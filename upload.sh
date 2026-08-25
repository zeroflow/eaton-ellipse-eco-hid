#!/usr/bin/env bash
# OTA-Flash mit Rollback-Gegenpruefung.
#
# Warum ein eigenes Skript und nicht einfach "./build.sh run":
#
#   1. "OTA successful" ist KEIN Beleg dafuer, dass das Geraet den neuen Stand
#      faehrt. Mit CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE=y startet ein Image, das
#      vor esp_ota_mark_app_valid_cancel_rollback() abstuerzt, still auf dem ALTEN
#      Image neu -- der Upload meldet trotzdem Erfolg. Genau so sind in diesem
#      Projekt schon zwei Abstuerze unbemerkt geblieben.
#      Einziger Beleg: build_time_str des Builds == "compiled on ..." im Boot-Banner.
#      Diese Pruefung macht das Skript und setzt den Exitcode danach.
#
#   2. "run" haengt danach im Log-Tail. Dieses Skript liest das Log mit fester
#      Zeitschranke und beendet sich. Die Zeitschranke allein reichte nicht: sie
#      beendete nur den Docker-Client, nicht den Container. Der hielt stdout
#      offen, ein nachgeschaltetes tail/tee sah nie EOF -- der Aufruf blieb
#      haengen, obwohl dieses Skript fertig war. Das Abraeumen macht inzwischen
#      build.sh selbst (siehe dort, "Container benennen und beim Beenden
#      abraeumen"), geprueft von tests/build_sh_no_orphan_test.sh.
#
# Aufruf:
#   ./upload.sh                        eaton-ellipse-eco.yaml flashen und pruefen
#   ./upload.sh nut-ups-hid.yaml       andere Konfiguration
#   LOG_SECONDS=120 ./upload.sh        laenger auf das Boot-Banner warten
#
# Exitcodes:
#   0  Neuer Stand belegt auf dem Geraet
#   1  Banner gefunden, aber mit anderer Bauzeit -> stiller Rollback, ALARM
#   2  Aufruffehler (Datei fehlt o. ae.)
#   3  Bauen oder Upload fehlgeschlagen
#   4  Kein Banner im Zeitfenster -- unentschieden, von Hand nachsehen
#   5  Boot-Banner gefunden und Bauzeit korrekt, aber andere Komponenten-SHA
#   6  Flash verweigert: Komponenten-Checkout nicht eindeutig (dirty, unbekannt oder SHA-Ermittlung fehlgeschlagen)
set -uo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
yaml="${1:-eaton-ellipse-eco.yaml}"
log_seconds="${LOG_SECONDS:-90}"

case "$yaml" in
  -h|--help|help)
    awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "${BASH_SOURCE[0]}"
    exit 0
    ;;
esac

if [[ ! -f "${PROJECT_DIR}/${yaml}" ]]; then
  echo "Fehler: ${PROJECT_DIR}/${yaml} existiert nicht." >&2
  exit 2
fi

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT
compile_log="${workdir}/compile.log"
boot_log="${workdir}/boot.log"

echo "==> Konfiguration pruefen"
if ! "${PROJECT_DIR}/build.sh" config "$yaml" >"${workdir}/config.log" 2>&1; then
  echo "Konfiguration ist ungueltig:" >&2
  tail -20 "${workdir}/config.log" >&2
  exit 3
fi

echo "==> Bauen"
if ! "${PROJECT_DIR}/build.sh" compile "$yaml" >"$compile_log" 2>&1; then
  echo "Bauen fehlgeschlagen:" >&2
  tail -30 "$compile_log" >&2
  exit 3
fi

# ESPHome gibt die Bauzeit als 'build_time_str=<zeit>' aus. Sie ist der Fingerabdruck,
# an dem sich der geflashte Stand spaeter im Boot-Banner wiedererkennen laesst.
build_time="$(grep -o 'build_time_str=.*' "$compile_log" | tail -1 | cut -d= -f2- | sed 's/[[:space:]]*$//')"
if [[ -z "$build_time" ]]; then
  echo "Fehler: keine build_time_str in der Bauausgabe gefunden -- ohne sie ist der" >&2
  echo "        Rollback-Nachweis nicht moeglich. Bauausgabe: $compile_log" >&2
  exit 3
