# Testing Patterns

**Analysis Date:** 2026-08-23

## Test Framework

**Runner:**
- Bash shell scripts (`.sh`) as primary test harness
- Python 3 for test logic and data processing
- C++ test compilation with GCC/g++ for unit tests
- No centralized test framework (pytest, Jest, etc.)

**Test Discovery:**
- Tests in `tests/` directory at repo root (11 test files total)
- Tests in `esphome-components/tests/` for component-specific tests
- Naming pattern: `*_test.sh` or `*_selftest.sh`

**Run Commands:**
```bash
# Individual test
tests/hid_coverage_test.sh

# All tests (manual)
for f in tests/*_test.sh; do "$f"; done

# With error checking
bash -c 'for f in tests/*_test.sh esphome-components/tests/*.sh; do echo "Running $f..."; "$f" || exit 1; done'
```

**Assertions:**
- Shell scripts: Direct comparison or test exit codes
- Python: Standard comparison in embedded test blocks
- C++ test harnesses: Custom `expect()` function with output

## Test File Organization

**Location:**
- Co-located: Tests in `tests/` directory (not alongside source)
- Root tests: Integration/system-level tests
- Component tests: Under `esphome-components/` (if any present)

**Naming:**
- Pattern: `{component}_{aspect}_test.sh`
- Examples:
  - `hid_coverage_test.sh` - HID protocol coverage audit
  - `nut_split_args_test.sh` - NUT server string parsing
  - `nut_client_timeout_test.sh` - NUT client timeout behavior
  - `parse_hid_rdesc_test.sh` - HID report descriptor parsing
  - `build_sh_test.sh` - Build script behavior
  - `static_init_no_logging_test.sh` - Logging safety checks

**Structure:**
```
tests/
├── _test.sh                    # Executable test scripts
├── hid_coverage.py             # Python test logic
├── fixtures/                   # Test data
│   ├── eaton-ellipse-eco.rdesc.hex
│   ├── hid-coverage-eaton-ellipse-eco.tsv
│   └── ...
└── __pycache__/                # Generated Python cache
```

## Test Structure

**Bash Test Pattern:**
```bash
#!/usr/bin/env bash
# Test description and purpose (German preferred)
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Find sources
source="${ROOT}/path/to/component"

# Early validation
if [[ ! -f "$source" ]]; then
  echo "FAIL - Quelltext fehlt: ${source}"
  exit 1
fi

# Main test logic
if command_succeeded; then
  echo "OK - Test description"
  exit 0
else
  echo "FAIL - Reason for failure"
  exit 1
fi
```

**Test Output Patterns:**
- `FAIL - <reason>` - Test failed (exit 1)
- `SKIP - <reason>` - Test skipped (exit 0)
- `OK - <description>` - Test passed (exit 0)

**Exit Codes:**
- `0` - Test passed (or skipped)
- `1` - Logical test failure
- Other (2+) - Test infrastructure error (e.g., signal crash, sanitizer abort)

## Test Types

**1. Coverage Audits**
- File: `hid_coverage_test.sh`, `hid_coverage.py`
- Purpose: Verify all HID report descriptors mapped to NUT variables and ESPHome entities
- Scope: Without hardware, without network, without ESPHome
- Data source: `tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv` (TSV table)
- Checks:
  - Every table row has implementation target (NUT var or entity)
  - Every whitelist entry has corresponding table row
  - No placeholder descriptions (skeleton entries not finalized)
- Output: Percentage coverage, failure list

**2. Configuration Validation**
- File: `validate_configs.sh`
- Purpose: Verify YAML configs parse and expand correctly
- Uses ESPHome config validation command
- Reports errors in YAML structure

**3. Protocol/Parser Tests**
- File: `parse_hid_rdesc_test.sh`, `nut_split_args_test.sh`
- Purpose: Unit tests for parsing logic
- Embedded test implementation in shell script or Python
- Compiles synthetic test data and validates parser output
- Example (parse_hid_rdesc_test.sh):
  ```python
  # Embedded Python test logic validates parser with synthetic HID descriptors
  SYNTH = bytes([...])  # Synthetic HID report descriptor
  usages = mod.parse(SYNTH)
  check("zwei Usages erkannt", len(usages), 2)  # Assert usage count
  ```

**4. Undefined Behavior Detection**
- File: `nut_split_args_test.sh`
- Purpose: Detect UB in C++ string handling
- Method:
  1. Extract function from source (via Python)
  2. Compile as standalone test with sanitizers
  3. Pass potentially-crashing inputs
  4. Check for crashes or sanitizer violations
- Compiler flags: `-D_GLIBCXX_ASSERTIONS -fsanitize=undefined -fno-sanitize-recover=all`

**5. Static Analysis**
- File: `static_init_no_logging_test.sh`
- Purpose: Verify no logging happens during static initialization
- Scope: C++ component code only
- Method: Regex scan for `ESP_LOG*` calls in constructors and file-scope initializers
- Rationale: Static ctors run before logger setup; logging would crash device boot

**6. Build Validation**
- File: `build_sh_test.sh`, `build_sh_no_orphan_test.sh`
- Purpose: Test build script commands and side effects
- Checks: Commands execute, cleanup runs, Docker containers removed, etc.

## Mocking

**Framework:** None (no mocking library present)

**Patterns:**
- Simulation mode: `UpsHidComponent::set_simulation_mode(true)` in code
- Fixture data: Pre-recorded HID report descriptors in `tests/fixtures/`
- Stubbed transport: `TransportSimulation` class for protocol testing without hardware

**What to Mock:**
- USB/HID hardware layer (use `TransportSimulation`)
- Network/NUT client responses (fixture responses in test data)
- Timer and millis() behavior (test fixtures use relative time)

