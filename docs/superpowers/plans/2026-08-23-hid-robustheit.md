# Review-Zyklus: HID-Robustheit

Stand 2026-08-23. Kein Implementierungsplan, sondern die Charta eines Review-Zyklus.

## Anlass

Die USB-Verbindung zur USV ist zweimal ausgefallen. Symptom beide Male: die Firmware lief
normal weiter (Ethernet, API, NUT-Server antworteten), las aber keine Daten mehr von der USV.
Behoben wurde es einmal durch Neustart des ESP32, einmal durch Abziehen und erneutes
Anstecken des USB-Kabels — beim Neustart erst im zweiten Anlauf. Der Fehler ist sporadisch.

Der Zustand ist in `eaton-ellipse-eco.yaml:236-241` festgehalten; als Notbehelf existiert
seither ein `button: restart` und ein `text_sensor: usb_state`.

## Ziel

1. **Ursache eingrenzen.** Welche Codepfade koennen dazu fuehren, dass der USB-Transport
   dauerhaft stumm bleibt, waehrend der Rest der Firmware laeuft? Besonderes Augenmerk auf
   liegengebliebene Ressourcen: eingereichte, nie abgeschlossene Transfers, nicht freigegebene
   Handles, geclaimte Interfaces, Semaphoren, Heap.
2. **Wiederanlauf.** `ups_hid` kennt fuer diesen Fall keinen Wiederanlauf: `update()` kehrt
   endlos frueh zurueck, `cleanup()`/`deinitialize()` sind toter Code. Welche Rueckfallebenen
   sind moeglich und in welcher Reihenfolge — Transfer abbrechen, Endpoint spuelen, Geraet neu
   oeffnen, USB-Host-Stack neu installieren, als letztes Mittel Geraeteneustart?
3. **Beobachtbarkeit.** Was muesste nach aussen sichtbar sein, damit der naechste Ausfall nicht
   wieder nur aus einem fluechtigen Boot-Log zu rekonstruieren ist?

## Umfang

Aktiv geladen und damit im Umfang: `transport_esp32.cpp/.h`, `ups_hid.cpp/.h`,
`protocol_eaton.cpp`, `protocol_factory.cpp`, `eaton-ellipse-eco.yaml`.
Nicht im Umfang: `protocol_apc.cpp`, `protocol_cyberpower.cpp`, `transport_simulation.cpp`,
`nut_server.cpp` (ausser wo er den USB-Zustand nach aussen meldet).

## Globale Randbedingungen

- **Zielhardware** Waveshare ESP32-S3-ETH, ESP-IDF-Framework, ESPHome min. 2026.8.0.
  USB-Host ueber `usb/usb_host.h`. Logger auf UART0 (USB-Serial-JTAG kollidiert mit USB-OTG).
- **Der Hauptloop darf nicht blockieren.** `update()` laeuft auf dem ESPHome-Loop-Task;
  blockiert er, verhungern Ethernet, API, OTA und `nut_server::loop()`, und der
  Task-Watchdog startet das Geraet neu. Konfiguriert sind `update_interval: 10s` und
  `protocol_timeout: 15s`.
- **Keine Falschmeldung nach aussen.** Ein USB-Ausfall darf dem angeschlossenen Rechner
  weder einen Batteriebetrieb (`OB`) noch ein `LB` vortaeuschen, und er darf ein echtes `LB`
  nicht verschlucken. Vgl. `docs/code-review-hid-nut.md`, Befunde 1 und 5.
- **Kein Geraet zur Hand.** Jeder Befund muss aus dem Code oder aus den abgelegten Logs
  belegbar sein. Was nur am Geraet zu klaeren ist, wird als solches gekennzeichnet.
- **Bestandscode.** `esphome-components` ist ein Fremdrepo auf dem Branch
  `fix/platform-guards-and-socket-namespace`. Befunde duerfen Bestandscode betreffen.

## Ablauf

Vier Review-Agenten mit verschiedenen Blickwinkeln, danach adversarielle Gegenpruefung der
Befunde, danach Synthese in `docs/hid-robustheit.md` mit priorisierten Empfehlungen.
Implementierung ist nicht Teil dieses Zyklus, sondern folgt aus seinem Ergebnis.
