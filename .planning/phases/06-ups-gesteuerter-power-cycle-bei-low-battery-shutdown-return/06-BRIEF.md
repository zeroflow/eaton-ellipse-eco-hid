# Phase 6 — Auftrag (Originalwortlaut, 2026-09-16)

> Eingang über `/gsd-phase`. Grundlage für `/gsd-discuss-phase 6` bzw. `/gsd-plan-phase 6`.
> Die Annahmen hier (z. B. Komponentenname „esphome-eaton-hid", aktuelle Delay-Werte, Ursache der
> Beobachtung) sind in Teil 1 gegen Code und Gerät zu verifizieren.

## Ziel
Bei Netzausfall mit Low Battery soll die Eaton-USV den Ausgang zuverlässig
abschalten und bei vorhandenem Netz wieder einschalten. Das muss auch dann
gelten, wenn das Netz zwischen LB und Batterieende zurückkehrt. Heute
fährt der Router in diesem Fall herunter und bleibt aus, weil kein
Power-Cycle stattfindet.

## Kontext / Topologie
- Eaton-USV, per USB-HID (Power Device Class) an ESP32 mit Komponente
  esphome-eaton-hid.
- Am USV-Ausgang: PoE-Switch → ESP (PoE-versorgt) und Router.
- Nur der Router braucht einen Graceful Shutdown. Switch und ESP werden
  hart abgeschaltet, das ist akzeptiert.
- Konsequenz: Das ESP stirbt während des Countdowns mit. Der Countdown
  muss vollständig in der USV laufen, das ESP setzt ihn nur ab.
- Aktuelle Werte in der Komponente: Battery Charge Low Threshold 20 %,
  Shutdown Delay 20 s, Start Delay 30 s, Button "Restart".
- Beobachtung: Test mit Low Threshold 90 % und Netzrückkehr → USV-Ausgang
  blieb an. Erwartete Ursache: Die Delays sind nur Parameter, und bei LB
  sendet niemand den Befehl. Das ist nicht verifiziert.

## Teil 1 – Untersuchung (vor jeder Implementierung)
1. Code-Analyse der Komponente:
   - Was sendet der "Restart"-Button exakt? Welche Reports, in welcher
     Reihenfolge, mit welchen Werten?
   - Werden Shutdown/Start Delay nur lokal gehalten oder sofort an die
     USV geschrieben? Werden sie persistiert?
   - Gibt es SET_REPORT für Feature-Reports (Control Transfer,
     bRequest=0x09, wValue=(0x03<<8)|reportId)?
   - Sendet die Komponente beim Boot/Init irgendetwas, das einen laufenden
     Countdown abbricht (z. B. Delay = -1)? Muss ausgeschlossen werden.
2. HID Report Descriptor der konkreten USV auslesen und dokumentieren
   (Modell, Report-IDs, Einheiten, Skalierung). Relevante Usages (gegen
   den Descriptor verifizieren, nicht hartcodieren):
   - 0x84:0x56 DelayBeforeStartup
   - 0x84:0x57 DelayBeforeShutdown
   - 0x84:0x55 DelayBeforeReboot (falls vorhanden, Alternative)
   - 0x85:0xD0 ACPresent, 0x85:0x44 Charging, 0x85:0x45 Discharging
   - 0x85:0x42 BelowRemainingCapacityLimit
   - 0x85:0x29 RemainingCapacityLimit
   - 0x85:0x68 RunTimeToEmpty
   - Outlet-Collections (UPS.OutletSystem.Outlet[n]): existieren
     schaltbare Gruppen mit eigenen Delays?
3. Referenz: NUT drivers/mge-hid.c, Umsetzung von shutdown.return
   (erst Startup-Delay, dann Shutdown-Delay schreiben) sowie Semantik von
   -1 (Cancel).
4. Ergebnis als kurzer Bericht: Ist-Verhalten, Lücken, gewählter
   Implementierungsweg.

