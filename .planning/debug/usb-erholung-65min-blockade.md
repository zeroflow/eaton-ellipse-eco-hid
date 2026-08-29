---
status: diagnosed
trigger: |
  04:08:54 the UPS briefly went unavailable. 04:08:59 it came back.
  check: did auto-recovery work, and can we learn something from that?
created: 2026-08-29
updated: 2026-08-29
goal: diagnose_only
---

# Debug: USB-Erholung 65 Minuten blockiert, erst Stufe 4 (Neustart) hat gelöst

## Symptome

- **Erwartet:** Ein USB-Lesefehler wird von Erholung Stufe 1 (Protokoll neu erkennen)
  bzw. Stufe 2 (Gerät neu öffnen) binnen Minuten behoben. Stufe 4 (Neustart) ist
  ausdrücklich letztes Mittel.
- **Beobachtet (Anwendersicht):** Die USV-Entities waren am 2026-08-29 um 04:08:54 kurz
  `unavailable`, um 04:08:59 wieder da. Sah nach einem harmlosen Aussetzer aus.
- **Beobachtet (Mitschnitt):** Der sichtbare 5-Sekunden-Aussetzer ist nur der **Neustart**.
  Davor lag eine **65 Minuten** lange Phase ohne einen einzigen gültigen Lesezyklus, in der
  die Entities laut Gerät weiter „gültige" (eingefrorene) Werte trugen.
- **Fehlermeldungen:** siehe Evidence unten.
- **Zeitleiste:** Beginn der Fehlerserie ca. 2026-08-29T03:03:36 (abgeleitet aus
  `age=3917s` zum Neustartzeitpunkt 04:08:53). Neustart 04:08:53. Gerät wieder oben 04:09:12
  (uptime=18 s im ersten Ping nach Wiederverbindung).
- **Reproduktion:** Nicht willentlich reproduzierbar; belegt im Dauermitschnitt
  `~/.local/state/eaton-ausfall/ausfall-dauerlauf.log` (D-14/D-15.3, Dienst läuft).

## Datenquelle

Dauermitschnitt: `/home/claude/.local/state/eaton-ausfall/ausfall-dauerlauf.log`
(490 MiB, >11,3 Mio. Zeilen — **niemals ganz einlesen**, immer mit `sed -n 'A,Bp'` schneiden).

Zeilenanker (Stand der Erhebung):
- `505` — erster Beleg `Letzte Erholung = #3 (0 je Ausfall, 3 je 24 h)`, 2026-08-26T15:02:35
- `7460879` — `Rebooting safely` / `Storing reboot source: esphome.ota`, 2026-08-28T09:04:09
  (der letzte Boot vor dem Ereignis)
- `10692882` — `### abgerissen 2026-08-29T04:04:10 curl_rc=28` (planmäßige Neuverbindung)
- `10696048` — `[I][app:271]: Rebooting safely` (**der Neustart selbst**)
- `10696066` — `### abgerissen 2026-08-29T04:09:11 curl_rc=28` (Stream endete)
- `10696067` — `### verbunden 2026-08-29T04:09:12` — danach Bootsequenz mit `uptime: 18`

Ausfallfenster als Relativschnitt (verwendet in dieser Untersuchung):
`sed -n '10650000,10700000p' LOG` → darin Relativzeilen `4565..46048` = 03:03:36 bis 04:08:53
(41.484 Zeilen).

**Wichtig:** `### abgerissen ... curl_rc=28` ist die *normale* 5-Minuten-Neuverbindung des
Recorders und **kein** Gerätefehler. Alle 13 Abrisse im Ausfallfenster sind `curl_rc=28`
(geprüft) — es gab in den 65 Minuten **keinen** zweiten Neustart.
Zeitstempel am Zeilenanfang sind Recorder-Zeit (Hostkiste), nicht Gerätezeit.

**Codestand:** Der Arbeitsbaum `esphome-components/` (Branch `fix/hid-robustheit`, HEAD
`4a95ad6`, sauber) ist mit der laufenden Firmware **zeilengleich**. Gegenprobe an drei
unabhängigen Stellen: `ups_hid:1336`, `ups_hid.esp32_usb:459`, `ups_hid.esp32_usb:1327`
treffen im Arbeitsbaum exakt auf die erzeugenden Anweisungen. Alle Codeverweise unten sind
damit auf das laufende Gerät anwendbar.

## Current Focus

hypothesis: |
  ABGESCHLOSSEN. Alle drei Kandidaten (a), (b), (c) bestätigt — und ein vierter dazu.
  Die 65 Minuten sind keine einzelne Ursache, sondern eine Kette aus vier voneinander
  unabhängigen Sperren, von denen jede allein harmlos wäre. Siehe Resolution.
test: |
  Erledigt. Monotonie des Schwebe-Zählers im Mitschnitt geprüft (367 Stichproben,
  streng steigend), Zähler-Lebenszyklus im Code vollständig ausgewertet (alle Schreib-
  stellen), Stufe-3-Compile-Guard belegt, Budget-Aufrufgraph vollständig belegt,
  Datenintegrität beider Ausgabekanäle getrennt geprüft.
expecting: |
  Erfüllt: N stieg streng monoton von 4 auf 371, immer rd+1, kein einziger Rückgang.
next_action: |
  Keine. Diagnose abgeschlossen, Bericht abgelegt unter
  docs/hid-robustheit/ausfall-2026-08-29-bericht.md. Vorschläge V1-V6 stehen dort als
  Vorschläge und sind NICHT angewendet. Nächster Schritt gehört in die Phasenplanung.

## Evidence

### Erhebung 1 (Vorlauf, unverändert übernommen)

- timestamp: 2026-08-29T04:08:43 (Gerätezeit)
  fact: |
    Zustand kurz vor dem Neustart, direkt aus dem Mitschnitt:
      USB State: "Connected (VID 0x0463, PID 0xFFFF) | conn=1 proto=1 rd=369 det=0
                  cyc=390 trunc=1 rec=0/0/7/0/3!?"
      Sekunden seit letztem Lesezyklus: 3907 s
      Erholungsfehler Stufe 1: 0 | Stufe 2: 7 | Stufe 4: 0
      USB Recovery Cycles: 0 | USB Recovery Reboots: 3
    Das Gerät galt die ganze Zeit als **verbunden** (conn=1, dev=1, USB Devices=1) und das
    Protokoll als erkannt (proto=1) — nur die Reports liefen in Timeouts.

- timestamp: 2026-08-29T04:08:53.696
  fact: |
    [E][ups_hid:1165]: "Erholung Stufe 4: automatischer Neustart. ausl=Stufe 2 erschoepft,
    kein Lesezyklus | cyc=392 rd=370 det=0 conn=1 proto=1 dev=1 age=3917s heap=187628 lb=0 frisch=0"
    [E][ups_hid:1172]:   Anlaeufe je Stufe seit dem letzten Erfolg: 1=0 2=7 3=0 (insgesamt 0/7/0)
    Stufe 1 = 0 Anläufe, Stufe 3 = 0 Anläufe über die gesamten 65 Minuten.

### Erhebung 2 (diese Sitzung)

