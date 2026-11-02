// Host-Test fuer die geraetefreie Logik aus shutdown_return.h (06-02-PLAN.md,
// Aufgabe 1). Deutscher Kopfkommentar wie in den uebrigen Tests dieses
// Projekts. Keine ESPHome-Abhaengigkeiten -- kompiliert mit
// g++ -std=c++17 gegen components/ups_hid als Include-Pfad, laeuft ohne
// Geraet und ohne Docker.
#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>

#include "shutdown_return.h"

using esphome::ups_hid::ShutdownReturnAusloeser;
using esphome::ups_hid::ShutdownReturnBeobachtung;
using esphome::ups_hid::ShutdownReturnFlanke;
using esphome::ups_hid::ShutdownReturnWerte;
using esphome::ups_hid::ShutdownReturnZeugen;
using esphome::ups_hid::shutdown_return_widerspruch;
using esphome::ups_hid::shutdown_return_ausloeser_marke;
using esphome::ups_hid::shutdown_return_berechne;
using esphome::ups_hid::shutdown_return_r8_warnung;
namespace vorgaben = esphome::ups_hid::shutdown_return_vorgaben;

namespace {
int fehler = 0;

void pruefe(const char *name, bool bedingung) {
  if (bedingung) {
    std::printf("ok   - %s\n", name);
  } else {
    std::printf("FAIL - %s\n", name);
    fehler++;
  }
}

// Baut eine ShutdownReturnBeobachtung fuer ShutdownReturnFlanke::bewerte()
// (06-03-PLAN.md Aufgabe 1, H1-H9).
ShutdownReturnBeobachtung beob(bool frisch, bool countdown_bekannt, bool auf_batterie, bool low_battery,
                                int32_t countdown_shutdown_s) {
  ShutdownReturnBeobachtung b{};
  b.frisch = frisch;
  b.countdown_bekannt = countdown_bekannt;
  b.auf_batterie = auf_batterie;
  b.low_battery = low_battery;
  b.countdown_shutdown_s = countdown_shutdown_s;
  return b;
}

// Wie beob(), mit ausdruecklicher Plausibilitaet (Regel 3, Fehlausloesung 2026-10-21).
ShutdownReturnBeobachtung beob_p(bool auf_batterie, bool low_battery, int32_t countdown_shutdown_s, bool plausibel) {
  ShutdownReturnBeobachtung b = beob(true, true, auf_batterie, low_battery, countdown_shutdown_s);
  b.plausibel = plausibel;
  return b;
}

// Zeugen fuer shutdown_return_widerspruch(). Rohbits des Statusreports plus Ladung,
// Abschaltgrenze und Last desselben Zyklus.
ShutdownReturnZeugen zeugen(bool ac_present, bool charging, bool below_limit, bool overload, float ladung,
                            float grenze, float last) {
  ShutdownReturnZeugen z{};
  z.status_bits_gelesen = true;
  z.ac_present = ac_present;
  z.charging = charging;
  z.below_remaining_capacity_limit = below_limit;
  z.overload = overload;
  z.ladung_prozent = ladung;
  z.ladegrenze_prozent = grenze;
  z.last_prozent = last;
  return z;
}
}  // namespace

