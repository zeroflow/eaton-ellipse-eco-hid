---
date: "2026-08-25 15:45"
promoted: false
---

Betriebsnotiz: Am 2026-08-25 zwischen 18:00 und 21:00 wird/wurde am Netzwerk gearbeitet. Ausfaelle des Geraets eaton-ellipse-eco in diesem Zeitfenster sind erwartet und NICHT als USB- oder USV-Fehler zu werten. Wichtig fuer die spaetere Auswertung der HA-Historie. Das Geraet haengt an PoE -- eine Unterbrechung am Switch ist ein Kaltstart, kein safe_reboot(); unterscheidbar an der Entity "Reset Reason" (Power-on statt "Reboot request from ups_hid"). Das Zeitfenster liegt vor Tag 0 der 14-Tage-Frist und beruehrt SOAK-03/04 daher nicht.

Nachtrag (vom Anwender, 15:50): In diesem Fenster wurde ausserdem der USB-Stecker
abgezogen und "weiterer Schabernack" getrieben. Die Ausfaelle in 18:00-21:00 sind damit
nicht nur netzbedingt, sondern zum Teil bewusst provozierte USB-Abrisse. Folgen fuer die
Auswertung:

- Erholungsereignisse in diesem Fenster sind mutwillig herbeigefuehrt und belegen weder
  einen Serienfehler noch die Zuverlaessigkeit im Normalbetrieb.
- Der NVS-String "Letzte Erholung" traegt immer nur das JUENGSTE Ereignis. Jedes Ereignis
  aus diesem Fenster ueberschreibt den Beleg des echten Ausfalls von 14:05. Der ist
  gesichert: docs/hid-robustheit/ausfall-2026-08-25-mitschnitt.log.gz sowie die
  Grundlinienwerte in 01-UAT.md.
- Die Laufzeitzaehler (Erholungsfehler Stufe 1/2/4, USB Recovery Reboots/Cycles,
  Letzter Erholungsgrund, Reset Reason) geben ab diesem Fenster nicht mehr den Stand des
  14:05-Ereignisses wieder.
- Es lief kein Mitschnitt (vom Anwender abgelehnt). Was in diesem Fenster passiert ist,
  ist daher nur ueber die HA-Historie und den NVS-Reststand rekonstruierbar, nicht ueber
  den DEBUG-Logstrom.

