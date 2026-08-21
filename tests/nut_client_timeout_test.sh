#!/usr/bin/env bash
# Der Leerlauf-Test des NUT-Servers darf nicht unterlaufen.
#
# Hintergrund: cleanup_inactive_clients() laeuft in loop() auf dem
# ESPHome-Haupttask, last_activity setzt der NUT-Server-Task. Beide teilen sich
# clients_mutex_, aber der Server-Task haelt das Lock ueber den kompletten
# Client-Durchgang inklusive recv/send -- im Feld 6 bis 18 ms. Wartet der
# Haupttask in dieser Zeit auf das Lock, ist last_activity beim Aufwachen
# groesser als das eigene now. Als vorzeichenlose Differenz laeuft now -
# last_activity dann auf rund 4,29 Mrd. ms unter, jede frische Verbindung sieht
# aus wie 49 Tage Leerlauf und wird kommentarlos geschlossen. Der Client sieht
# davon nur ein TCP RST ohne Protokollantwort.
#
# Geprueft wird der Helfer nut_client_timed_out() aus nut_server.h direkt: er
# wird aus dem Header geschnitten und einzeln uebersetzt, damit der Test ohne
# ESPHome, ohne Toolchain fuer den ESP32 und ohne Geraet laeuft.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HDR="${ROOT}/esphome-components/components/nut_server/nut_server.h"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [[ ! -f "$HDR" ]]; then
  echo "FAIL - Header fehlt: ${HDR}"
  exit 1
fi

python3 - "$HDR" "${WORK}/helper.h" <<'PY'
import re, sys, pathlib

text = pathlib.Path(sys.argv[1]).read_text()
m = re.search(r'^inline bool nut_client_timed_out\s*\([^)]*\)\s*\{', text, re.M)
if not m:
    print("FAIL - nut_client_timed_out() nicht in nut_server.h gefunden")
    sys.exit(1)

# Funktionsrumpf ueber Klammerbilanz einsammeln.
depth, end = 0, None
for i in range(m.end() - 1, len(text)):
    if text[i] == '{':
        depth += 1
    elif text[i] == '}':
        depth -= 1
        if depth == 0:
            end = i + 1
            break
if end is None:
    print("FAIL - Rumpf von nut_client_timed_out() nicht abgeschlossen")
    sys.exit(1)

pathlib.Path(sys.argv[2]).write_text("#include <cstdint>\n" + text[m.start():end] + "\n")
PY
[[ $? -eq 0 ]] || exit 1

cat > "${WORK}/main.cpp" <<'CPP'
#include "helper.h"
#include <cstdio>

static int failures = 0;

static void check(const char *what, bool got, bool want) {
  if (got != want) {
    std::printf("FAIL - %s: erwartet %s, bekommen %s\n",
                what, want ? "true" : "false", got ? "true" : "false");
    ++failures;
  } else {
    std::printf("ok   - %s\n", what);
  }
}

int main() {
  const uint32_t timeout = 60000;

  // Der Fall aus dem Paketmitschnitt: der Haupttask hat now vor dem Lock
  // gelesen, der Server-Task hat last_activity waehrend der Wartezeit
  // fortgeschrieben. Die Verbindung ist keine Millisekunde alt.
  check("last_activity 18 ms vor now -> kein Timeout",
        nut_client_timed_out(1000000u, 1000018u, timeout), false);
  check("last_activity 1 ms vor now -> kein Timeout",
        nut_client_timed_out(1000000u, 1000001u, timeout), false);

  // Regulaerer Betrieb.
  check("gerade erst aktiv -> kein Timeout",
        nut_client_timed_out(1000000u, 1000000u, timeout), false);
  check("59 s Leerlauf -> kein Timeout",
        nut_client_timed_out(1059000u, 1000000u, timeout), false);
  check("61 s Leerlauf -> Timeout",
        nut_client_timed_out(1061000u, 1000000u, timeout), true);

  // millis() laeuft nach rund 49,7 Tagen ueber. Ueber den Ueberlauf hinweg
  // muss weiter die tatsaechliche Differenz zaehlen.
  check("61 s Leerlauf ueber den millis()-Ueberlauf -> Timeout",
        nut_client_timed_out(1000u, 0xFFFFFFFFu - 60999u, timeout), true);
  check("1 s Leerlauf ueber den millis()-Ueberlauf -> kein Timeout",
        nut_client_timed_out(1000u, 0xFFFFFFFFu - 999u, timeout), false);

  if (failures == 0) {
    std::printf("\nLeerlauf-Test des NUT-Servers unterlaeuft nicht.\n");
  } else {
    std::printf("\n%d Fall/Faelle falsch entschieden.\n", failures);
  }
  return failures > 0;
}
CPP

if ! g++ -std=c++17 -Wall -Wextra -Werror -I "$WORK" -o "${WORK}/t" "${WORK}/main.cpp" 2>"${WORK}/cc.log"; then
  echo "FAIL - Helfer laesst sich nicht uebersetzen"
  cat "${WORK}/cc.log"
  exit 1
fi

"${WORK}/t"