- timestamp: 2026-08-29T03:03:33.881 (Onset, Frage F)
  fact: |
    Der erste hängende Transfer ist auf die Millisekunde belegt:
      03:03:33.877 [D][ups_hid.eaton_hid:466]: Attempting to read report 0x10 from parent device
      03:03:33.881 [D][ups_hid.esp32_usb:379]: HID GET_REPORT: type=0x03, id=0x10, max_len=64
      03:03:36.202 [W][ups_hid.esp32_usb:459]: HID GET_REPORT timeout
      03:03:36.205 [D][ups_hid.eaton_hid:478]: Feature Report 0x10 failed: ESP_ERR_TIMEOUT
    Feature Report 0x10 wurde eingereiht und kehrte nie zurück = Schwebe-Zähler Nr. 1.
    Dieser Zyklus galt TROTZDEM als Erfolg (ups_hid.eaton_hid:420: "Pflichtreport 0x01 war
    gelesen, der Zyklus gilt als Erfolg") — daher der age-Bezugspunkt 03:03:36.
    Ab dem nächsten Poll (03:03:46) scheiterte bereits Report 0x01 selbst.
    Report 0x10 war unmittelbar davor (03:03:23.935, 03:02:03.938) fehlerfrei mit 7 Byte
    gelesen worden und steht NICHT auf der Eaton-Sperrliste 0x16/0x30/0x31/0x40/0x50
    (transport_esp32.cpp:364-378).
    NICHT BELEGT: ob 0x10 den Hänger verursachte oder nur das erste Opfer war.
  implication: Auslöser lokalisiert; Ursache des Hängers selbst bleibt offen.

- timestamp: 2026-08-29T03:04:13 bis 04:08:53 (Frage A, Mitschnitt)
  checked: Monotonie des Schwebe-Zählers über das gesamte Ausfallfenster
  found: |
    367 Vorkommen von "[D][ups_hid:1336]: Erholung Stufe 1 verschoben: N Control-Transfer(s)
    noch in der Schwebe". N läuft von 4 (03:04:13.695) auf 371 (04:08:53.677).
    Maschinelle Prüfung: **kein einziger Rückgang**, 366 von 367 Schritten exakt +1.
    Der eine +2-Schritt (03:28:53 N=140 → 03:29:13 N=142) ist ein RECORDER-Artefakt: der
    Recorder war um 03:29:03 in seiner planmäßigen 5-Min-Neuverbindung. Die Entity
    "USB State" belegt für denselben Zeitraum lückenlos rd=139 → 140 → 141.
    Gegenprobe der Kopplung an den Lesefehlerzähler: 03:28:13 rd=138, N=139 (= rd+1).
    ZWEITE, unabhängige Logstelle bestätigt dieselbe Monotonie (ups_hid.esp32_usb:1327):
    9, 18, 79, 139, 199, 259, 319 bei den sieben Stufe-2-Abbrüchen.
  implication: Der Zähler ist über die gesamten 65 Minuten monoton wachsend. Hypothese gestützt.

- timestamp: 2026-08-29 (Frage A, Codeinspektion — BEWEIS)
  checked: Lebenszyklus von inflight_control_, alle Schreibstellen
  found: |
    Torwächter: ups_hid.cpp:1334-1337 — ein blankes `return`, keine Frist, kein Ausweg.
    ZWEITE Sperre auf derselben Bedingung: redetect_protocol_slice()
    (ups_hid.cpp:1391-1400) bricht auch einen bereits LAUFENDEN Durchgang ab. Stufe 1 ist
    damit am Eintritt UND an der Fortsetzung blockiert.

    Vollständige Auswertung aller Vorkommen in transport_esp32.{cpp,h}
    (Deklaration: transport_esp32.h:149, `std::atomic<int> inflight_control_{0};`):
      ERHÖHT (3x): ControlTransferReservation-Konstruktor (transport_esp32.cpp:72-74),
        angelegt in hid_get_report():337, hid_set_report():483, get_string_descriptor():597
      VERRINGERT (1x): Completion-Callback control_transfer_done()
        (transport_esp32.cpp:150-152)
      VERRINGERT (bedingt): ~ControlTransferReservation (:77-81) — NUR wenn commit()
        nicht gerufen wurde, also nur wenn es gar nicht zum Submit kam
      ZURÜCKGESETZT: **nirgends**. Kein `= 0`, kein `.store(0)`, keine Neuinitialisierung,
        kein Fehlerpfad, kein Reset beim Schließen, beim Neu-Öffnen oder in
        deinitialize(). Der Initialisierer `{0}` greift nur bei einem NEU gebauten
        Esp32UsbTransport; initialize_transport() (ups_hid.cpp:1881-1899) hat genau eine
        Aufrufstelle, setup() (ups_hid.cpp:50). Das einzige weitere transport_.reset()
        steht in cleanup() (ups_hid.cpp:2623-2626) — und cleanup() hat im ganzen Projekt
        keinen Aufrufer (nur Deklaration ups_hid.h:787 und Definition; der Code sagt es
        selbst, ups_hid.cpp:2104).
      ABBRUCH VON AUSSEN: keiner. Suche über den gesamten Transport nach
        usb_host_endpoint_halt|_flush|_clear|transfer_cancel: 0 Aufrufstellen, einzige
        Erwähnung ist ein Kommentar (transport_esp32.cpp:1394).

    Der Bruch: `reservation.commit()` unmittelbar nach geglücktem Submit
    (transport_esp32.cpp:438, :562, :670 — je einmal in den drei Control-Pfaden) gibt den
    Anspruch der Reservierung auf. Ab da kann NUR noch der Callback senken.
    Und der Timeout-Pfad (transport_esp32.cpp:459-462) lautet vollständig:
        ESP_LOGW(..., "HID GET_REPORT timeout");
        ret = ESP_ERR_TIMEOUT;
        // Der Transfer bleibt eingereiht. ... das erledigt der Callback ueber den Refcount.
    Kein Abbruch, kein usb_host_endpoint_halt/_flush/_clear, keine Stornierung.
  implication: |
    BESTÄTIGT: Bleibt der Bus verkeilt, läuft der Callback nie und der Zähler kehrt nicht
    auf 0 zurück. PRÄZISIERUNG zum Wachstum: erhöht wird er nur von den Versuchen, deren
    Submit ESP_OK lieferte und die danach nie fertig wurden — alle frühen Rückkehrpfade
    VOR dem Submit rollen die Reservierung korrekt zurück (fehlendes dev_hdl
    transport_esp32.cpp:349-354, Eaton-Sperrliste :365-377, fehlgeschlagene Allokation
    :399, gescheitertes Submit :464-470). Im gemessenen Verlauf traf beides zusammen,
    daher sauber rd+1 je Poll.
    Die Vorbedingung `inflight == 0` ist damit nach dem ersten dauerhaft hängenden Transfer
    unerfüllbar — auf dieser Hardware, per Software, bei weiterhin angemeldetem Gerät.
    Zwei Ausgänge bleiben: ein Neustart (Stufe 4, deren Auslöser by_age
    ups_hid.cpp:1029-1030 NICHT am Schwebe-Zähler hängt) und ein echtes Abmelden des
    Geräts (handle_device_gone(), transport_esp32.cpp:1208), das hier nur durch Umstecken
    von Hand auslösbar ist. Stufe 1 ist nicht langsam, sondern bis zu einem dieser beiden
    Ereignisse tot.

- timestamp: 2026-08-29 (Frage A, Codeinspektion — Nebenbefund)
  checked: constants_ups.h:76-78
  found: |
    Der Mechanismus stand bereits im Code beschrieben, als Begründung für die
    Stufe-2-Frist STAGE2_INFLIGHT_WAIT_MS:
      "Ohne Frist waere die Stufe nicht bloss langsam, sondern tot: heruntergezaehlt wird
       inflight_control_ ausschliesslich vom Completion-Callback, und genau der bleibt
       bei einem haengenden EP0-Transfer aus."
    Für Stufe 2 wurde daraus eine 20-s-Frist gebaut (constants_ups.h:79). Für Stufe 1 nicht.
  implication: Die Falle war bekannt und wurde nur an einer von zwei Stellen entschärft.

- timestamp: 2026-08-29T03:05:03 bis 04:00:13 (Frage D)
  checked: Was Stufe 2 in ihren 7 Anläufen tatsächlich getan hat
  found: |
    Alle 7 Anläufe enden nach 20 s mit (transport_esp32.cpp:1327, 7x im Log):
      "Erholungsstufe 2 aufgegeben: N Control-Transfer(s) auch nach 20000 ms noch in der
       Schwebe -- Schliessen waere ein sicherer Absturz"
    Der Code (transport_esp32.cpp:1314-1333) prüft inflight_control_ VOR
    release_and_close_device_locked() und kehrt mit BLOCKED_INFLIGHT zurück. Sachlich
    richtig: usbh_dev_close() prüft assert(num_ctrl_xfers_inflight == 0) (usbh.c:1058),
    Asserts sind auf diesem Build scharf.
    GEGENPROBE IM MITSCHNITT: im gesamten 65-Min-Fenster **0 Treffer** für
    device_close / Interface freigegeben / "neu geoeffnet". Stufe 2 hat das Gerät
    KEIN EINZIGES MAL angefasst. Sieben Leerläufe zu je 30 s.
    Stufe 2 sagt das auch (ups_hid.cpp:631, 7x): "Erholung Stufe 2 kommt nicht zum Zug:
    ein Control-Transfer haengt dauerhaft -- das loest erst Stufe 3".
  implication: Stufe 2 hängt am SELBEN Zähler wie Stufe 1 und verweist auf Stufe 3.

- timestamp: 2026-08-29 (Frage D, Taktung)
  checked: 7 Anläufe / 65 Min gegen RECOVERY_POLICY
  found: |
    RECOVERY_POLICY[REOPEN_DEVICE] = {cooldown 90000, max_attempts 2, backoff 600000}
    (ups_hid.h:137). recovery_stage_due() (ups_hid.cpp:1508-1521) wählt backoff_ms sobald
    attempts >= max_attempts. Der Zeitstempel wird zweimal gesetzt — begin
    (ups_hid.cpp:1533) UND end (ups_hid.cpp:1557); maßgeblich ist das Ende.
    Anlauf 1: 03:05:03 → Ende 03:05:33 → +90 s → fällig 03:07:03, tatsächlich 03:07:03 ✓
    Anlauf 2: 03:07:03 → Ende 03:07:33 → +600 s → 03:17:33, tatsächlich 03:17:43 ✓
    Anlauf 3: 03:17:43 → Ende 03:18:13 → +600 s → 03:28:13, tatsächlich 03:28:13 ✓
    Anlauf 4: 03:28:13 → Ende 03:28:43 → +600 s → 03:38:43, tatsächlich 03:38:43 ✓
    Anlauf 5: 03:38:43 → Ende 03:39:13 → +600 s → 03:49:13, tatsächlich 03:49:13 ✓
    Anlauf 6: 03:49:13 → Ende 03:49:43 → +600 s → 03:59:43, tatsächlich 03:59:43 ✓
    Anlauf 7: 03:59:43 → Ende 04:00:13 → +600 s → 04:10:13, vom Neustart überholt
    Abweichungen = 10-s-Körnung des Polls.
  implication: |
    Die vermuteten "9-10 min" sind backoff_ms (600 s), nicht cooldown_ms (90 s). Nach
    2 erfolglosen Anläufen tritt die Stufe planmäßig zurück, damit die nächste zum Zug
    kommt. Es kam keine nächste Stufe. Rechnung geht vollständig auf.

- timestamp: 2026-08-29 (Frage B)
  checked: Warum Stufe 3 null-mal lief
  found: |
    Compile-Schalter UPS_HID_ENABLE_PORT_POWER_CYCLE steht in ups_hid.h:82-84 auf 0.
    Begründung ups_hid.h:71-81: Messung M1 — VBUS auf dem Waveshare ESP32-S3-ETH nicht
    schaltbar, konstant 4,8 V (docs/hid-robustheit/pruefung-v3-portpower.md). "Nicht
    deaktiviert, sondern nicht baubar, weil wirkungslos" (D-01, D-03).
    Kein überschreibender build_flag in der YAML (geprüft, 0 Treffer).
    Der Aufruf maybe_start_port_power_cycle() steht hinter demselben Guard
    (ups_hid.cpp:506-508) und wird im Betrieb nie erreicht.
    ENTSCHEIDEND (ups_hid.cpp:677-682): "der Port-Zyklus ist der einzige oeffentliche Weg,
    einen eingereihten EP0-Transfer wieder loszuwerden (usb_host_endpoint_halt/_flush/
    _clear lehnen Adresse 0 ab, usbh.c:197-207)".
  implication: |
    BESTÄTIGT: Eskalationskette faktisch 1→2→4. Die EINZIGE Maßnahme, die den
    Schwebe-Zähler senken könnte, ist auf dieser Hardware nicht baubar. Stufe 1 und
    Stufe 2 warten beide auf eine Bedingung, die nur Stufe 4 herstellen kann.

- timestamp: 2026-08-29T03:07:43 / 04:08:53 (Frage C)
  checked: War Stufe 4 durch das 24-h-Budget gesperrt?
  found: |
    03:07:43.699 [E][ups_hid:1104]: "Erholung Stufe 4 aufgegeben (Stufe 2 erschoepft,
      kein Lesezyklus): drei automatische Neustarts in den letzten 24 h"
      = Grenze 2 in reboot_budget_allows(), ups_hid.cpp:894-897,
        window_count >= REBOOT_MAX_PER_WINDOW (3, constants_ups.h:151)
    04:08:53.681 [I][ups_hid:863]: "das 24-h-Fenster ist abgelaufen, das Neustart-Budget
      faengt von vorn an (3 Neustarts im abgelaufenen Fenster)"
    04:08:53.693 [W][ups_hid:1539]: "Erholung Stufe 4 laeuft an" — **12 ms später**
  implication: |
    BESTÄTIGT: Stufe 4 war ab 03:07:43 volle 61 Minuten allein durch dieses Fenster
    gesperrt, und ausschließlich sein Ablauf hat sie freigegeben. Der Ausfall endete
    nicht, weil eine Erholung griff, sondern weil eine Uhr ablief.

