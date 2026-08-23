# Phase 1: Erholungsleiter entkoppeln und beobachtbar machen - Discussion Log

> **Nur Prüfspur.** Nicht als Eingabe für Planungs-, Recherche- oder
> Ausführungsagenten benutzen. Die Entscheidungen stehen in CONTEXT.md — dieses
> Protokoll bewahrt die verworfenen Alternativen.

**Datum:** 2026-08-23
**Phase:** 1 — Erholungsleiter entkoppeln und beobachtbar machen
**Besprochene Bereiche:** Stufe-4-Auslöser und Tempo, Neustart-Sperre bei
Batteriebetrieb, Stilllegung der Stufe 3, Provenienz bei schmutzigem Checkout

---

## Verlauf

Die erste Fragerunde bot vier breite Grauzonen zur Auswahl an (Stufe 3
stilllegen / Stufe-4-Auslöser / Zuschnitt der Diagnose-Entities /
Provenienz-Kette). Der Nutzer brach sie ab mit „entscheide du. strikt
notwendig?" und bat anschließend um eine neue Fragestellung.

Daraufhin wurde umgestellt: Was eine vertretbare Voreinstellung hat, wurde ohne
Rückfrage entschieden und offengelegt; gefragt wurde nur dort, wo ein Fehlgriff
das produktive Gerät oder den späteren Nachweis kostet. Vier Fragen blieben, alle
vier wurden mit der jeweils empfohlenen Antwort beschieden.

---

## Stufe-4-Auslöser und Tempo

**Frage:** Stufe 2 ist erschöpft (2 Anläufe, ~3–4 min ohne Lesezyklus). Wann darf
die Bridge neu starten?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Sofort (Empfohlen) | Neustart, sobald Stufe 2 durch ist — ~3–4 min Ausfall statt 30. Passt zum Core Value; die Neustartschleife verhindert das `RebootBudget` im NVS (2 je Ausfall, 3 je 24 h). | ✓ |
| Eigene Frist, ~10 min | Stufe 2 erschöpft *und* 10 min ohne Lesezyklus. Mittelweg. | |
| Beim 30-Minuten-Auslöser bleiben | Nur die Entkopplung, kein neuer Auslöser. Widerspräche Erfolgskriterium 2 der Roadmap. | |

