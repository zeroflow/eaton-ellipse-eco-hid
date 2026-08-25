#!/usr/bin/env bash
# Provenienzkette (PROV-01..03, D-15..D-17) ohne Geraet pruefen: von der
# SHA-Ermittlung ueber die Argumentreihenfolge in build.sh bis zu upload.sh und
# der eaton-ellipse-eco.yaml. Legt sich eigene temporaere Git-Repos an und
# verlaesst sich ausdruecklich nicht auf den Zustand des echten Kind-Repos
# esphome-components/, damit der Test auch neben laufender Arbeit dort
# reproduzierbar bleibt.
#
# Optionaler erster Parameter: Pfad zu der zu pruefenden upload.sh (Default:
# upload.sh im Projektverzeichnis) -- so laesst sich der Test auch gegen eine
# praeparierte Kopie fahren (Zaehne-Nachweis, siehe Acceptance-Kriterien von
# 01-04-PLAN.md Aufgabe 3).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPLOAD_SH="${1:-${ROOT}/upload.sh}"
SHA_TOOL="${ROOT}/tools/component-sha.sh"
BUILD_SH="${ROOT}/build.sh"
YAML="${ROOT}/eaton-ellipse-eco.yaml"
failures=0

ok()   { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; failures=$((failures + 1)); }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Eigenes temporaeres Git-Repo -- unabhaengig vom echten Kind-Repo.
repo="${WORK}/repo"
mkdir -p "$repo"
git -C "$repo" init -q
git -C "$repo" config user.email "test@example.invalid"
git -C "$repo" config user.name "test"
echo "inhalt" > "${repo}/datei.txt"
git -C "$repo" add datei.txt
git -C "$repo" commit -q -m init

# 1. component-sha.sh ist ausfuehrbar und liefert gegen ein sauberes Repo mit
#    einem Commit genau zwoelf Hexziffern.
if [[ -x "$SHA_TOOL" ]]; then
  out="$("$SHA_TOOL" "$repo")"
  if [[ "$out" =~ ^[0-9a-f]{12}$ ]]; then
    ok "component-sha.sh ist ausfuehrbar und liefert 12 Hexziffern gegen ein sauberes Repo"
  else
    fail "component-sha.sh liefert '${out}' statt zwoelf Hexziffern"
  fi
else
  fail "component-sha.sh ist nicht ausfuehrbar"
fi

# 2. Aenderung einer versionierten Datei -> Ausgabe endet auf -dirty.
echo "aenderung" >> "${repo}/datei.txt"
out="$("$SHA_TOOL" "$repo")"
if [[ "$out" == *-dirty ]]; then
  ok "unsauberer Arbeitsstand haengt -dirty an"
else
  fail "unsauberer Arbeitsstand liefert '${out}' statt eines -dirty-Suffix"
fi
git -C "$repo" checkout -q -- datei.txt

# 3. Verzeichnis ohne Git -> unknown, Exitcode 0.
nogit="${WORK}/nogit"
mkdir -p "$nogit"
out="$("$SHA_TOOL" "$nogit")"; rc=$?
if [[ "$out" == "unknown" && "$rc" -eq 0 ]]; then
  ok "Verzeichnis ohne Git liefert unknown und Exitcode 0"
else
  fail "Verzeichnis ohne Git liefert '${out}' (Exitcode ${rc}) statt unknown/0"
fi

# 4. Nicht existierender Pfad -> Exitcode 2.
"$SHA_TOOL" "${WORK}/gibtsnicht" >/dev/null 2>&1
rc=$?
if [[ "$rc" -eq 2 ]]; then
  ok "nicht existierender Pfad endet mit Exitcode 2"
else
  fail "nicht existierender Pfad endet mit Exitcode ${rc} statt 2"
fi

# 5. build.sh: die Substitutionsargumente stehen in der docker-run-Zeile vor
#    dem Subcommand ($cmd) -- der eigentliche Befund der Recherche.
line="$(grep '^docker run' "$BUILD_SH" || true)"
pos_sub=$(awk -v l="$line" 'BEGIN{print index(l, "sub_args")}')
pos_cmd=$(awk -v l="$line" 'BEGIN{print index(l, "\"$cmd\"")}')
if [[ -n "$line" && "$pos_sub" -gt 0 && "$pos_sub" -lt "$pos_cmd" ]]; then
  ok "build.sh: Substitutionsargumente stehen vor dem Subcommand in der docker-run-Zeile"
else
  fail "build.sh: Substitutionsargumente stehen nicht vor dem Subcommand"
fi

# 6. build.sh ruft component-sha.sh auf und knuepft die Uebergabe an eine
#    Pruefung auf component_sha in der Ziel-YAML.
if grep -q 'component-sha.sh' "$BUILD_SH" && grep -qF "grep -q 'component_sha'" "$BUILD_SH"; then
  ok "build.sh ruft component-sha.sh auf und prueft component_sha in der Ziel-YAML"
else
  fail "build.sh ruft component-sha.sh nicht auf oder prueft component_sha in der Ziel-YAML nicht"
fi

# 7. Der Kopfkommentar von upload.sh dokumentiert die Codes 0 bis 6 lueckenlos,
#    das Skript enthaelt je genau einen exit 5 und einen exit 6.
codes_ok=true
for n in 0 1 2 3 4 5 6; do
  grep -Eq "^#   ${n}  " "$UPLOAD_SH" || codes_ok=false
done
if $codes_ok \
   && [[ "$(grep -c 'exit 5' "$UPLOAD_SH")" -eq 1 ]] \
   && [[ "$(grep -c 'exit 6' "$UPLOAD_SH")" -eq 1 ]]; then
  ok "Kopfkommentar von upload.sh dokumentiert die Codes 0 bis 6, je ein exit 5 und exit 6"