fi
echo "    Bauzeit dieses Builds: ${build_time}"

# Provenienz (D-16): schmutziger Checkout -- bauen ja, flashen nein. Ein Flash auf
# das produktive Geraet ohne eindeutigen Codestand liesse sich dem spaeteren
# 14-Tage-Nachweis nicht mehr zuordnen. "build.sh compile" bleibt davon
# unberuehrt und jederzeit erlaubt -- verweigert wird ausschliesslich der Flash.
#
# upload.sh laeuft bewusst ohne "set -e" (siehe build.sh-Kopfkommentar), darum wird
# der Exitstatus von tools/component-sha.sh hier EXPLIZIT geprueft: ein Fehlschlag
# des Werkzeugs (z. B. beschaedigtes .git, git voruebergehend nicht im PATH, ein
# unfertiger/losgeloester HEAD) darf nicht als leere, aber "passende" Komponenten-SHA
# durchgehen -- eine leere SHA wuerde den spaeteren Boot-Banner-Vergleich per
# Glob-Muster "*<leer>*" gegen JEDEN Wert matchen lassen und den Flash faelschlich
# als verifiziert melden, obwohl der tatsaechliche Codestand unbekannt ist.
sha_fehler=""
if component_sha="$("${PROJECT_DIR}/tools/component-sha.sh")"; then
  :
else
  sha_status=$?
  component_sha=""
  sha_fehler="tools/component-sha.sh ist fehlgeschlagen (Exitcode ${sha_status})."
fi
verweigerungsgrund=""
case "$component_sha" in
  *-dirty) verweigerungsgrund="Kind-Repo-Checkout esphome-components/ ist nicht sauber (${component_sha})." ;;
  unknown) verweigerungsgrund="Kind-Repo-Checkout esphome-components/ ist kein Git-Verzeichnis (unknown)." ;;
  "") verweigerungsgrund="${sha_fehler:-Komponenten-SHA konnte nicht ermittelt werden (leere Ausgabe ohne erkennbaren Fehler).}" ;;
esac
if [[ -n "$verweigerungsgrund" ]]; then
  echo "Fehler: ${verweigerungsgrund}" >&2
  echo "        Das Bauen selbst ist nicht betroffen -- 'build.sh compile' bleibt" >&2
  echo "        jederzeit erlaubt, verweigert wird nur der Flash aufs produktive Geraet." >&2
  echo "        Committen Sie ausstehende Aenderungen in esphome-components/ bzw." >&2
  echo "        stellen Sie den Checkout her und versuchen Sie es erneut." >&2
  exit 6
fi
echo "    Komponenten-SHA dieses Builds: ${component_sha}"

echo "==> OTA-Upload"
if ! "${PROJECT_DIR}/build.sh" upload "$yaml" >"${workdir}/upload.log" 2>&1; then
  echo "Upload fehlgeschlagen:" >&2
  tail -20 "${workdir}/upload.log" >&2
  exit 3
fi
grep -a 'Upload took\|OTA successful' "${workdir}/upload.log" | sed 's/^/    /'

echo "==> Boot-Banner abwarten (bis zu ${log_seconds}s) -- \"OTA successful\" allein beweist nichts"
timeout "$log_seconds" "${PROJECT_DIR}/build.sh" logs "$yaml" >"$boot_log" 2>&1

banner="$(grep -a -m1 'compiled on' "$boot_log" || true)"

