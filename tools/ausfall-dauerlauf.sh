#!/usr/bin/env bash
# Dauerlauf-Waechter fuer tools/ausfall-mitschnitt.sh (D-14, D-15.3).
#
# Installiert eine systemd-User-Unit, die den Dauermitschnitt ohne angemeldete
# Sitzung laufen laesst: ein Neustart der Hostkiste oder eine abgebrochene
# SSH-Sitzung darf den Kanal nicht abreissen. Beendet sich
# tools/ausfall-mitschnitt.sh unerwartet, startet systemd es nach kurzer Pause
# neu (Restart=always). Ohne "loginctl enable-linger" wuerde der Dienst mit
# der letzten Sitzung enden -- genau das soll er nicht.
#
# Kosten (gemessen am 2026-11-02, nicht geschaetzt): Die urspruengliche Einzeldatei
# wuchs auf 13 GB in 68 Tagen (~190 MB/Tag, nie rotiert), am 2026-11-01 kam es zu
# ENOSPC, und ein date-Aufruf je Zeile hatte in 9 Tagen 12 h CPU verbrannt. Seit
# dem Umbau gilt: nur data:-Zeilen und Marken, Zeitstempel ohne Prozessabspaltung,
# je Lokaltag eine Datei dauerlauf-JJJJ-MM-TT.log im Protokollverzeichnis, Vortage
# per "nice -n 19 xz -6e" gepackt. Erwartet werden ~3-4 MB/Tag gepackt, ~1,3 GB/Jahr.
# Es wird NIE etwas geloescht (kein Ringpuffer); statt dessen pausiert der
# Plattenschutz (MIN_FREI_GB, Default 5) die Aufzeichnung mit einer Marke.
# "status" unten meldet Dateianzahl und Gesamtgroesse, damit eine Abweichung
# auffaellt.
#
# Aufruf:
#   tools/ausfall-dauerlauf.sh installieren [--nur-unit-schreiben]
#   tools/ausfall-dauerlauf.sh starten
#   tools/ausfall-dauerlauf.sh status
#   tools/ausfall-dauerlauf.sh stoppen
#   tools/ausfall-dauerlauf.sh deinstallieren
#
# --nur-unit-schreiben schreibt ausschliesslich die Unit-Datei -- kein
# Protokollverzeichnis, kein systemctl/loginctl-Aufruf. Fuer Tests ohne
# laufendes systemd bzw. ohne Seiteneffekte auf der Hostkiste.
#
# Umgebungsvariablen:
#   PROTOKOLL_DIR   eigener Ablageort des Dauerprotokolls, Default
#                   ${XDG_STATE_HOME:-$HOME/.local/state}/eaton-ausfall;
#                   die Tagesdateien liegen darin im Unterverzeichnis dauerlauf/
#
# tools/ausfall-mitschnitt.service im Repo ist eine Kopie der Unit, die dieses
# Skript erzeugt (tests/ausfall_mitschnitt_test.sh vergleicht beide). Eine
# Aenderung an unit_inhalt() braucht dort dieselbe Aenderung.
#
# Sicherheit (T-02-03): die Unit uebergibt weder Benutzername noch Kennwort
# als Kommandozeilenargument -- tools/ausfall-mitschnitt.sh liest beides
# selbst aus secrets.yaml relativ zum WorkingDirectory. Kommandozeilenargumente
# laufender Prozesse sind ueber ps(1) fuer jeden lokalen Benutzer lesbar; ein
# Kennwort dort waere ein Informationsleck (Prozessliste). Die Unit-Datei
# bekommt deshalb Rechte 600, das Protokollverzeichnis 700.
#
# Exitcodes:
#   0  erfolgreich
#   2  Aufruffehler
#   3  systemd-User-Instanz nicht erreichbar
#   4  Dienst laeuft nicht
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UNIT_NAME="ausfall-mitschnitt.service"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
UNIT_PFAD="${UNIT_DIR}/${UNIT_NAME}"
PROTOKOLL_DIR="${PROTOKOLL_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/eaton-ausfall}"
PROTOKOLL_VERZ="${PROTOKOLL_DIR}/dauerlauf"

usage() {
  cat <<USAGE
Verwendung: tools/ausfall-dauerlauf.sh <befehl>

Befehle:
  installieren [--nur-unit-schreiben]  systemd-User-Unit schreiben; ohne den
                                        Schalter zusaetzlich aktivieren und
                                        Linger setzen (ruft systemctl/loginctl)
  starten                              Dienst starten
  status                               Aktivzustand, Protokollverzeichnis, Anzahl
                                        und Groesse der Tagesdateien, aktuelle
                                        Tagesdatei (Groesse, Zeilen, letzte Zeile),
                                        moegliche Geraeteneustarts (curl_rc != 28)
                                        und Plattenschutz-Pausen
  stoppen                              Dienst anhalten, ohne ihn zu deaktivieren
  deinstallieren                       Unit deaktivieren und entfernen
                                        (Protokolle bleiben unangetastet)

Umgebungsvariablen:
  PROTOKOLL_DIR   Ablageort des Dauerprotokolls; die Tagesdateien liegen im
                  Unterverzeichnis dauerlauf/
                  (Default: \${XDG_STATE_HOME:-\$HOME/.local/state}/eaton-ausfall)

Exitcodes:
  0  erfolgreich
  2  Aufruffehler
  3  systemd-User-Instanz nicht erreichbar
  4  Dienst laeuft nicht
USAGE
}