int main() {
  pruefe("marke(KEINER) == \"keiner\"",
         std::strcmp(shutdown_return_ausloeser_marke(ShutdownReturnAusloeser::KEINER), "keiner") == 0);
  pruefe("marke(AUTO) == \"auto\"",
         std::strcmp(shutdown_return_ausloeser_marke(ShutdownReturnAusloeser::AUTO), "auto") == 0);
  pruefe("marke(BOOT) == \"boot\"",
         std::strcmp(shutdown_return_ausloeser_marke(ShutdownReturnAusloeser::BOOT), "boot") == 0);
  pruefe("marke(MANUELL) == \"manuell\"",
         std::strcmp(shutdown_return_ausloeser_marke(ShutdownReturnAusloeser::MANUELL), "manuell") == 0);
  pruefe("marke(ABBRUCH) == \"abbruch\"",
         std::strcmp(shutdown_return_ausloeser_marke(ShutdownReturnAusloeser::ABBRUCH), "abbruch") == 0);

  const std::string variante(vorgaben::VARIANTE);

  {
    ShutdownReturnWerte w = shutdown_return_berechne(60, vorgaben::START_DELAY_SEC);
    pruefe("berechne(60, START_DELAY_SEC): ablehnung == nullptr", w.ablehnung == nullptr);
    pruefe("berechne(60, START_DELAY_SEC): wert_0x09 == 60", w.wert_0x09 == 60);
    if (variante == "wortlaut") {
      pruefe("berechne(60, START_DELAY_SEC): wert_0x0a == 30 (wortlaut)", w.wert_0x0a == 30);
    } else {
      pruefe("berechne(60, START_DELAY_SEC): wert_0x0a == 90 (pause/nut)", w.wert_0x0a == 90);
    }
  }

  {
    ShutdownReturnWerte w = shutdown_return_berechne(-5, 30);
    pruefe("berechne(-5, 30): ablehnung != nullptr", w.ablehnung != nullptr);
  }

  {
    ShutdownReturnWerte w = shutdown_return_berechne(60, -5);
    pruefe("berechne(60, -5): ablehnung != nullptr", w.ablehnung != nullptr);
  }

  if (variante == "pause") {
    ShutdownReturnWerte w = shutdown_return_berechne(600, 10);
    pruefe("pause: berechne(600, 10): ablehnung != nullptr (Summe ueber 600)", w.ablehnung != nullptr);
  } else if (variante == "nut") {
    ShutdownReturnWerte w = shutdown_return_berechne(60, 60);
    pruefe("nut: berechne(60, 60): ablehnung != nullptr (Start nicht groesser als Shutdown)",
           w.ablehnung != nullptr);
  } else if (variante == "wortlaut") {
    ShutdownReturnWerte w = shutdown_return_berechne(60, 30);
    pruefe("wortlaut: berechne(60, 30): ablehnung == nullptr", w.ablehnung == nullptr);
    pruefe("wortlaut: berechne(60, 30): warnung != nullptr", w.warnung != nullptr);
  } else {
    pruefe("VARIANTE ist eine der drei bekannten Varianten (pause/nut/wortlaut)", false);
  }

  // ---- ShutdownReturnFlanke::bewerte() (06-03-PLAN.md Aufgabe 1, H1-H9) ----
  // Je Fall eine eigene Instanz -- die Flanke ist eine Zustandsmaschine, kein
  // zustandsloser Rechner.

  {
    // H1: frisch=false mit Bedingung wahr -> KEINER und kein Zustandswechsel;
    // danach frisch, Bedingung falsch -> KEINER; danach frisch, Bedingung
    // wahr mit 0x09=-1 -> erst KEINER (1/2, Entprellung), dann AUTO (die zweite
    // Beobachtung setzt die Referenz FALSCH, die vierte bestaetigt die Flanke).
    ShutdownReturnFlanke f;
    auto a1 = f.bewerte(beob(false, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H1: frisch=false mit Bedingung wahr -> KEINER", a1 == ShutdownReturnAusloeser::KEINER);
    pruefe("H1: frisch=false -> kein Zustandswechsel (ausstehend() bleibt false)", !f.ausstehend());
    auto a2 = f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    pruefe("H1: danach frisch, Bedingung falsch -> KEINER", a2 == ShutdownReturnAusloeser::KEINER);
    auto a3 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H1: danach frisch, Bedingung wahr, 0x09=-1 -> KEINER (1/2, Entprellung)",
           a3 == ShutdownReturnAusloeser::KEINER);
    auto a4 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H1: zweite wahre Beobachtung in Folge -> AUTO", a4 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // H2: nach AUTO und melde_ergebnis(true) liefern drei weitere frische
    // Beobachtungen mit Bedingung wahr jeweils KEINER (R3).
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    auto ausloeser = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H2: steigende Flanke -> AUTO (Vorbereitung)", ausloeser == ShutdownReturnAusloeser::AUTO);
    f.melde_ergebnis(true);
    bool alle_keiner = true;
    for (int i = 0; i < 3; i++) {
      auto a = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
      if (a != ShutdownReturnAusloeser::KEINER) {
        alle_keiner = false;
      }
    }
    pruefe("H2: nach AUTO+melde_ergebnis(true) liefern drei weitere Beobachtungen mit Bedingung wahr "
           "jeweils KEINER (R3)",
           alle_keiner);
  }

  {
    // H3: auf_batterie=false, low_battery=true in beliebiger Folge -> immer
    // KEINER (R2, T5).
    ShutdownReturnFlanke f;
    const bool folge[] = {true, false, true, true, false};
    bool immer_keiner = true;
    for (bool lb : folge) {
      auto a = f.bewerte(beob(true, true, false, lb, vorgaben::KEIN_COUNTDOWN));
      if (a != ShutdownReturnAusloeser::KEINER) {
        immer_keiner = false;
      }
    }
    pruefe("H3: auf_batterie=false, low_battery in beliebiger Folge -> immer KEINER (R2, T5)", immer_keiner);
  }

  {
    // H4: steigende Flanke mit countdown_shutdown_s=45 -> KEINER (D-05).
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    auto a = f.bewerte(beob(true, true, true, true, 45));
    pruefe("H4: steigende Flanke mit countdown_shutdown_s=45 -> KEINER (D-05)", a == ShutdownReturnAusloeser::KEINER);
  }

  {
    // H5: erste gueltige Beobachtungen nach dem Start mit Bedingung wahr und
    // 0x09=-1 -> erst KEINER (1/2), dann BOOT (Vorgabe trigger_on_boot=true).
    ShutdownReturnFlanke f;
    auto a1 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H5: erste gueltige Beobachtung wahr, 0x09=-1 -> KEINER (1/2, Entprellung)",
           a1 == ShutdownReturnAusloeser::KEINER);
    auto a = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H5: zweite gueltige Beobachtung wahr, 0x09=-1 -> BOOT (trigger_on_boot=true)",
           a == ShutdownReturnAusloeser::BOOT);
  }

  {
    // H6: erste gueltige Beobachtung mit Bedingung wahr und countdown 50 ->
    // KEINER; weitere Beobachtungen mit laufendem Countdown -> KEINER (T4).
    ShutdownReturnFlanke f;
    auto a1 = f.bewerte(beob(true, true, true, true, 50));
    pruefe("H6: erste gueltige Beobachtung wahr, Countdown 50 -> KEINER", a1 == ShutdownReturnAusloeser::KEINER);
    auto a2 = f.bewerte(beob(true, true, true, true, 40));
    auto a3 = f.bewerte(beob(true, true, true, true, 10));
    pruefe("H6: weitere Beobachtungen mit laufendem Countdown -> KEINER (T4)",
           a2 == ShutdownReturnAusloeser::KEINER && a3 == ShutdownReturnAusloeser::KEINER);
  }

  {
    // H7: nach AUTO+melde(true): falsch mit countdown 30 -> KEINER (nicht neu
    // scharf); wahr mit countdown 20 -> KEINER; wahr mit -1 -> KEINER; falsch
    // mit -1 -> KEINER (jetzt scharf); wahr mit -1 -> AUTO (D-08).
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    f.melde_ergebnis(true);

    auto a1 = f.bewerte(beob(true, true, false, false, 30));
    pruefe("H7: falsch mit countdown 30 -> KEINER (nicht neu scharf)", a1 == ShutdownReturnAusloeser::KEINER);

    auto a2 = f.bewerte(beob(true, true, true, true, 20));
    pruefe("H7: wahr mit countdown 20 -> KEINER", a2 == ShutdownReturnAusloeser::KEINER);

    auto a3 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H7: wahr mit -1 -> KEINER", a3 == ShutdownReturnAusloeser::KEINER);

    auto a4 = f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    pruefe("H7: falsch mit -1 -> KEINER (jetzt scharf)", a4 == ShutdownReturnAusloeser::KEINER);

    auto a5 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H7: wahr mit -1 -> KEINER (1/2, Entprellung)", a5 == ShutdownReturnAusloeser::KEINER);
    auto a6 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H7: noch einmal wahr mit -1 -> AUTO (D-08)", a6 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // H8: countdown_bekannt=false -> KEINER ohne Zustandswechsel; eine vorher
    // gesehene falsche Bedingung bleibt die Referenz fuer die Flanke.
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    auto a_unbekannt = f.bewerte(beob(true, false, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H8: countdown_bekannt=false -> KEINER ohne Zustandswechsel",
           a_unbekannt == ShutdownReturnAusloeser::KEINER);
    auto a_erste = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H8: die unbekannte Beobachtung zaehlt nicht als Bestaetigung -> KEINER (1/2)",
           a_erste == ShutdownReturnAusloeser::KEINER);
    auto a_flanke = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H8: eine vorher gesehene falsche Bedingung bleibt Referenz fuer die Flanke -> AUTO",
           a_flanke == ShutdownReturnAusloeser::AUTO);
  }

  {
    // H9: nach AUTO ohne melde_ergebnis() liefert bewerte() KEINER
    // (ausstehend).
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    auto a = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H9: steigende Flanke -> AUTO (Vorbereitung)", a == ShutdownReturnAusloeser::AUTO);
    auto a2 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H9: nach AUTO ohne melde_ergebnis() liefert bewerte() KEINER (ausstehend)",
           a2 == ShutdownReturnAusloeser::KEINER);
  }

  {
    // H10: set_trigger_on_boot(false); erste gueltige Beobachtung wahr mit
    // -1 -> KEINER; weitere wahr mit -1 -> KEINER; falsch mit -1 -> KEINER;
    // wahr mit -1 -> KEINER (1/2), noch einmal wahr -> AUTO (R4-Wortlaut abschaltbar).
    ShutdownReturnFlanke f;
    f.set_trigger_on_boot(false);
    auto a1 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H10: trigger_on_boot=false, erste gueltige Beobachtung wahr mit -1 -> KEINER",
           a1 == ShutdownReturnAusloeser::KEINER);
    auto a2 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H10: weitere Beobachtung wahr mit -1 -> KEINER", a2 == ShutdownReturnAusloeser::KEINER);
    auto a3 = f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    pruefe("H10: falsch mit -1 -> KEINER", a3 == ShutdownReturnAusloeser::KEINER);
    auto a4 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H10: wahr mit -1 -> KEINER (1/2, Entprellung)", a4 == ShutdownReturnAusloeser::KEINER);
    auto a5 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H10: noch einmal wahr mit -1 -> AUTO (R4-Wortlaut abschaltbar)", a5 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // H11: AUTO, melde_ergebnis(false), naechste frische Beobachtung wahr
    // mit -1 -> AUTO (versuche 2); melde(false) -> AUTO (versuche 3);
    // melde(false) -> naechste wahr mit -1 -> KEINER (P-06, aufgegeben);
    // falsch mit -1 und danach wahr mit -1 -> AUTO (neues Ereignis).
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    auto a1 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H11: steigende Flanke -> AUTO (Vorbereitung)", a1 == ShutdownReturnAusloeser::AUTO);
    f.melde_ergebnis(false);

    auto a2 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H11: nach melde_ergebnis(false) -> AUTO (versuche 2)",
           a2 == ShutdownReturnAusloeser::AUTO && f.versuche() == 2);
    f.melde_ergebnis(false);

    auto a3 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H11: nach zweitem melde_ergebnis(false) -> AUTO (versuche 3)",
           a3 == ShutdownReturnAusloeser::AUTO && f.versuche() == 3);
    f.melde_ergebnis(false);

    auto a4 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H11: nach drittem melde_ergebnis(false) -> KEINER (P-06, aufgegeben)",
           a4 == ShutdownReturnAusloeser::KEINER);

    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    auto a5 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H11: falsch mit -1 und danach zweimal wahr mit -1 -> AUTO (neues Ereignis)",
           a5 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // H12: BOOT, melde_ergebnis(false), naechste wahr mit -1 -> BOOT
    // (Wiederholung behaelt den Ausloeser).
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    auto a1 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H12: zwei gueltige Beobachtungen wahr mit -1 -> BOOT", a1 == ShutdownReturnAusloeser::BOOT);
    f.melde_ergebnis(false);
    auto a2 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H12: naechste wahr mit -1 -> BOOT (Wiederholung behaelt den Ausloeser)",
           a2 == ShutdownReturnAusloeser::BOOT);
  }

  {
    // H13: shutdown_return_r8_warnung(60, 0.5f) == true; (60, 1.0f) == true;
    // (60, 45.0f) == false; (60, NAN) == false.
    pruefe("H13: shutdown_return_r8_warnung(60, 0.5f) == true", shutdown_return_r8_warnung(60, 0.5f) == true);
    pruefe("H13: shutdown_return_r8_warnung(60, 1.0f) == true", shutdown_return_r8_warnung(60, 1.0f) == true);
    pruefe("H13: shutdown_return_r8_warnung(60, 45.0f) == false", shutdown_return_r8_warnung(60, 45.0f) == false);
    pruefe("H13: shutdown_return_r8_warnung(60, NAN) == false",
           shutdown_return_r8_warnung(60, std::nanf("")) == false);
  }

  // ---- Entprellung (Regel 3a, Fehlausloesung 2026-10-21) ----

  {
    // E1: F, T -> KEINER mit wahr_in_folge()==1; T -> AUTO. BESTAETIGUNGEN ist 2.
    ShutdownReturnFlanke f;
    pruefe("E1: BESTAETIGUNGEN == 2", vorgaben::BESTAETIGUNGEN == 2);
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    auto a1 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("E1: erste wahre Beobachtung -> KEINER, wahr_in_folge()==1",
           a1 == ShutdownReturnAusloeser::KEINER && f.wahr_in_folge() == 1);
    auto a2 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("E1: zweite wahre Beobachtung in Folge -> AUTO", a2 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // E2: abwechselnd F, T ueber zehn Zyklen -> nie ein Ausloeser (jedes F setzt zurueck).
    ShutdownReturnFlanke f;
    bool nie = true;
    for (int i = 0; i < 10; i++) {
      if (f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN)) != ShutdownReturnAusloeser::KEINER ||
          f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN)) != ShutdownReturnAusloeser::KEINER) {
        nie = false;
      }
    }
    pruefe("E2: F, T im Wechsel ueber zehn Zyklen -> nie ein Ausloeser", nie);
  }

  {
    // E3: Boot mit einzelnem wahren Rahmen: T, F -> nie BOOT; danach T, T -> AUTO (nicht BOOT).
    ShutdownReturnFlanke f;
    auto a1 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    auto a2 = f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    pruefe("E3: Boot, einzelner wahrer Rahmen, dann falsch -> kein BOOT",
           a1 == ShutdownReturnAusloeser::KEINER && a2 == ShutdownReturnAusloeser::KEINER);
    f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    auto a4 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("E3: danach zweimal wahr -> AUTO, nicht BOOT", a4 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // E4: eine veraltete Beobachtung zwischen zwei wahren setzt die Zaehlung nicht zurueck
    // und zaehlt nicht mit: F, T, T(frisch=false), T -> AUTO erst beim letzten.
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    auto a1 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    auto a2 = f.bewerte(beob(false, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("E4: veraltete Beobachtung dazwischen zaehlt nicht mit (wahr_in_folge()==1)",
           a1 == ShutdownReturnAusloeser::KEINER && a2 == ShutdownReturnAusloeser::KEINER && f.wahr_in_folge() == 1);
    auto a3 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("E4: naechste frische wahre Beobachtung -> AUTO", a3 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // C1: Abbruch heisst Abbruch. F, T mit laufendem Countdown (z. B. manuell gesetzt),
    // danach Countdown abgebrochen (0x09=-1) bei weiter wahrer Bedingung -> nie AUTO, bis
    // die Bedingung einmal frisch falsch war. Gleiches Verhalten wie vor der Entprellung.
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    auto a1 = f.bewerte(beob(true, true, true, true, 55));
    auto a2 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    auto a3 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("C1: wahr mit laufendem Countdown, danach abgebrochen -> kein AUTO",
           a1 == ShutdownReturnAusloeser::KEINER && a2 == ShutdownReturnAusloeser::KEINER &&
               a3 == ShutdownReturnAusloeser::KEINER);
  }

  {
    // C2: dasselbe direkt nach dem Boot: erste Beobachtung wahr mit laufendem Countdown,
    // dann abgebrochen -> nie BOOT (D-05, H6).
    ShutdownReturnFlanke f;
    auto a1 = f.bewerte(beob(true, true, true, true, 40));
    auto a2 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    auto a3 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("C2: Boot mit laufendem Countdown, danach abgebrochen -> kein BOOT",
           a1 == ShutdownReturnAusloeser::KEINER && a2 == ShutdownReturnAusloeser::KEINER &&
               a3 == ShutdownReturnAusloeser::KEINER && !f.scharf());
  }

  // ---- Plausibilitaet: shutdown_return_widerspruch() ----

  {
    // P1: der Rahmen vom 2026-10-21 (raw 0xE6: ACPresent=0, BelowLimit=1, Charging=1,
    // NeedReplacement=1; Overload/ShutdownImminent gesetzt) gegen Ladung 100 %, Grenze 20 %,
    // Last 8 % -> Widerspruch.
    pruefe("P1: Rahmen 0xE6 mit 100 %/20 %/8 % -> Widerspruch",
           shutdown_return_widerspruch(zeugen(false, true, true, true, 100.0f, 20.0f, 8.0f)) != nullptr);
    // Jeder Zeuge einzeln.
    pruefe("P1a: nur Charging ohne ACPresent -> Widerspruch",
           shutdown_return_widerspruch(zeugen(false, true, false, false, 50.0f, 20.0f, 8.0f)) != nullptr);
    pruefe("P1b: nur BelowLimit bei 100 % gegen 20 % -> Widerspruch",
           shutdown_return_widerspruch(zeugen(false, false, true, false, 100.0f, 20.0f, 8.0f)) != nullptr);
    pruefe("P1c: nur Overload bei 8 % Last -> Widerspruch",
           shutdown_return_widerspruch(zeugen(false, false, false, true, 15.0f, 20.0f, 8.0f)) != nullptr);
  }

  {
    // P2: echte Ausloesungen am Geraet (docs/shutdown-return-geraetetests.md, T3) sind
    // plausibel: Lauf 2 85 %/85 %, Lauf 1 90 %/90 %, Charging=0, kein Overload.
    pruefe("P2: T3 Lauf 2 (85 %/85 %, Last 8 %) -> plausibel",
           shutdown_return_widerspruch(zeugen(false, false, true, false, 85.0f, 85.0f, 8.0f)) == nullptr);
    pruefe("P2: T3 Lauf 1 (90 %/90 %, Last 8 %) -> plausibel",
           shutdown_return_widerspruch(zeugen(false, false, true, false, 90.0f, 90.0f, 8.0f)) == nullptr);
    pruefe("P2: echter Tiefstand (18 %/20 %) -> plausibel",
           shutdown_return_widerspruch(zeugen(false, false, true, false, 18.0f, 20.0f, 8.0f)) == nullptr);
  }

  {
    // P3: Grenzen des LB-Spielraums (5 Prozentpunkte): 25 gegen 20 plausibel, 26 nicht.
    pruefe("P3: BelowLimit bei 25 % gegen 20 % (Grenze + 5) -> plausibel",
           shutdown_return_widerspruch(zeugen(false, false, true, false, 25.0f, 20.0f, 8.0f)) == nullptr);
    pruefe("P3: BelowLimit bei 26 % gegen 20 % (Grenze + 6) -> Widerspruch",
           shutdown_return_widerspruch(zeugen(false, false, true, false, 26.0f, 20.0f, 8.0f)) != nullptr);
  }

  {
    // P4: Grenzen der Overload-Pruefung (50 % Last): 49 Widerspruch, 50 plausibel.
    pruefe("P4: Overload bei 49 % Last -> Widerspruch",
           shutdown_return_widerspruch(zeugen(false, false, false, true, 15.0f, 20.0f, 49.0f)) != nullptr);
    pruefe("P4: Overload bei 50 % Last -> plausibel",
           shutdown_return_widerspruch(zeugen(false, false, false, true, 15.0f, 20.0f, 50.0f)) == nullptr);
  }

  {
    // P5: unbekannte Messwerte (NAN) heben die Pruefung auf, die sie braucht -- nicht die
    // anderen. Ohne gelesene Rohbits (andere Protokolle) gibt es keinen Widerspruch.
    pruefe("P5: BelowLimit, Ladung NAN -> plausibel",
           shutdown_return_widerspruch(zeugen(false, false, true, false, NAN, 20.0f, 8.0f)) == nullptr);
    pruefe("P5: BelowLimit, Grenze NAN -> plausibel",
           shutdown_return_widerspruch(zeugen(false, false, true, false, 100.0f, NAN, 8.0f)) == nullptr);
    pruefe("P5: Overload, Last NAN -> plausibel",
           shutdown_return_widerspruch(zeugen(false, false, false, true, 15.0f, 20.0f, NAN)) == nullptr);
    pruefe("P5: Charging ohne ACPresent greift auch ohne Messwerte",
           shutdown_return_widerspruch(zeugen(false, true, false, false, NAN, NAN, NAN)) != nullptr);
    ShutdownReturnZeugen ohne_bits = zeugen(false, true, true, true, 100.0f, 20.0f, 8.0f);
    ohne_bits.status_bits_gelesen = false;
    pruefe("P5: Rohbits nicht gelesen (anderes Protokoll) -> kein Widerspruch",
           shutdown_return_widerspruch(ohne_bits) == nullptr);
  }

  {
    // P6: Netzbetrieb mit Laden ist kein Widerspruch (Charging mit ACPresent).
    pruefe("P6: ACPresent und Charging -> plausibel",
           shutdown_return_widerspruch(zeugen(true, true, false, false, 80.0f, 20.0f, 8.0f)) == nullptr);
  }

  // ---- Plausibilitaet in der Zustandsmaschine (Regel 3) ----

  {
    // PF1: F, dann beliebig viele unplausible wahre Beobachtungen -> nie ein Ausloeser.
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    bool nie = true;
    for (int i = 0; i < 5; i++) {
      if (f.bewerte(beob_p(true, true, vorgaben::KEIN_COUNTDOWN, false)) != ShutdownReturnAusloeser::KEINER) {
        nie = false;
      }
    }
    pruefe("PF1: fuenfmal unplausibel wahr -> nie ein Ausloeser, wahr_in_folge()==0", nie && f.wahr_in_folge() == 0);
  }

  {
    // PF2: eine unplausible Beobachtung zwischen zwei plausiblen wahren zaehlt nicht und
    // setzt nicht zurueck: F, T, T(unplausibel), T -> AUTO beim letzten.
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    auto a1 = f.bewerte(beob_p(true, true, vorgaben::KEIN_COUNTDOWN, true));
    auto a2 = f.bewerte(beob_p(true, true, vorgaben::KEIN_COUNTDOWN, false));
    auto a3 = f.bewerte(beob_p(true, true, vorgaben::KEIN_COUNTDOWN, true));
    pruefe("PF2: F, T, T(unplausibel), T -> KEINER, KEINER, AUTO",
           a1 == ShutdownReturnAusloeser::KEINER && a2 == ShutdownReturnAusloeser::KEINER &&
               a3 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // PF3: Plausibilitaet ist nur ein Veto gegen WAHR -- eine falsche Bedingung schaltet
    // auch mit plausibel=false neu scharf (Regel 6).
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    f.melde_ergebnis(true);
    pruefe("PF3: nach AUTO+melde(true) nicht scharf", !f.scharf());
    f.bewerte(beob_p(false, false, vorgaben::KEIN_COUNTDOWN, false));
    pruefe("PF3: falsche Bedingung mit plausibel=false schaltet trotzdem neu scharf", f.scharf());
  }

  {
    // V2: Vorfall 2026-10-21 mit allen drei Schichten der Automatik: der fremde Rahmen
    // ist laut Zeugen unplausibel; selbst zweimal hintereinander loest er nicht aus.
    const char *w = shutdown_return_widerspruch(zeugen(false, true, true, true, 100.0f, 20.0f, 8.0f));
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    auto a1 = f.bewerte(beob_p(true, true, vorgaben::KEIN_COUNTDOWN, w == nullptr));
    auto a2 = f.bewerte(beob_p(true, true, vorgaben::KEIN_COUNTDOWN, w == nullptr));
    pruefe("V2: Rahmen 0xE6 zweimal in Folge -> unplausibel, kein Ausloeser",
           w != nullptr && a1 == ShutdownReturnAusloeser::KEINER && a2 == ShutdownReturnAusloeser::KEINER);
  }

  {
    // V3: T3 Lauf 2 (echte Ausloesung) bleibt erhalten: OB ohne LB, dann LB bei 85 %/85 %
    // zweimal plausibel -> AUTO nach der Bestaetigung.
    const char *w = shutdown_return_widerspruch(zeugen(false, false, true, false, 85.0f, 85.0f, 8.0f));
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    f.bewerte(beob_p(true, false, vorgaben::KEIN_COUNTDOWN, true));
    auto a1 = f.bewerte(beob_p(true, true, vorgaben::KEIN_COUNTDOWN, w == nullptr));
    auto a2 = f.bewerte(beob_p(true, true, vorgaben::KEIN_COUNTDOWN, w == nullptr));
    pruefe("V3: T3 Lauf 2 -> KEINER (1/2), dann AUTO",
           w == nullptr && a1 == ShutdownReturnAusloeser::KEINER && a2 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // V1: Fehlausloesung 2026-10-21 23:13:05 (.planning/debug/shutdown-return-fehlausloesung.md).
    // 23:12:45 frisch, Bedingung falsch, 0x09=-1 (Referenz FALSCH). 23:13:05 ein einzelner
    // fremder 0x01-Rahmen (raw 0xE6): auf Batterie + LB, 0x09=-1. 23:13:14 wieder normal.
    // Eine Einzelbeobachtung darf keinen Power-Cycle ausloesen.
    ShutdownReturnFlanke f;
    auto a1 = f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    auto a2 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    auto a3 = f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    pruefe("V1: Vorfall 2026-10-21 (F, einzelner fremder Rahmen T, F) -> nie ein Ausloeser",
           a1 == ShutdownReturnAusloeser::KEINER && a2 == ShutdownReturnAusloeser::KEINER &&
               a3 == ShutdownReturnAusloeser::KEINER);
  }

  std::printf("\n");
  if (fehler) {
    std::printf("%d Verstoss/Verstoesse gefunden.\n", fehler);
    return 1;
  }
  std::printf("Alle Pruefungen bestanden.\n");
  return 0;
}
