# Phase 6: UPS-gesteuerter Power-Cycle bei Low Battery (shutdown.return) - Discussion Log

> **Audit trail only.** Do not use as input to planning, research, or execution agents.
> Decisions are captured in CONTEXT.md — this log preserves the alternatives considered.

**Date:** 2026-09-16
**Phase:** 06-ups-gesteuerter-power-cycle-bei-low-battery-shutdown-return
**Areas discussed:** Delay-Werte & Number-Entities, Trigger/Boot/Flanke, Router-Shutdown-Hook (R5), Beobachtbarkeit & Gerätetests

---

## Delay-Werte & Number-Entities

| Option | Description | Selected |
|--------|-------------|----------|
| HA-Number, ESP-lokal | NVS, schreibt nicht in USV | ✓ |
| Fest in YAML | nur per OTA änderbar | |
| YAML-Default + HA-Number | Kombination | |

| Option (Alt-Numbers, 1. Runde) | Description | Selected |
|--------|-------------|----------|
| Umbauen auf ESP-lokal | | |
| Aus eaton-YAML entfernen | | |
| Unverändert lassen | | |

**User's choice:** Rückfrage „sorgen die sofort dafür, dass die UPS ausschaltet?" → Erklärung aus NUT `mge-hid.c`, dann „klären oder sag mir, wie ich teste" → Testanleitung (Lasten an Wand, Number = 600, Sensor beobachten) → „Ich teste jetzt".
**Testergebnis (Anwender):** Wert zählte im 10-s-Takt von 600 herunter; bei 0 alle Ausgänge aus; kam nicht von selbst zurück, erst per Tastendruck; Ausgang an nur an Output Voltage erkennbar, „online" auch bei Ausgang aus.

| Option (Alt-Numbers, 2. Runde) | Description | Selected |
|--------|-------------|----------|
| Sofort entschärfen + umbauen | Quick-Task-Flash vorab | |
| Nur in Phase 6 umbauen | Falle bleibt bis Rollout | ✓ |
| Neue Typen, alte für Upstream lassen | | |

| Option (Sensor-Anzeige) | Description | Selected |
|--------|-------------|----------|
| Rohwert zeigen | -1 = inaktiv | ✓ |
| Nur Readback im Log | | |

| Option (R8) | Description | Selected |
|--------|-------------|----------|
| Nur warnen | | ✓ |
| Delay kappen | | |

| Option („Ausgang an"-Entity) | Description | Selected |
|--------|-------------|----------|
| Ja, als Teil von R7 | | ✓ |
| Nein, Output Voltage reicht | | |

---

## Trigger, Boot & Flanke

| Option (Merker) | Description | Selected |
|--------|-------------|----------|
| Readback 0x09 ≠ -1 | USV als Quelle | ✓ (nach Klärung) |
| Readback + NVS-Merker | | |

**Notes:** Rückfrage „per default steht der Wert ja auf einem korrekten Wert — oder rechnen wir -1 um?" → ja, heute -1 → 20/30; mit Rohwert-Anzeige eindeutig.

| Option (Boot-Fall) | Description | Selected |
|--------|-------------|----------|
| Default nichts, per YAML schaltbar | | |
| Immer auslösen, wenn kein Countdown | | |

**User's choice:** „Du entscheide" → Claude: auslösen, abschaltbar per `trigger_on_boot` (Default true).

| Option (Flattern) | Description | Selected |
|--------|-------------|----------|
| Nein, solange Countdown läuft | | ✓ |
| Neu scharf nach Mindestzeit | | |

| Option (Stale-Daten) | Description | Selected |
|--------|-------------|----------|
| Nur bei frischen Daten | | ✓ |
| Veraltet = Bedingung falsch | | |

---

## Router-Shutdown-Hook (R5)

| Option (Umfang) | Description | Selected |
|--------|-------------|----------|
| Ja, als YAML-Automation | | ✓ (später durch NUT/FSD ersetzt) |
| Nur Trigger-Punkt | | |
| Eigene Folgephase | | |

| Option (Mechanismus) | Description | Selected |
|--------|-------------|----------|
| HTTP an OpenWrt | | |
| HA-Event | | |
| MQTT | | |
| Recherche | | |

**User's choice:** „Der Router hat NUT und zieht sich den Status."

| Option (Einbindung) | Description | Selected |
|--------|-------------|----------|
| FSD aus Countdown-Readback | | ✓ (nach Erklärung „was ist FSD") |
| FSD + YAML-Automation-Hook | | |
| Nur vorhandenes OB LB | | |

| Option (Reihenfolge) | Description | Selected |
|--------|-------------|----------|
| Nein, sofort beides | | ✓ |
| Kurze feste Wartezeit | | |

| Option (Router-Cfg prüfen) | Description | Selected |
|--------|-------------|----------|
| Ja, nur lesen | | |
| Nein, liegt außerhalb | | ✓ |

---

## Beobachtbarkeit & Gerätetests

| Option (R7) | Description | Selected |
|--------|-------------|----------|
| Entities + Log | | ✓ |
| Nur Log | | |

| Option (Testablauf) | Description | Selected |
|--------|-------------|----------|
| Lasten an die Wand, nur T3/T5 echt | | ✓ |
| Alles in echter Topologie | | |

| Option (T3-LB) | Description | Selected |
|--------|-------------|----------|
| Low Threshold 90 %, danach zurück | | ✓ |
| Anderer Weg | | |

---

## Claude's Discretion

- Boot-Verhalten (D-07): auslösen bei anliegender Bedingung und `0x09 = -1`, abschaltbar.
- YAML-/Entity-Namen, Quelle für „USV-Ausgang an".

## Deferred Ideas

- Router-Hang-Watchdog; upsmon-Konfiguration des Routers; Outlet-Gruppen-Variante; generischer Automation-Hook.
