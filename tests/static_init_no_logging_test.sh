#!/usr/bin/env bash
# Kein Logging auf dem Pfad der statischen Initialisierung von ups_hid.
#
# Hintergrund: esphome/core/log.cpp:34 ruft logger::global_logger->log_vprintf_()
# ohne Null-Pruefung auf; die Pruefung existiert nur unter ESPHOME_DEBUG, das in
# Release-Builds nicht definiert ist. Statische Initialisierung laeuft vor
# App.setup(), global_logger ist dort noch nullptr -- ein ESP_LOG* an dieser
# Stelle setzt das Geraet beim Boot zurueck, bevor Logger und Netzwerk stehen.
# Der Fehler ist per Netz-Log unsichtbar und endet mit OTA-Rollback auf den
# alten Slot.
#
# Geprueft werden zwei Bereiche:
#   1. Anonyme Namensraeume auf Dateiebene (dort stehen die Protokoll-Registrare)
#   2. Die Factory-Funktionen, die aus diesen Registraren heraus laufen
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${ROOT}/esphome-components/components/ups_hid"

if [[ ! -d "$SRC" ]]; then
  echo "FAIL - Komponentenquellen fehlen: ${SRC}"
  exit 1
fi

python3 - "$SRC" <<'PY'
import re, sys, pathlib

src = pathlib.Path(sys.argv[1])
failures = 0
LOG = re.compile(r'\bESP_LOG[A-Z]*\s*\(')

def strip_noise(text):
    """Kommentare und String-Literale durch Leerzeichen ersetzen, Zeilen erhalten."""
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c == '/' and i + 1 < n and text[i+1] == '/':
            j = text.find('\n', i)
            j = n if j < 0 else j
            out.append(' ' * (j - i)); i = j
        elif c == '/' and i + 1 < n and text[i+1] == '*':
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

def block_end(text, open_brace):
    depth = 0
    for k in range(open_brace, len(text)):
        if text[k] == '{': depth += 1
        elif text[k] == '}':
            depth -= 1
            if depth == 0: return k
    return len(text)

def report(path, text, start, end, what):
    global failures
    for m in LOG.finditer(text, start, end):
        line = text.count('\n', 0, m.start()) + 1
        print(f"FAIL - {path.name}:{line} loggt in {what}")
        failures += 1

# 1. Konstruktoren, die bei statischer Initialisierung laufen.
#    Erfasst werden Typen, von denen im selben Dateibereich eine Instanz mit
#    statischer Speicherdauer angelegt wird -- deren Konstruktor laeuft vor main().
#    Reine Hilfsklassen in anonymen Namensraeumen sind davon nicht betroffen,
#    ihre Methoden laufen erst zur Laufzeit.
STATIC_INSTANCE = re.compile(
    r'^[ \t]*(?:static[ \t]+)?([A-Za-z_]\w*)[ \t]+([A-Za-z_]\w*)[ \t]*(?:=[^;{]*)?;[ \t]*$', re.M)

for path in sorted(src.glob('*.cpp')):
    text = strip_noise(path.read_text(encoding='utf-8', errors='replace'))

    static_types = set()
    for m in re.finditer(r'^namespace\s*\{', text, re.M):
        ns_open = m.end() - 1
        ns_close = block_end(text, ns_open)
        depth, k = 0, ns_open
        # nur Deklarationen direkt auf Namensraumebene, nicht in verschachtelten Bloecken
        spans, seg_start = [], ns_open + 1
        while k < ns_close:
            if text[k] == '{':
                if depth == 0: spans.append((seg_start, k))
                depth += 1
            elif text[k] == '}':
                depth -= 1
                if depth == 0: seg_start = k + 1
            k += 1
        spans.append((seg_start, ns_close))
        for a, b in spans:
            for d in STATIC_INSTANCE.finditer(text[a:b]):
                static_types.add(d.group(1))

    for type_name in sorted(static_types):
        ctor = re.search(r'\b(?:struct|class)\s+' + re.escape(type_name) + r'\b[^;{]*\{', text)
        if not ctor:
            continue
        body_end = block_end(text, ctor.end() - 1)
        for c in re.finditer(r'\b' + re.escape(type_name) + r'\s*\([^)]*\)\s*(?::[^{]*)?\{',
                             text[ctor.end():body_end]):
            off = ctor.end() + c.end() - 1
            report(path, text, off, block_end(text, off),
                   f"Konstruktor von {type_name} (laeuft bei statischer Initialisierung)")

# 2. Factory-Funktionen, die aus den Registraren heraus laufen
factory = src / 'protocol_factory.cpp'
if factory.exists():
    text = strip_noise(factory.read_text(encoding='utf-8', errors='replace'))
    for fn in ('ensure_initialized', 'register_builtin_protocols',
               'register_protocol_for_vendor', 'register_fallback_protocol'):
        m = re.search(r'ProtocolFactory::' + fn + r'\s*\([^)]*\)\s*\{', text)
        if not m:
            print(f"FAIL - protocol_factory.cpp: {fn}() nicht gefunden")
            failures += 1
            continue
        report(factory, text, m.end() - 1, block_end(text, m.end() - 1),
               f"{fn}() (laeuft aus statischer Initialisierung)")

if failures:
    print(f"\n{failures} Verstoss/Verstoesse gefunden.")
    sys.exit(1)
print("ok   - kein ESP_LOG* auf dem Pfad der statischen Initialisierung")
PY
