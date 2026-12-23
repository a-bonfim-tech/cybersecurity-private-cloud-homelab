# SOC Tier 1 alert triage case

## Case record

| Field | Value |
| --- | --- |
| Case ID | LAB-SOC-001 (illustrative ticket) |
| Classification | EXECUTED_SYNTHETIC_TEST_EVIDENCE |
| Status | Closed — expected positive detection test (illustrative disposition) |
| Source | Offline Suricata replay and separate Wazuh logtest |
| Incident severity | Not applicable to this synthetic fixture |
| Confidence | High for the bounded rule match; no assessment of real adversary intent |
| ATT&CK | T1046 — Network Service Discovery (rule mapping) |

This is a retrospective analyst exercise based on retained evidence, not an actual incident ticket or a live SIEM alert. No response actions or escalation were executed.

## Evidence and timeline

The following is a logical evidence sequence, not a reconstructed production timeline. Consult the source artifacts for recorded execution metadata.

| Sequence | Observation | Evidence |
| --- | --- | --- |
| 1 | Nine qualifying SYN packets in the positive fixture; one SID 1000001 alert | [Suricata summary](executions/suricata/SURICATA-EXEC-001-summary.json) |
| 2 | Seven SYN packets and eight ACK packets in separate negative fixtures; zero matching alerts in each | Same Suricata summary |
| 3 | Canonicalized alert evaluated by Wazuh logtest: JSON decoder, rule 100010, level 7 | [Wazuh summary](executions/wazuh/WAZUH-EXEC-001-summary.json) |
| 4 | Two bounded Wazuh negative inputs did not match rule 100010 | Same Wazuh summary |

The historical synthetic source and destination ranges are VLAN 30 and VLAN 20 respectively. They are not the current native PF topology. No unified live sensor-to-manager path is demonstrated.

## Triage and hypotheses

| Hypothesis | Assessment |
| --- | --- |
| Expected synthetic reconnaissance pattern | Supported by fixture design and matching rule |
| Authorized scanner or monitoring activity | Plausible alternative in a real environment; not investigated here |
| Unauthorized reconnaissance | Would require corroborating telemetry and asset context; not established |
| Successful access or compromise | Not established by SYN traffic or a rule match |

In a live environment, confirm asset ownership, approved scan windows, event timestamps, sensor identity, destination services, session outcomes and related endpoint, firewall and authentication telemetry. Record missing data explicitly.

## Severity and escalation

Wazuh level 7 is a rule level, not an incident severity. For a real alert, determine priority using asset criticality, scope, corroboration, confidence and organizational policy. Escalate unresolved suspicious activity or evidence of successful access according to the applicable playbook. Do not isolate hosts or block addresses solely on the rule match.

## Illustrative Tier 2 handover (not sent)

- **Observation:** threshold-based SYN detection; corresponding Wazuh rule evaluation.
- **Evidence:** SID 1000001, rule 100010, T1046 mapping and linked execution summaries.
- **Unknowns in a live equivalent:** asset identity, authorization, successful sessions, impact and corroborating telemetry.
- **Requested investigation if escalated:** establish scope, verify authorized activity and review related network and endpoint events.
- **Containment:** none performed; authorization and evidence required.

## Closure

Disposition: expected positive detection test, not a production true positive. The bounded negative controls support the tested conditions only; no general false-positive rate is inferred. No production ingestion, notification, firewall enforcement or compromise is claimed.

See the [detection walkthrough](SOC-TIER1-DETECTION-WALKTHROUGH.md), [evidence register](evidence-register.md) and [manifest](evidence-manifest.json) for source context and integrity references. This document is an interpretation, not a replacement for the retained execution artifacts.
