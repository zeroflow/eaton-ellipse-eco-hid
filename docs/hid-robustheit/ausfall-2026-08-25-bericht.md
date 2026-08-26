# Ausfallbericht: der Ernstfall vom 2026-08-25

Stand 2026-08-26. Dieses Dokument ist nach D-03 (`02-CONTEXT.md`) die **einzige** Stelle, die
den Ausfall vom 2026-08-25 analysiert. Andere Dokumente — insbesondere `01-UAT.md` — verweisen
hierher, statt die Analyse zu wiederholen.

Form wie `docs/hid-robustheit.md`: Prosa mit Codeverweisen `datei.cpp:Zeile`, jede Aussage mit
Belegstatus *gemessen*, *belegt* (Codeinspektion oder Betriebshistorie) oder *abgeleitet*
(Vermutung, nicht am Gerät nachgewiesen).

## 1 Hergang

Am 2026-08-25 gegen 14:05 ist am produktiven Gerät `eaton-ellipse-eco` ein echter Ausfall
aufgetreten (*belegt*, vom Anwender bestätigt — kein herbeigeführter Test). Das Gerät lief zu
diesem Zeitpunkt auf dem in der Phase-01-UAT geflashten Stand `f54bb6535670`, geflasht
noch am selben Tag um 11:19:46 UTC. Der Anwender beobachtete das Gerät in Home Assistant als
`unavailable`. Ausgang: Selbstheilung über Erholungsstufe 4 (`safe_reboot()`), ohne
manuelles Zutun, rund vier Minuten nach dem letzten erfolgreichen Lesezyklus.

Ausdrücklich festgehalten: dies ist **kein** provozierter Ausfall. Die am selben Abend
zwischen 18:00 und 21:00 Uhr bewusst herbeigeführten USB- und Netzabrisse (siehe
`.planning/notes/2026-08-25-netzwerkarbeit-erwartete-ausfaelle.md`) sind ein separates,
späteres Ereignis und Gegenstand von Abschnitt 5, nicht von diesem Hergang.

## 2 Der Beweis-String

Der NVS-String der Entity `Letzte Erholung`, der den anschließenden Neustart überlebt hat,
lautete vollständig (*gemessen*, direkt aus dem `/events`-Mitschnitt um 14:06:45.063 Uhr):

```
#1 (0 je Ausfall, 1 je 24 h) | ausl=Stufe 2 erschoepft, kein Lesezyklus | cyc=25 rd=18 det=0 conn=1 proto=1 dev=1 age=247s heap=285660 lb=0 frisch=0
```

Dazu, unabhängig davon, die Entity `Reset Reason` mit dem Wert `Reboot request from ups_hid`
(*gemessen*, 14:06:45.100 Uhr) — ein zweiter, von `Letzte Erholung` unabhängiger Beleg dafür,
dass der Neustart aus der Komponente kam und kein Kaltstart, kein Watchdog- und kein
Panik-Reset war.

Feld für Feld:

- `#1 (0 je Ausfall, 1 je 24 h)` — die Neustartzählung mit ihren beiden Fenstern: erster
  automatischer Neustart in dieser Ausfallserie, erster in den laufenden 24 Stunden.
- `ausl=Stufe 2 erschoepft, kein Lesezyklus` — der Auslöser: `by_stage2_exhausted`
  (`ups_hid.cpp:1020`), der aggressive Stufe-4-Trigger aus Phase 1.
- `cyc=25 rd=18 det=0` — 25 Zyklen ohne erfolgreichen Lesezyklus, davon 18 fehlgeschlagene
  Lesevorgänge, keine fehlgeschlagene Protokollerkennung.
- `conn=1 proto=1 dev=1` — Transport verbunden, Protokoll erkannt, ein USB-Gerät enumeriert
  — alle drei Werte gelesen im Moment des Neustartbeschlusses (siehe Abschnitt 4).
- `age=247s` — Alter des letzten erfolgreichen Lesezyklus zu diesem Zeitpunkt.
- `heap=285660` — freier interner Heap in Byte.
- `lb=0 frisch=0` — kein Low-Battery-Zustand, `ups_data_fresh()` bereits `false` (Daten zu
  diesem Zeitpunkt schon veraltet).

Erzeugt von `build_recovery_evidence()` (`esphome-components/components/ups_hid/ups_hid.cpp:929-956`).

## 3 Was der String belegt

Zum Zeitpunkt des Neustartbeschlusses war das Gerät verbunden (`conn=1`), enumeriert
(`dev=1`) und das Protokoll erkannt (`proto=1`), während achtzehn Lesevorgänge über 247
Sekunden gescheitert waren (`rd=18`) und keine Protokollerkennung fehlgeschlagen ist
(`det=0`). *Belegt.*

