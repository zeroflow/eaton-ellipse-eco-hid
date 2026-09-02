# Ausfallbericht: der Port-Zyklus vom 2026-09-02

Stand 2026-09-02. Dieses Dokument ist die **einzige** Stelle, die den Ausfall vom
2026-09-02 analysiert.

Form wie `docs/hid-robustheit/ausfall-2026-08-29-bericht.md`: Prosa mit Codeverweisen
`datei.cpp:Zeile`, jede Aussage mit Belegstatus *gemessen* (aus dem Mitschnitt), *belegt*
(Codeinspektion oder Betriebshistorie) oder *abgeleitet* (Vermutung, nicht am Gerät
nachgewiesen).

Alle Zeitangaben sind Recorder-Zeit (Hostkiste, Europe/Vienna). Die Geräte-Logzeilen laufen
live über `/events` durch und liegen im Millisekundenbereich daneben.

**Rohdaten:** `docs/hid-robustheit/ausfall-2026-09-02-mitschnitt.log.gz` — Fenster
19:15:03 bis 19:25:59, 24220 Zeilen, herausgeschnitten aus dem Dauermitschnitt D-15.3
(`~/.local/state/eaton-ausfall/ausfall-dauerlauf.log`). Der Ausschnitt liegt vollständig
innerhalb **einer** Recorder-Sitzung (`### verbunden 19:18:52`, `### abgerissen 19:23:52`,
`curl_rc=28` = das gewollte `--max-time 300`); der Ausfall selbst hat damit **keine
Abdeckungslücke** (*gemessen*).

**Codestand.** Auf dem Gerät lief Komponenten-SHA `0e26297af7ab`; das ist der HEAD von
`esphome-components/` bei sauberem Arbeitsbaum. Die Zeilennummern der Logzeilen sind
deshalb nicht bloß stichprobenweise, sondern **konstruktionsbedingt** zeilengleich mit dem
Arbeitsbaum; neunzehn Verweise sind zusätzlich einzeln gegengeprüft und treffen sämtlich
auf die erzeugende Anweisung (*belegt*). Die Logmarken stehen für die Quelldateien:
`ups_hid:N` → `ups_hid.cpp:N`, `esp32_usb:N` → `transport_esp32.cpp:N`, `eaton_hid:N` →
`protocol_eaton.cpp:N`, jeweils unter `esphome-components/components/ups_hid/`.
Geflasht wurde dieser Stand am 2026-08-29 um
11:40 (Rollout-Protokoll in Commit `8bc54c0`); `uptime` 372843 s um 19:15:05 rechnet auf
denselben Zeitpunkt zurück (*gemessen*). Zwischen Flash und Ausfall lag kein Neustart.

---

## 1 Hergang

Der Anwender hat gegen 19:20 gemeldet: Status „veraltet" um 19:20, „online" um 19:22, die
Messwerte in genau diesem Fenster ohne Wert. Das trifft zu und ist vollständig — es war ein
Aussetzer von **3 Minuten 39 Sekunden** ohne gültigen Lesezyklus, den die Erholungsleiter
aus eigener Kraft beendet hat. **Kein Neustart.**

