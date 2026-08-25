---
phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen
fixed_at: 2026-08-25T10:35:00Z
review_path: .planning/phases/01-erholungsleiter-entkoppeln-und-beobachtbar-machen/01-REVIEW.md
iteration: 1
findings_in_scope: 3
fixed: 3
skipped: 1
status: all_fixed
---

# Phase 1: Code Review Fix Report

**Fixed at:** 2026-08-25T10:35:00Z
**Source review:** .planning/phases/01-erholungsleiter-entkoppeln-und-beobachtbar-machen/01-REVIEW.md
**Iteration:** 1

**Summary:**
- Findings in scope (fix_scope: critical_warning): 3 (CR-01, WR-01, WR-02)
- Fixed: 3
- Skipped: 1 (IN-01, out of scope per instructions — fails safe today, documented below)

## Fixed Issues

### CR-01: `upload.sh` silently treats a failed SHA lookup as a match, defeating both provenance guards at once

**Files modified:** `upload.sh`, `tests/provenienz_test.sh`
**Commit:** `7649b72`
**Applied fix:** The command substitution `component_sha="$("${PROJECT_DIR}/tools/component-sha.sh")"` no longer runs unchecked. Its exit status is now captured explicitly via an `if/else` (not `!`, which would have thrown away the real exit code before it could be read from `$?`). On failure, `component_sha` is forced empty and a `sha_fehler` message is recorded. The existing `case` block gained a third arm (`""`) that folds an empty/failed lookup into the *same* refusal path as the already-handled `-dirty`/`unknown` cases, exiting with the existing exit code 6 — no new exit code was invented, per the constraint. This closes both halves of the defect at once: the pre-flash refusal now catches the empty value, and the post-flash boot-banner comparison (`[[ "$sha_zeile" != *"$component_sha"* ]]`) can never see an empty `component_sha` glob pattern anymore, since the script exits before reaching it. The exit-6 header-comment line was updated to mention "oder SHA-Ermittlung fehlgeschlagen" for accuracy. `grep -c 'exit 6' upload.sh` and `grep -c 'exit 5' upload.sh` both remain exactly 1, preserving the plan's D-17 constraint (existing 0–4 exit codes unchanged, exactly one `exit 6` in the whole script).

**Required regression test (added as `tests/provenienz_test.sh` Prüfung 10):** The new check extracts the actual `component_sha`-handling block verbatim from `$UPLOAD_SH` (anchored on either `sha_fehler=""` (post-fix) or `component_sha="$(...` (pre-fix), so it can run against any version of the file — this is exactly the "Zähne-Nachweis" mechanism the existing Prüfung 8 already used for a different assertion), runs it in a harness against a deliberately-failing `tools/component-sha.sh` stub (`exit 1`, empty stdout — the precise CR-01 reproduction), and asserts the harness exits 6 without reaching a sentinel echoed after the block.

**Red/green proof performed during this fix (both observations, as required):**
- **RED (temporarily reverted):** Ran `tests/provenienz_test.sh` against `git show HEAD~3:upload.sh` (the pre-fix version, extracted to a temp file before any of these three commits existed). Prüfung 10 failed: `FAIL - upload.sh verweigert NICHT bei fehlschlagendem component-sha.sh -- Exitcode 0, Ausgabe: KEINE_VERWEIGERUNG` — i.e. the extracted pre-fix block ran the failing stub, got an empty `component_sha`, matched neither `case` arm, and fell through to the harness's own success sentinel with exit 0. This is the exact silent-pass-through the review reported.
- **GREEN (fix restored):** Ran `tests/provenienz_test.sh` against the fixed `upload.sh` (current working tree). All 10 checks passed, including: `ok - upload.sh verweigert den Flash (Exitcode 6), wenn component-sha.sh zur Laufzeit fehlschlaegt (CR-01)`.

### WR-01: `tools/component-sha.sh` doesn't guard the dirty-check against a failing `git status`

**Files modified:** `tools/component-sha.sh`
**Commit:** `d987a8e`
**Applied fix:** `git -C "$repo" status --porcelain` is no longer embedded directly inside the `if [[ -n "$(...)" ]]` condition (where a `-e`-invisible failure degrades to empty output, i.e. falsely "clean"). Its output and exit status are now captured separately: `if ! status_out="$(git -C "$repo" status --porcelain)"; then` exits 3 with a message on stderr; only on success is `status_out` tested for non-emptiness to append `-dirty`. Added a new exit code 3 to the tool's header-comment "Verhalten" section for documentation. No existing behavior (12-hex output, `-dirty` suffix, `unknown`/exit 0 for no checkout, exit 2 for a nonexistent explicit path) changed.

