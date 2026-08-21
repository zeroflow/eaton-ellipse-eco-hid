#!/usr/bin/env bash
# Validiert alle Projekt-YAMLs. Schnell (kein Compile).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIGS=( nut-ups-hid.yaml eaton-ellipse-eco.yaml )
failures=0

for cfg in "${CONFIGS[@]}"; do
  if [[ ! -f "${ROOT}/${cfg}" ]]; then
    echo "FAIL - ${cfg} fehlt"
    failures=$((failures + 1))
    continue
  fi
  if out="$("${ROOT}/build.sh" config "$cfg" 2>&1)" && [[ "$out" == *"Configuration is valid!"* ]]; then
    echo "ok   - ${cfg} validiert"
  else
    echo "FAIL - ${cfg} validiert nicht"
    echo "$out" | tail -20
    failures=$((failures + 1))
  fi
done

echo
(( failures == 0 )) && echo "Alle Konfigurationen gültig." || echo "${failures} Konfiguration(en) ungültig."
exit $(( failures > 0 ))