systemd_erreichbar() {
  systemctl --user show-environment >/dev/null 2>&1
}

# Nice=10 statt 19 fuer den Mitschnitt selbst, damit die Millisekunden-Zeitstempel
# unter Last nicht verzoegern; das xz im Kind setzt sich per "nice -n 19" ohnehin
# ans Ende, und die Idle-IO-Klasse erbt es. TZ ist explizit gesetzt, damit die
# Tagesgrenze nicht von der Umgebung abhaengt. Kommentare gehoeren nicht in die
# Unit selbst (sonst stimmt der Vergleich mit tools/ausfall-mitschnitt.service nicht).
unit_inhalt() {
  cat <<UNIT
[Unit]
Description=Eaton USV Ausfall-Dauermitschnitt (D-14/D-15.3)
After=network-online.target

[Service]
Type=simple
WorkingDirectory=${PROJECT_DIR}
Environment=MINUTEN=0
Environment=TZ=Europe/Vienna
ExecStart=${PROJECT_DIR}/tools/ausfall-mitschnitt.sh ${PROTOKOLL_VERZ}/
Restart=always
RestartSec=10
Nice=10
IOSchedulingClass=idle

[Install]
WantedBy=default.target
UNIT
}

installieren() {
  local nur_schreiben=0
  [[ "${1:-}" == "--nur-unit-schreiben" ]] && nur_schreiben=1

  mkdir -p "$UNIT_DIR"
  unit_inhalt > "$UNIT_PFAD"
  chmod 600 "$UNIT_PFAD"
  echo "Unit geschrieben: ${UNIT_PFAD}"

  if (( nur_schreiben )); then
    echo "--nur-unit-schreiben: Protokollverzeichnis, systemctl und loginctl uebersprungen."
    return 0
  fi

  mkdir -p "$PROTOKOLL_VERZ"
  chmod 700 "$PROTOKOLL_DIR" "$PROTOKOLL_VERZ"

  if ! systemd_erreichbar; then
    echo "Fehler: systemd-User-Instanz nicht erreichbar. Unit-Datei liegt unter" >&2
    echo "        ${UNIT_PFAD}, wurde aber nicht aktiviert." >&2
    exit 3
  fi
  systemctl --user daemon-reload
  systemctl --user enable "$UNIT_NAME"

  # "loginctl enable-linger" auf sich selbst kann per Polkit verweigert
  # werden, AUCH WENN Linger schon aktiv ist (Access denied bleibt ein
  # Fehler, unabhaengig vom Ziel-Zustand) -- ein "set -euo pipefail"-Skript
  # wuerde dann trotz erreichtem Ziel abbrechen. Deshalb: nur aufrufen, wenn
  # Linger tatsaechlich noch fehlt; ist es schon "yes", ist nichts zu tun.
  if [[ "$(loginctl show-user "$USER" -p Linger --value 2>/dev/null)" == "yes" ]]; then
    echo "Linger fuer ${USER} bereits aktiv."
  elif loginctl enable-linger "$USER" 2>&1; then
    echo "Linger fuer ${USER} aktiviert."
  else
    echo "Warnung: 'loginctl enable-linger ${USER}' fehlgeschlagen und Linger ist" >&2
    echo "         nicht gesetzt. Ohne Linger endet der Dienst mit der Sitzung --" >&2
    echo "         von Hand nachholen (ggf. mit sudo): loginctl enable-linger ${USER}" >&2
  fi
  echo "Aktiviert. 'tools/ausfall-dauerlauf.sh starten' startet den Dienst."
}

starten() {
  systemd_erreichbar || { echo "Fehler: systemd-User-Instanz nicht erreichbar." >&2; exit 3; }
  systemctl --user start "$UNIT_NAME"
  echo "Gestartet."
}

stoppen() {
  systemd_erreichbar || { echo "Fehler: systemd-User-Instanz nicht erreichbar." >&2; exit 3; }
  systemctl --user stop "$UNIT_NAME"
  echo "Angehalten (nicht deaktiviert -- 'starten' nimmt ihn wieder auf)."
}

deinstallieren() {
  systemd_erreichbar || { echo "Fehler: systemd-User-Instanz nicht erreichbar." >&2; exit 3; }
  systemctl --user disable --now "$UNIT_NAME" >/dev/null 2>&1 || true
  rm -f "$UNIT_PFAD"
  systemctl --user daemon-reload
  echo "Unit entfernt. Protokolle bleiben unangetastet: ${PROTOKOLL_VERZ}"
}

