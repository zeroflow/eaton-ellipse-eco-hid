---
phase: 01-erholungsleiter-entkoppeln-und-beobachtbar-machen
reviewed: 2026-08-23T00:00:00Z
depth: standard
files_reviewed: 14
files_reviewed_list:
  - build.sh
  - upload.sh
  - tools/component-sha.sh
  - eaton-ellipse-eco.yaml
  - docs/hid-robustheit.md
  - tests/recovery_entkopplung_test.sh
  - tests/diagnose_entities_test.sh
  - tests/provenienz_test.sh
  - esphome-components/components/ups_hid/ups_hid.h
  - esphome-components/components/ups_hid/ups_hid.cpp
  - esphome-components/components/ups_hid/constants_ups.h
  - esphome-components/components/ups_hid/__init__.py
  - esphome-components/components/ups_hid/sensor.py
  - esphome-components/components/ups_hid/text_sensor.py
findings:
  critical: 1
  warning: 2
  info: 1
  total: 4
status: issues_found
---

# Phase 1: Code Review Report

**Reviewed:** 2026-08-23
**Depth:** standard
**Files Reviewed:** 14
**Status:** issues_found

## Summary

Reviewed the diffs introduced by Phase 1 (four plans: recovery-ladder decoupling, diagnostic
counters/reasons, observability via `debug:`/timestamp sensor, and the provenance chain) against
their respective base commits in both the parent repo and the gitignored child repo
(`esphome-components/`).

The C++/YAML work on the recovery ladder (Plan 01-01/01-02) and observability (Plan 01-03) is
careful and internally consistent: the `UPS_HID_ENABLE_PORT_POWER_CYCLE` compile guard is applied
symmetrically at every member/method/call-site pair I traced (verified both by manual grep and
by re-running `tests/recovery_entkopplung_test.sh`, which passed 9/9), `abandon_recovery_stage()`
correctly threads the new `RecoveryFailureReason` enum through all seven call sites, and
`get_recovery_total_attempts()` reads the never-reset `total_attempts` field as documented. No
concurrency, null-pointer, or off-by-one defects were found in the reviewed hunks.

Plan 01-04 (provenance chain) is where I found a real defect: `upload.sh`'s deliberate omission of
`set -e` (documented as intentional) leaves one specific code path unguarded — a failure inside
`tools/component-sha.sh` degrades to an *empty* `component_sha` in `upload.sh` rather than a
detected error, and that empty value silently defeats **both** of the new provenance checks (the
pre-flash "dirty/unknown" refusal, PROV-01/D-16, and the post-flash boot-banner comparison,
PROV-02) at once. This is exactly the class of failure the phase's own design brief calls out
("die Kette darf nie einen Codestand behaupten, den sie nicht belegen kann") — and it is provable
today by making `tools/component-sha.sh` fail once and observing that `upload.sh` reports success
regardless of what the device actually booted. Details and a reproduction below.

## Critical Issues

### CR-01: `upload.sh` silently treats a failed SHA lookup as a match, defeating both provenance guards at once

**File:** `upload.sh:86-99` and `upload.sh:156-164`

**Issue:** `upload.sh` intentionally runs under `set -uo pipefail` (no `-e`) — the header comment
in `build.sh` explains why `-e` is unsafe for the container-cleanup trap, and `upload.sh` inherits
the same posture. That means every command whose failure matters must be checked explicitly. Line
86 does not:

```bash
component_sha="$("${PROJECT_DIR}/tools/component-sha.sh")"
verweigerungsgrund=""
case "$component_sha" in
  *-dirty) verweigerungsgrund="Kind-Repo-Checkout esphome-components/ ist nicht sauber (${component_sha})." ;;
  unknown) verweigerungsgrund="Kind-Repo-Checkout esphome-components/ ist kein Git-Verzeichnis (unknown)." ;;
esac
```

