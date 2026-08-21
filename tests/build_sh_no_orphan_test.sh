#!/usr/bin/env bash
# build.sh darf keinen verwaisten Container zuruecklassen.
#
# Hintergrund: build.sh startete den Container per "exec docker run". Bekam der
# Docker-Client SIGTERM -- etwa durch das timeout(1) in upload.sh --, starb der
# Client, der Container lief weiter. Er hatte stdout geerbt, ein nachgeschaltetes
# tail/tee sah deshalb nie EOF und wartete endlos, obwohl das aufrufende Skript
# laengst fertig war. Genau so sind hier mehrere "esphome logs"-Container
# zurueckgeblieben, einer davon ueber drei Stunden.
#
# Der Test ersetzt docker(1) durch eine Attrappe, die den entscheidenden Zug des
# echten Containers nachbildet: SIGTERM ignorieren und stdout offen halten.
# Geprueft wird, ob die Pipeline nach dem timeout endet und ob der Container
# abgeraeumt ist.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="${ROOT}/build.sh"
WORK="$(mktemp -d)"
trap 'pkill -9 -f "$WORK/marker" 2>/dev/null; rm -rf "$WORK"' EXIT
failures=0

mkdir -p "${WORK}/bin" "${WORK}/state"

cat > "${WORK}/bin/docker" <<'STUB'
#!/usr/bin/env bash
# Attrappe fuer docker(1). Kein echter Container, nur sein Verhalten.
STATE="${STUB_STATE}"
case "${1:-}" in
  run)
    name=""
    while [[ $# -gt 0 ]]; do
      if [[ "$1" == "--name" ]]; then name="${2:-}"; shift; fi
      shift
    done
    trap '' TERM INT          # wie der echte Container: SIGTERM laeuft ins Leere
    sleep 20 &                # haelt stdout offen, solange niemand aufraeumt
    child=$!
    [[ -n "$name" ]] && printf '%s %s\n' "$$" "$child" > "${STATE}/${name}"
    wait "$child"
    ;;
  rm)
    shift
    while [[ "${1:-}" == -* ]]; do shift; done
    for n in "$@"; do
      if [[ -f "${STATE}/${n}" ]]; then
        # shellcheck disable=SC2046
        kill -9 $(cat "${STATE}/${n}") 2>/dev/null
        rm -f "${STATE}/${n}"
      fi
    done
    ;;
  *) exit 0 ;;
esac
STUB
chmod +x "${WORK}/bin/docker"

echo "==> build.sh logs unter timeout, Ausgabe in eine Pipe"
start=$SECONDS
PATH="${WORK}/bin:${PATH}" STUB_STATE="${WORK}/state" \
  timeout 3 "$BUILD" logs eaton-ellipse-eco.yaml 2>/dev/null | cat >/dev/null
elapsed=$(( SECONDS - start ))

if (( elapsed < 10 )); then
  echo "ok   - Pipeline endet nach dem timeout (${elapsed}s)"
else
  echo "FAIL - Pipeline haengt nach dem timeout (${elapsed}s) -- der Container haelt stdout"
  failures=$((failures + 1))
fi

leftover=$(find "${WORK}/state" -type f 2>/dev/null | wc -l)
if (( leftover == 0 )); then
  echo "ok   - kein Container zurueckgeblieben"
else
  echo "FAIL - ${leftover} verwaiste(r) Container:"
  find "${WORK}/state" -type f -printf '       %f\n' 2>/dev/null
  failures=$((failures + 1))
fi

echo
if (( failures == 0 )); then
  echo "build.sh raeumt seinen Container ab."
else
  echo "${failures} Test(s) fehlgeschlagen."
fi
exit $(( failures > 0 ))
