# Live Suricata SYN detection test

## Question

Does SID 1000001 detect an ordinary port scan when Suricata inspects live
traffic, and does it stay quiet during normal web access?

## Method

Two temporary Linux network namespaces represent VLAN 30 (`10.10.30.5`) and
VLAN 20 (`10.10.20.15`). Suricata and tcpdump listen on the server side of a
veth pair. The traffic is real and live, but generated for the test. It does not
use a physical interface or reach another host.

## Results

**Baseline: physical Kali Linux machine, Suricata 8.0.9, SID 1000001 only**

| Case | SYNs to the rule's four ports | Alerts |
| --- | ---: | ---: |
| Single scan of the four ports | 4 | 0 |
| Scan of ports 1-10000 | 4 | 0 |
| Four repeated scans of the four ports | 16 | 8 |

**Comparison of both rules: identical counts on the Kali machine (Suricata 8.0.9,
one run) and in a cloud container (Suricata 7.0.3, two runs)**

| Case | SYNs, all ports | SID 1000001 | SID 1000002 |
| --- | ---: | ---: | ---: |
| Scan of four ports | 4 | 0 | 0 |
| Scan of ports 1-100 | 100 | **0** | 1 |
| Scan of ports 1-10000 | 10000 | **0** | 1 |
| Slow scan, one port per second | 25 | 0 | 0 |
| Benign: 12 web requests, 0.5 s apart | 12 | **4** | 0 |
| Benign: 40 simultaneous web requests | 40 | **32** | 1 |

## Interpretation

- **False negative:** an ordinary scan sends about one SYN per port. SID 1000001
  watches four ports and needs more than eight SYNs, so it does not alert.
- **False positive:** SID 1000001 alerts on ordinary repeated web requests.
- SID 1000002 watches all ports and alerts once per source and ten-second window
  after 20 SYNs. It improved both results in the tested cases.

## Limits

- SID 1000002 measures connection rate, not distinct ports. It misses slow and
  very small scans and can alert on a legitimate burst.
- The threshold is a lab value. No general false-positive rate is established.
- The Kali baseline used an earlier version of the test script, identified by hash in
  the [summary](SURICATA-LIVE-001-summary.json). The figures come from its console
  output; packet captures and logs are retained outside the repository.
- No live delivery to a Wazuh manager was tested, and Wazuh rule 100010 does not
  cover SID 1000002.

## Reproduce

~~~sh
sudo tools/run_live_suricata_lab.sh /tmp/homelab-live-output
~~~

Requires iproute2, nmap, Suricata, tcpdump, jq, curl and Python 3. The script
removes the namespaces on exit and refuses to overwrite existing output.