If `tools/component-sha.sh` exits non-zero for any reason other than the two cases it explicitly
handles ("no `.git` dir" → prints `unknown`/exit 0) — e.g. a corrupted `.git`, a `git` binary that
is temporarily unavailable in `PATH`, a detached/unborn `HEAD`, or a permissions problem reading
objects — its own `set -euo pipefail` makes it exit non-zero with **empty stdout**. Because
`upload.sh` has no `-e`, that failure is swallowed: `component_sha` becomes the empty string `""`
and execution continues normally.

The empty string then defeats both provenance checks:

1. **Pre-flash refusal (PROV-01/D-16):** neither `case` pattern (`*-dirty`, `unknown`) matches an
   empty string, so `verweigerungsgrund` stays empty and the flash is **not** refused — even
   though the codestate is now genuinely unknown (worse than the explicit "unknown" case, which
   *is* correctly refused).
2. **Post-flash comparison (PROV-02, lines 156-164):**
   ```bash
   if [[ "$sha_zeile" != *"$component_sha"* ]]; then
     ... ALARM ... exit 5
   fi
   ```
   With `component_sha` empty, the glob pattern becomes `**`, which matches *any* string
   (including the empty string) in bash's `[[ ]]` pattern matching. The mismatch branch can
   therefore never fire — `upload.sh` will print `OK: Das Geraet faehrt den soeben gebauten
   Stand (…, )` and **exit 0**, regardless of what SHA the device actually reports in its boot
   banner. A stale or entirely different firmware build would be reported as verified.

I reproduced the substring-matching half of this in isolation:

```bash
$ bash -c '
component_sha=""
sha_zeile="Component SHA: totallydifferentvalue"
if [[ "$sha_zeile" != *"$component_sha"* ]]; then
  echo "MISMATCH DETECTED (correct behavior)"
else
  echo "BUG: falsely reports match"
fi'
BUG: falsely reports match
```

`tests/provenienz_test.sh` does not exercise this path — all nine of its checks are static
(grep/structure), none simulate `component-sha.sh` failing at runtime, so the regression is not
caught by the new test suite either.