Der in Phase 1 gebaute Auslöser `by_stage2_exhausted` (`ups_hid.cpp:1020`) hat nach rund
vier statt dreißig Minuten gegriffen — das ist die Einlösung von RECOV-02. *Belegt.*

Die Beweissicherung über den Neustart hat getragen: `Letzte Erholung` und `Reset Reason`
standen unmittelbar nach dem Boot zur Verfügung — das ist die Einlösung von RECOV-04.
*Belegt.*

Der Reset-Grund `Reboot request from ups_hid` unterscheidet diesen bewussten Neustart von
einem Kaltstart (der `Power-on` melden würde) — das ist die Einlösung von DIAG-04. *Belegt.*

## 4 Was der String nicht belegt

`build_recovery_evidence()` (`esphome-components/components/ups_hid/ups_hid.cpp:929-956`)
liest `conn`, `proto` und `dev` **live im Moment des Neustartbeschlusses**, also am Ende der
247-Sekunden-Fehlerserie. Der String ist damit eine Momentaufnahme, kein Verlaufsprotokoll.

**Nicht belegt:** dass die Verbindung *während* dieser 247 Sekunden durchgehend stand. Ein
zwischenzeitlicher Abriss mit anschließender Wiederkehr erzeugt exakt dieselbe Momentaufnahme
— `conn=1 proto=1 dev=1` am Ende sagt nichts darüber, was in der Mitte der Serie war. Die
Aussage „Hänger bei stehender Verbindung, kein Abriss" ist von der Evidenz **nicht**
gedeckt; eine frühere Fassung der Phasenakte (`02-CONTEXT.md`, vor Commit `9317ee5`) hat den
Befund genau so gelesen und musste korrigiert werden.

*Wie das auffiel:* Am Abend des 2026-08-25 hat der Anwender zu Prüfzwecken USB und später die
Stromversorgung gezogen. Die dabei erzwungenen Erholungsereignisse tragen eine in `cyc`,
`rd`, `det`, `conn`, `proto`, `dev` und `age` **identische** Signatur zum 14:05-Ereignis —
weil beim jeweiligen Neustart wieder alles steckte. `cyc=25 rd=18 age=247s` sind ohnehin nur
die deterministische Folge davon, dass Lesevorgänge aufhören, und tragen keine Information
über die Ursache des Ausbleibens.

Offen bleibt damit allein die **Art** des Ausfalls (durchgehender Hänger oder
zwischenzeitlicher Abriss mit Wiederkehr). Für die M1-Entscheidung ändert das nichts: Stufe 3
(Root-Port-Zyklus) ist unabhängig davon durch Messung M1 widerlegt — der USB-Root-Port ist
nicht stromlos schaltbar, VBUS bleibt konstant bei 4,8 V
(`docs/hid-robustheit/pruefung-v3-portpower.md`).

## 5 Beweisstücke und wie man sie liest

Der Rohmitschnitt liegt als `docs/hid-robustheit/ausfall-2026-08-25-mitschnitt.log.gz`
(Zeitraum 14:06–15:35 Uhr, 249.525 Zeilen entpackt, gepackt rund 1,1 MB). Er enthält den
`/events`-Strom des Geräts im selben Doppelkanal aus Entity-Zuständen und DEBUG-Log, den
`tools/ausfall-mitschnitt.sh` seither dauerhaft mitschreibt.

Auswerten mit:

```
tools/ausfall-mitschnitt.sh --auswerten <entpackte datei>
```

**Hinweis zur aktuellen Auswertung:** Der Auswertepfad wurde in Plan 02-02 nachgerüstet
(D-15.1) und ordnet Abbruchmarken heute über den mitgeschriebenen `curl`-Exitcode ein. Der
Mitschnitt dieses Ausfalls stammt jedoch von *vor* dieser Nachrüstung und trägt keine
`curl_rc=`-Angabe; die vier Abbruchmarken darin (15:16:57, 15:21:58, 15:26:59, 15:32:00 Uhr —
alle exakt 5:00 auseinander, also planmäßige `--max-time 300`-Sitzungsenden weit nach dem
14:05-Ereignis) klassifiziert `--auswerten` deshalb korrekt als
`unbekannt (Mitschnitt vor D-15.1)`, nicht als möglichen Geräteneustart. Die Ausgabe endet mit
`keine moeglichen Geraeteneustarts` — der Mitschnitt selbst enthält also keinen zweiten,
vom 14:05-Ereignis unabhängigen Neustart.

Zusätzlich stehen die Grundlinienwerte in `01-UAT.md` (Prüfpunkte 1, 3, 5, 6, 8, erhoben am
2026-08-25).

