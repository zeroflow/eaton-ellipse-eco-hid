#!/usr/bin/env bash
# Assertions für build.sh. Läuft ohne echten ESPHome-Build (nur "version" startet Docker).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${ROOT}/build.sh"
failures=0

assert_exit() {  # $1=erwarteter Code  $2=Beschreibung  Rest=Kommando
  local expected="$1" desc="$2"; shift 2
  "$@" >/dev/null 2>&1
  local actual=$?
  if [[ "$actual" == "$expected" ]]; then
    echo "ok   - ${desc}"
  else
    echo "FAIL - ${desc} (erwartet Exit ${expected}, war ${actual})"
    failures=$((failures + 1))
  fi
}

assert_contains() {  # $1=Suchtext  $2=Beschreibung  Rest=Kommando
  local needle="$1" desc="$2"; shift 2
  local out
  out="$("$@" 2>&1)"
  if [[ "$out" == *"$needle"* ]]; then
    echo "ok   - ${desc}"
  else
    echo "FAIL - ${desc} (Ausgabe enthielt '${needle}' nicht)"
    echo "       Ausgabe: ${out}"
    failures=$((failures + 1))
  fi
}

assert_exit 0 "build.sh ist ausführbar"                   test -x "$BUILD"
assert_exit 0 "--help liefert Exit 0"                    "$BUILD" --help
assert_exit 2 "unbekannter Befehl liefert Exit 2"        "$BUILD" bogus-command
assert_exit 2 "fehlende YAML liefert Exit 2"             "$BUILD" compile
assert_exit 2 "nicht existierende YAML liefert Exit 2"   "$BUILD" compile gibtsnicht.yaml
assert_contains "config"  "Hilfe nennt den Befehl 'config'"  "$BUILD" --help
assert_contains "2026.8.0" "version nutzt die Default-Version" "$BUILD" version
assert_contains "2026.7.4" "ESPHOME_VERSION wird durchgereicht" \
  env ESPHOME_VERSION=2026.7.4 "$BUILD" version

echo
if (( failures == 0 )); then
  echo "Alle Tests bestanden."
else
  echo "${failures} Test(s) fehlgeschlagen."
fi
exit $(( failures > 0 ))