This directly undermines the stated purpose of Plan 01-04 ("die Kette darf nie einen Codestand
behaupten, den sie nicht belegen kann") on the one script that is explicitly allowed to touch the
production device.

**Fix:** Check the exit status and reject an empty/unset value explicitly, treating a lookup
failure the same as (or worse than) the already-handled `unknown` case:

```bash
if ! component_sha="$("${PROJECT_DIR}/tools/component-sha.sh")" || [[ -z "$component_sha" ]]; then
  echo "Fehler: Komponenten-SHA konnte nicht ermittelt werden (tools/component-sha.sh ist" >&2
  echo "        fehlgeschlagen oder lieferte keine Ausgabe)." >&2
  exit 6
fi
verweigerungsgrund=""
case "$component_sha" in
  *-dirty) verweigerungsgrund="Kind-Repo-Checkout esphome-components/ ist nicht sauber (${component_sha})." ;;
  unknown) verweigerungsgrund="Kind-Repo-Checkout esphome-components/ ist kein Git-Verzeichnis (unknown)." ;;
esac
```

With this fix, the later `[[ "$sha_zeile" != *"$component_sha"* ]]` comparison can never see an
empty `component_sha`, closing the false-positive path as well.

## Warnings

### WR-01: `tools/component-sha.sh` doesn't guard the dirty-check against a failing `git status`

**File:** `tools/component-sha.sh:59-63`

**Issue:**
```bash
sha="$(git -C "$repo" rev-parse --short=12 HEAD)"
if [[ -n "$(git -C "$repo" status --porcelain)" ]]; then
  sha="${sha}-dirty"
fi
echo "$sha"
```
The script runs under `set -euo pipefail`, but a command substitution embedded inside an `if
[[ ... ]]` condition does not trigger `-e` on failure (this is standard bash behaviour, not a typo
here). If `git -C "$repo" status --porcelain` fails for a transient reason (e.g. a lock file,
racing with a concurrent `git` operation on the same checkout, or a filesystem hiccup) while the
preceding `git rev-parse` succeeded, its output is simply empty, `[[ -n "" ]]` is false, and the
checkout is reported as **clean** — i.e. a `git` failure is silently interpreted as "nothing to
report" instead of "status unknown". Since both `build.sh` (hard abort via its own `-e`) and
`upload.sh` (see CR-01) rely on this tool as the single source of truth for "is the codestate
provable", a silently-dropped dirty flag here would let a genuinely modified child-repo checkout
be flashed and recorded as clean.

**Fix:** Capture the status output and its exit code explicitly:
```bash
sha="$(git -C "$repo" rev-parse --short=12 HEAD)"
if ! status_out="$(git -C "$repo" status --porcelain)"; then
  echo "Fehler: git status in ${repo} fehlgeschlagen." >&2
  exit 3
fi
if [[ -n "$status_out" ]]; then
  sha="${sha}-dirty"
fi
echo "$sha"
```

### WR-02: `build.sh` turns any `component-sha.sh` failure into a hard abort of the entire build, not just the substitution

**File:** `build.sh:97-104`

**Issue:** `component-sha.sh`'s own docstring states the graceful-degradation intent explicitly:
"ein frischer Klon ohne Kind-Repo darf den Build nicht hart brechen" — and that promise is kept
for the one case it special-cases (missing `.git`, prints `unknown`, exits 0). But any *other*
failure of the tool (corrupted `.git`, `git` transiently unavailable, etc.) propagates through
`build.sh`'s `set -euo pipefail` and aborts the *entire* `./build.sh config|compile|upload|run`
invocation — including plain `config`/`compile` runs that have no actual dependency on a resolved
SHA (they would work fine with the YAML's own `component_sha: "unknown"` default, exactly as they
do today when `esphome-components/.git` is altogether absent). This is a narrower, "fail loud"
counterpart to CR-01 rather than a silent-wrong-answer bug, but it means a transient/fixable `git`
problem in the child repo can block compiling firmware that doesn't need the SHA to be resolved at
all, which is a quality/availability regression relative to the tool's own stated contract.

**Fix:** Treat a `tools/component-sha.sh` failure the same as its own "no checkout" case for
build purposes — warn and fall back to no substitution (letting the YAML's `unknown` default
stand) rather than aborting the whole build:
```bash
if [[ ... ]]; then
  if sha="$("${PROJECT_DIR}/tools/component-sha.sh")"; then
    sub_args=( -s component_sha "$sha" )
  else
    echo "Warnung: component_sha konnte nicht ermittelt werden, Substitution entfaellt." >&2
  fi
fi
```

## Info

### IN-01: `tools/component-sha.sh` treats a `.git` *file* (worktree/submodule checkout) as "no checkout"

**File:** `tools/component-sha.sh:54-57`

**Issue:** `[[ ! -d "${repo}/.git" ]]` assumes `.git` is always a directory. For a `git worktree`
or submodule checkout, `.git` is a *file* containing a `gitdir:` pointer, so a perfectly valid
checkout would be reported as `unknown`. In the current setup `esphome-components/` is a plain
clone (verified: `.git` is a directory), so this doesn't bite today, and — unlike WR-01 — it fails
*safe*: `upload.sh`'s existing `unknown` branch correctly refuses the flash (exit 6) rather than
proceeding with a wrong assumption. Worth a one-line note for future portability (e.g. if the
child repo is ever managed as a worktree), not a functional defect today.

**Fix (optional, low priority):** use `git -C "$repo" rev-parse --git-dir` (or `-e` instead of
`-d`) to detect both directory- and file-form `.git` entries.

---

_Reviewed: 2026-08-23_
_Reviewer: Claude (gsd-code-reviewer)_
_Depth: standard_