# Zaehlt Tagesdateien (.log und .log.xz) im Verzeichnis. Eigene Funktion, damit
# nullglob nur hier gilt und der Rueckgabestatus unter "set -e" 0 bleibt.
tagesdateien_zaehlen() {
  local d n_log=0 n_xz=0
  shopt -s nullglob
  for d in "$PROTOKOLL_VERZ"/dauerlauf-????-??-??.log; do n_log=$((n_log + 1)); done
  for d in "$PROTOKOLL_VERZ"/dauerlauf-????-??-??.log.xz; do n_xz=$((n_xz + 1)); done
  shopt -u nullglob
  echo "${n_log} ungepackt (.log), ${n_xz} gepackt (.log.xz)"
  return 0
}

# Letzte (lexikografisch groesste) ungepackte Tagesdatei = die aktuelle.
aktuelle_tagesdatei() {
  local d letzte=""
  shopt -s nullglob
  for d in "$PROTOKOLL_VERZ"/dauerlauf-????-??-??.log; do letzte="$d"; done
  shopt -u nullglob
  echo "$letzte"
  return 0
}

status() {
  if ! systemd_erreichbar; then
    echo "Fehler: systemd-User-Instanz nicht erreichbar." >&2
    exit 3
  fi
  local aktiv
  aktiv="$(systemctl --user is-active "$UNIT_NAME" 2>/dev/null || true)"
  [[ -z "$aktiv" ]] && aktiv="unbekannt"
  echo "Aktivzustand: ${aktiv}"
  echo "Protokollverzeichnis: ${PROTOKOLL_VERZ}"
  if [[ -d "$PROTOKOLL_VERZ" ]]; then
    local gesamt_b aktuelle groesse_b zeilen letzte neustarts pausen
    gesamt_b="$(du -sb "$PROTOKOLL_VERZ" 2>/dev/null | awk '{ print $1 + 0 }' || true)"
    echo "Tagesdateien: $(tagesdateien_zaehlen)"
    echo "Gesamtgroesse: $(awk -v b="${gesamt_b:-0}" 'BEGIN{printf "%.1f MiB", b/1048576}')"
    aktuelle="$(aktuelle_tagesdatei)"
    if [[ -n "$aktuelle" ]]; then
      groesse_b="$(stat -c%s "$aktuelle" 2>/dev/null || echo 0)"
      zeilen="$(wc -l < "$aktuelle" 2>/dev/null || echo 0)"
      letzte="$(tail -1 "$aktuelle" 2>/dev/null || true)"
      # awk statt einer grep-Pipeline: "grep" (auch "-v"/"-c") beendet sich mit
      # Exitcode 1, wenn die Trefferzahl 0 ist. Unter "pipefail" ist der
      # Exitcode einer Pipeline der des am weitesten rechts stehenden
      # FEHLGESCHLAGENEN Gliedes -- ein nachgeschaltetes "wc -l" (das selbst
      # immer 0 liefert) aendert daran nichts, und "set -e" haette das Skript
      # dann trotz korrekt eingefangenem Zaehlwert abgebrochen. awk hat dieses
      # Problem nicht: es liefert bei keinem Treffer trotzdem Exitcode 0.
      neustarts="$(awk '/^### abgerissen/ && $0 !~ /curl_rc=28/ { n++ } END { print n + 0 }' \
                   "$aktuelle" 2>/dev/null)"
      pausen="$(awk '/^### pausiert/ { n++ } END { print n + 0 }' "$aktuelle" 2>/dev/null)"
      echo "Aktuelle Tagesdatei: ${aktuelle}"
      echo "Groesse: $(awk -v b="$groesse_b" 'BEGIN{printf "%.1f MiB", b/1048576}')"
      echo "Zeilen: ${zeilen}"
      echo "Letzte Zeile: ${letzte:-<leer>}"
      echo "Abbruchmarken mit curl_rc != 28 (moeglicher Geraeteneustart): ${neustarts}"
      echo "Plattenschutz-Pausen (### pausiert): ${pausen}"
    else
      echo "Noch keine Tagesdatei vorhanden."
    fi
  else
    echo "Noch kein Protokollverzeichnis vorhanden."
  fi
  [[ "$aktiv" == "active" ]] || exit 4
}

befehl="${1:-}"
case "$befehl" in
  installieren) shift; installieren "${1:-}" ;;
  starten) starten ;;
  status) status ;;
  stoppen) stoppen ;;
  deinstallieren) deinstallieren ;;
  -h|--help|help) usage; exit 0 ;;
  "") usage; exit 2 ;;
  *) echo "Unbekannter Befehl: ${befehl}" >&2; echo >&2; usage >&2; exit 2 ;;
esac