| Zeit (2026-09-02) | Ereignis | Beleg |
|---|---|---|
| 19:19:18.048 | Feature Report `0x08` wird eingereiht — und kehrt nie zurück | `esp32_usb:379` |
| 19:19:20.420 | Aufrufer läuft in den Timeout (2,37 s) | `esp32_usb:459` |
| 19:19:20.435 | **letzter erfolgreicher Lesezyklus** (`0x01` lag vor, gilt als Erfolg) | `eaton_hid:420` |
| 19:19:30.467 | erster gescheiterter Zyklus, `rd=1` | `ups_hid:244` |
| 19:19:57.921 | **„Nutzdaten-Entities veralten"**, Alter 37 s | `ups_hid:2407` |
| 19:20:27.937 | Stufe 1, Anlauf 1 — läuft trotz 7 schwebender Transfer(s) an, Frist abgelaufen | `ups_hid:1405`, `:1622` |
| 19:21:38.936 | Stufe 1 erfolglos: „in keiner der 8 Scheiben geantwortet", `det=1` | `ups_hid:1573`, `:261` |
| 19:21:47.925 | Stufe 2, Anlauf 1 (ausgelöst durch Alter, 9 Zyklen) | `ups_hid:1622`, `:587` |
| 19:22:07.987 | Stufe 2 aufgegeben: 15 Transfer(s) auch nach 20 s in der Schwebe | `esp32_usb:1327` |
| 19:22:17.918 | „kommt nicht zum Zug … das löst erst Stufe 3" — `!`-Kennzeichen gesetzt | `ups_hid:651` |
| 19:22:27.927 | **Stufe 3, Anlauf 1** (ausgelöst durch hängenden Transfer) | `ups_hid:1622`, `:756` |
| 19:22:27.973 | Root-Port stromlos | `esp32_usb:1542` |
| 19:22:27.988 | `USB device disconnected` | `esp32_usb:1018` |
| 19:22:28.035 | Root-Port wieder bestromt (Versuch 1) | `esp32_usb:1626` |
| 19:22:29.252 | `New USB device detected: address=3` | `esp32_usb:1013` |
| 19:22:29.350 | **Stufe 3 abgeschlossen: neu enumeriert und beansprucht** (1,43 s) | `esp32_usb:1490` |
| 19:22:47.921 | Stufe 1, Anlauf 2 — Protokoll auf dem frischen Gerät | `ups_hid:1622` |
| 19:22:48.001 | `'Eaton HID'` in Scheibe 0 wieder erkannt | `ups_hid:1555`, `:160` |
| 19:22:59.375 | **erste echte Messwerte zurück**, Status „Online" | `/events` |

Ausgang: Selbstheilung über **Stufe 3**, in 3 min 39 s, ohne Neustart und ohne Zutun.
Das Neustart-Budget im NVS blieb unangetastet (`USB Recovery Reboots` durchgehend 5).

---

## 2 Was den Ausfall ausgelöst hat

Der Zyklus um 19:19:17 lief zunächst normal: `0x01` (Status) und `0x06` (Ladung/Restzeit)
kamen in je rund 50 ms zurück (*gemessen*, `eaton_hid:473`). Der **dritte** Report des
Zyklus, `0x08`, wurde um 19:19:18.048 eingereiht (`esp32_usb:379`) und ist nie
zurückgekommen; der Aufrufer lief um 19:19:20.420 in den Timeout (`esp32_usb:459`).

Das ist zeichengenau dieselbe Signatur wie am 2026-08-29 — dort hing `0x10`, hier `0x08`
(*belegt*, Vergleich mit `ausfall-2026-08-29-bericht.md` § 1). Der Endpunkt EP0 bleibt
danach dauerhaft verkeilt: die Zahl der schwebenden Control-Transfer beginnt bei 7 und
steigt streng monoton mit jedem Poll auf 15 (*gemessen*, `ups_hid:1480`, acht Stichproben
zwischen 19:20:37 und 19:22:17, kein einziger Rückgang). Genau dieses Verhalten hat der
29.08.-Bericht beschrieben; es ist damit kein Einzelfall mehr, sondern reproduziert.

Was den Transfer verkeilt, sagt der Mitschnitt nicht (*abgeleitet*: bleibt offen). Kein
Netzausfall, kein Batteriebetrieb, keine Lastspitze — die letzten gültigen Werte waren
230,0 V ein, 230,0 V aus, 7 % Last, 100 % Ladung (*gemessen*, 19:19:08).

Bemerkenswert am Rand: der **erste** angeschnittene Zyklus (19:19:20.435) galt trotz des
Timeouts als **Erfolg** — der Pflichtreport `0x01` war zu diesem Zeitpunkt bereits gelesen,
nur die Nebenwerte fielen weg (`eaton_hid:420`, Kennzeichen `trunc=1` in der Entity
`USB State` um 19:19:27). Das ist der gewollte Ausgang des Loop-Budgets
(`LOOP_BUDGET_MS = 2500`, `constants_ups.h:43`) und keine Fehlbuchung: die Bremse hat den
Zyklus vor dem Watchdog abgeschnitten und trotzdem einen tragfähigen Messwert geliefert.
Erst der Folgezyklus, in dem auch `0x01` ausblieb, zählte als Fehlschlag.

---

## 3 Die Leiter im Einzelnen

Die Auslöseschwellen stehen in `constants_ups.h`: Stufe 1 bei 3 verpassten Zyklen (`:60`),
Stufe 2 bei 9 (`:65`), Stufe 3 bei 15 (`:114`); die Sperrfristen in `RECOVERY_POLICY`
(`ups_hid.h:189`). Alle drei gelaufenen Stufen sind an ihrer jeweiligen Schwelle angelaufen
(*gemessen*).

