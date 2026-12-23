#!/usr/bin/env bash
# CR-01 (06-REVIEW.md): Host-Test von ConfigData::uebernimm_countdown() plus Pruefung,
# dass sie im Geraetecode auf dem Pfad liegt. Ohne Docker und ohne Geraet.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${ROOT}/esphome-components/components/ups_hid"
BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT
rc=0

if g++ -std=c++17 -Wall -Wextra -Werror -I "$SRC_DIR" -o "${BUILD_DIR}/t" \
     "${ROOT}/tests/countdown_uebernahme_host_test.cpp"; then
  "${BUILD_DIR}/t" || rc=1
else
  echo "FAIL - Kompilat von countdown_uebernahme_host_test.cpp fehlgeschlagen"
  rc=1
fi

python3 - "${SRC_DIR}/ups_hid.cpp" <<'PY' || rc=1
import re
import sys

text = re.sub(r'//[^\n]*', '', open(sys.argv[1], encoding='utf-8').read())
failures = 0


def body(name):
    m = re.search(r'^\w+ UpsHidComponent::' + name + r'\([^)]*\)[^{;]*\{(.*?)^\}', text, re.S | re.M)
    return m.group(1) if m else ''


def pruefe(msg, bedingung):
    global failures
    print(('ok   - ' if bedingung else 'FAIL - ') + msg)
    failures += not bedingung


b = body('read_ups_data')
pruefe('V1: read_ups_data() uebernimmt den Countdown unter der Sperre, vor dem Kopieren',
       re.search(r'lock_guard.*fresh_data\.config\.uebernimm_countdown\(ups_data_\.config\);\s*ups_data_ = fresh_data;',
                 b, re.S) is not None)
for name in ('shutdown_return', 'evaluate_shutdown_return_trigger_'):
    pruefe(f'V2: {name}() entscheidet nur auf einem in diesem Zyklus gelesenen 0x09',
           'ups_data_.config.delay_shutdown_frisch_gelesen()' in body(name))
b = body('shutdown_return_readback_')
pruefe('V3: shutdown_return_readback_() setzt das Alter beider Werte zurueck',
       'delay_shutdown_uebernahmen = 0' in b and 'delay_start_uebernahmen = 0' in b)
sys.exit(1 if failures else 0)
PY
exit $rc