### WR-02: `build.sh` turns any `component-sha.sh` failure into a hard abort of the entire build, not just the substitution

**Files modified:** `build.sh`
**Commit:** `0e5c472`
**Applied fix:** The unconditional `sha="$("${PROJECT_DIR}/tools/component-sha.sh")"` (which, under `build.sh`'s own `set -e`, aborted the entire `config`/`compile`/`upload`/`run` invocation on any failure other than the tool's own "no checkout" case) is now wrapped in `if sha="$(...)"; then sub_args=( -s component_sha "$sha" ); else echo "Warnung: ..." >&2; fi`. A failure now degrades gracefully — the build proceeds without the substitution, falling back to the YAML's own `component_sha: "unknown"` default, matching the tool's own stated graceful-degradation contract ("ein frischer Klon ohne Kind-Repo darf den Build nicht hart brechen"). The literal `grep -q 'component_sha'` check used by `tests/provenienz_test.sh` Prüfung 6 and the `docker run` argument ordering used by Prüfung 5 were left untouched.

## Skipped Issues

### IN-01: `tools/component-sha.sh` treats a `.git` *file* (worktree/submodule checkout) as "no checkout"

**File:** `tools/component-sha.sh:54-57`
**Reason:** Out of scope per explicit instruction — `fix_scope` is `critical_warning` and the task instructions explicitly named IN-01 as excluded from this run ("Leave IN-01 unfixed (it already fails safe); record it as skipped"). The review itself classifies this as fail-safe today (a worktree/submodule `.git` file would be misreported as `unknown`, which `upload.sh`'s existing `unknown` branch correctly refuses rather than proceeding on a wrong assumption) and low priority. `esphome-components/` in this project is confirmed a plain clone (`.git` is a directory), so the condition doesn't currently apply.
**Original issue:** `[[ ! -d "${repo}/.git" ]]` assumes `.git` is always a directory; for a `git worktree`/submodule checkout it is a file containing a `gitdir:` pointer, so a valid checkout would be reported as `unknown` instead of a real SHA.

## Verification Performed

All required checks were run inside the isolated git worktree (`gsd-reviewfix/01-3803772`), with `esphome-components/`, `secrets.yaml`, `.esphome`, `.esphome-cache`, and `.platformio` made available as real copies/originals so that Docker-containerized `build.sh` runs (which bind-mount only the worktree directory) could see them — `esphome-components/` was copied wholesale (`cp -a`, including `.git`) from the untouched main-repo checkout so its git state (`f54bb6535670`, clean) is identical to the real child repo; it was not modified by this fix and remains gitignored/untouched by any commit.

| Check | Result |
|---|---|
| `tests/provenienz_test.sh` (10 Prüfungen incl. new CR-01 regression test) | PASS (10/10) |
| `tests/build_sh_test.sh` | PASS (8/8) |
| `tests/build_sh_no_orphan_test.sh` | PASS (2/2) |
| `tests/diagnose_entities_test.sh` | PASS (8/8) |
| `tests/recovery_entkopplung_test.sh` | PASS (9/9) |
| `./build.sh config eaton-ellipse-eco.yaml` | exit 0; output carries `component_sha: f54bb6535670` (real SHA), not `unknown` |
| `./build.sh config nut-ups-hid.yaml` | exit 0 (this config doesn't reference `component_sha` and remains unaffected) |
| `bash -n` on `upload.sh`, `tools/component-sha.sh`, `build.sh`, `tests/provenienz_test.sh` | all exit 0 |
| Regression-test red/green proof (CR-01) | RED against pre-fix `upload.sh` (Prüfung 10 fails, exit 0/`KEINE_VERWEIGERUNG`), GREEN against fixed `upload.sh` (10/10 pass) — see CR-01 section above |

No device (`./upload.sh` against the real UPS) was touched, per the constraints — only `build.sh config` (fast, no OTA) was run.

---

_Fixed: 2026-08-25_
_Fixer: Claude (gsd-code-fixer)_
_Iteration: 1_
