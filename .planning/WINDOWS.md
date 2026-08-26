---
schema_version: 1
open_count: 0
waived_count: 0
fixed_count: 1
total_count: 1
last_updated: 2026-08-26T12:11:47.558Z
---

# Broken Windows Ledger

> Cross-phase defect register. `/gsd-ship` blocks while `open_count > 0`.
> Waive with `gsd-tools windows waive <id> "<reason>"` (reason required).
> Mark fixed with `gsd-tools windows fixed <id>`.

| id | phase | kind | file | line | description | status | reason | recorded_at | resolved_at |
|----|-------|------|------|------|-------------|--------|--------|-------------|-------------|
| 1 | 01 | unrun-verify | tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv |  | Vier neue Diagnose-Entities (recovery_errors_stage1/2/4, last_recovery_reason) haben keine Zeile in der Deckungstabelle -- hid_coverage_test.sh zeigt jetzt 12 statt 8 Verstoesse; ausserhalb des Scopes von Plan 01-02, aus 01-01 bereits bekannt | fixed |  | 2026-08-23T21:13:19.820Z | 2026-08-26T12:11:47.558Z |

````json
[
  {
    "id": 1,
    "kind": "unrun-verify",
    "phase": "01",
    "file": "tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv",
    "line": null,
    "description": "Vier neue Diagnose-Entities (recovery_errors_stage1/2/4, last_recovery_reason) haben keine Zeile in der Deckungstabelle -- hid_coverage_test.sh zeigt jetzt 12 statt 8 Verstoesse; ausserhalb des Scopes von Plan 01-02, aus 01-01 bereits bekannt",
    "status": "fixed",
    "reason": "",
    "recorded_at": "2026-08-23T21:13:19.820Z",
    "resolved_at": "2026-08-26T12:11:47.558Z"
  }
]
````