**What NOT to Mock:**
- Parsing logic (test with real algorithms)
- String handling (test with real UTF-8, edge cases)
- Memory/sanitizer checks (let real compilers detect issues)

## Fixtures and Factories

**Test Data:**
- Location: `tests/fixtures/`
- Files:
  - `eaton-ellipse-eco.rdesc.hex` - Real HID report descriptor (hex dump)
  - `hid-coverage-eaton-ellipse-eco.tsv` - Coverage table (report ID → usage → entity)
  - Other device-specific descriptors as added

**Data Format:**
- HID report descriptors: Hex byte sequences (e.g., `0x05, 0x84`)
- Coverage table: TSV (tab-separated values) with 7 columns:
  ```
  hid_usage\treport_id\tups_hid_field\tnut_var\tesphome_entity\tstatus\tbegruendung
  ```
- Status values: `exportiert` (exported), `offen` (open), `ausgelassen` (skipped)

**Fixture Usage:**
```bash
TABLE="${ROOT}/tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv"
python3 "${ROOT}/tests/hid_coverage.py" --root "$ROOT" --table "$TABLE"
```

## Coverage

**Requirements:** None enforced (no CI gating present)

**Current State:**
- HID protocol coverage: Tracked in `hid-coverage-eaton-ellipse-eco.tsv` (11+ entities)
- Component functionality: Covered by `hid_coverage_test.sh`, `parse_hid_rdesc_test.sh`, `nut_*_test.sh`
- Build/configuration: Validated by `validate_configs.sh`, `build_sh_test.sh`
- Static safety: Checked by `static_init_no_logging_test.sh`

**View Coverage:**
```bash
# Coverage audit output
tests/hid_coverage_test.sh | grep -E "OK|FAIL"

# Check what's mapped
grep "exportiert" tests/fixtures/hid-coverage-eaton-ellipse-eco.tsv | wc -l
```

**Not Tested:**
- Full integration with real hardware (requires physical UPS device)
- End-to-end firmware upload (OTA tested via `upload.sh`, but no CI automation)
- Real-time timing under load
- Multi-client NUT server stress

## Test Types and Scope

**Unit Tests:**
- Scope: Single function or class method
- Examples: `split_args()` string parsing, HID parser
- Framework: Embedded C++ or Python test code
- No external dependencies

**Integration Tests:**
- Scope: Component communication (protocol + transport, or multiple protocols)
- Examples: `parse_hid_rdesc_test.sh` with synthetic descriptors
- Framework: Bash + Python test harnesses
- External: Fixture data files

**System Tests:**
- Scope: Full configuration validation
- Examples: `validate_configs.sh` checks YAML → expanded config
- Requires: ESPHome tooling

**E2E Tests:**
- Framework: None (manual testing with real devices required)
- Would test: Device enumeration, protocol detection, full polling cycle
- Current limitation: No CI/CD pipeline to run automated E2E tests

## Common Patterns

**Error Testing:**
```bash
# Bash test pattern
expect() {
  local input="$1" want="$2" label="$3"
  local got=$(your_function "$input")
  if [[ "$got" == "$want" ]]; then
    echo "ok   - $label"
  else
    echo "FAIL - $label: '$got' != '$want'"
    return 1
  fi
}

# Usage
expect "input" "expected_output" "test description"
```

**Memory Safety Testing:**
```bash
# Compile with sanitizers
g++ -std=gnu++17 \
    -D_GLIBCXX_ASSERTIONS \
    -fsanitize=undefined \
    -fno-sanitize-recover=all \
    -o test_binary test_code.cpp

# Run and check
if ./test_binary; then
  echo "OK - No UB detected"
else
  echo "FAIL - Undefined behavior detected"
  exit 1
fi
```

**Temporary File Handling:**
```bash
# Create temp directory
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Use for intermediate files
python3 extract.py > "$work/output.txt"
g++ -I"$work" -o "$work/test" test.cpp
"$work/test"
```

**Subprocess Error Capture:**
```bash
# Capture stderr
if ! g++ -c source.cpp 2>"$work/build.log"; then
  echo "FAIL - Compilation error:"
  tail -20 "$work/build.log"
  exit 1
fi
```

## Special Test Considerations

**No Hardware Required:**
- All tests run on host machine without device
- Fixture-based testing (pre-recorded HID descriptors)
- Simulation mode for protocol testing

**ESPHome-Aware:**
- Some tests depend on ESPHome installation (e.g., `validate_configs.sh`)
- Others are standalone (e.g., `parse_hid_rdesc_test.sh`)
- Graceful degradation: Tests SKIP if ESPHome not available

**Docker-Safe:**
- Tests compatible with containerized execution
- No host-specific assumptions
- Use of `mktemp` for cross-platform temp files

**Language:**
- Test descriptions in German (matching codebase)
- Output messages: "FAIL", "OK", "SKIP" (fixed English)

## CI/CD

**Current State:** No automated CI pipeline present

- No `.github/workflows/`, `.gitlab-ci.yml`, or `.travis.yml`
- Tests runnable manually via shell scripts
- No gating on test results (pre-commit hooks not configured)

**To Run All Tests Manually:**
```bash
#!/bin/bash
set -e
cd /home/claude/eaton
for test in tests/*_test.sh esphome-components/tests/*.sh 2>/dev/null; do
  echo "Running $test..."
  "$test" || exit 1
done
echo "All tests passed"
```

**Future CI Considerations:**
- GitHub Actions workflow would run `tests/*_test.sh`
- Each commit should pass `validate_configs.sh` and `static_init_no_logging_test.sh` at minimum
- Full coverage audit (`hid_coverage_test.sh`) on release branches

---

*Testing analysis: 2026-08-23*