else
  fail "Kopfkommentar/Exitcodes von upload.sh unvollstaendig (Codes 0-6, exit 5, exit 6)"
fi

# 8. Die Verweigerung (exit 6) steht vor dem OTA-Upload-Aufruf.
zeile_exit6=$(grep -n 'exit 6' "$UPLOAD_SH" | head -1 | cut -d: -f1)
zeile_upload=$(grep -n 'build.sh" upload' "$UPLOAD_SH" | head -1 | cut -d: -f1)
if [[ -n "$zeile_exit6" && -n "$zeile_upload" && "$zeile_exit6" -lt "$zeile_upload" ]]; then
  ok "die Verweigerung (exit 6) steht vor dem OTA-Upload-Aufruf"
else
  fail "die Verweigerung (exit 6) steht NICHT vor dem OTA-Upload-Aufruf"
fi

# 9. eaton-ellipse-eco.yaml fuehrt component_sha mit Default unknown, gibt es
#    beim Boot mit dem Praefix "Component SHA:" aus und zeigt es als Entity
#    "Komponenten-SHA".
if grep -Eq '^[[:space:]]+component_sha: "unknown"' "$YAML" \
   && grep -q 'Component SHA:' "$YAML" \
   && grep -q 'Komponenten-SHA' "$YAML"; then
  ok "eaton-ellipse-eco.yaml fuehrt component_sha (Default unknown), Boot-Logzeile und Entity 'Komponenten-SHA'"
else
  fail "eaton-ellipse-eco.yaml fehlt component_sha, Boot-Logzeile oder Entity 'Komponenten-SHA'"
fi

# 10. Zaehne-Nachweis der Provenienzpruefung selbst (CR-01): schlaegt
#     tools/component-sha.sh zur LAUFZEIT fehl (Exitcode != 0, leere Ausgabe --
#     z. B. beschaedigtes .git, git voruebergehend nicht im PATH, ein
#     unfertiger/losgeloester HEAD), MUSS upload.sh den Flash verweigern
#     (Exitcode 6) statt eine leere Komponenten-SHA stillschweigend als Treffer
#     durchgehen zu lassen -- eine leere SHA wuerde den spaeteren
#     Boot-Banner-Vergleich per Glob-Muster "*<leer>*" gegen JEDEN Wert matchen
#     lassen. Anders als Pruefung 1-9 ist das kein statischer grep/structure-Check:
#     der betroffene Codeblock wird wortgetreu aus $UPLOAD_SH extrahiert und
#     gegen einen absichtlich fehlschlagenden component-sha.sh-Stub ausgefuehrt --
#     ohne echtes Geraet, aber mit echtem Laufzeitverhalten.
# Startanker akzeptiert beide Formen bewusst: "sha_fehler=\"\"" (Stand nach dem
# CR-01-Fix) UND "component_sha=\"\$(...\" (Stand davor) -- so extrahiert diese
# Pruefung den echten Block aus JEDER Version von upload.sh und zeigt den
# tatsaechlichen Verhaltensunterschied, statt bei einer reinen Ankertext-Aenderung
# nur an der Extraktion selbst zu scheitern.
sha_block_start=$(grep -nE '^sha_fehler=""$|^component_sha="\$\(' "$UPLOAD_SH" | head -1 | cut -d: -f1)
sha_block_exit6=$(grep -n 'exit 6' "$UPLOAD_SH" | head -1 | cut -d: -f1)
sha_block_end=""
if [[ -n "$sha_block_start" && -n "$sha_block_exit6" ]]; then
  sha_block_end=$(awk -v s="$sha_block_exit6" 'NR>s && /^fi$/ { print NR; exit }' "$UPLOAD_SH")
fi

if [[ -n "$sha_block_start" && -n "$sha_block_end" ]]; then
  harness_dir="${WORK}/harness"
  mkdir -p "${harness_dir}/tools"
  cat > "${harness_dir}/tools/component-sha.sh" <<'STUB'
#!/usr/bin/env bash
# Reproduziert CR-01: component-sha.sh schlaegt fehl (Exitcode != 0, leere
# stdout-Ausgabe), z. B. durch ein beschaedigtes .git im Kind-Repo-Checkout.
exit 1
STUB
  chmod +x "${harness_dir}/tools/component-sha.sh"

  harness_script="${harness_dir}/lauf.sh"
  {
    echo '#!/usr/bin/env bash'
    echo 'set -uo pipefail'
    echo "PROJECT_DIR=\"${harness_dir}\""
    sed -n "${sha_block_start},${sha_block_end}p" "$UPLOAD_SH"
    echo 'echo KEINE_VERWEIGERUNG'
    echo 'exit 0'
  } > "$harness_script"
  chmod +x "$harness_script"

  harness_out="$("$harness_script" 2>&1)"
  harness_rc=$?
  if [[ "$harness_rc" -eq 6 && "$harness_out" != *KEINE_VERWEIGERUNG* ]]; then
    ok "upload.sh verweigert den Flash (Exitcode 6), wenn component-sha.sh zur Laufzeit fehlschlaegt (CR-01)"
  else
    fail "upload.sh verweigert NICHT bei fehlschlagendem component-sha.sh -- Exitcode ${harness_rc}, Ausgabe: ${harness_out}"
  fi
else
  fail "Provenienzblock in upload.sh konnte fuer Pruefung 10 nicht extrahiert werden (sha_fehler=\"\" / exit 6 / abschliessendes fi nicht gefunden)"
fi

echo
if (( failures == 0 )); then
  echo "Alle Pruefungen bestanden."
else
  echo "${failures} Pruefung(en) fehlgeschlagen."
fi
exit $(( failures > 0 ))