**Der Beleg im Gerät selbst ist seit dem Abend des 25.08. überschrieben.** `Letzte Erholung`
trägt immer nur das jüngste Ereignis (siehe Abschnitt 6); nach den beiden am Abend
provozierten Neustarts steht dort inzwischen `#3`. Die einzigen verbliebenen Kopien des
14:05-Befunds sind der Rohmitschnitt und die Grundlinie in `01-UAT.md`. Einzelheiten zum
Abend in `.planning/notes/2026-08-25-netzwerkarbeit-erwartete-ausfaelle.md`.

## 6 Grenzen der Aussagekraft

Die drei Beobachtbarkeitsgrenzen aus D-16 (`02-CONTEXT.md`), jede mit Codeverweis und
Belegstatus:

1. **Der NVS trägt nur das jüngste Ereignis** (*belegt*, Codeinspektion +
   Betriebshistorie). `Letzte Erholung` überschreibt sich bei jedem automatischen Neustart
   mit dem neuesten Zustand (`ups_hid.cpp:36-41` begründet das ausdrücklich: die
   Beweissicherung soll den Neustart tragen, nicht die gesamte Vorgeschichte). Bei mehreren
   Ausfällen lebt der Detailbefund der früheren allein in der HA-Historie. Genau das ist am
   Abend des 25.08. eingetreten: zwei provozierte Neustarts haben den Beleg des
   14:05-Ereignisses im Gerät überschrieben — nur der Rohmitschnitt und die
   `01-UAT.md`-Grundlinie überstehen das. **Damit ist SOAK-01 keine Formalie, sondern trägt
   SOAK-04 mit** (siehe `docs/soak-01-recorder-nachweis.md`).

2. **Der Beweis-String ist eine Momentaufnahme, kein Verlauf** (*belegt*, Codeinspektion,
   siehe Abschnitt 4). `conn`, `proto` und `dev` werden in
   `build_recovery_evidence()` (`ups_hid.cpp:929-956`) live im Moment des
   Neustartbeschlusses gelesen, also am Ende der Fehlerserie. Ein zwischenzeitlicher Abriss
   ist von einem durchgehenden Ausbleiben der Reports darin **nicht unterscheidbar**. Wer
   aus `conn=1 proto=1 dev=1` auf den Verlauf schließt, überdehnt den Befund.

3. **Die Restlaufzeit des 24-Stunden-Neustartfensters ist nirgends ablesbar** (*belegt*,
   Codeinspektion). Das Fenster misst aufsummierte Gerätelaufzeit, nicht Wanduhrzeit
   (`reboot_window_elapsed_ms()`, `ups_hid.cpp:849-875`: `seit_basis = millis() -
   reboot_window_base_ms_`; die Grenze `REBOOT_WINDOW_MS = 86400000` steht in
   `constants_ups.h:152`). `window_ms` erscheint weder als eigene Entity noch in
   `dump_config()` (`ups_hid.cpp:1629-1633`), das nur `window_count` und `total` ausgibt.
   Ist das Budget erschöpft, lässt sich am Gerät nicht feststellen, wann Stufe 4 wieder
   scharf wird. Der Zustand selbst ist über `usb_recovery_given_up` und `Letzte Erholung`
   sichtbar, der Zeitpunkt seiner Aufhebung nicht.

Ein vierter Punkt hält fest, was durch D-02 bewusst unbelegt bleibt (*belegt*, Folge einer
expliziten Entscheidung, nicht einer Messung): Ratenbegrenzung (2 je Ausfall, 3 je 24 h) und
der Zustand `usb_recovery_given_up` sind nie echt ausgelöst worden — dieser Ausfall wurde
bereits im ersten Anlauf gefangen (`#1`). Wer seine Alarmierung auf `given_up` legt (siehe
`<specifics>` in `02-CONTEXT.md`), legt sie auf einen Pfad, der nie gelaufen ist.

## 7 Einordnung in die Frist

Der Ernstfall liegt **vor Tag 0** der 14-Tage-Beobachtungsfrist (Tag 0 wird erst nach dem
letzten Flash dieser Phase ausgerufen, D-10) und zählt damit nicht zur Frist. Er belegt
Phase-1-Anforderungen (RECOV-01, RECOV-02, RECOV-04, DIAG-04), nicht SOAK-03 oder SOAK-04.

Dieser Bericht enthält keine Empfehlung zur Härtung gegen den Ausfall selbst. Die Roadmap
legt Härtung ausdrücklich hinter die Beobachtungsfrist — erst beobachten, dann härten, wo
sich zeigt, dass es nicht reicht (siehe `<deferred>` in `02-CONTEXT.md`).