- timestamp: 2026-08-29 (Frage C, der eigentliche Befund)
  checked: Warum ein "24-h"-Fenster über 60 h zu blieb
  found: |
    Das Fenster misst aufsummierte GERÄTELAUFZEIT, nicht Wanduhrzeit
    (reboot_window_elapsed_ms(), ups_hid.cpp:849-873; reboot_window_base_ms_ = 0 beim
    Laden, ups_hid.cpp:1215). Zwei Eigenschaften machen es unbestimmt lang:

    (a) window_ms wird NUR von einem Stufe-4-Neustart fortgeschrieben. Einzige Zuweisung:
        ups_hid.cpp:1132 (neu.window_ms = fenster_ms), erreichbar nur im Buchungspfad
        eines automatischen Neustarts. Jeder ANDERE Neustart — OTA, Reset-Knopf,
        Stromausfall, Panik — setzt seit_basis auf 0 und VERWIRFT die Laufzeit.

    (b) Das Fenster wird NUR während eines Ausfalls ausgewertet. Aufrufgraph vollständig
        geprüft: reboot_window_elapsed_ms() hat genau 2 Aufrufstellen (ups_hid.cpp:879,
        :1124), reboot_budget_allows() genau 1 (ups_hid.cpp:1094) — und die liegt in
        maybe_start_reboot() HINTER dem Auslöser-Check (ups_hid.cpp:1036-1038), der ohne
        aktiven Stufe-4-Auslöser sofort zurückkehrt. Im gesunden Betrieb rollt das
        Fenster nie weiter, egal wie viel Laufzeit vergeht.

    ZAHLEN DIESES FALLS:
      Letzter Boot 2026-08-28T09:04:10, ausgelöst durch OTA (Logzeile 7460883,
        "Storing reboot source: esphome.ota"; Ping 09:05:11 meldet uptime 61) [gemessen]
      Laufzeit beim Fensterablauf: 68.683 s = 19 h 04 m 43 s [gemessen, Ping 03:28:12
        meldet uptime 66242, dazu 2441 s]
      Daraus window_ms ~ 86.400 − 68.683 = 17.717 s ~ 4 h 55 m [abgeleitet]
      Dieser Wert lag seit dem 3. Stufe-4-Neustart unverändert im NVS.

    MESSBARE SPERRDAUER (allein aus dem Mitschnitt): von 2026-08-26T15:02:35 (Zeile 505,
    erster Beleg) bis 2026-08-29T03:07:43 trug "Letzte Erholung" DURCHGEHEND und ohne
    eine einzige Abweichung "#3 (0 je Ausfall, 3 je 24 h) | ... cyc=25 rd=18 age=247s".
    Das sind **60 h 05 min Wanduhrzeit**, in denen ein "24-h-Fenster" geschlossen war.
    (Gesamtauswertung: 735x #3, dann 48x #4 — kein anderer Wert im ganzen Log.)
  implication: |
    Der Selbstschutz gegen Neustartschleifen ist auf einem Gerät, das regelmäßig
    geflasht wird, ein Selbstschutz gegen Erholung.

- timestamp: 2026-08-29 (Frage C, Schranke)
  checked: Welche Ausfalldauer lässt dieser Entwurf zu?
  found: |
    Bedingung für das Wiederscharfwerden:
      window_ms + Laufzeit_dieses_Boots >= REBOOT_WINDOW_MS = 86.400.000 ms
                                                             (constants_ups.h:152)
    also  Laufzeit_dieses_Boots >= 86.400 s − window_ms.
    Untergrenze von window_ms über Grenze 3 (ups_hid.cpp:906-909): REBOOT_MIN_SPACING_MS
    = 600.000 ms (constants_ups.h:150) zwischen zwei automatischen Neustarts; für drei
    Neustarts also mindestens 2 x 600 s = 1.200 s → window_ms >= 1.200 s.
      maximal nötige ununterbrochene Laufzeit = 86.400 − 1.200 = 85.200 s ~ 23 h 40 min
    SCHRANKE 1 (innerhalb eines Boots): ~23 h 40 min Ausfall ohne jede wirksame Maßnahme.
    SCHRANKE 2 (Wanduhrzeit): KEINE. Weil (a) jeden Nicht-Stufe-4-Neustart die Laufzeit
    verwirft, erreicht ein Gerät, das häufiger als ~alle 23 h 40 min neu gestartet oder
    geflasht wird, das Fensterende NIE.
  implication: |
    Die 65 Minuten waren Timing-Glück. Wäre das Fenster erst um 05:30 abgelaufen, hätte
    der Ausfall bis 05:30 gedauert — es gibt im Code nichts, was ihn vorher beendet hätte.

- timestamp: 2026-08-29 (Frage E — NUT-Kanal)
  checked: Hat der NUT-Server veraltete Werte ausgeliefert?
  found: |
    NEIN. get_ups_var() (nut_server.cpp:781) beginnt mit einer unbedingten Frischeprüfung
    (nut_server.cpp:782-784: `if (!has_ups_data()) return "";`) — kein direkter Aufruf von
    ups_data_fresh(), sondern über has_ups_data() (nut_server.cpp:1049-1051), einen
    Einzeiler auf ups_data_fresh() (nut_server.cpp:1031-1047). Das prüft
    millis_since_last_read() <= max(update_interval*3, 30000), bei 10 s Poll also 30 s —
    und verlangt ZUSÄTZLICH ups_hid_->is_connected() (nut_server.cpp:1032). Die
    NUT-Frischeprüfung ist damit STRENGER als die gleichnamige in ups_hid; der Unterschied
    ist Absicht und dort begründet (ups_hid.cpp:921-925).
    Das Alter lag durchgehend 7..3917 s und überschritt die Schwelle nach spätestens 30 s
    dauerhaft. Also lieferte get_ups_var() für JEDE Variable "" und handle_get_var() gab
    ERR DATA-STALE aus (nut_server.cpp:529-534); handle_list_var()
    (nut_server.cpp:477-480) ebenso. get_ups_status() prüft unabhängig noch einmal
    (nut_server.cpp:1056) und gibt bei veralteten Daten ausdrücklich "" zurück.
    Im Fenster: 779x "GET VAR eaton ups.status", 66x "LIST VAR eaton" von 192.168.4.37,
    dazu 9 Neuverbindungen mit "Client timeout, disconnecting" — der Client bekam
    erkennbar keine brauchbaren Daten.
    BELEGSTATUS: *belegt* (Codeinspektion), nicht *gemessen* — der Mitschnitt trägt die
    eingehenden NUT-Kommandos, aber NICHT die ausgehenden Antworten.
  implication: Der NUT-Kanal hat sich korrekt verhalten.

- timestamp: 2026-08-29 (Frage E — HA/API-Kanal, SCHWERSTER BEFUND)
  checked: Waren die HA-Entities unavailable oder trugen sie Altwerte?
  found: |
    ALTWERTE. update_sensors() (ups_hid.cpp:2238) wird ausschließlich im Erfolgszweig
    gerufen (ups_hid.cpp:202-203: `if (read_ups_data()) { update_sensors();`).
    Vollständiger Aufrufgraph: genau ZWEI Aufrufstellen — :203 direkt und :2677 in
    check_and_update_timers(), das seinerseits nur aus :221 gerufen wird, also ebenfalls
    Erfolgszweig. Im Ausfall läuft die Funktion daher nie. Der Fehlerzweig
    (ups_hid.cpp:222-236) erhöht Zähler, loggt — und fasst die Entities NICHT an. Es gibt
    keinen Invalidierungspfad: kein publish_state(NAN), keine Verfügbarkeitsflagge.
    Der Header hält das zweimal als bewusste Entwurfseigenschaft fest (ups_hid.h:519-521
    „Bewusst getrennt von update_sensors(): das laeuft nur nach einem erfolgreichen Read,
    also nie im Fehlerfall"; ups_hid.h:652-653 „genau im Ausfall laeuft update_sensors()
    nie"). Die Trennung war gewollt — ihre Folge für die Nutzdaten-Entities nicht.
    Ein ESPHome-Sensor, der nicht veröffentlicht, behält in HA seinen letzten Wert;
    unavailable entsteht erst, wenn die API-Verbindung abreißt.

    MITSCHNITT-BELEG: für sensor/Battery Charge gab es im 65-Min-Fenster genau EINE
    reguläre Veröffentlichung (03:03:36.225, die letzte gültige) und danach 13
    vollständige Zustandsabzüge aus den Recorder-Neuverbindungen — ALLE mit 100 %.
    Stand um 04:04:11/12, also 60 Minuten in den Ausfall hinein:
      Battery Charge  = 100 %       (bekannt seit 03:03:36)
      Battery Runtime = 50 min      (bekannt seit 03:03:36)
      Input Voltage   = 230.0 V     (bekannt seit 03:03:36)
      UPS Load        = 7 %         (bekannt seit 03:03:36)
      UPS Status      = Online      (bekannt seit 03:03:36)
      Battery Status  = Charging    (bekannt seit 03:03:36)
    Keine davon unavailable. Unabhängige Stütze: der Anwender sah unavailable NUR
    zwischen 04:08:54 und 04:08:59, also ausschließlich während der Bootzeit.
  implication: |
    Die Diagnose-Entities haben den Ausfall korrekt und in Echtzeit angezeigt. Die
    NUTZDATEN-Entities haben ihn 65 Minuten verschwiegen und plausible, aber falsche
    Werte gezeigt — während das Gerät im selben Moment frisch=0 protokollierte.
    Ein Ausfall, der sich als Normalbetrieb ausgibt, ist eine Falschaussage an drei
    abhängige Verbraucher.

- timestamp: 2026-08-29 (Frage E — Gegenprobe: null Lesezyklen)
  checked: Gab es zwischen 03:03:36 und 04:08:53 irgendeinen erfolgreichen Lesezyklus?
  found: |
    NEIN, doppelt belegt. (1) Die Entity "Sekunden seit letztem Lesezyklus" steigt über
    404 Stichproben streng monoton von 7 auf 3917 und fällt kein einziges Mal zurück
    (maschinell geprüft). (2) Im gesamten Fenster steht genau EINE Erfolgsmarke
    ("READ SUCCESS" / "data read completed successfully") — die des letzten Zyklus um
    03:03:36.221.
  implication: 65 min 17 s ohne einen einzigen gültigen Lesezyklus. Bestätigt.

- timestamp: 2026-08-29 (Frage G)
  checked: Logvolumen je 5-Minuten-Block, 02:30 bis 04:35
  found: |
    02:35–02:55  14.461 … 14.965 Zeilen  (gesund, VOR dem Ausfall)
    03:05–04:00   2.993 …  3.295 Zeilen  (Ausfall)
    04:10–04:30  14.442 … 14.902 Zeilen  (gesund, nach dem Neustart)
    Erklärung: ein gesunder Eaton-Lesezyklus liest ~15 Reports zu je 3-4 DEBUG-Zeilen
    = 50-60 Zeilen je Poll. Ein gescheiterter Zyklus bricht nach dem ersten Timeout ab
    und schreibt 8.
  implication: |
    Die Arbeitshypothese war INVERTIERT. Es gab keine Verfünffachung ab 04:09, sondern
    einen Einbruch auf ein Fünftel ab 03:05. Der Ausfall hat das Log verstummen lassen,
    nicht der Neustart es aufgedreht. Kein neues Problem.

- timestamp: 2026-08-29 (Nebenbefund, toter Code)
  checked: Esp32UsbTransport::submit_control_transfer() (transport_esp32.cpp:950)
  found: |
    Reicht einen Control-Transfer OHNE Reservierung und OHNE Callback ein
    (transfer->callback = nullptr, :987). Wird nirgends aufgerufen (geprüft, nur
    Deklaration transport_esp32.h:288 und Definition).
  implication: |
    Ohne Einfluss auf dieses Ereignis. Würde sie je verdrahtet, wäre sie ein zweiter Weg,
    den Schwebe-Zähler zu verfälschen — diesmal nach unten.

### Gegenprobe (unabhängige Quellprüfung)

- timestamp: 2026-08-29 (Nachprüfung durch eine zweite, unabhängige Instanz)
  checked: die beiden tragenden Codebehauptungen dieser Untersuchung gegen den Quelltext
  found: |
    BEIDE BESTÄTIGT.
      Behauptung 1 — der Torwächter vor Stufe 1 ist selbstsperrend: bestätigt.
      Behauptung 2 — die Nutzdaten-Entities veralten nie: bestätigt.
    Korrigierte Zeilenverweise (links der ursprüngliche, rechts der richtige; alle
    eingearbeitet):
      ups_hid.h:82-83              → ups_hid.h:82-84 (#ifndef :82, das #define ... 0
                                     selbst :83, #endif :84)
      ups_hid.cpp:676-681          → ups_hid.cpp:677-682 (Zeile 676 ist leer)
      ups_hid.cpp:222-238          → ups_hid.cpp:222-236 (die Restzeilen sind ein
                                     Kommentar über entfernten Code)
      ups_hid.cpp:1391-1394        → ups_hid.cpp:1391-1400 (der Abbruch des laufenden
                                     Durchgangs gehört zum Verweis dazu)
      transport_esp32.cpp:150-151  → :150-152
      transport_esp32.cpp:78-82    → :77-81 (der Destruktorkopf gehört dazu)
      nut_server.cpp:1048-1050     → :1049-1051 (has_ups_data())
      nut_server.cpp:1031-1046     → :1031-1047 (ups_data_fresh())
      nut_server.cpp:527-534       → :529-534 (die Stelle, die ERR DATA-STALE ausgibt)
    Sachliche Präzisierungen aus der Nachprüfung, alle eingearbeitet:
      (1) nut_server.cpp:782-784 ist kein direkter Aufruf von ups_data_fresh(), sondern
          `if (!has_ups_data()) return "";`; has_ups_data() ist der Einzeiler davor.
          Das NUT-seitige ups_data_fresh() ist STRENGER als das in ups_hid — es verlangt
          zusätzlich is_connected() (nut_server.cpp:1032); der Unterschied ist Absicht
          und in ups_hid.cpp:921-925 begründet.
      (2) Stufe 1 ist an ZWEI Stellen auf dieselbe Bedingung gesperrt, am Eintritt
          (ups_hid.cpp:1334-1337) und an der Fortsetzung (ups_hid.cpp:1391-1400).
      (3) Der Schwebe-Zähler wächst nur bei Versuchen mit geglücktem Submit; die frühen
          Rückkehrpfade rollen die Reservierung korrekt zurück (siehe U1).
      (4) „Nirgends ein Reset" gilt nicht absolut: Stufe 4 und ein echtes Abmelden des
          Geräts senken ihn sehr wohl (siehe U1, Vorbehalte 1 und 2).
    NICHT BESTÄTIGT: die Nachprüfung verortet STAGE2_INFLIGHT_WAIT_MS auf
    constants_ups.h:78. Im Arbeitsbaum (HEAD 4a95ad6) steht dort die letzte Zeile des
    begründenden Kommentars; die Konstante selbst steht auf :79. Die Angaben in dieser
    Akte (Kommentar :76-78, Konstante :79) bleiben deshalb unverändert.
  implication: |
    Beide Befunde stehen unverändert. Die Nachprüfung betrifft ausschließlich die
    Genauigkeit der Verweise und zwei Formulierungen, die absoluter waren als der Beleg.

## Eliminated

- hypothesis: "Der Aussetzer 04:08:54–04:08:59 war ein kurzer Netz-/API-Hänger"
  why: |
    Widerlegt. Der Mitschnitt zeigt um 04:08:53.772 ausdrücklich "[I][app:271]: Rebooting
    safely" und "[D][debug:058]: Storing reboot source: ups_hid", danach "Powering down
    ethernet PHY". Das Gerät hat sich selbst neu gestartet; der Ausfall ist die Bootzeit.

- hypothesis: "Das USB-Gerät hatte sich abgemeldet / VBUS-Problem"
  why: |
    Widerlegt. Über die gesamten 65 Minuten meldete das Gerät conn=1, dev=1,
    "USB Devices: 1" und "Connected (VID 0x0463, PID 0xFFFF)". Die USB-Enumeration stand;
    ausschließlich die HID-Control-Transfers liefen in Timeouts.

- hypothesis: "Die Verfünffachung des Logvolumens ab 04:09 ist ein Nebeneffekt des
    Neustarts (andere Logstufe / Pollrate) oder ein neues Problem"
  why: |
    Widerlegt, und die Prämisse war invertiert. Messung je 5-Min-Block: 02:35–02:55
    (gesund, VOR dem Ausfall) bereits 14.461–14.965 Zeilen; 03:05–04:00 (Ausfall)
    2.993–3.295; 04:10–04:30 (gesund) 14.442–14.902. Der Sprung um 04:09 ist die
    RÜCKKEHR AUF DEN NORMALWERT. Die Anomalie war der Einbruch auf ein Fünftel ab 03:05,
    weil ein gescheiterter Lesezyklus nach dem ersten Timeout abbricht (8 Zeilen statt
    50-60). Keine Logstufenänderung, keine Pollratenänderung, kein neues Problem.

- hypothesis: "Die 7 Stufe-2-Anläufe über 65 Minuten deuten auf eine Sperrfrist von
    9-10 Minuten, die von cooldown_ms abweicht"
  why: |
    Widerlegt bzw. aufgelöst. Es sind ZWEI Fristen: die ersten beiden Anläufe liegen
    90 s auseinander (cooldown_ms), die restlichen fünf 600 s (backoff_ms), weil
    recovery_stage_due() (ups_hid.cpp:1508-1521) ab attempts >= max_attempts auf
    backoff_ms umschaltet. Mit dem zweiten Zeitstempel aus recovery_stage_end()
    (ups_hid.cpp:1557) und den 30 s Laufzeit je Anlauf ergeben sich alle sieben
    Zeitpunkte auf die Poll-Körnung genau. RECOVERY_POLICY ist konsistent mit dem Log.

- hypothesis: "Der +2-Sprung des Schwebe-Zählers (140 → 142) widerlegt die strenge
    Monotonie / deutet auf einen zweiten Zählpfad"
  why: |
    Widerlegt. Recorder-Artefakt: der Recorder war um 03:29:03 in seiner planmäßigen
    5-Minuten-Neuverbindung (curl_rc=28), die Logzeile jenes Polls ist ihm entgangen.
    Die Entity "USB State" belegt für denselben Zeitraum lückenlos rd=139 → 140 → 141.
    Der Zähler wuchs durchgehend +1 je Poll.

- hypothesis: "Der NUT-Server hat den drei abhängigen Verbrauchern veraltete Werte
    ausgeliefert"
  why: |
    Widerlegt (Codeinspektion). get_ups_var() (nut_server.cpp:782-784) beginnt mit einer
    unbedingten Frischeprüfung und liefert bei veralteten Daten für JEDE Variable "".
    handle_get_var() antwortet darauf ERR DATA-STALE (nut_server.cpp:529-534). Bei einem
    Datenalter von 7..3917 s gegen eine Schwelle von 30 s war ups_data_fresh() nach
    spätestens 30 s dauerhaft false. Der Fehlbefund liegt NICHT beim NUT-Kanal, sondern
    beim HA/API-Kanal (siehe Evidence).

- hypothesis: "Stufe 2 ist zwar erfolglos, hat aber immerhin das Gerät geschlossen und
    neu geöffnet"
  why: |
    Widerlegt. Alle 7 Anläufe brechen VOR release_and_close_device_locked() ab
    (transport_esp32.cpp:1314-1333, BLOCKED_INFLIGHT). Gegenprobe im Mitschnitt:
    0 Treffer für device_close / Interface freigegeben / "neu geoeffnet" im gesamten
    65-Minuten-Fenster. Stufe 2 hat den Bus kein einziges Mal angefasst.

## Offene Fragen für die Untersuchung — beantwortet

1. **Ist der Torwächter „Control-Transfer(s) noch in der Schwebe" vor Stufe 1
   selbstblockierend? Wo wird der Zähler dekrementiert?**
   JA, bestätigt. Dekrementiert wird `inflight_control_` an genau einer Stelle: im
   Completion-Callback `control_transfer_done()` (transport_esp32.cpp:150-152) — plus im
   Destruktor der Reservierung (:77-81), aber nur wenn es gar nicht zum Submit kam.
   Nach geglücktem Submit gibt `reservation.commit()` (:438, :562, :670) diesen Anspruch
   auf. Der Timeout-Pfad (:459-462) bricht den Transfer NICHT ab; er bleibt eingereiht.
   Bei verkeiltem Bus läuft der Callback nie → der Zähler kehrt nicht auf 0 zurück. Im
   Transport gibt es keinen Reset; zurücksetzen können ihn nur ein Neustart (Stufe 4) oder
   ein echtes Abmelden des Geräts (handle_device_gone(), transport_esp32.cpp:1208), und
   letzteres ist auf dieser Hardware nur durch Umstecken von Hand auslösbar (M1). Bei
   angemeldetem Gerät ist die Bedingung `inflight == 0` damit per Software unerfüllbar,
   und der Torwächter (ups_hid.cpp:1334-1337) ist ein blankes `return` ohne Frist —
   verstärkt durch eine zweite Sperre auf derselben Bedingung, die einen bereits laufenden
   Durchgang abbricht (ups_hid.cpp:1391-1400).
   Im Log: 367 Stichproben, streng monoton 4 → 371, kein Rückgang.

2. **Warum lief Stufe 3 null-mal? Ist sie wegen M1 deaktiviert — und ist die Kette
   dadurch faktisch 1→2→4?**
   JA zu beidem. `UPS_HID_ENABLE_PORT_POWER_CYCLE` steht auf 0 (ups_hid.h:82-84),
   Begründung M1 (ups_hid.h:71-81), kein YAML-Override. Die Stufe ist nicht deaktiviert,
   sondern nicht gebaut. Kette faktisch 1→2→4, und mit gesperrter Stufe 1 bleibt 2→4.
   VERSCHÄRFUNG: laut ups_hid.cpp:677-682 ist der Port-Zyklus der EINZIGE öffentliche Weg,
   einen eingereihten EP0-Transfer loszuwerden (usb_host_endpoint_halt/_flush/_clear
   lehnen Adresse 0 ab). Die einzige Maßnahme, die den Torwächter aus Frage 1 öffnen
   könnte, ist auf dieser Hardware nicht baubar. Stufe 1 und 2 warten damit beide auf
   eine Bedingung, die nur Stufe 4 herstellen kann.

3. **War Stufe 4 wirklich 65 Minuten durch das 24-h-Budget gesperrt? Ist das die gewollte
   Abwägung?**
   Sie war ab 03:07:43 volle 61 Minuten allein dadurch gesperrt (ups_hid:1104), und der
   Fensterablauf um 04:08:53.681 hat sie 12 ms später freigegeben (ups_hid:1539).
   Zur Abwägung: der Entwurf hat ein anderes Problem als das gewollte. Das Fenster misst
   aufsummierte Gerätelaufzeit, wird nur während eines Ausfalls ausgewertet
   (Aufrufgraph: reboot_budget_allows() nur aus maybe_start_reboot() hinter dem
   Auslöser-Check, ups_hid.cpp:1094/1036-1038) und verliert bei jedem
   Nicht-Stufe-4-Neustart die aufgelaufene Laufzeit (einzige Zuweisung von window_ms:
   ups_hid.cpp:1132). Ergebnis: ein "24-h-Fenster", das im Mitschnitt nachweislich
   60 h 05 min zu war. Das ist keine bewusste Abwägung, sondern eine Nebenwirkung.
   SCHRANKE: bis ~23 h 40 min Ausfall je Boot; in Wanduhrzeit unbegrenzt, wenn das Gerät
   häufiger als ~alle 23 h 40 min geflasht/neu gestartet wird.

4. **Woher kamen die 3 vorherigen Neustarts im abgelaufenen 24-h-Fenster?**
   Sie liegen vor dem Beginn des Dauermitschnitts (2026-08-26T15:02:32) und sind aus ihm
   daher nicht direkt belegbar (D-16: der NVS trägt nur das jüngste Ereignis). Über
   docs/hid-robustheit/ausfall-2026-08-25-bericht.md § 5 und die Notizakte
   .planning/notes/2026-08-25-netzwerkarbeit-erwartete-ausfaelle.md sind es das
   14:05-Ereignis vom 2026-08-25 (#1) und die beiden am selben Abend provozierten
   Neustarts (#2, #3) — *belegt*, nicht *gemessen*.
   Was der Mitschnitt allein trägt: von Zeile 505 (2026-08-26T15:02:35) bis 2026-08-29
   T03:07:43 stand "Letzte Erholung" DURCHGEHEND auf
   "#3 (0 je Ausfall, 3 je 24 h) | ... cyc=25 rd=18 age=247s" — 60 h 05 min.
   Über die gesamte Aufzeichnung gibt es nur zwei Werte: 735x #3 und 48x #4.
   Nebenbefund: cyc=25 rd=18 age=247s ist zeichengleich mit der 14:05-Signatur vom
   2026-08-25 (dort heap=285660, hier heap=285728) — genau wie § 4 des 08-25-Berichts
   vorhergesagt hat: diese Felder sind die deterministische Folge ausbleibender
   Lesevorgänge und tragen keine Ursacheninformation.

5. **Waren die Entities in HA unavailable oder trugen sie eingefrorene Altwerte?**
   EINGEFRORENE ALTWERTE — und das ist der schwerste Befund dieser Untersuchung.
   Der Befund ist KANALABHÄNGIG:
   - NUT (Port 3493): KORREKT. get_ups_var() (nut_server.cpp:782-784) gated jede Variable
     über has_ups_data() → ups_data_fresh() (:1049-1051 → :1031-1047); bei 7..3917 s Alter
     gegen 30 s Schwelle kam durchgehend ERR DATA-STALE (:529-534). Der Client
     (192.168.4.37) lief 9x in "Client timeout".
   - HA / ESPHome-API: FALSCH. update_sensors() (ups_hid.cpp:2238) hat genau zwei
     Aufrufstellen, beide im Erfolgszweig (:203 und :2677 über check_and_update_timers(),
     gerufen aus :221); der Fehlerzweig (:222-236) fasst die Entities nicht an, kein
     Invalidierungspfad.
     Um 04:04, 60 Minuten in den Ausfall hinein, trugen die Entities noch:
     Battery Charge 100 %, Battery Runtime 50 min, Input Voltage 230.0 V, UPS Load 7 %,
     UPS Status "Online", Battery Status "Charging" — alle Stand 03:03:36. Keine
     unavailable. Der Anwender sah unavailable nur 04:08:54–04:08:59 (Bootzeit).
   Die Diagnose-Entities haben den Ausfall korrekt angezeigt; die Nutzdaten-Entities
   haben ihn als Normalbetrieb ausgegeben, während das Gerät frisch=0 protokollierte.

6. **Was verursacht die Verfünffachung des Logvolumens ab 04:09?**
   Nichts — die Frage war invertiert gestellt. 02:35–02:55 (gesund, vor dem Ausfall):
   14.461–14.965 Zeilen je 5-Min-Block. 03:05–04:00 (Ausfall): 2.993–3.295.
   04:10–04:30 (gesund): 14.442–14.902. Der Sprung um 04:09 ist die Rückkehr auf den
   Normalwert; die Anomalie war der Einbruch ab 03:05. Ursache: ein gesunder
   Eaton-Lesezyklus schreibt 50-60 DEBUG-Zeilen je Poll (~15 Reports zu je 3-4 Zeilen),
   ein gescheiterter bricht nach dem ersten Timeout ab und schreibt 8.

## Resolution

root_cause: |
  Vier voneinander unabhängige Ursachen, von denen JEDE FÜR SICH ALLEIN harmlos wäre. Die
  65 Minuten entstehen erst aus ihrem Zusammentreffen (UND-Verknüpfung, keine Kette von
  Folgefehlern).

  U1 — Stufe 1 ist durch einen selbstsperrenden Torwächter tot.
    ups_hid.cpp:1334-1337 verlangt inflight_control() == 0 und kehrt sonst ohne Frist
    zurück. Dieselbe Bedingung sperrt ein ZWEITES Mal: redetect_protocol_slice()
    (ups_hid.cpp:1391-1400) bricht auch einen bereits LAUFENDEN Durchgang ab. Stufe 1 ist
    damit am Eintritt und an der Fortsetzung blockiert.
    Der Zähler wird nach geglücktem Submit (reservation.commit(),
    transport_esp32.cpp:438, :562, :670) nur noch vom Completion-Callback gesenkt
    (transport_esp32.cpp:150-152). Der Timeout-Pfad (transport_esp32.cpp:459-462) bricht
    den Transfer nicht ab — er bleibt eingereiht. Bei verkeiltem EP0 kommt der Callback
    nie.
    PRÄZISIERUNG zum Wachstum: der Zähler steigt nicht bei jedem Fehlversuch, sondern nur
    bei denen, deren Submit ESP_OK lieferte und die danach nie fertig wurden. Alle frühen
    Rückkehrpfade vor dem Submit rollen die Reservierung korrekt zurück (fehlendes dev_hdl
    transport_esp32.cpp:349-354, Eaton-Sperrliste :365-377, fehlgeschlagene Allokation
    :399, gescheitertes Submit :464-470). Im gemessenen Verlauf traf beides zusammen:
    4 → 371, streng monoton, je Poll +1.
    VORBEHALT 1 — „nirgends ein Reset" gilt nicht absolut. Stufe 4 bleibt erreichbar und
    setzt den Zähler mit dem Neustart des Chips zurück; ihr Auslöser by_age
    (ups_hid.cpp:1029-1030) hängt allein an cycles_since_read_ und an der verstrichenen
    Zeit, NICHT am Schwebe-Zähler. Die Leiter kommt also heraus — zum Preis eines
    Neustarts und vorbehaltlich des NVS-Budgets (U4) und der LB-Sperre (ups_hid.cpp:1082).
    Genau so ist dieser Fall auch ausgegangen.
    VORBEHALT 2 — ein echtes Abmelden des Geräts würde ihn ebenfalls senken:
    handle_device_gone() (transport_esp32.cpp:1208) läuft bei DEV_GONE, der Stack schließt
    die eingereihten Transfer mit NO_DEVICE ab, der Callback zählt herunter. Auf dieser
    Hardware ist das ohne physisches Umstecken nicht auslösbar (M1: VBUS nicht schaltbar).
    PRÄZISE FASSUNG: auf dieser Hardware, per Software, bei weiterhin angemeldetem Gerät
    gibt es keinen Weg, der den Zähler zurücksetzt. Die einzigen Ausgänge sind ein Neustart
    oder ein Umstecken von Hand.

  U2 — Stufe 2 hängt am selben Zähler und ist damit ein reiner Leerlauf.
    transport_esp32.cpp:1314-1333 wartet 20 s auf denselben Zähler und kehrt mit
    BLOCKED_INFLIGHT zurück, VOR jedem Zugriff auf das Gerät. Gemessen: 7 Anläufe,
    0 device_close, 0 Interface-Freigaben. Der Code verweist selbst auf Stufe 3
    (ups_hid.cpp:631).

  U3 — Stufe 3 ist auf dieser Hardware nicht gebaut (M1), ist aber laut Code
    (ups_hid.cpp:677-682) der EINZIGE öffentliche Weg, einen eingereihten EP0-Transfer
    loszuwerden. UPS_HID_ENABLE_PORT_POWER_CYCLE = 0 (ups_hid.h:82-84). Damit kann der
    Torwächter aus U1/U2 auf diesem Gerät prinzipiell nur durch einen Neustart geöffnet
    werden.

  U4 — Stufe 4 war durch ein 24-h-Fenster gesperrt, das in Wanduhrzeit nicht vergeht.
    window_count = 3/3 (ups_hid.cpp:894-897). Das Fenster misst aufsummierte
    Gerätelaufzeit, wird NUR während eines Ausfalls ausgewertet (reboot_budget_allows()
    nur aus maybe_start_reboot() hinter dem Auslöser-Check, ups_hid.cpp:1094 /
    1036-1038) und verliert bei JEDEM Nicht-Stufe-4-Neustart die aufgelaufene Laufzeit
    (einzige Zuweisung von window_ms: ups_hid.cpp:1132). Gemessene Sperrdauer:
    60 h 05 min statt 24 h. Freigegeben ausschließlich durch den Fensterablauf um
    04:08:53.681 — der Neustart folgte 12 ms später.

  AUSLÖSER (nicht Ursache der Dauer): Feature Report 0x10, eingereiht 03:03:33.881,
  nie zurückgekehrt. Ob 0x10 den Hänger verursacht hat oder nur das erste Opfer war, ist
  aus dem Mitschnitt NICHT entscheidbar.

  SEPARATER BEFUND, unabhängig von der Erholung (Datenintegrität):
  U5 — Die Nutzdaten-Entities veralten nicht. update_sensors() (ups_hid.cpp:2238) hat
    genau ZWEI Aufrufstellen, und beide liegen im Erfolgszweig: ups_hid.cpp:203 direkt und
    ups_hid.cpp:2677 in check_and_update_timers(), das seinerseits nur aus ups_hid.cpp:221
    gerufen wird — ebenfalls Erfolgszweig. Im Ausfall läuft die Funktion also nie. Der
    Fehlerzweig (ups_hid.cpp:222-236) hat keinen Invalidierungspfad.
    Der Header hält das ZWEIMAL als bewusste Entwurfseigenschaft fest: ups_hid.h:519-521
    („Bewusst getrennt von `update_sensors()`: das laeuft nur nach einem erfolgreichen
    Read, also nie im Fehlerfall") und ups_hid.h:652-653 („genau im Ausfall laeuft
    `update_sensors()` nie"). Die Trennung war gewollt und für die Diagnose-Entities
    richtig; nur wurde ihre Kehrseite für die Nutzdaten-Entities nicht zu Ende geführt.
    GEGENPROBE, dass kein anderer Pfad die Nutzdaten-Entities ungültig macht:
    publish_usb_state() (ups_hid.cpp:2079) schreibt nur den usb_state-Textsensor;
    publish_diagnostics() (ups_hid.cpp:2160) schreibt nur seconds_since_last_read,
    usb_devices, free_heap_internal und usb_recovery_cycles; publish_recovery_state() nur
    die Beweis-Entities der Stufe 4; status_set_error()/status_clear_error() setzen die
    ESPHome-Komponentenflagge, die Entities NICHT unavailable macht; in der YAML trägt kein
    Nutzdatensensor ein `filters: - timeout:` (einziger Filter in eaton-ellipse-eco.yaml:
    `- delta: 256` auf dem Heap-Sensor, :287-288); und die API-Schicht meldet unavailable
    erst, wenn das ganze Gerät von der API fällt — der ESP war durchgehend online.
    PRÄZEDENZFALL FÜR V1: publish_diagnostics() macht es an genau dieser Stelle bereits
    richtig — es veröffentlicht NAN für „nicht feststellbar" (ups_hid.cpp:2182, :2187,
    :2195). Und ups_data_fresh() (ups_hid.cpp:916-927) beantwortet die Frage „sind diese
    Werte noch etwas wert" schon, wird aber ausschließlich für die Stufe-4-Sperre (:1082)
    und ein Diagnosefeld (:955) benutzt, nie zum Sperren der Sensorveröffentlichung. Beide
    Bausteine für V1 liegen fertig im selben Bauteil und sind an den Nutzdatenpfad nur
    nicht angeschlossen.
    65 Minuten lang trugen Battery Charge, Battery Runtime, Input Voltage, UPS Load,
    UPS Status und Battery Status Werte vom 03:03:36 und waren nicht unavailable —
    während das Gerät im selben Moment frisch=0 protokollierte. Der NUT-Kanal war davon
    NICHT betroffen (nut_server.cpp:782-784 → has_ups_data() → ups_data_fresh(),
    :1031-1047).

fix: |
  **NICHT ANGEWENDET.** Diese Sitzung war ausdrücklich diagnose-only ("Nur
  diagnostizieren"). Es wurde keine Zeile Code geändert, nichts gebaut, nichts geflasht.
  Die folgenden Punkte sind VORSCHLÄGE; ihre Bewertung gehört in die Phasenplanung.
  Ausführlich in docs/hid-robustheit/ausfall-2026-08-29-bericht.md § 12.

  Nach Wirkung geordnet:

  V1 (höchste Wirkung, kleinste Änderung) — Nutzdaten-Entities veralten lassen.
    Sobald ups_data_fresh() (ups_hid.cpp:916-927) false meldet, publish_state(NAN) für
    die numerischen und leerer String / "veraltet" für die Text-Entities. Adressiert U5,
    also den einzigen Befund, bei dem heute falsche Werte nach außen gehen. Wirkt
    unabhängig von jeder Erholungsfrage.

  V2 — Stufe 1 vom Schwebe-Zähler entkoppeln. Stufe 1 baut ein Protokollobjekt neu auf
    und schließt kein Gerät; sie läuft daher NICHT in assert(num_ctrl_xfers_inflight==0).
    Die Vorbedingung ist für sie fachlich keine. Falls doch gewollt: mindestens hinter
    dieselbe Frist wie Stufe 2 (constants_ups.h:79) statt hinter ein unbedingtes return.
    Adressiert U1.

  V3 — Das 24-h-Fenster ehrlich machen. (a) window_ms auch von nicht-automatischen
    Neustarts fortschreiben (Shutdown-Hook mit window_ms += seit_basis), sonst verwirft
    jeder OTA-Flash Fensterlaufzeit. (b) reboot_window_elapsed_ms() je Poll aufrufen
    statt nur im Ausfall. Adressiert U4 und die unbegrenzte Wanduhr-Schranke.

  V4 — Restlaufzeit des Fensters als Entity sichtbar machen. D-16 Punkt 3 des
    08-25-Berichts hat genau diese Blindstelle vorhergesagt; sie hat hier 65 Minuten
    gekostet, in denen niemand hätte sagen können, wie lange es noch dauert.

  V5 — Für den verkeilten EP0 einen Ausweg ohne Stufe 3 schaffen. Solange U3 gilt, sollte
    die Leiter "EP0 verkeilt UND Stufe 3 nicht gebaut" erkennen und Stufe 4 direkt
    ansteuern, statt sieben Leerläufe der Stufe 2 zu fahren. Verkürzt den Ausfall nicht
    (Stufe 4 war ja gesperrt), macht die Diagnose aber ehrlich. Offen und nicht
    untersucht: ob usb_host_interface_release() + usb_host_device_close() auf einem
    anderen Weg als über open_count == 0 erreichbar wäre.

  V6 — Transferstatus mitschneiden. ctx->status (transport_esp32.cpp:143) trägt die
    Unterscheidung STALL / NO_DEVICE / CANCELED / ERROR bereits; sie wird im Timeout-Fall
    nur nicht ausgegeben. Würde die offene Frage aus § 9 des Berichts entscheidbar machen.

verification: |
  Wie ein Fix zu belegen wäre (nichts davon durchgeführt — Betrieb an einem einzigen
  produktiven Gerät mit drei abhängigen Verbrauchern, D-02):

  V1: Am Gerät ohne USB-Gerät oder mit gezogenem USB-Stecker starten und beobachten, ob
      die Nutzdaten-Entities nach max(3*update_interval, 30 s) in HA auf "unavailable"
      bzw. NaN gehen, während die Diagnose-Entities weitermelden. Gegenprobe: der
      NUT-Server muss im selben Moment DATA-STALE liefern (upsc-Mitschnitt, der heute
      fehlt — siehe Bericht § 10).

  V2: Nur mit einem reproduzierbaren EP0-Hänger belastbar. Der ist heute NICHT
      reproduzierbar (siehe Symptome). Ersatzweise: Simulationstransport um einen
      Modus "inflight_control() liefert dauerhaft != 0" erweitern und im Testbau prüfen,
      dass Stufe 1 anläuft statt zu verschieben.

  V3: Direkt prüfbar OHNE Ausfall. Nach V3(b) muss ein Gerät, das 24 h+ am Stück läuft,
      window_count von selbst auf 0 zurücksetzen — sichtbar an der Entity aus V4. Nach
      V3(a) muss ein OTA-Flash die Fensterlaufzeit erhalten: window_ms vor und nach dem
      Flash vergleichen. Beides ist am laufenden Gerät gefahrlos beobachtbar und wäre
      der billigste Nachweis der ganzen Liste.

  V4: Trivial — Entity erscheint und zählt herunter.

  V5/V6: Erst nach V3, weil sonst der Nachweis wieder am gesperrten Budget hängt.

  Regressionsschutz, der heute fehlt: es gibt keinen Test, der die INVARIANTE prüft
  "jede Erholungsstufe, die auf eine Transportbedingung wartet, hat eine Frist". Genau
  diese Invariante ist bei Stufe 2 eingehalten (constants_ups.h:79) und bei Stufe 1
  verletzt (ups_hid.cpp:1334-1337) — obwohl die Begründung für die Frist im selben Repo
  ausformuliert steht (constants_ups.h:76-78). Ein Test dieser Invariante hätte U1
  gefunden.

files_changed: |
  Keine Codeänderungen. Diagnose-only.
  Nur Dokumentation:
    - docs/hid-robustheit/ausfall-2026-08-29-bericht.md   (neu)
    - .planning/debug/usb-erholung-65min-blockade.md      (diese Datei)
  esphome-components/ wurde ausschließlich LESEND ausgewertet (Arbeitsbaum unverändert,
  git status sauber, HEAD 4a95ad6).
  Nichts committet (Vorgabe dieser Sitzung).
