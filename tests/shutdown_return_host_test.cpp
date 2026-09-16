// Host-Test fuer die geraetefreie Logik aus shutdown_return.h (06-02-PLAN.md,
// Aufgabe 1). Deutscher Kopfkommentar wie in den uebrigen Tests dieses
// Projekts. Keine ESPHome-Abhaengigkeiten -- kompiliert mit
// g++ -std=c++17 gegen components/ups_hid als Include-Pfad, laeuft ohne
// Geraet und ohne Docker.
#include <cstdio>
#include <cstring>
#include <string>

#include "shutdown_return.h"

using esphome::ups_hid::ShutdownReturnAusloeser;
using esphome::ups_hid::ShutdownReturnWerte;
using esphome::ups_hid::shutdown_return_ausloeser_marke;
using esphome::ups_hid::shutdown_return_berechne;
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

  std::printf("\n");
  if (fehler) {
    std::printf("%d Verstoss/Verstoesse gefunden.\n", fehler);
    return 1;
  }
  std::printf("Alle Pruefungen bestanden.\n");
  return 0;
}