**Stufe 1, Anlauf 1 (19:20:27–19:21:38).** Angelaufen 67 s nach dem letzten Erfolg, also
eine Pollperiode nach der Schwelle. Der Schwebe-Torwächter aus V2 hat hier zum ersten Mal
im Feld getan, wofür er gebaut wurde: die Stufe lief **trotz** 7 schwebender Transfer(s)
an, weil `STAGE1_INFLIGHT_WAIT_MS` abgelaufen war (`ups_hid:1405`). Vor V2 hätte sie an
dieser Stelle unbegrenzt gewartet — das war Ursache 1 des 65-Minuten-Ausfalls. Genützt hat
es nichts: das frisch gebaute Protokollobjekt bekam in allen acht Scheiben keine Antwort
(`ups_hid:1573`), weil der Bus selbst hing. Das ist die erwartete Grenze der Stufe und
kein Defekt — sie baut ein Softwareobjekt neu, sie räumt keinen Endpunkt frei.

**Stufe 2, Anlauf 1 (19:21:47–19:22:17).** Ausgelöst durch das Alter (`ups_hid:587`), nicht
durch die verbrauchten Anläufe der Stufe 1 — die Schwelle von 9 Zyklen war längst
überschritten, während Stufe 1 noch lief. Der `usb_client_task` hat den Auftrag angenommen
und ihn nach 20 s **von sich aus abgelehnt**: 15 Transfer(s) weiterhin in der Schwebe,
„Schliessen waere ein sicherer Absturz" (`esp32_usb:1327`). Das ist der Selbstschutz vor
dem Close-Assert (`assert(num_ctrl_xfers_inflight == 0)`, `usbh.c:1058`) und die
ausdrücklich vorgesehene Übergabe an Stufe 3: `ReopenResult::BLOCKED_INFLIGHT` setzt
`reopen_blocked_inflight_`, sichtbar als `!` am Ende der Entity `USB State` (*gemessen*,
ab 19:22:27).

**Stufe 3, Anlauf 1 (19:22:27.927–19:22:29.350).** Siehe § 4.

**Stufe 1, Anlauf 2 (19:22:47–19:22:48).** Nach dem Port-Zyklus stand ein frisch
enumeriertes Gerät ohne Protokollobjekt am Bus (`proto=0`). Stufe 1 lief planmäßig ein
zweites Mal an und war in **Scheibe 0** fertig: Report `0x06` antwortete sofort,
`'Eaton HID'` war wieder erkannt (`ups_hid:1555`, `:160`). Was im ersten Anlauf acht
Scheiben lang nicht gelang, gelang jetzt in 80 ms — der Unterschied ist genau der
Port-Zyklus dazwischen.

---

## 4 Der Befund: Stufe 3 wirkt auf dieser Hardware

Das ist der Grund, warum dieser Bericht existiert.

Stufe 3 ist seit Commit `1da7663` im Komponenten-Repo scharf und wurde mit dem Flash vom
2026-08-29 erstmals überhaupt übersetzt (*belegt*, Rollout-Protokoll `8bc54c0`). Am
2026-09-02 um 19:22:27 ist sie **zum ersten Mal gelaufen**, und sie hat den Ausfall
beendet.

Der Ablauf im Einzelnen (*gemessen*, alle Zeilen im Mitschnitt):

```
19:22:27.973  Erholungsstufe 3: Root-Port ist stromlos, warte auf das Abraeumen    esp32_usb:1542
19:22:27.988  USB device disconnected                                              esp32_usb:1018
19:22:27.999  USB device disconnected and cleaned up                               esp32_usb:1231
19:22:28.011  All devices freed                                                    esp32_usb:1755
19:22:28.035  Root-Port wieder bestromt (Versuch 1), warte auf die Neu-Enumeration esp32_usb:1626
19:22:29.252  New USB device detected: address=3                                   esp32_usb:1013
19:22:29.262  USB device opened: VID=0x0463, PID=0xFFFF, Speed=1                   esp32_usb:1160
19:22:29.350  Erholungsstufe 3 abgeschlossen: Geraet neu enumeriert und beansprucht esp32_usb:1490
```

Das ist genau die Beobachtung, die `pruefung-stufe3-stackwirkung.md` als fehlend benannt
hat. Ihr Verdikt (AUSGANG A) trug die Stufe, ließ aber zwei Fragen ausdrücklich offen, und
zwar beide als *abgeleitet*, nicht *gemessen*:

- **F2** — feuert `DISCONNINT` überhaupt, wenn nur `HPRT.prtpwr` gelöscht wird? Beleg war
  bis heute ein Treiberkommentar (`hcd_dwc.c:1233`), nicht das Datenblatt; wörtlich:
  „Auf dieser Hardware ist das nie beobachtet worden — Stufe 3 lief hier bislang kein
  einziges Mal."
- **F4** — kommt das Gerät danach zurück, obwohl der D+-Pull-Up der USV mangels VBUS-Abfall
  durchgehend aktiv bleibt? Beleg war ein Indiz aus Espressifs eigener CI
  (`msc_client_async_dconn.c`), ausdrücklich „kein Beweis für *dieses* Gerät".

Die Prüfung hat auch gesagt, was sie entscheiden würde: „ein Flash mit Stufe 3 scharf und
ein beobachteter Zyklus am echten Gerät (`New USB device detected` im Log innerhalb weniger
Sekunden nach dem Wiedereinschalten)". Genau das steht jetzt im Mitschnitt — 1,2 Sekunden
nach dem Wiedereinschalten. **F2 und F4 sind damit von *abgeleitet* auf *gemessen*
gehoben** (F2: `USB device disconnected` 15 ms nach dem Löschen des Bits; F4:
`New USB device detected: address=3`). Damit ist auch Restrisiko R4 aus
`pruefung-v3-portpower.md` — „Fehler liegt geräteseitig, die Neu-Enumeration liefert
dasselbe stumme Gerät" — für diesen Fall widerlegt: das neu enumerierte Gerät hat sofort
wieder geantwortet.

Zwei Punkte gehören dazu:

**Der VBUS-Befund bleibt unberührt.** VBUS bleibt auf dieser Platine gemessen konstant bei
4,8 V, die USV sieht kein Ausstecken, und daran ändert dieser Ausfall nichts. Die Wirkung
liegt vollständig auf der ESP32-Seite: der Host-Stack gibt das Gerät auf und nimmt es neu
auf. Beide Aussagen stehen nebeneinander, ohne einander zu widersprechen. Widerlegt ist
ausschließlich die daraus früher gezogene Folgerung, die Stufe sei auf dieser Hardware
deshalb **wirkungslos**.

**15 verkeilte Transfer(s) waren danach weg.** Vor dem Zyklus stieg der Schwebe-Zähler
streng monoton, ohne einen einzigen Rückgang; nach dem Zyklus las der nächste
Protokollanlauf in der ersten Scheibe durch (*gemessen*). Das ist der Beleg, der dem
29.08.-Bericht fehlte: Stufe 3 ist auf dieser Hardware **das** Mittel gegen einen
verkeilten EP0 — und zwar das einzige außer dem Neustart.

**Was das wert ist.** Derselbe Fehler hat am 2026-08-29 **65 Minuten** gedauert und endete
mit einem Selbstneustart. Am 2026-09-02 dauerte er **3 Minuten 39 Sekunden** und endete
ohne. Die beiden Fälle sind nicht identisch — am 29.08. lagen zusätzlich das gesperrte
24-h-Fenster (V3(b)) und der selbstsperrende Torwächter (V2) im Weg —, aber die Richtung
ist eindeutig, und der Unterschied ist an genau der Stufe festzumachen, die dazwischen
scharf geschaltet wurde.

---

## 5 Was die Verbraucher gesehen haben

Auch das ist ein Erstbeleg im Feld, nämlich für V1 aus Plan `260829-d71`.

Um 19:19:57.921, nach 37 s ohne gültigen Lesezyklus, hat `publish_payload_staleness()`
(`ups_hid.cpp:2387`) die Nutzdaten-Entities entwertet (*gemessen*):

- `sensor/Battery Charge` und `sensor/Input Voltage` gingen auf `NA` (intern `NAN`),
- `text_sensor/UPS Status` auf die Marke `veraltet`
  (`payload_staleness::STALE_TEXT_MARKER`, `constants_ups.h:507`),
- die **Diagnose**-Entities schrieben unverändert weiter — `USB State`,
  `Sekunden seit letztem Lesezyklus` und die vier Stufenzähler haben den gesamten Ausfall
  über im 10-Sekunden-Takt gemeldet (*gemessen*).

Die Schwelle ist `ups_data_fresh()` (`ups_hid.cpp:962`): drei verpasste Zyklen, Untergrenze
30 s. Die 37 s statt exakt 30 s sind der Rasterabstand — geprüft wird nur beim Poll.