**Wahl:** Sofort.
**Anmerkungen:** Deckt Erfolgskriterium 2 der Roadmap („ohne Umweg über den auf
dieser Hardware nie laufenden Stufe-3-Anlauf und ohne auf den 30-Minuten-
Zeitauslöser zu warten"). Der 30-Minuten-Auslöser bleibt als zweiter Weg
bestehen, für den Fall, dass Stufe 2 gar nicht erst anläuft.

---

## Neustart-Sperre bei Batteriebetrieb

**Frage:** Netzausfall ohne Low-Battery — darf die Bridge dann neu starten?
RECOV-05 sagt „nein", der Code sperrt heute nur bei LB.

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Nur bei LB sperren (Empfohlen) | Heutiger Code bleibt. Bei langem Stromausfall ist die Bridge am wichtigsten; 20 s Neustart verkraftbar, ein Hänger über Stunden nicht. | ✓ |
| Auch bei Batteriebetrieb sperren | Wortgetreu zu RECOV-05. Preis: bei mehrstündigem Netzausfall heilt sich die Bridge nicht — im teuersten Moment. | |
| Bei Batterie sperren, aber befristet | Sperre fällt nach z. B. 15 min ohne Lesezyklus; LB sperrt weiter hart. | |

**Wahl:** Nur bei LB sperren.
**Anmerkungen:** Bewusste Abweichung vom heutigen Wortlaut der Anforderung
RECOV-05. CONTEXT.md ist maßgeblich; der Anforderungstext ist beim
Phasenübergang nachzuziehen. Als Nebenpunkt festgehalten in CONTEXT.md unter
„Deferred Ideas".

---

## Stilllegung der Stufe 3

**Frage:** Was passiert mit dem Code der Stufe 3 (Port-Zyklus)?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Compile-Zeit-Guard (Empfohlen) | Code bleibt lesbar, wird per Default nicht gebaut. Erfüllt RECOV-03 hart und bleibt für andere Hardware und Upstream erhalten. | ✓ |
| Eigener Laufzeit-Schalter, Default aus | `usb_port_power_cycle: false` mit Warnung in `dump_config()`. Weicher, aber scharfschaltbar. | |
| Ersatzlos löschen | Schlankster Code. Preis: die Arbeit ist weg, Upstream verlöre die Stufe. | |

**Wahl:** Compile-Zeit-Guard.
**Anmerkungen:** RECOV-03 verlangt „kann nicht versehentlich scharf geschaltet
werden" — ein YAML-Schlüssel mit Default `false` erfüllt das nur dem Buchstaben
nach. Folgewirkung: die drei heute an Stufe 3 gekoppelten Stufe-4-Auslöser
(`by_stage3`, `by_stuck`, `by_stage3_done`) verlieren ihre Grundlage und sind
mit stillzulegen.

---

## Provenienz bei schmutzigem Checkout

**Frage:** Uncommittete Änderungen in `esphome-components/` — wie streng?

| Option | Beschreibung | Gewählt |
|--------|--------------|---------|
| Bauen ja, flashen nein (Empfohlen) | SHA bekommt `-dirty`, `build.sh` läuft durch, `upload.sh` verweigert den Flash. | ✓ |
| Nur warnen | `-dirty` im SHA, alles läuft weiter. Bequem, aber der Nachweis kann auf „irgendwas plus lokale Änderungen" zeigen. | |
| Build bricht ab | Härteste Variante, kostet bei jedem Zwischenbau einen Commit. | |

**Wahl:** Bauen ja, flashen nein.
**Anmerkungen:** Trennt Entwicklungsbequemlichkeit von Nachweishärte. Der Flash
auf das produktive Gerät ist der Punkt, an dem der 14-Tage-Nachweis entsteht —
dort wird streng geprüft, davor nicht.

---

## Ohne Rückfrage entschieden

Vom Nutzer ausdrücklich delegiert („entscheide du"). Offengelegt vor der
Fragerunde:

- **Reset-Grund, Heap, Fragmentierung, Schleifenlaufzeit** über ESPHomes
  eingebaute `debug:`-Komponente als reines YAML statt eigenem C++ — deckt
  DIAG-04/05 ab, ohne das Kind-Repo anzufassen, das später an Upstream geht.
- **Fehlerzähler je Stufe** aus `RecoveryState::total_attempts` (monoton) statt
  `attempts` (wird zurückgesetzt, mit `total_increasing` unbrauchbar).
- **Fehlergrund (DIAG-02)** als `text_sensor` mit kurzem Enum, gespeist aus den
  vorhandenen Gründen in `abandon_recovery_stage()`.
- **Provenienz-Weg:** `build.sh` liest die SHA per `git rev-parse` → Substitution
  in den Build → `upload.sh` vergleicht sie neben `build_time_str` →
  `text_sensor` in HA.

Weiterhin freigestellt: Entity-Namen und -IDs, konkrete Form des
Compile-Zeit-Guards, Plan-Zuschnitt innerhalb der Phase, Ablageort der
Enum-Werte, technische Form der SHA-Übergabe in den Build.

## Zurückgestellte Punkte

- **Blocker A1/A2** (USB-Host-Client-API-Audit, `ASSERTION_LEVEL` und
  `get_string_descriptor()`-Zwilling-Bug) — in `.planning/STATE.md` als „vor dem
  Rollout" geführt, aber keiner Phase als Anforderung zugeordnet. Fällt derzeit
  zwischen Phase 1 (Code) und Phase 2 (Gerätetermin). Vor Phase 2 zu entscheiden;
  nicht eigenmächtig in Phase 1 gezogen.
- **Wortlaut RECOV-05** — beim Phasenübergang an die LB-only-Entscheidung
  anzupassen.
- **DIAG-08** (Crash-Schnappschuss in RTC-noinit) — bleibt v2.
- **A0** (HA-Recorder-Aufbewahrung) — gehört zu Phase 2, SOAK-01.
- **Stufe 3 auf anderer Hardware** — der Compile-Zeit-Guard erhält den Pfad
  bewusst; in diesem Meilenstein passiert damit nichts.
