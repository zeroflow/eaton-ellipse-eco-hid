#!/usr/bin/env bash
# Vorflug fuer Phase 6 (shutdown.return): buendelt alle geraetefreien Gates der Phase
# plus den Compile in einem Lauf, unmittelbar vor dem Flash (Plan 06-05 fuehrt dieses
# Skript direkt vor dem Rollout aus). Bricht nicht beim ersten Fehlschlag ab -- jeder
# Schritt laeuft, jeder Fehlschlag wird gezaehlt, damit ein einziger Durchlauf das
# vollstaendige Bild liefert statt eines abgeschnittenen.
#
# tests/recovery_entkopplung_test.sh und tests/diagnose_entities_test.sh sind bewusst
# NICHT enthalten: beide tragen je einen Vorbefund, der schon VOR Phase 6 rot war
# (UPS_HID_ENABLE_PORT_POWER_CYCLE seit Plan 260829-d71 auf 1, recovery_errors_stage3
# trotz "Stufe 3 nicht gebaut"-Testkommentar) -- siehe
# 06-UNTERSUCHUNGSBERICHT.md § Luecken, Abschnitt "Vorbefunde der Testsuite". Diese
# Phase aendert daran nichts, ein rotes Vorflug-Ergebnis wegen eines Alt-Befunds waere
# irrefuehrend.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

failures=0

schritt() {
  local name="$1"
  shift
  if "$@" >/tmp/vorflug-schritt.log 2>&1; then
    echo "ok   - ${name}"
  else
    echo "FAIL - ${name}"
    tail -20 /tmp/vorflug-schritt.log
    failures=$((failures + 1))
  fi
}

# Compile-Ausgabe muss zusaetzlich "Successfully compiled program." enthalten -- ein
# Exitcode 0 allein belegt bei ESPHome/PlatformIO nicht zuverlaessig einen echten Erfolg.
schritt_compile() {
  local out
  if out="$("${ROOT}/build.sh" compile eaton-ellipse-eco.yaml 2>&1)" \
      && [[ "$out" == *"Successfully compiled program."* ]]; then
    echo "ok   - ./build.sh compile eaton-ellipse-eco.yaml"
  else
    echo "FAIL - ./build.sh compile eaton-ellipse-eco.yaml"
    echo "$out" | tail -40
    failures=$((failures + 1))
  fi
}

# Letzte Vorbedingung von upload.sh (Exitcode 6): das Kind-Repo darf keine
# uncommitteten Aenderungen tragen, sonst laesst sich der geflashte Stand keinem
# Commit eindeutig zuordnen (Provenienzkette, PROV-01..03).
schritt_kind_repo_sauber() {
  if [[ -d "${ROOT}/esphome-components" ]] && git -C "${ROOT}/esphome-components" status --porcelain | grep -q .; then
    echo "FAIL - git -C esphome-components status --porcelain ist nicht leer"
    git -C "${ROOT}/esphome-components" status --porcelain
    failures=$((failures + 1))
  else
    echo "ok   - git -C esphome-components status --porcelain ist leer"
  fi
}

schritt "tests/shutdown_return_deskriptor_test.sh" "${ROOT}/tests/shutdown_return_deskriptor_test.sh"
schritt "tests/shutdown_return_host_test.sh" "${ROOT}/tests/shutdown_return_host_test.sh"
schritt "tests/hid_antwort_host_test.sh" "${ROOT}/tests/hid_antwort_host_test.sh"
schritt "tests/hid_antwort_verdrahtung_test.sh" "${ROOT}/tests/hid_antwort_verdrahtung_test.sh"
schritt "tests/shutdown_return_test.sh" "${ROOT}/tests/shutdown_return_test.sh"
schritt "tests/nut_fsd_test.sh" "${ROOT}/tests/nut_fsd_test.sh"
schritt "tests/hid_coverage_test.sh" "${ROOT}/tests/hid_coverage_test.sh"
schritt "tests/static_init_no_logging_test.sh" "${ROOT}/tests/static_init_no_logging_test.sh"
schritt "tests/nut_read_commands_unauthenticated_test.sh" "${ROOT}/tests/nut_read_commands_unauthenticated_test.sh"
schritt "tests/nut_split_args_test.sh" "${ROOT}/tests/nut_split_args_test.sh"
schritt "tests/validate_configs.sh" "${ROOT}/tests/validate_configs.sh"
schritt_compile
schritt_kind_repo_sauber

rm -f /tmp/vorflug-schritt.log

echo
if (( failures == 0 )); then
  echo "VORFLUG OK"
  exit 0
else
  echo "${failures} Fehlschlag/Fehlschlaege im Vorflug."
  exit 1
fi