Genau das war am 29.08. der Befund § 8.2: die Messwert-Entities trugen 65 Minuten lang
plausible Altwerte und sahen aus wie Normalbetrieb. Diesmal nicht. Die Kante in der
HA-Historie, die der Anwender gesehen und gemeldet hat, **ist** die Wirkung dieser
Änderung.

Die vier Binärsensoren (`online`, `on_battery`, `low_battery`, `charging`) behielten ihre
letzten Werte — das ist die dokumentierte Grenze der ESPHome-API (`binary_sensor.h` kennt
keinen unbekannten Zustand) und keine Regression.

Was die NUT-Verbraucher in diesen 3½ Minuten bekommen haben, sagt der Mitschnitt **nicht**:
der `nut_server` protokolliert nur `Received command`, nicht die Antwort (*gemessen*, 44
`GET VAR eaton ups.status` und 4 `LIST VAR eaton` zwischen dem letzten und dem ersten
gültigen Lesezyklus, ohne eine einzige Antwortzeile). Nach der
Alterungsprüfung des NUT-Servers müssten sie `DATA-STALE` gesehen haben (*abgeleitet*,
Codepfad, nicht am Gerät nachgewiesen).

---

## 6 Zwei Beobachtungslücken

Beide sind hier **benannt und nicht behoben** — die Entscheidung darüber gehört dem
Anwender, nicht diesem Bericht.

**6.1 Die DIAG-02-Marke blieb den ganzen Ausfall über auf `none`.**

`text_sensor/Letzter Erholungsgrund` hat sich zwischen 19:15 und 19:26 kein einziges Mal
bewegt (*gemessen*, letzte Veröffentlichung 19:18:53 mit dem Wert `none`) — obwohl mit
Stufe 2 eine Stufe erkennbar gescheitert ist, mit einem sauber formulierten Grund im Log.

Die Ursache ist im Code eindeutig: `last_failure_reason_` wird **ausschließlich** in
`abandon_recovery_stage()` gesetzt (`ups_hid.cpp:408`), und der Ausgang
`ReopenResult::BLOCKED_INFLIGHT` geht nicht dort durch, sondern über das reguläre
`recovery_stage_end()` (`ups_hid.cpp:647-664`) — *belegt*. Aus Sicht der Buchführung ist
das konsequent: die Stufe ist nicht abgestürzt, sie hat ihre Vorbedingung geprüft und ist
korrekt zurückgetreten. Aus Sicht einer HA-Automatisierung, die sich laut DIAG-02 auf diese
Marke stützen soll, ist es eine Lücke: der einzige Stufenfehlschlag dieses Ausfalls hat
dort keine Spur hinterlassen.

Verloren war die Information nicht — sie stand im `!`-Kennzeichen der Entity `USB State`
(`ups_hid.cpp:2234`), ab 19:22:27 und bis 19:23:07. Nur eben in einem Freitextfeld statt in
der kurzen, stabilen Marke, für die DIAG-02 gebaut wurde.

**6.2 Die Entities „Erholungsfehler Stufe N" zählen Anläufe, nicht Fehler.**

Gespeist werden sie aus `get_recovery_total_attempts()` (`ups_hid.cpp:2339-2346`), und
`total_attempts` wird in `recovery_stage_begin()` hochgezählt (`ups_hid.cpp:1620`) — also
beim **Start** einer Stufe, unabhängig vom Ausgang (*belegt*).

Die Folge steht in der Historie dieses Ausfalls: `Erholungsfehler Stufe 3` sprang um
19:22:37 von 0 auf 1 — für den Lauf, der den Ausfall **behoben** hat. Wer die Entity nach
ihrem Namen liest, liest das Gegenteil dessen, was geschehen ist. Für die Stufen 1 und 2
fällt es nicht auf, weil ihre Läufe hier tatsächlich erfolglos blieben; bei Stufe 3 fällt
es sofort auf, weil sie erfolgreich war.

Dass die Entity denselben Zähler benutzt wie `USB Recovery Cycles`, ist ausdrücklich so
gewollt (Kommentar bei `ups_hid.cpp:2313`) und kein Versehen. Die Frage ist allein der
Name.

---

## 7 Was das für ältere Dokumente bedeutet

Nichts wurde im Zuge dieses Berichts umgeschrieben; die Historie bleibt lesbar. Betroffen
sind drei Stellen (*belegt*, jeweils gelesen):

