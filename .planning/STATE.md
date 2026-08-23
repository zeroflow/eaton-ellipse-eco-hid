---
gsd_state_version: '1.0'
status: planning
progress:
  total_phases: 5
  completed_phases: 0
  total_plans: 0
  completed_plans: 0
  percent: 0
---

# Project State

## Project Reference

See: .planning/PROJECT.md (aktualisiert 2026-08-23)

**Core value:** Die USV-Daten stehen dauerhaft und ohne manuelles Zutun im Netz — ein Aussetzer darf passieren, ein Hänger bis zum Neustart oder Umstecken nicht.
**Current focus:** Phase 1 — Erholungsleiter entkoppeln und beobachtbar machen

## Current Position

Phase: 1 von 5 (Erholungsleiter entkoppeln und beobachtbar machen)
Plan: 0 von TBD in der aktuellen Phase
Status: Ready to plan
Last activity: 2026-08-23 — Roadmap erstellt, 40/40 v1-Anforderungen zugeordnet

Progress: [░░░░░░░░░░] 0%

## Performance Metrics

**Velocity:**
- Total plans completed: 0
- Average duration: —
- Total execution time: —

**By Phase:**

| Phase | Plans | Total | Avg/Plan |
|-------|-------|-------|----------|
| - | - | - | - |

**Recent Trend:**
- Last 5 plans: —
- Trend: —

*Wird nach jedem abgeschlossenen Plan aktualisiert*

## Accumulated Context

### Decisions

Vollständiges Entscheidungsprotokoll in PROJECT.md (Key Decisions). Für die aktuelle Arbeit relevant:

- Erholungsstufe 3 bleibt dauerhaft aus (M1 durchgefallen: Root-Port nicht schaltbar, VBUS konstant 4,8 V) — der Schalter für Stufe 3 und Stufe 4 wird entkoppelt
- Erst ausrollen und beobachten, dann härten — die Altausfälle passierten ohne den Robustheits-Zweig
- Der gebündelte Gerätedurchgang des Deckungsabgleichs reist im Rollout-Termin mit (ein Produktivgerät, drei abhängige Verbraucher)
- Erfolg bei Upstream ist „PR gestellt", nicht „gemerged"
- Kein künstlich provozierter Ausfall vor der Beobachtungsfrist — der Preis ist bewusst gezahlt

### Pending Todos

Keine.

### Blockers/Concerns

- **A0 (kritisch, vor Tag 0):** HA-Recorder-Purge steht standardmäßig auf 10 Tage und würde den 14-Tage-Nachweis löschen, bevor er gebraucht wird — SOAK-01 muss am echten Gerät geprüft, nicht angenommen werden
- **A1/A2 (vor dem Rollout):** USB-Host-Client-API auf Aufrufer aus mehreren Tasks auditieren; `ASSERTION_LEVEL` klären und den `get_string_descriptor()`-Zwilling-Bug fixen, sonst reißt ein `abort()` an der Erholungsleiter vorbei
- **Auflage während des Beobachtungsfensters:** `fix/hid-robustheit` darf nicht rebased werden, solange Phase 3 daraus PR-Zweige schneidet
- **Provenienz:** `external_components: type: local` pinnt keinen Git-Ref — ohne PROV-01..03 ließe sich der 14-Tage-Nachweis keinem Codestand zuordnen

## Deferred Items

| Category | Item | Status | Deferred At |
|----------|------|--------|-------------|
| Upstream | PR-07: Erholungsleiter als eigener PR — Vorbedingung ist SOAK-03 | v2 | 2026-08-23 |
| Beobachtbarkeit | DIAG-08: Crash-Schnappschuss in RTC-noinit-Speicher | v2 | 2026-08-23 |

## Session Continuity

Last session: 2026-08-23
Stopped at: ROADMAP.md und STATE.md geschrieben, Rückverfolgbarkeit in REQUIREMENTS.md gefüllt
Resume file: None
