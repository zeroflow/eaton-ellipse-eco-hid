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
    // wahr mit 0x09=-1 -> AUTO (die zweite Beobachtung setzt die Referenz
    // FALSCH, die dritte ist die steigende Flanke daraus).
    ShutdownReturnFlanke f;
    auto a1 = f.bewerte(beob(false, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H1: frisch=false mit Bedingung wahr -> KEINER", a1 == ShutdownReturnAusloeser::KEINER);
    pruefe("H1: frisch=false -> kein Zustandswechsel (ausstehend() bleibt false)", !f.ausstehend());
    auto a2 = f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    pruefe("H1: danach frisch, Bedingung falsch -> KEINER", a2 == ShutdownReturnAusloeser::KEINER);
    auto a3 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H1: danach frisch, Bedingung wahr, 0x09=-1 -> AUTO", a3 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // H2: nach AUTO und melde_ergebnis(true) liefern drei weitere frische
    // Beobachtungen mit Bedingung wahr jeweils KEINER (R3).
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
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
    // H5: erste gueltige Beobachtung nach dem Start mit Bedingung wahr und
    // 0x09=-1 -> BOOT (Vorgabe trigger_on_boot=true).
    ShutdownReturnFlanke f;
    auto a = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H5: erste gueltige Beobachtung wahr, 0x09=-1 -> BOOT (trigger_on_boot=true)",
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
    pruefe("H7: wahr mit -1 -> AUTO (D-08)", a5 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // H8: countdown_bekannt=false -> KEINER ohne Zustandswechsel; eine vorher
    // gesehene falsche Bedingung bleibt die Referenz fuer die Flanke.
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    auto a_unbekannt = f.bewerte(beob(true, false, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H8: countdown_bekannt=false -> KEINER ohne Zustandswechsel",
           a_unbekannt == ShutdownReturnAusloeser::KEINER);
    auto a_flanke = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H8: eine vorher gesehene falsche Bedingung bleibt Referenz fuer die Flanke -> AUTO",
           a_flanke == ShutdownReturnAusloeser::AUTO);
  }

  {
    // H9: nach AUTO ohne melde_ergebnis() liefert bewerte() KEINER
    // (ausstehend).
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
    auto a = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H9: steigende Flanke -> AUTO (Vorbereitung)", a == ShutdownReturnAusloeser::AUTO);
    auto a2 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H9: nach AUTO ohne melde_ergebnis() liefert bewerte() KEINER (ausstehend)",
           a2 == ShutdownReturnAusloeser::KEINER);
  }

  {
    // H10: set_trigger_on_boot(false); erste gueltige Beobachtung wahr mit
    // -1 -> KEINER; weitere wahr mit -1 -> KEINER; falsch mit -1 -> KEINER;
    // wahr mit -1 -> AUTO (R4-Wortlaut abschaltbar).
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
    pruefe("H10: wahr mit -1 -> AUTO (R4-Wortlaut abschaltbar)", a4 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // H11: AUTO, melde_ergebnis(false), naechste frische Beobachtung wahr
    // mit -1 -> AUTO (versuche 2); melde(false) -> AUTO (versuche 3);
    // melde(false) -> naechste wahr mit -1 -> KEINER (P-06, aufgegeben);
    // falsch mit -1 und danach wahr mit -1 -> AUTO (neues Ereignis).
    ShutdownReturnFlanke f;
    f.bewerte(beob(true, true, false, false, vorgaben::KEIN_COUNTDOWN));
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
    auto a5 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H11: falsch mit -1 und danach wahr mit -1 -> AUTO (neues Ereignis)",
           a5 == ShutdownReturnAusloeser::AUTO);
  }

  {
    // H12: BOOT, melde_ergebnis(false), naechste wahr mit -1 -> BOOT
    // (Wiederholung behaelt den Ausloeser).
    ShutdownReturnFlanke f;
    auto a1 = f.bewerte(beob(true, true, true, true, vorgaben::KEIN_COUNTDOWN));
    pruefe("H12: erste gueltige Beobachtung wahr mit -1 -> BOOT", a1 == ShutdownReturnAusloeser::BOOT);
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

  std::printf("\n");
  if (fehler) {
    std::printf("%d Verstoss/Verstoesse gefunden.\n", fehler);
    return 1;
  }
  std::printf("Alle Pruefungen bestanden.\n");
  return 0;
}