- **`pruefung-v3-portpower.md`** — der Abschnitt „Was nur am Gerät zu klären ist" listet
  drei Messungen. Zwei davon sind durch diesen Ausfall beantwortet, beide mit **ja**:
  „Feuert der Disconnect überhaupt?" und „Kommt das Gerät zurück?". Die dritte (fällt VBUS
  wirklich nicht?) ist unberührt und steht weiter auf dem alten Befund. Restrisiko R4
  („Massnahme wirkungslos") ist für diesen Fall widerlegt.
- **`pruefung-stufe3-stackwirkung.md`** — Einschränkung 1 (F2) und Einschränkung 2 (F4) des
  Verdikts sind eingelöst; Einschränkung 4 („Diese Prüfung ist reine Codeinspektion. Nichts
  davon ist an diesem Gerät beobachtet worden") gilt für den Kernpfad nicht mehr. Die
  Panik-Pfade aus F5 bleiben unberührt — sie sind hier schlicht nicht eingetreten, was
  etwas anderes ist als widerlegt.
- **`eaton-ellipse-eco.yaml`**, Kommentarblock über `ups_hid:` — beschreibt Stufe 3 als
  Maßnahme, deren Wirkung am USV-Ende widerlegt sei und die nur stackseitig helfe. Das
  bleibt richtig, ist jetzt aber nicht mehr Prognose, sondern gemessen.

**Zur Bezifferung der Messungen:** `pruefung-v3-portpower.md` nummeriert sie M1 (Disconnect),
M2 (Rückkehr des Geräts), M3 (VBUS); spätere Dokumente — `pruefung-stufe3-stackwirkung.md`
und die Projektbeschreibung in `.claude/CLAUDE.md` — benutzen **M1** für das VBUS-Ergebnis.
Dieser Bericht nennt deshalb durchgehend die Fragen und nicht die Nummern. Die
Vereinheitlichung ist eine offene Kleinigkeit, keine Aussage dieses Berichts.

---

## 8 Grenzen der Aussagekraft

- **Die Auslöseursache bleibt offen.** Warum Report `0x08` hängenblieb, sagt der Mitschnitt
  nicht. Zwei Vorfälle mit derselben Signatur (`0x10` am 29.08., `0x08` am 02.09.) sind ein
  Muster, aber keine Ursache.
- **Ein Fall ist kein Nachweis der Zuverlässigkeit.** Stufe 3 hat einmal gewirkt, beim
  ersten Anlauf, in 1,43 s. Ob sie das reproduzierbar tut — und ob sie es auch dann tut,
  wenn der Stack schon tiefer verklemmt ist als hier —, ist offen.
- **Was die NUT-Verbraucher gesehen haben, ist nicht gemessen** (§ 5).
- **Der Bericht stützt sich auf Gerätelog und `/events`, nicht auf die HA-Historie.** Die
  Beobachtung des Anwenders („veraltet" 19:20 / „online" 19:22) deckt sich mit den
  gemessenen Zeiten (19:19:58 / 19:22:59) im Rahmen der Ableseschärfe; ein Abgleich mit dem
  Recorder ist nicht erfolgt und war für die Befunde nicht nötig.
- **Der NVS-Beweispfad wurde nicht berührt.** Ohne Neustart schreibt Stufe 4 keinen Dump;
  `Letzte Erholung` trägt weiterhin den Zustand vor dem Selbstneustart `#5` vom 29.08.
  (*gemessen*). Ein Ausfall, den die Leiter ohne Neustart löst, hinterlässt im Gerät
  **keine** eigene Spur — er lebt allein im Dauermitschnitt und in der HA-Historie. Das ist
  die Kehrseite des guten Ausgangs und ein weiteres Argument für SOAK-01.

---

## 9 Einordnung

Gemessen am Core Value des Projekts — „ein Aussetzer darf passieren, ein Hänger bis zum
Neustart oder Umstecken nicht" — ist dies der erste protokollierte Fall, der auf der
richtigen Seite dieser Grenze liegt: derselbe Fehler, der am 23.08. einen von Hand
ausgelösten Neustart (und den erst im zweiten Anlauf) und am 29.08. einen Selbstneustart
nach 65 Minuten brauchte, war diesmal nach 3 Minuten 39 Sekunden von selbst erledigt.

Offen bleiben die Auslöseursache und die zwei Beobachtungslücken aus § 6.
