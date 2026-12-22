# SOC Tier 1 Detection Walkthrough — Suricata and Wazuh

## Purpose and evidence boundary

This walkthrough connects the repository's existing bounded Suricata and Wazuh test evidence to a Tier 1 analyst workflow. It is an interpretation of retained synthetic test artifacts, not a production alert, live attack, operating SIEM service or proof of control effectiveness.

Evidence classification: `EXECUTED_SYNTHETIC_TEST_EVIDENCE`.

## Reviewer path

1. [Suricata detection rule](../../detections/suricata/local.rules)
2. [Suricata execution summary](executions/suricata/SURICATA-EXEC-001-summary.json)
3. [Wazuh correlation rule](../../detections/wazuh/local_rules.xml)
4. [Wazuh execution summary](executions/wazuh/WAZUH-EXEC-001-summary.json)
5. [Wazuh execution details](executions/wazuh/README.md)
6. [Security evidence register](evidence-register.md)
7. [Purple-team scenario and safety boundaries](purple-team-runs/RUNBOOK-001-recon-and-pivoting.md)

## 1. Detection intake

The controlled scenario models repeated TCP SYN traffic from the historical synthetic VLAN 30 range toward selected service ports in the synthetic VLAN 20 range.

Suricata SID `1000001` uses a source-tracked threshold: more than eight qualifying SYN packets within ten seconds. The rule is a bounded lab heuristic. A match is an indicator for investigation, not proof of a port scan, compromise or successful access.

Important topology boundary: the synthetic VLAN 30 / VLAN 20 scenario is the historical reference topology used by the detection test vectors. It is not the current native FreeBSD PF topology.

## 2. Evidence observed

### Suricata

The retained Suricata 8.0.6 offline replay records:

| Test | Input | Observed SID 1000001 alerts |
|---|---|---:|
| Positive | 9 qualifying SYN packets | 1 |
| Negative control 1 | 7 SYN packets below threshold | 0 |
| Negative control 2 | 8 ACK packets outside the SYN rule | 0 |

Configuration validation and all three offline replay commands returned exit code 0. The evidence is in [SURICATA-EXEC-001](executions/suricata/SURICATA-EXEC-001-summary.json).

### Wazuh

The retained Wazuh 4.14.7 `wazuh-logtest` execution evaluated the canonicalized Suricata alert:

- Decoder: `json`.
- Matched rule: `100010`.
- Rule level: `7`.
- ATT&CK technique recorded by the rule: `T1046`.
- Positive assertion: `100010:7:json`, exit code 0.
- Two bounded negative inputs: no match for rule `100010`.

See [WAZUH-EXEC-001](executions/wazuh/WAZUH-EXEC-001-summary.json) and its [execution notes](executions/wazuh/README.md).

## 3. Tier 1 interpretation

**What is supported:** the specified synthetic PCAP crossed the configured Suricata threshold; the retained Suricata alert was then decoded and matched by the Wazuh rule test. The two retained negative controls did not match the same Suricata/Wazuh conditions.

**What is not supported:** the evidence does not establish that a live host performed reconnaissance, that a production SIEM received or stored an alert, that a firewall blocked the traffic, or that the controls are effective against a broad population of traffic.

The Wazuh numeric rule level is not the repository's incident severity scale. Do not automatically convert level 7 into a Medium or High incident.

## 4. Analyst disposition

For this test fixture, the correct result is **expected positive detection test**. It is not a real incident and must not be recorded as a production True Positive.

If equivalent telemetry appeared in an actual environment, a Tier 1 analyst should:

1. Validate source and destination assets, ownership, zone membership and business purpose.
2. Confirm the event timestamp, sensor, rule SID, packet direction and available packet metadata.
3. Review connection attempts, destination ports, frequency, duration and any successful sessions.
4. Correlate firewall, endpoint, DNS, authentication and SIEM events where available.
5. Check whether the source is an authorized scanner, monitoring system, vulnerability assessment or approved test.
6. Assess affected asset criticality, scope, confidence and possible impact.
7. Document observations, benign alternatives, unknowns and evidence references.
8. Escalate unresolved or corroborated suspicious activity according to the employer's policy.

Do not block an address, isolate an endpoint or change firewall policy solely because a rule matched. Follow the organization's authority and containment procedures.

## 5. Separate firewall evidence

The repository has two distinct firewall evidence classes:

- **Reference nftables harness:** bounded synthetic allow/deny tests and rule counters, documented under [firewall execution evidence](executions/firewall/README.md).
- **Native FreeBSD PF lab:** observed routing, NAT, inter-zone allow/deny behavior and controlled reboot persistence, documented under [native PF execution evidence](executions/freebsd-pf-segmentation/README.md).

Neither is the same execution as the Suricata offline PCAP replay or Wazuh `wazuh-logtest` run. The Suricata evidence explicitly records `firewall_enforcement_observed=false`; the Wazuh evidence also records no firewall enforcement.

## 6. Known limitations

- The PCAPs are deterministic synthetic test vectors, not captured production traffic.
- The positive test exercises one bounded SYN threshold and selected destination ports.
- Two negative controls do not establish a general false-positive rate.
- The Wazuh test proves decoder and rule evaluation, not Manager ingestion, alert persistence, notification delivery or operational monitoring.
- The test does not validate the unified live packet path from a network sensor through a running Wazuh Manager.
- ATT&CK T1046 is a rule mapping for the simulated behavior, not proof of adversary intent.
- The reference detection topology must not be conflated with the current native PF topology.

## 7. Evidence and reproduction

- [Machine-readable evidence manifest](evidence-manifest.json)
- [Human-readable evidence register](evidence-register.md)
- [Suricata test runner](../../tools/run_suricata_tests.sh)
- [Wazuh test runner](../../tools/run_wazuh_tests.sh)
- [Repository validation workflow](../../.github/workflows/lint-and-validate.yml)

Reproduce only in the authorized isolated lab. Preserve the existing evidence, record tool versions and exit codes, and publish only reviewed synthetic derivatives. Do not change classifications or expected outcomes merely to obtain a passing test.
