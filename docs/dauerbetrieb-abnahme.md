# Dauerbetriebsnachweis: Abnahme durch Anwenderentscheidung

Stand 2026-09-16, Quick 260916-ov0.

## Entscheidung

Der Anwender hat am 2026-09-16 wörtlich entschieden: „wir entfernen den long-time test. es ist nun seit ca. 2 wochen im einsatz und hat sich nun immer erholt. markieren wir den test als durchgeführt."

Damit sind geschlossen: **SOAK-01**, **SOAK-03**, **SOAK-04**, **SOAK-05**. Phase 2 (Plan
02-06, Aufgabe 2 — Tag 0 ausrufen) ist gegenstandslos; `docs/dauerbetrieb-tag0.md` wird nicht
angelegt. Phase 5 ist ohne formale 14-Tage-Frist und ohne eigene Pläne geschlossen. **PR-07**
(v2) hat damit seine Vorbedingung SOAK-03 per Abnahme erfüllt — nicht durch einen
HA-Historien-Nachweis.

## Grundlage

Auf dem produktiven Gerät läuft seit dem Flash vom **2026-08-29** die Komponenten-SHA
`0e26297af7ab` (Bauzeit `2026-08-29 09:39:09 +0000`, `upload.sh` Exitcode 0). Das
Rollout-Protokoll liegt in Commit `8bc54c0`; der OTA-Neustart steht im Dauermitschnitt als
`### abgerissen 2026-08-29T11:42:03 curl_rc=56`.

Der Beobachtungszeitraum reicht von diesem Neustart bis zum 2026-09-16 — rund 18 Tage
(~2,5 Wochen) Produktivbetrieb.

In diesem Zeitraum ist genau eine Ausfallakte entstanden:
`docs/hid-robustheit/ausfall-2026-09-02-bericht.md`. Der Aussetzer dauerte 3 Minuten 39
Sekunden (19:19:20 bis 19:22:59), wurde von Erholungsstufe 3 beendet — ihr erster Feldlauf
überhaupt, und wirksam —, verlief ohne Neustart und ließ das Neustart-Budget unberührt. Das ist
*gemessen*.

Dazu kommt die Anwenderaussage: das Gerät „hat sich nun immer erholt" — es gab in diesem
Zeitraum keinen manuellen Neustart und kein Umstecken (*Anwenderaussage*).

Der SOAK-01-Konfigurationsbeleg liegt vor: `purge_keep_days=31`, gesetzt 2026-08-26. Details in
`docs/soak-01-recorder-nachweis.md`.

Die frühere Ausfallakte `docs/hid-robustheit/ausfall-2026-08-29-bericht.md` (65-Minuten-Blockade
in der Nacht zum 2026-08-29, endete über Stufe 4) liegt **vor** dem Flash vom 2026-08-29 auf dem
Vorgängerstand und zählt nicht zur Grundlage dieser Abnahme.

## Grenzen

1. Es gibt keinen HA-Recorder-Nachweis. Die Wirkungshälfte von SOAK-01 wurde **nie gemessen**,
   die für ca. 2026-08-30 vorgesehene Nachprüfung hat nicht stattgefunden. Das Annahmekriterium
   im SOAK-01-Dokument bleibt „nicht erfüllt"; die Anforderung ist per Abnahme geschlossen,
   nicht per Beleg.
2. Es wurde keine lückenlose 14-Tage-Historie ausgewertet — weder der HA-Recorder noch der
   Dauermitschnitt wurden systematisch über den ganzen Zeitraum durchgesehen. Ob außer dem
   2026-09-02 weitere Aussetzer auftraten, ist nicht ausgewertet. Dass es keinen manuellen
   Neustart und kein Umstecken gab, beruht auf der Anwenderaussage, nicht auf einer Auswertung.
3. SOAK-04 im Wortlaut (Grund, Stufe, Dauer in der HA-Historie) ist für den 2026-09-02 nur über
   den Dauermitschnitt rekonstruiert. In Home Assistant blieb die DIAG-02-Marke auf „none", und
   die Stufenzähler zählen Anläufe, nicht Fehler. Weitere Aussetzer wurden nicht systematisch
   gesucht.
4. Tag 0 wurde nie ausgerufen. Die Zuordnung zum Codestand stützt sich auf den Flash vom
   2026-08-29. Der Arbeitsstand von `esphome-components` ist seither weitergelaufen (`4ea3889`,
   laut Akten nicht geflasht), und die laufende SHA wurde für diese Abnahme nicht erneut am
   Gerät gegengeprüft.
5. Die Grenze aus ROADMAP Phase 5 Kriterium 4 gilt sinngemäß: Belegt ist „die Leiter hat den
   einen dokumentierten Aussetzer ohne Zutun beendet", nicht „die Leiter greift in jedem Fall".
6. Der **A1/A2**-Blocker bleibt von dieser Abnahme unberührt offen (Panik-Pfade der Stufe 3
   scharf, `abort()` außerhalb des `RebootBudget`). Ebenso offen bleiben die Laufzeitbelege V3
   und V4 aus Quick 260829-d71.
7. Wer PR-07 stellt, beruft sich auf diese Grundlage, nicht auf eine 14-Tage-Auswertung aus der
   HA-Historie.

Keine Zugangsdaten, Hostnamen oder IPs, keine HA-Konfigurationsauszüge außer dem Wert
`purge_keep_days` sind in diesem Dokument enthalten.
