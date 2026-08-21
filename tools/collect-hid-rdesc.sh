#!/usr/bin/env bash
# Erhebt den HID-Report-Deskriptor einer USV an einem Linux-Rechner.
#
# Hintergrund: Der Deskriptor ist die Grundwahrheit fuer den Deckungsabgleich
# (docs/superpowers/specs/2026-08-21-hid-deckungsabgleich-design.md). Der Versuch,
# ihn per GET_DESCRIPTOR(0x22) vom ESP32 aus zu holen, ist dreimal gescheitert --
# siehe ARBEITSSTAND.md, Abschnitt "HID-Deckungsabgleich". Dieses Skript holt ihn
# stattdessen direkt vom Kernel.
#
# Der Deskriptor ist eine Geraeteeigenschaft und aendert sich nicht. Er muss also
# genau einmal erhoben werden.
#
# Verwendung:
#   sudo ./tools/collect-hid-rdesc.sh                  # Eaton Ellipse ECO (Default)
#   sudo ./tools/collect-hid-rdesc.sh 051d:0002        # anderes Geraet
#   sudo ./tools/collect-hid-rdesc.sh 0463:ffff /pfad/ziel.hex
#
# Ergebnis: eine Hexdatei im Format, das tools/parse-hid-rdesc.py liest.
set -uo pipefail

VIDPID="${1:-0463:ffff}"
VID="${VIDPID%%:*}"
PID="${VIDPID##*:}"
OUT="${2:-tests/fixtures/eaton-ellipse-eco.rdesc.hex}"

VID_UC="$(echo "$VID" | tr 'a-f' 'A-F')"
PID_UC="$(echo "$PID" | tr 'a-f' 'A-F')"

