#!/usr/bin/env bash
# Live path test on Linux: generated traffic -> Suricata -> eve.json -> Wazuh.
#
# Traffic stays inside two temporary network namespaces. Wazuh runs in a
# container without network access and only starts the three daemons this path
# needs: wazuh-db, wazuh-analysisd and wazuh-logcollector. There is no agent,
# indexer, dashboard or notification.
#
# Usage: sudo tools/run_live_suricata_wazuh_lab.sh <new-output-directory>
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo." >&2; exit 1; }
[ "$#" -eq 1 ] || { echo "Usage: $0 <new-output-directory>" >&2; exit 1; }
for tool in ip nmap suricata jq tcpdump curl python3 docker; do
  command -v "$tool" >/dev/null || { echo "Missing tool: $tool" >&2; exit 1; }
done

out=$(realpath -m "$1")
[ ! -e "$out" ] || { echo "Output already exists: $out" >&2; exit 1; }
cd "$(dirname "$0")/.."
root=$PWD

image=${WAZUH_IMAGE:-wazuh/wazuh-manager@sha256:c364ef100ba40d501537b1668a5a72bba4c4fbcf39bbef6a02123ff221fc40d0}
container=homelab-wazuh-live-$$
attacker=hl-attacker
server=hl-server
for ns in "$attacker" "$server"; do
  if ip netns list | grep -qw "$ns"; then
    echo "Namespace already exists: $ns" >&2
    exit 1
  fi
done

mkdir -p "$out/suricata"
web_root=$(mktemp -d)
suricata_pid=
tcpdump_pid=
web_pid=

cleanup() {
  docker rm -f "$container" >/dev/null 2>&1 || true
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

wait_for() { # pattern, file, seconds
  for _ in $(seq "$3"); do
    grep -q "$1" "$2" 2>/dev/null && return 0
    sleep 1
  done
  echo "Timed out waiting for '$1' in $2" >&2
  return 1
}

docker image inspect "$image" >/dev/null 2>&1 || docker pull -q "$image"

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
ip netns exec "$server" tcpdump -Z root -i hl-s -U -w "$out/live.pcap" \
  2>"$out/tcpdump.log" &
tcpdump_pid=$!
ip netns exec "$server" suricata -i hl-s -k none -l "$out/suricata" \
  -c tests/suricata/suricata.yaml -S detections/suricata/local.rules \
  >"$out/suricata-console.log" 2>&1 &
suricata_pid=$!
wait_for "Engine started" "$out/suricata-console.log" 30
eve=$out/suricata/eve.json
[ -f "$eve" ] || { echo "Suricata did not create eve.json" >&2; exit 1; }

# The image entrypoint would start every manager service, so it is bypassed.
docker run -d --name "$container" \
  --network none \
  --memory 512m --memory-swap 512m \
  --pids-limit 256 \
  --security-opt no-new-privileges \
  --mount "type=bind,src=$root/detections/wazuh/local_rules.xml,dst=/var/ossec/etc/rules/local_rules.xml,readonly" \
  --mount "type=bind,src=$root/detections/wazuh/suricata_syn_rate_rules.xml,dst=/var/ossec/etc/rules/suricata_syn_rate_rules.xml,readonly" \
  --mount "type=bind,src=$out/suricata,dst=/eve,readonly" \
  --entrypoint /bin/sleep "$image" 1800 >/dev/null

docker exec -i "$container" /bin/bash -s >"$out/wazuh-start.log" 2>&1 <<'WAZUH'
set -eu
# Restore the default files that the image entrypoint normally puts in place.
cd /var/ossec/data_tmp/exclusion
find . -type f | while read -r file; do cp -p "$file" "/$file"; done
cat >>/var/ossec/etc/ossec.conf <<'XML'
<ossec_config>
  <localfile>
    <log_format>json</log_format>
    <location>/eve/eve.json</location>
  </localfile>
</ossec_config>
XML
for daemon in wazuh-db wazuh-analysisd wazuh-logcollector; do
  "/var/ossec/bin/$daemon"
  sleep 3
done
WAZUH

ready=false
for _ in $(seq 60); do
  docker exec "$container" cat /var/ossec/logs/ossec.log >"$out/ossec.log" 2>/dev/null || true
  if grep -q "Analyzing file: '/eve/eve.json'" "$out/ossec.log" &&
    grep -q "wazuh-logcollector: INFO: Started" "$out/ossec.log"; then
    ready=true
    break
  fi
  sleep 1
done
[ "$ready" = true ] || { echo "Wazuh did not start; see $out" >&2; exit 1; }
sleep 5

count_eve() {
  jq -s --argjson sid "$1" \
    '[.[] | select(.event_type == "alert" and .alert.signature_id == $sid)] | length' "$eve"
}

fetch_alerts() {
  docker exec "$container" cat /var/ossec/logs/alerts/alerts.json >"$out/wazuh-alerts.json"
}

count_wazuh() {
  jq -s --arg id "$1" '[.[] | select(.rule.id == $id)] | length' "$out/wazuh-alerts.json"
}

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

failures=0
s1=0 s2=0 w1=0 w2=0
run_case() { # name, expectation for rule 100011 (zero|some|report), command...
  local name=$1 expectation=$2 n1 n2 m1 m2 verdict=PASS
  shift 2
  echo "== $name $(date -u +%Y-%m-%dT%H:%M:%SZ)" >>"$out/traffic.log"
  "$@" >>"$out/traffic.log" 2>&1
  # Longer than the ten-second rule window, so cases do not share a counter.
  sleep 13
  fetch_alerts
  n1=$(($(count_eve 1000001) - s1)); n2=$(($(count_eve 1000002) - s2))
  m1=$(($(count_wazuh 100010) - w1)); m2=$(($(count_wazuh 100011) - w2))
  s1=$((s1 + n1)); s2=$((s2 + n2)); w1=$((w1 + m1)); w2=$((w2 + m2))
  # Every Suricata alert must arrive in Wazuh as exactly one alert.
  [ "$n1" -eq "$m1" ] && [ "$n2" -eq "$m2" ] || verdict=FAIL
  case $expectation in
    zero) [ "$m2" -eq 0 ] || verdict=FAIL ;;
    some) [ "$m2" -ge 1 ] || verdict=FAIL ;;
    report) [ "$verdict" = FAIL ] || verdict=REPORTED ;;
  esac
  [ "$verdict" != FAIL ] || failures=$((failures + 1))
  printf '%-14s sid1000001=%-3s rule100010=%-3s sid1000002=%-3s rule100011=%-3s %s\n' \
    "$name" "$n1" "$m1" "$n2" "$m2" "$verdict"
}

date -u +%Y-%m-%dT%H:%M:%SZ
suricata -V
nmap --version | head -1
docker exec "$container" /var/ossec/bin/wazuh-control info 2>/dev/null | grep VERSION || true
sha256sum detections/suricata/local.rules detections/wazuh/*.xml

run_case scan_1_1000  some   scan -p 1-1000
run_case web_paced    zero   web 12 0.5
run_case web_burst    report web 40 0

docker stats --no-stream --format 'wazuh_memory={{.MemUsage}}' "$container"
docker exec "$container" cat /var/ossec/logs/ossec.log >"$out/ossec.log"

if [ "$failures" -ne 0 ]; then
  echo "LIVE_PIPELINE_LAB=FAIL cases=$failures"
  exit 1
fi
echo "LIVE_PIPELINE_LAB=PASS"
