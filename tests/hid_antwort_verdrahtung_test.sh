#!/usr/bin/env bash
# Statischer Verdrahtungstest zur Fehlausloesung von shutdown_return am 2026-10-21
# (.planning/debug/shutdown-return-fehlausloesung.md). Die reine Logik pruefen
# tests/hid_antwort_host_test.sh und tests/shutdown_return_host_test.sh; dieser
# Test prueft, dass sie im Geraetecode auch wirklich auf dem Pfad liegt:
#
#   (a) EatonProtocol::read_hid_report() prueft den Feature- UND den Input-Rahmen
#       ueber antwort_annehmen_(), bevor report.data befuellt wird.
#   (b) Ein verworfener Feature-Rahmen faellt NICHT auf den Input-Report zurueck.
#   (c) antwort_annehmen_() benutzt HidAntwortPruefung::pruefe() und loggt den
#       verworfenen Rahmen mit Hexdump.
#   (d) parse_present_status_report() fuellt power.present_status (gelesen = true).
#   (e) evaluate_shutdown_return_trigger_() fragt shutdown_return_widerspruch() und
#       gibt das Ergebnis als b.plausibel an bewerte() weiter.
#
# Geruest wie tests/shutdown_return_test.sh: Python ueber den Quelltext, ohne
# Docker und ohne Geraet.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${ROOT}/esphome-components/components/ups_hid"

if [[ ! -d "$SRC" ]]; then
  echo "FAIL - Komponentenquellen fehlen: ${SRC}" >&2
  exit 1
fi

python3 - "$SRC" <<'PY'
import re
import sys
import pathlib

src = pathlib.Path(sys.argv[1])
failures = 0


def ok(msg):
    print(f"ok   - {msg}")


def fail(msg):
    global failures
    print(f"FAIL - {msg}")
    failures += 1


def strip_noise(text):
    """Kommentare und String-Literale durch Leerzeichen ersetzen, Zeilen erhalten."""
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c == '/' and i + 1 < n and text[i + 1] == '/':
            j = text.find('\n', i)
            j = n if j < 0 else j
            out.append(' ' * (j - i)); i = j
        elif c == '/' and i + 1 < n and text[i + 1] == '*':
            j = text.find('*/', i + 2)
            j = n if j < 0 else j + 2
            out.append(''.join(ch if ch == '\n' else ' ' for ch in text[i:j])); i = j
        elif c in '"\'':
            q, j = c, i + 1
            while j < n and text[j] != q:
                j += 2 if text[j] == '\\' else 1
            j = min(j + 1, n)
            out.append(''.join(ch if ch == '\n' else ' ' for ch in text[i:j])); i = j
        else:
            out.append(c); i += 1
    return ''.join(out)


def func_body(text, signature_re):
    m = re.search(signature_re, text)
    if not m:
        return None
    start = m.end() - 1
    depth = 0
    for k in range(start, len(text)):
        if text[k] == '{':
            depth += 1
        elif text[k] == '}':
            depth -= 1
            if depth == 0:
                return text[start:k + 1]
    return None


eaton = strip_noise((src / 'protocol_eaton.cpp').read_text())
ups = strip_noise((src / 'ups_hid.cpp').read_text())

# ---- (a)/(b) read_hid_report() ----
body = func_body(eaton, r'bool\s+EatonProtocol::read_hid_report\s*\([^)]*\)\s*\{')
if body is None:
    fail("EatonProtocol::read_hid_report() nicht gefunden")
