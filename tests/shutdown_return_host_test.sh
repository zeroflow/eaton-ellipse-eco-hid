#!/usr/bin/env bash
# Host-Kompilat und Lauf der reinen Logik aus shutdown_return.h (06-02-PLAN.md,
# Aufgabe 1). Kompiliert tests/shutdown_return_host_test.cpp gegen die eine
# Header-Datei, ohne Docker und ohne Geraet -- die Datei selbst ist absichtlich
# frei von ESPHome-Abhaengigkeiten (siehe deren Kopfkommentar).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${ROOT}/esphome-components/components/ups_hid"
TEST_CPP="${ROOT}/tests/shutdown_return_host_test.cpp"

if [[ ! -f "${SRC_DIR}/shutdown_return.h" ]]; then
  echo "FAIL - ${SRC_DIR}/shutdown_return.h fehlt"
  exit 1
fi

if [[ ! -f "$TEST_CPP" ]]; then
  echo "FAIL - ${TEST_CPP} fehlt"
  exit 1
fi

if ! command -v g++ >/dev/null 2>&1; then
  echo "FAIL - g++ ist nicht installiert"
  exit 1
fi

BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT

BIN="${BUILD_DIR}/shutdown_return_host_test"

if ! g++ -std=c++17 -Wall -Wextra -Werror -I "$SRC_DIR" -o "$BIN" "$TEST_CPP"; then
  echo "FAIL - Kompilat von shutdown_return_host_test.cpp fehlgeschlagen"
  exit 1
fi

"$BIN"
exit $?
