// Host-Test fuer ConfigData::uebernimm_countdown() aus data_config.h (CR-01,
// 06-REVIEW.md). Reisst das Loop-Zeitbudget einen Lesezyklus ab, bevor 0x09/0x0A an
// der Reihe sind, gilt der zuletzt gelesene Countdown weiter -- begrenzt, und fuer
// Schreibentscheidungen als "nicht frisch gelesen" erkennbar. Ohne Geraet und Docker.
#include <cmath>
#include <cstdio>

#include "data_config.h"

using esphome::ups_hid::ConfigData;

namespace {
int fehler = 0;

void pruefe(const char *name, bool bedingung) {
  std::printf("%s - %s\n", bedingung ? "ok  " : "FAIL", name);
  if (!bedingung) {
    fehler++;
  }
}

ConfigData gelesen(int16_t shutdown_s, int16_t start_s) {
  ConfigData c;
  c.delay_shutdown = shutdown_s;
  c.delay_shutdown_valid = true;
  c.delay_start = start_s;
  c.delay_start_valid = true;
  return c;
}
}  // namespace

int main() {
  {
    ConfigData neu;
    neu.uebernimm_countdown(gelesen(90, 120));
    pruefe("U1: beide Reports uebersprungen -- laufender Countdown gilt weiter",
           neu.delay_shutdown_valid && neu.delay_shutdown == 90 && neu.delay_start_valid && neu.delay_start == 120);
    pruefe("U2: uebernommener Wert gilt nicht als frisch gelesen", !neu.delay_shutdown_frisch_gelesen());
  }
  {
    ConfigData neu = gelesen(-1, -1);
    neu.uebernimm_countdown(gelesen(90, 120));
    pruefe("U3: frisch gelesene -1 beendet den Countdown sofort",
           neu.delay_shutdown_valid && neu.delay_shutdown == -1 && neu.delay_start == -1);
    pruefe("U4: gelesener Wert gilt als frisch gelesen", neu.delay_shutdown_frisch_gelesen());
  }
  {
    ConfigData neu;
    neu.delay_shutdown = 80;
    neu.delay_shutdown_valid = true;
    neu.uebernimm_countdown(gelesen(90, 120));
    pruefe("U5: nur 0x0A uebersprungen -- 0x09 neu, 0x0A uebernommen",
           neu.delay_shutdown == 80 && neu.delay_shutdown_frisch_gelesen() && neu.delay_start_valid &&
               neu.delay_start == 120);
  }
  {
    // APC/CyberPower setzen die Werte ohne Gueltigkeitsmarke: nichts ueberschreiben.
    ConfigData alt;
    alt.delay_shutdown = 20;
    ConfigData neu;
    neu.delay_shutdown = 60;
    neu.uebernimm_countdown(alt);
    pruefe("U6: Protokoll ohne Marken -- gelesener Wert bleibt stehen",
           neu.delay_shutdown == 60 && !neu.delay_shutdown_valid);
  }
  {
    ConfigData stand = gelesen(90, 120);
    for (int i = 0; i < ConfigData::COUNTDOWN_UEBERNAHME_MAX; i++) {
      ConfigData neu;
      neu.uebernimm_countdown(stand);
      stand = neu;
    }
    pruefe("U7: bis zur Grenze uebernommen", stand.delay_shutdown_valid && stand.delay_start_valid);
    ConfigData neu;
    neu.uebernimm_countdown(stand);
    pruefe("U8: danach unbekannt -- FSD bleibt nicht ewig haengen",
           !neu.delay_shutdown_valid && !neu.delay_start_valid && neu.delay_shutdown == -1);
  }

  if (fehler) {
    std::printf("\n%d Verstoss/Verstoesse gefunden.\n", fehler);
    return 1;
  }
  std::printf("\nAlle Pruefungen bestanden.\n");
  return 0;
}