else:
    feat = re.search(r'hid_get_report\s*\(\s*HID_REPORT_TYPE_FEATURE', body)
    inp = re.search(r'hid_get_report\s*\(\s*HID_REPORT_TYPE_INPUT', body)
    if not feat or not inp:
        fail("read_hid_report(): Feature- oder Input-Abruf nicht gefunden")
    else:
        feat_part = body[feat.end():inp.start()]
        inp_part = body[inp.end():]
        for name, part, typ in (("Feature", feat_part, "HID_REPORT_TYPE_FEATURE"),
                                ("Input", inp_part, "HID_REPORT_TYPE_INPUT")):
            chk = re.search(r'if\s*\(\s*!\s*antwort_annehmen_\s*\(\s*' + typ + r'\s*,', part)
            assign = part.find('report.data.assign')
            if chk and assign >= 0 and chk.start() < assign:
                ok(f"(a) read_hid_report(): {name}-Rahmen geht durch antwort_annehmen_() vor report.data.assign")
            else:
                fail(f"(a) read_hid_report(): {name}-Rahmen wird nicht vor report.data.assign geprueft")
        # (b): unmittelbar im Verwerfen-Zweig des Feature-Rahmens steht return false.
        m = re.search(r'if\s*\(\s*!\s*antwort_annehmen_\s*\(\s*HID_REPORT_TYPE_FEATURE[^)]*\)\s*\)\s*\{', feat_part)
        if m:
            branch = func_body(feat_part[m.start():], r'\{')
            if branch is not None and re.search(r'return\s+false\s*;', branch):
                ok("(b) verworfener Feature-Rahmen: return false, kein Rueckfall auf den Input-Report")
            else:
                fail("(b) verworfener Feature-Rahmen faellt auf den Input-Report zurueck")
        else:
            fail("(b) Verwerfen-Zweig des Feature-Rahmens nicht gefunden")

# ---- (c) antwort_annehmen_() ----
body_c = func_body(eaton, r'bool\s+EatonProtocol::antwort_annehmen_\s*\([^)]*\)\s*\{')
if body_c is None:
    fail("(c) EatonProtocol::antwort_annehmen_() nicht gefunden")
else:
    if re.search(r'antwort_pruefung_\s*\.\s*pruefe\s*\(', body_c) and \
       re.search(r'format_hex_pretty_to\s*\(', body_c) and re.search(r'ESP_LOGW\s*\(', body_c):
        ok("(c) antwort_annehmen_(): pruefe(), Hexdump und ESP_LOGW vorhanden")
    else:
        fail("(c) antwort_annehmen_(): pruefe()/Hexdump/ESP_LOGW fehlt")

# ---- (d) parse_present_status_report() ----
body_d = func_body(eaton, r'bool\s+EatonProtocol::parse_present_status_report\s*\([^)]*\)\s*\{')
if body_d is None:
    fail("(d) parse_present_status_report() nicht gefunden")
else:
    need = ['gelesen', 'ac_present', 'charging', 'below_remaining_capacity_limit', 'overload']
    missing = [f for f in need if not re.search(r'data\.power\.present_status\.' + f + r'\s*=', body_d)]
    if not missing:
        ok("(d) parse_present_status_report() fuellt power.present_status vollstaendig")
    else:
        fail(f"(d) parse_present_status_report(): present_status-Felder fehlen: {missing}")

# ---- (e) evaluate_shutdown_return_trigger_() ----
body_e = func_body(ups, r'void\s+UpsHidComponent::evaluate_shutdown_return_trigger_\s*\(\s*\)\s*\{')
if body_e is None:
    fail("(e) evaluate_shutdown_return_trigger_() nicht gefunden")
else:
    w = re.search(r'shutdown_return_widerspruch\s*\(', body_e)
    p = re.search(r'\bb\s*\.\s*plausibel\s*=', body_e)
    bw = re.search(r'\.\s*bewerte\s*\(\s*b\s*\)', body_e)
    if w and p and bw and w.start() < p.start() < bw.start():
        ok("(e) evaluate_shutdown_return_trigger_(): widerspruch -> b.plausibel -> bewerte(b)")
    else:
        fail("(e) evaluate_shutdown_return_trigger_(): Plausibilitaet nicht vor bewerte() verdrahtet")

print()
if failures:
    print(f"{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)
print("Alle Pruefungen bestanden.")
PY