## Teil 2 – Implementierung
Anforderungen:
- R1: Aktion "shutdown_return" als eigene Action/Button: schreibt
  DelayBeforeStartup (Start Delay), danach DelayBeforeShutdown (Shutdown
  Delay). Reihenfolge ist fix.
- R2: Automatischer Trigger bei (on_battery AND low_battery), nur an der
  steigenden Flanke. Nicht bei LB allein: LB kann nach Restart im
  Netzbetrieb noch anstehen und würde sonst eine Reboot-Schleife erzeugen.
- R3: Genau ein Trigger pro Ereignis. Kein erneutes Senden, solange die
  Bedingung anhält.
- R4: Beim ESP-Boot keinerlei Cancel und kein Trigger, falls die Bedingung
  schon beim Boot anliegt, außer es ist explizit so konfiguriert. Grund:
  Ein ESP-Reboot während des Countdowns (PoE-Glitch) darf den Shutdown
  weder abbrechen noch neu starten.
- R5: Optional konfigurierbar: vor R1 den Router-Shutdown auslösen
  (HTTP/MQTT/SSH, Router vermutlich OpenWrt; Mechanismus als
  austauschbarer Hook). Der Router soll nicht zusätzlich eine eigene
  LB-Logik brauchen.
- R6: Separater Cancel-Button (schreibt -1 auf beide Delays) für
  manuelle Tests.
- R7: Logging: Zeitpunkt des Triggers, gesendete Werte, Rückmeldung der
  USV (Readback der Delay-Reports, falls möglich), RunTimeToEmpty beim
  Trigger.
- R8: Default Shutdown Delay auf 60 s anheben. 20 s liegt im Bereich
  der Router-Halt-Zeit. Validierung: Shutdown Delay < RunTimeToEmpty bei
  LB, sonst Warnung loggen.

Nicht-Ziele:
- Kein Router-Hang-Watchdog in dieser Phase (ggf. Folgephase).
- Keine Änderung an Switch-Konfiguration.

## Akzeptanzkriterien / Tests
- T1 (manuell, Netz an): Restart/shutdown_return auslösen → Ausgang
  nach ~Shutdown Delay aus, nach ~Start Delay wieder an, Switch/ESP/Router
  booten.
- T2 (Cancel): shutdown_return, dann innerhalb des Delays Cancel →
  Ausgang bleibt an.
- T3 (Hauptfall): Low Threshold temporär 90 %, Netz ziehen → LB-Trigger
  wird geloggt, Router fährt herunter. Netz VOR Ablauf des Delays wieder
  einstecken → Ausgang geht trotzdem aus und kommt nach Start Delay zurück.
- T4 (ESP-Reboot im Countdown): Nach Trigger ESP neu starten → Countdown
  läuft weiter, kein Doppeltrigger.
- T5 (Kein Loop): Nach Wiederkehr im Netzbetrieb mit LB-Flag gesetzt →
  kein erneuter Trigger.
- T6: Low Threshold nach Tests auf Produktivwert zurücksetzen.

## Bekannte Risiken / offene Punkte
- Manche Eaton-Modelle schreiben Delays nur in bestimmten Zuständen oder
  ignorieren DelayBeforeStartup im Batteriebetrieb. Durch T1/T3 klären.
- USV-Einstellungen prüfen: Auto-Restart aktiv. Mindestladung für Restart
  (battery.charge.restart) auf 0 oder niedrig, sonst bleibt der Ausgang
  bis zur Nachladung aus.
- Einheit/Skalierung der Delay-Reports (s vs. andere Exponenten) aus dem
  Descriptor bestimmen.
- Falls die USV schaltbare Outlet-Gruppen hat: Variante dokumentieren
  (Switch/ESP auf fester Gruppe, Router auf schaltbarer Gruppe), aber
  nicht ohne Rücksprache implementieren.
