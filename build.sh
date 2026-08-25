#!/usr/bin/env bash
# Docker-Wrapper für ESPHome. Es muss kein ESPHome lokal installiert sein.
#
#   ./build.sh config   eaton-ellipse-eco.yaml
#   ./build.sh compile  eaton-ellipse-eco.yaml
#   ./build.sh run      eaton-ellipse-eco.yaml
#   ESPHOME_VERSION=2026.7.4 ./build.sh compile nut-ups-hid.yaml
set -euo pipefail

ESPHOME_VERSION="${ESPHOME_VERSION:-2026.8.0}"
IMAGE="ghcr.io/esphome/esphome:${ESPHOME_VERSION}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CACHE_DIR="${ESPHOME_CACHE_DIR:-${PROJECT_DIR}/.esphome-cache}"

usage() {
  cat <<'USAGE'
Verwendung: ./build.sh <befehl> [yaml-datei] [weitere esphome-argumente...]

Befehle:
  config   <yaml>   Konfiguration validieren und expandiert ausgeben
  compile  <yaml>   Firmware bauen
  clean    <yaml>   Buildverzeichnis dieser Konfiguration löschen
  upload   <yaml>   Firmware per OTA flashen
  logs     <yaml>   Logs des laufenden Geräts anzeigen
  run      <yaml>   compile + upload + logs
  idedata  <yaml>   Compiler-/Include-Pfade ausgeben (für IDEs)
  version           ESPHome-Version des verwendeten Images anzeigen

Umgebungsvariablen:
  ESPHOME_VERSION    Image-Tag von ghcr.io/esphome/esphome (Default: 2026.8.0)
  ESPHOME_CACHE_DIR  PlatformIO-Cache (Default: <projekt>/.esphome-cache)
USAGE
}

cmd="${1:-}"
case "$cmd" in
  ""|-h|--help|help) usage; exit 0 ;;
  config|compile|clean|upload|logs|run|idedata|version) shift ;;
  *) echo "Unbekannter Befehl: ${cmd}" >&2; echo >&2; usage >&2; exit 2 ;;
esac

yaml=""
if [[ "$cmd" != "version" ]]; then
  yaml="${1:-}"
  if [[ -z "$yaml" ]]; then
    echo "Fehler: ${cmd} braucht eine YAML-Datei." >&2; exit 2
  fi
  if [[ ! -f "${PROJECT_DIR}/${yaml}" ]]; then
    echo "Fehler: ${PROJECT_DIR}/${yaml} existiert nicht." >&2; exit 2
  fi
  shift
fi

mkdir -p "$CACHE_DIR"

docker_args=(
  --rm
  --user "$(id -u):$(id -g)"
  -e HOME=/config
  -v "${PROJECT_DIR}:/config"
  -v "${CACHE_DIR}:/cache"
)
# OTA-Upload, Logs und run brauchen Zugriff aufs LAN inkl. mDNS-Discovery.
case "$cmd" in
  upload|logs|run) docker_args+=( --network host ) ;;
esac
# Achtung: nicht als "[[ -t 1 ]] && ..." schreiben — unter set -e beendet das
# den Skriptlauf, sobald die Ausgabe kein TTY ist (Pipe, CI, tee).
if [[ -t 1 ]]; then
  docker_args+=( -t )
fi

# Container benennen und beim Beenden abraeumen.
#
# Warum nicht "exec docker run": bekommt der Docker-Client SIGTERM -- etwa durch
# das timeout(1) in upload.sh --, stirbt der Client, waehrend der Container
# weiterlaeuft. Er hat stdout geerbt, ein nachgeschaltetes tail/tee sieht deshalb
# nie EOF und wartet endlos. Genau so sind hier mehrere "esphome logs"-Container
# haengengeblieben, einer davon ueber drei Stunden.
#
# Deshalb: fester Name, Start im Hintergrund und "wait". Nur so kann die Shell
# den Signal-Handler sofort ausfuehren -- bei einem Vordergrundkommando wuerde
# bash den Trap bis zu dessen Ende aufschieben, also genau bis zum Haenger.
container="esphome-${cmd}-$$"
docker_args+=( --name "$container" )

cleanup() {
  docker rm -f "$container" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

# Provenienz (PROV-01): die Commit-SHA des Kind-Repo-Checkouts esphome-components
# wird als ESPHome-Substitution durchgereicht -- ohne sie liesse sich der spaetere
# 14-Tage-Nachweis keinem Codestand zuordnen. Die Position ist der eigentliche
# Punkt: "-s/--substitution" ist ein globales Flag der ESPHome-CLI und muss VOR
# dem Subcommand stehen, sonst kaeme die Substitution gar nicht erst an.
sub_args=()
if [[ "$cmd" =~ ^(config|compile|upload|run)$ ]] \
   && [[ -n "$yaml" ]] \
   && grep -q 'component_sha' "${PROJECT_DIR}/${yaml}" \
   && [[ -d "${PROJECT_DIR}/esphome-components/.git" ]]; then
  # build.sh laeuft unter "set -e": ein hartes Scheitern von tools/component-sha.sh
  # (z. B. beschaedigtes .git, git voruebergehend nicht im PATH) darf hier nicht
  # den GANZEN Build abbrechen -- component-sha.sh selbst degradiert bei fehlendem
  # Checkout schon nach "unknown"/Exitcode 0; ein davon verschiedener Fehler bekommt
  # dieselbe grosszuegige Behandlung: warnen und ohne Substitution weiterbauen (die
  # YAML traegt dafuer ihren eigenen "unknown"-Default). Verweigert wird nur der
  # FLASH auf das produktive Geraet (siehe upload.sh), nicht das Bauen.
  if sha="$("${PROJECT_DIR}/tools/component-sha.sh")"; then
    sub_args=( -s component_sha "$sha" )
  else
    echo "Warnung: component_sha konnte nicht ermittelt werden, Substitution entfaellt." >&2
  fi
fi

docker run "${docker_args[@]}" "$IMAGE" ${sub_args[@]+"${sub_args[@]}"} "$cmd" ${yaml:+"$yaml"} "$@" &
docker_pid=$!

status=0
wait "$docker_pid" || status=$?
exit "$status"
