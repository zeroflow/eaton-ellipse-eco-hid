#!/usr/bin/env bash
# Ermittelt die Commit-SHA des Checkouts esphome-components als zwoelf Hexziffern.
#
# Eigenes Werkzeug statt die Logik in build.sh und upload.sh zu duplizieren:
# beide brauchen dieselbe Antwort ueber denselben Codestand, und zwei Kopien
# derselben Logik waeren zwei Antworten, die im Zweifel auseinanderlaufen.
#
# Verwendung:
#   tools/component-sha.sh [pfad-zum-checkout]
#
# Ohne Parameter gilt <projektverzeichnis>/esphome-components, wobei das
# Projektverzeichnis wie in build.sh aus BASH_SOURCE abgeleitet wird (eine
# Ebene ueber tools/).
#
# Verhalten:
#   - Liegt am Zielpfad kein Git-Verzeichnis, schreibt das Werkzeug "unknown"
#     nach stdout und endet mit 0 -- ein frischer Klon ohne Kind-Repo darf den
#     Build nicht hart brechen.
#   - Sonst schreibt es "git rev-parse --short=12 HEAD"; ist der Arbeitsstand
#     nicht sauber (git status --porcelain nicht leer), haengt es "-dirty" an.
#   - Ein explizit angegebener Pfad, der nicht existiert, ist ein Aufruffehler:
#     Exitcode 2, Meldung nach stderr.
#   - Schlaegt "git status --porcelain" am Zielpfad fehl (z. B. Sperrdatei,
#     wettlaufender git-Vorgang), endet das Werkzeug mit Exitcode 3 und einer
#     Meldung nach stderr, statt den Arbeitsstand faelschlich als sauber zu
#     melden.
#
# Die Ausgabe ist immer genau eine Zeile ohne Leerzeichen.
set -euo pipefail

usage() {
  cat <<'USAGE'
Verwendung: tools/component-sha.sh [pfad-zum-checkout]

Ermittelt die Commit-SHA des Checkouts esphome-components als zwoelf
Hexziffern (mit "-dirty"-Suffix bei unsauberem Arbeitsstand). Ohne
Git-Checkout am Zielpfad: Ausgabe "unknown", Exitcode 0. Ein angegebener
Pfad, der nicht existiert, ist ein Aufruffehler (Exitcode 2).
USAGE
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
esac

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ $# -gt 0 ]]; then
  repo="$1"
  if [[ ! -e "$repo" ]]; then
    echo "Fehler: ${repo} existiert nicht." >&2
    exit 2
  fi
else
  repo="${PROJECT_DIR}/esphome-components"
fi

if [[ ! -d "${repo}/.git" ]]; then
  echo "unknown"
  exit 0
fi

sha="$(git -C "$repo" rev-parse --short=12 HEAD)"

# Eine "if [[ ... $(cmd) ... ]]"-Bedingung loest "-e" nicht aus, wenn cmd fehlschlaegt
# (Standardverhalten von bash, kein Tippfehler). Ein fehlgeschlagenes "git status"
# darf deshalb NICHT als "nichts zu melden" (leere Ausgabe) durchgehen -- sonst
# wuerde ein tatsaechlich schmutziger Checkout als sauber gemeldet. Status und
# Ausgabe werden darum getrennt erfasst.
if ! status_out="$(git -C "$repo" status --porcelain)"; then
  echo "Fehler: git status in ${repo} fehlgeschlagen." >&2
  exit 3
fi
if [[ -n "$status_out" ]]; then
  sha="${sha}-dirty"
fi
echo "$sha"
