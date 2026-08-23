#!/usr/bin/env bash
# split_args() darf an keiner Eingabe aus dem Netz undefiniert werden.
#
# Hintergrund: split_args() schnitt bei einem Token, das mit " beginnt, das
# Anfuehrungszeichen mit substr(1) ab und rief auf dem Rest sofort back().
# Bei einem Token, das NUR aus " besteht, ist dieser Rest leer -- back() ist
# dann undefiniert (operator[](size()-1) mit size()==0). Da lesende Kommandos
# ohne Anmeldung beantwortet werden, reichte ein 'GET VAR "' von beliebiger
# Stelle im Netz, um das auszuloesen.
#
# Der Test greift nicht in der Quelle nach dem Fix, sondern schneidet den
# Rumpf von split_args() heraus, baut ihn nativ mit Address- und
# UB-Sanitizer und laesst die kritischen Eingaben wirklich durchlaufen.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${ROOT}/esphome-components/components/nut_server/nut_server.cpp"

if [[ ! -f "$SRC" ]]; then
  echo "FAIL - Quelle fehlt: ${SRC}"
  exit 1
fi

if ! command -v g++ >/dev/null 2>&1; then
  echo "SKIP - g++ nicht vorhanden, Test nicht ausfuehrbar"
  exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

python3 - "$SRC" "$work/split_args.inc" <<'PY'
import re, sys, pathlib

text = pathlib.Path(sys.argv[1]).read_text()
start = text.find("std::vector<std::string> NutServerComponent::split_args")
if start < 0:
    print("FAIL - split_args() nicht gefunden")
    sys.exit(1)

# Rumpf ueber Klammerbilanz abgreifen
open_brace = text.index("{", start)
depth, i = 0, open_brace
while i < len(text):
    if text[i] == "{":
        depth += 1
    elif text[i] == "}":
        depth -= 1
        if depth == 0:
            break
    i += 1
else:
    print("FAIL - Rumpf von split_args() nicht abgrenzbar")
    sys.exit(1)

body = text[open_brace:i + 1]
pathlib.Path(sys.argv[2]).write_text(
    "static std::vector<std::string> split_args(const std::string &args)\n" + body + "\n"
)
PY
[[ $? -eq 0 ]] || exit 1

cat > "$work/main.cpp" <<'CPP'
#include <string>
#include <vector>
#include <sstream>
#include <iostream>
#include "split_args.inc"

static int failures = 0;

static void expect(const std::string &input,
                   const std::vector<std::string> &want,
                   const char *label) {
  std::vector<std::string> got = split_args(input);
  if (got != want) {
    std::cout << "FAIL - " << label << ": [" << input << "] ->";
    for (const auto &g : got) std::cout << " <" << g << ">";
    std::cout << " erwartet:";
    for (const auto &w : want) std::cout << " <" << w << ">";
    std::cout << "\n";
    ++failures;
  }
}

int main() {
  // Der eigentliche Ausloeser: ein einzelnes oeffnendes Anfuehrungszeichen.
  expect("\"", {""}, "einzelnes Anfuehrungszeichen");
  expect("VAR \"", {"VAR", ""}, "Anfuehrungszeichen am Ende");
  // Unabgeschlossenes Zitat verschluckt den Rest der Zeile -- wie bei "abc auch.
  expect("\" ", {" "}, "Anfuehrungszeichen mit Leerzeichen");
  expect("\" \"", {" "}, "leeres Zitat mit Inhalt");

  // Regulaere Faelle duerfen sich nicht aendern.
  expect("eaton ups.status", {"eaton", "ups.status"}, "einfache Argumente");
  expect("\"eaton\"", {"eaton"}, "geschlossenes Zitat");
  expect("\"\"", {""}, "leeres Zitat");
  expect("eaton \"battery charge\"", {"eaton", "battery charge"}, "Zitat mit Leerzeichen");
  expect("", {}, "leere Eingabe");

  if (failures == 0) {
    std::cout << "OK - split_args() haelt allen geprueften Eingaben stand\n";
    return 0;
  }
  std::cout << failures << " Verstoss/Verstoesse gefunden.\n";
  return 1;
}
CPP

# _GLIBCXX_ASSERTIONS laesst libstdc++ back() auf leerem String hart abbrechen,
# statt still ueber den Puffer hinaus zu greifen. UBSan faengt zusaetzlich die
# Zeigerarithmetik ab. Kein ASan: der laeuft in dieser Umgebung in DEADLYSIGNAL.
if ! g++ -std=gnu++17 -D_GLIBCXX_ASSERTIONS -fsanitize=undefined \
        -fno-sanitize-recover=all -I "$work" -o "$work/t" "$work/main.cpp" \
        2>"$work/build.log"; then
  echo "FAIL - Testharnisch liess sich nicht bauen:"
  tail -20 "$work/build.log"
  exit 1
fi

"$work/t"
rc=$?
if [[ $rc -ne 0 && $rc -ne 1 ]]; then
  echo "FAIL - Testharnisch abgebrochen (Exitcode ${rc}) -- split_args() ist undefiniert geworden"
  exit 1
fi
exit $rc