# Absturzmeldungen aus dem RTC-Speicher ueberleben einen Neustart und stammen oft vom
# VORIGEN Stand. ESPHome sagt das selbst, wenn die Adressen nicht zum laufenden Bild
# passen -- diese Zeile entscheidet, ob die Meldung diesen Flash betrifft.
if grep -qa 'CRASH DETECTED ON PREVIOUS BOOT' "$boot_log"; then
  echo
  if grep -qa 'Captured by a different firmware build' "$boot_log"; then
    echo "    Hinweis: Absturzmeldung im Log, aber ausdruecklich von einem ANDEREN Build"
    echo "             ('Captured by a different firmware build'). Sie stammt aus dem"
    echo "             RTC-Speicher und betrifft diesen Flash nicht."
  else
    echo "    ACHTUNG: Absturzmeldung im Log, die zum laufenden Build passen koennte:" >&2
    grep -a -A6 'CRASH DETECTED ON PREVIOUS BOOT' "$boot_log" | sed 's/^/             /' >&2
  fi
fi

echo
if [[ -z "$banner" ]]; then
  echo "UNENTSCHIEDEN: im Zeitfenster kein Boot-Banner gesehen." >&2
  echo "               Das ist KEIN Erfolgsnachweis. Entweder war das Fenster zu kurz" >&2
  echo "               (LOG_SECONDS erhoehen) oder das Geraet kam nicht hoch." >&2
  echo "               Log: ./build.sh logs ${yaml}" >&2
  exit 4
fi

echo "    Banner: ${banner#*: }"
if [[ "$banner" == *"$build_time"* ]]; then
  # Provenienz (PROV-02): die Bauzeit allein bestaetigt nur, dass IRGENDEIN Build
  # dieses Zeitstempels laeuft -- die Komponenten-SHA bestaetigt zusaetzlich,
  # WELCHER Kind-Repo-Codestand mitgebaut wurde. Zwei unabhaengige Merkmale, damit
  # ein stiller Rollback auf beiden Wegen auffiele.
  sha_zeile="$(grep -a -m1 'Component SHA:' "$boot_log" || true)"
  if [[ -z "$sha_zeile" ]]; then
    echo >&2
    echo "UNENTSCHIEDEN: Bauzeit stimmt, aber keine 'Component SHA:'-Zeile im Zeitfenster" >&2
    echo "               gesehen. Das ist KEIN Erfolgsnachweis. Entweder war das Fenster" >&2
    echo "               zu kurz (LOG_SECONDS erhoehen) oder eaton-ellipse-eco.yaml fuehrt" >&2
    echo "               die on_boot-Aktion nicht (mehr)." >&2
    echo "               Log: ./build.sh logs ${yaml}" >&2
    exit 4
  fi

  if [[ "$sha_zeile" != *"$component_sha"* ]]; then
    echo >&2
    echo "ALARM: KOMPONENTEN-SHA WEICHT AB." >&2
    echo "       Erwartet: ${component_sha}" >&2
    echo "       Gemeldet: ${sha_zeile#*: }" >&2
    echo "       Die Bauzeit stimmt, der Codestand des Kind-Repo-Checkouts aber nicht --" >&2
    echo "       der 14-Tage-Nachweis liesse sich diesem Boot nicht eindeutig zuordnen." >&2
    exit 5
  fi

  echo
  echo "OK: Das Geraet faehrt den soeben gebauten Stand (${build_time}, ${component_sha})."
  if grep -qa 'Boot seems successful' "$boot_log"; then
    echo "    Zusaetzlich bestaetigt: 'Boot seems successful' -- der Bootzaehler ist zurueckgesetzt."
  fi
  exit 0
fi

echo >&2
echo "ALARM: STILLER ROLLBACK." >&2
echo "       Erwartet: ${build_time}" >&2
echo "       Gemeldet: ${banner#*: }" >&2
echo "       Der Upload hat Erfolg gemeldet, das Geraet laeuft aber auf dem alten Image." >&2
echo "       Das heisst: der neue Stand ist beim Start abgestuerzt. NICHT einfach noch" >&2
echo "       einmal flashen -- erst die Ursache klaeren (siehe ARBEITSSTAND.md)." >&2
exit 1