say()  { printf '%s\n' "$*" >&2; }
fail() { printf 'FEHLER: %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || say "Hinweis: ohne root schlagen die meisten Quellen fehl. Mit sudo starten."

say "Suche USV ${VID}:${PID} ..."
if command -v lsusb >/dev/null && ! lsusb -d "${VID}:${PID}" >/dev/null 2>&1; then
  fail "Geraet ${VID}:${PID} nicht am USB gefunden. Steckt es? 'lsusb' zeigt alle Geraete."
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
RAW="$TMP/raw.hex"
QUELLE=""

# --- Quelle 1: debugfs. Funktioniert auch, wenn usbhid-ups das Geraet beansprucht.
if [[ -z "$QUELLE" ]]; then
  if ! mountpoint -q /sys/kernel/debug 2>/dev/null; then
    say "  debugfs nicht eingehaengt, versuche mount ..."
    mount -t debugfs none /sys/kernel/debug 2>/dev/null || true
  fi
  # Verzeichnisse heissen z. B. 0003:0463:FFFF.0001
  for d in /sys/kernel/debug/hid/*:"${VID_UC}":"${PID_UC}".*; do
    [[ -r "$d/rdesc" ]] || continue
    # rdesc: erst die Rohbytes, dann eine Leerzeile, dann die geparste Struktur.
    awk 'BEGIN{RS=""} NR==1{print; exit}' "$d/rdesc" | tr -s ' \n' ' ' > "$RAW"
    [[ -s "$RAW" ]] && { QUELLE="debugfs ($d/rdesc)"; break; }
  done
fi

# --- Quelle 2: usbhid-dump aus usbutils.
if [[ -z "$QUELLE" ]] && command -v usbhid-dump >/dev/null; then
  say "  debugfs erfolglos, versuche usbhid-dump ..."
  # Ausgabe: Kopfzeile mit Doppelpunkt, danach Hexzeilen.
  usbhid-dump -d "${VID}:${PID}" 2>/dev/null \
    | awk '/^[0-9A-Fa-f]{3}:/{sub(/^[^:]*:/,""); print}' | tr -s ' \n' ' ' > "$RAW"
  [[ -s "$RAW" ]] && QUELLE="usbhid-dump"
fi

# --- Quelle 3: lsusb -v. Gibt den Report-Deskriptor nur als root und nur aus,
#     wenn kein Treiber das Interface beansprucht.
if [[ -z "$QUELLE" ]] && command -v lsusb >/dev/null; then
  say "  usbhid-dump erfolglos, versuche lsusb -v ..."
  lsusb -v -d "${VID}:${PID}" 2>/dev/null \
    | awk '/Report Descriptor/{f=1;next} f&&/^ *[0-9A-Fa-f]{2} /{print} f&&!/^ *[0-9A-Fa-f]{2} /{if(NR>1)f=0}' \
    | tr -s ' \n' ' ' > "$RAW"
  [[ -s "$RAW" ]] && QUELLE="lsusb -v"
fi

[[ -n "$QUELLE" ]] || fail "Keine Quelle lieferte Daten.
  - debugfs braucht root und CONFIG_DEBUG_FS
  - usbhid-dump steckt im Paket usbutils
  - lsusb -v liefert den Deskriptor nur, wenn kein Treiber das Interface haelt
    (dann hilft: modprobe -r usbhid, oder das Geraet vom NUT-Treiber loesen)"

say "Quelle: ${QUELLE}"

# --- Pruefen und in das Fixture-Format bringen.
python3 - "$RAW" "$OUT" "$VID" "$PID" "$QUELLE" <<'PY'
import sys, pathlib, datetime

raw, out, vid, pid, quelle = sys.argv[1:6]
toks = pathlib.Path(raw).read_text().split()
try:
    data = bytes(int(t, 16) for t in toks)
except ValueError as e:
    sys.exit(f"FEHLER: unlesbares Hexbyte in der Quellausgabe: {e}")

if not data:
    sys.exit("FEHLER: Quelle lieferte null Bytes.")
if data[0] != 0x05:
    print(f"WARNUNG: erstes Item ist 0x{data[0]:02X}, erwartet 0x05 (Usage Page).", file=sys.stderr)
if data[-1] != 0xC0:
    print(f"WARNUNG: letztes Byte ist 0x{data[-1]:02X}, erwartet 0xC0 (End Collection).", file=sys.stderr)

p = pathlib.Path(out)
p.parent.mkdir(parents=True, exist_ok=True)
stamp = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
lines = [
    f"# HID-Report-Deskriptor, VID 0x{vid}, PID 0x{pid}.",
    f"# Erhoben am {stamp} an einem Linux-Rechner, Quelle: {quelle}.",
    f"# {len(data)} Bytes.",
    "# Format: <offset>: <hexbytes>",
]
for i in range(0, len(data), 16):
    chunk = data[i:i+16]
    lines.append(f"{i:04X}: " + " ".join(f"{b:02X}" for b in chunk))
p.write_text("\n".join(lines) + "\n", encoding="utf-8")
print(f"\n{len(data)} Bytes geschrieben nach {p}")
print(f"  erstes Item 0x{data[0]:02X}, letztes Byte 0x{data[-1]:02X}")
PY
rc=$?
[[ $rc -eq 0 ]] || exit $rc

# --- Kuer: der geparste HID-Pfadbaum von usbhid-ups. Zeigt, welchen Pfad
#     mge-hid.c je NUT-Variable benutzt -- die direkte Antwort auf "warum
#     exportiert die Referenz Variable X und wir nicht".
if command -v usbhid-ups >/dev/null; then
  TREE="${OUT%.hex}.usbhid-ups.log"
  say ""
  say "usbhid-ups gefunden. Fuer den geparsten Pfadbaum zusaetzlich:"
  say "  sudo usbhid-ups -DDDDD -a <ups-name> 2>&1 | tee ${TREE}"
  say "(braucht einen Eintrag in ups.conf; ohne den ueberspringen)"
fi

say ""
say "Naechster Schritt auf dem Projektrechner:"
say "  python3 tools/parse-hid-rdesc.py ${OUT}"
