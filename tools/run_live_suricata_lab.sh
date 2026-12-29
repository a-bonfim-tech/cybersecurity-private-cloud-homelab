#!/usr/bin/env bash
# Live Suricata comparison of SID 1000001 and SID 1000002 on Linux.
#
# Traffic stays inside two temporary network namespaces joined by a veth pair.
# No physical interface is used and nothing leaves the host. Needs root for the
# namespaces and packet capture.
#
# Usage: sudo tools/run_live_suricata_lab.sh <new-output-directory>
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo." >&2; exit 1; }
[ "$#" -eq 1 ] || { echo "Usage: $0 <new-output-directory>" >&2; exit 1; }
for tool in ip nmap suricata jq tcpdump curl python3; do
  command -v "$tool" >/dev/null || { echo "Missing tool: $tool" >&2; exit 1; }
done

out=$(realpath -m "$1")
[ ! -e "$out" ] || { echo "Output already exists: $out" >&2; exit 1; }
cd "$(dirname "$0")/.."

attacker=hl-attacker
server=hl-server
for ns in "$attacker" "$server"; do
  if ip netns list | grep -qw "$ns"; then
    echo "Namespace already exists: $ns" >&2
    exit 1
  fi
done

mkdir -p "$out"
web_root=$(mktemp -d)
suricata_pid=
tcpdump_pid=
web_pid=

cleanup() {
  for pid in $suricata_pid $tcpdump_pid $web_pid; do
    kill "$pid" 2>/dev/null || true
  done
  wait 2>/dev/null || true
  ip netns del "$attacker" 2>/dev/null || true
  ip netns del "$server" 2>/dev/null || true
  rm -rf "$web_root"
  [ -z "${SUDO_USER:-}" ] || chown -R "$SUDO_USER": "$out"
}
trap cleanup EXIT

ip netns add "$attacker"
ip netns add "$server"
ip link add hl-a netns "$attacker" type veth peer name hl-s netns "$server"
ip -n "$attacker" addr add 10.10.30.5/24 dev hl-a
ip -n "$server" addr add 10.10.20.15/24 dev hl-s
ip -n "$attacker" link set lo up
ip -n "$server" link set lo up
ip -n "$attacker" link set hl-a up
ip -n "$server" link set hl-s up
ip -n "$attacker" route add 10.10.20.0/24 dev hl-a
ip -n "$server" route add 10.10.30.0/24 dev hl-s

ip netns exec "$server" python3 -m http.server 8080 \
  --bind 10.10.20.15 --directory "$web_root" >/dev/null 2>&1 &
web_pid=$!

scan() {
  ip netns exec "$attacker" nmap -n -Pn -sS "$@" 10.10.20.15
}

web() { # requests, pause in seconds
  local pids=()
  for _ in $(seq "$1"); do
    ip netns exec "$attacker" curl -sS -m 10 -o /dev/null http://10.10.20.15:8080/ &
    pids+=("$!")
    sleep "$2"
  done
  wait "${pids[@]}"
}

count_sid() {
  jq -s --argjson sid "$1" \
    '[.[] | select(.event_type == "alert" and .alert.signature_id == $sid)] | length' "$2"
}

failures=0
run_case() { # name, expectation for SID 1000002 (zero|some|report), command...
  local name=$1 expectation=$2 dir=$out/$1 syn old new verdict
  shift 2
  mkdir "$dir"
  ip netns exec "$server" tcpdump -Z root -i hl-s -U -w "$dir/live.pcap" \
    2>"$dir/tcpdump.log" &
  tcpdump_pid=$!
  ip netns exec "$server" suricata -i hl-s -k none -l "$dir" \
    -c tests/suricata/suricata.yaml -S detections/suricata/local.rules \
    >"$dir/console.log" 2>&1 &
  suricata_pid=$!
  for _ in $(seq 30); do
    grep -q "Engine started" "$dir/console.log" && break
    sleep 1
  done
  grep -q "Engine started" "$dir/console.log" || {
    echo "Suricata did not start; see $dir/console.log" >&2
    exit 1
  }
  sleep 2

  "$@" >"$dir/traffic.log" 2>&1

  sleep 3
  kill -INT "$suricata_pid" "$tcpdump_pid"
  wait "$suricata_pid" "$tcpdump_pid" || true
  suricata_pid=
  tcpdump_pid=

  # SYN set and ACK clear, matching the direction both rules inspect.
  syn=$(tcpdump -Z root -nr "$dir/live.pcap" \
    'src 10.10.30.5 and tcp[13] & 0x12 = 0x02' 2>/dev/null | wc -l)
  old=$(count_sid 1000001 "$dir/eve.json")
  new=$(count_sid 1000002 "$dir/eve.json")
  case $expectation in
    zero) [ "$new" -eq 0 ] && verdict=PASS || verdict=FAIL ;;
    some) [ "$new" -ge 1 ] && verdict=PASS || verdict=FAIL ;;
    report) verdict=REPORTED ;;
  esac
  [ "$verdict" != FAIL ] || failures=$((failures + 1))
  printf '%-18s syn=%-6s sid1000001=%-3s sid1000002=%-3s %s\n' \
    "$name" "$syn" "$old" "$new" "$verdict"
}

date -u +%Y-%m-%dT%H:%M:%SZ
suricata -V
nmap --version | head -1
sha256sum detections/suricata/local.rules

# Known limits are asserted too, so a behavior change is noticed.
run_case scan_four_ports  zero   scan -p 22,80,443,8080
run_case scan_1_100       some   scan -p 1-100
run_case scan_1_10000     some   scan -p 1-10000
run_case scan_slow        zero   scan -p 1-25 --scan-delay 1s
run_case web_paced        zero   web 12 0.5
run_case web_burst        report web 40 0

if [ "$failures" -ne 0 ]; then
  echo "LIVE_SURICATA_LAB=FAIL cases=$failures"
  exit 1
fi
echo "LIVE_SURICATA_LAB=PASS"
