#!/usr/bin/env bash
#
# Run SwiftLint's compiler-backed rules against the shipping targets.
#
# `unused_declaration` needs the complete module to understand cross-file
# references, so it must never be narrowed to changed files. `unused_import` is
# file-local and expensive; CI runs it only on Swift files changed by the current
# pull request or push. Set SWIFTLINT_ANALYZE_ALL_IMPORTS=1 for a deliberate full
# import audit.
#
# Every shipping source root is analyzed, not just the app: the widget and watch
# extensions ship too, and excluding them meant dead code and stale imports there were
# never reported even when their compiler log was available (issue #4625).

set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <xcodebuild-compiler-log>" >&2
  exit 64
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
compiler_log="$1"
if [[ "$compiler_log" != /* ]]; then
  compiler_log="$PWD/$compiler_log"
fi
swiftlint_bin="${SWIFTLINT_BIN:-swiftlint}"
parallel_jobs="${SWIFTLINT_ANALYZER_JOBS-4}"
# Validated up front: an empty, negative, non-numeric, or zero value reached `xargs` and
# failed there with a tool-specific diagnostic, after the expensive whole-module analysis
# had already run (issue #4626). `-P 0` means "unlimited" on GNU xargs and is an error on
# BSD, so it is rejected rather than being silently platform-dependent.
if [[ ! "$parallel_jobs" =~ ^[1-9][0-9]*$ ]] || (( parallel_jobs > 64 )); then
  echo "error: SWIFTLINT_ANALYZER_JOBS must be an integer from 1 to 64, got '$parallel_jobs'" >&2
  exit 64
fi

# Shipping source roots. A root that does not exist is skipped so this keeps working if a
# target is removed.
analyzer_roots=()
for candidate in PadBuddy RecentPadsWidget WatchApp; do
  [[ -d "$repo_root/$candidate" ]] && analyzer_roots+=("$candidate")
done
if [[ "${#analyzer_roots[@]}" -eq 0 ]]; then
  echo "error: no shipping source roots found to analyze" >&2
  exit 66
fi
baseline="$repo_root/.swiftlint-analyzer-baseline.json"

cd "$repo_root"

if [[ ! -f "$compiler_log" ]]; then
  echo "error: SwiftLint compiler log does not exist: $compiler_log" >&2
  exit 66
fi

if [[ ! -f "$baseline" ]]; then
  echo "error: SwiftLint analyzer baseline does not exist: $baseline" >&2
  exit 66
fi

diff_base=""
if [[ "${SWIFTLINT_ANALYZE_ALL_IMPORTS:-0}" != "1" ]]; then
  if [[ -n "${SWIFTLINT_ANALYZER_DIFF_BASE:-}" ]]; then
    if ! git rev-parse --verify "${SWIFTLINT_ANALYZER_DIFF_BASE}^{commit}" >/dev/null 2>&1; then
      echo "error: cannot resolve SWIFTLINT_ANALYZER_DIFF_BASE: $SWIFTLINT_ANALYZER_DIFF_BASE" >&2
      exit 64
    fi
    if ! diff_base="$(git merge-base "$SWIFTLINT_ANALYZER_DIFF_BASE" HEAD)"; then
      echo "error: analyzer base and HEAD have no common history" >&2
      exit 64
    fi
  elif git rev-parse --verify HEAD^ >/dev/null 2>&1; then
    diff_base="HEAD^"
  fi
fi

rm -f "$repo_root/swiftlint-analyzer-findings.json"
# Only an explicit CI comparison can skip the module scan. Compare all
# shipping roots together, including deletions, configuration and dependencies.
# Local runs without a base and full import audits always analyze the module.
if [[ -n "$diff_base" && -n "${SWIFTLINT_ANALYZER_DIFF_BASE:-}" ]] &&
    git diff --quiet "$diff_base" HEAD -- \
      PadBuddy RecentPadsWidget WatchApp \
      '*.xcconfig' '*.xcodeproj/*' '*.xcworkspace/*' 'Package.*' '*/Package.*' '*.plist' '*.entitlements' \
      '.swiftlint*' .xcode-version .github/workflows/ci.yml scripts/run-swiftlint-analyzer.sh scripts/reuse-swiftlint-analysis.sh; then
  echo "SwiftLint analyzer: shipping sources and analysis inputs are unchanged"
  exit 0
fi

temporary_directory="$(mktemp -d)"
# SwiftLint recognizes file lists by their .xcfilelist extension.
module_files="$temporary_directory/shipping.xcfilelist"
changed_files="$temporary_directory/changed"
trap 'rm -f "$module_files" "$changed_files"; rmdir "$temporary_directory"' EXIT

# CI runs the module rules once, then each platform checks its own imports.
# A local invocation with one compiler log retains the complete file list.
platform="${SWIFTLINT_IMPORT_PLATFORM:-all}"
case "$platform" in
  all|macos|ios) ;;
  *) echo "error: unexpected import platform: $platform" >&2; exit 64 ;;
esac

if [[ "${SWIFTLINT_ANALYZE_ALL_IMPORTS:-0}" == "1" ]]; then
  find "${analyzer_roots[@]}" -name '*.swift' -print0 > "$changed_files"
elif [[ -n "$diff_base" ]]; then
  while IFS= read -r -d '' source_file; do
    if [[ "$source_file" == *.swift && -f "$source_file" ]]; then
      printf '%s\0' "$source_file"
    fi
  done < <(git diff --name-only --diff-filter=ACMR -z "$diff_base" HEAD -- "${analyzer_roots[@]}") > "$changed_files"
else
  echo "warning: no parent commit is available; analyzing imports in every shipping source file" >&2
  find "${analyzer_roots[@]}" -name '*.swift' -print0 > "$changed_files"
fi

if [[ "$platform" != all && -s "$changed_files" ]]; then
  # A macOS cursor lookup on an inactive iOS import can stall SourceKit.
  # Only move unambiguous whole-file guards. Mixed sources stay on macOS.
  python3 - "$changed_files" "$platform" <<'PYIMPORTS'
import os
from pathlib import Path
import sys


def ios_only(path):
    lines = [line.strip() for line in path.read_text().splitlines()
             if line.strip() and not line.lstrip().startswith("//")]
    return (lines[:1] == ["#if os(iOS)"] and lines[-1:] == ["#endif"]
            and not any(line.startswith(("#if", "#else", "#endif")) for line in lines[1:-1]))


manifest = Path(sys.argv[1])
ios = sys.argv[2] == "ios"
paths = manifest.read_bytes().split(b"\0")
manifest.write_bytes(b"".join(path + b"\0" for path in paths
                              if path and ios_only(Path(os.fsdecode(path))) == ios))
PYIMPORTS
fi

analyze_module() {
  # Positional paths are combined with the normal config's `included` roots:
  # passing three roots expanded the app's file list three times, and passing
  # one changed file expanded it again for every import check. Script inputs
  # preserve the exact shipping-module and file-local scopes intended here.
  for source_root in "${analyzer_roots[@]}"; do
    find "$repo_root/$source_root" -name '*.swift' -print
  done > "$module_files"

  analyzer_status=0
  SCRIPT_INPUT_FILE_LIST_COUNT=1 SCRIPT_INPUT_FILE_LIST_0="$module_files" \
    "$swiftlint_bin" analyze --use-script-input-file-lists \
    --only-rule unused_declaration \
    --only-rule capture_variable \
    --only-rule typesafe_array_init \
    --baseline "$baseline" \
    --strict \
    --compiler-log-path "$compiler_log" \
    --reporter json \
    --output "$repo_root/swiftlint-analyzer-findings.json" \
    --quiet || analyzer_status=$?

  # GitHub retains only ten error annotations per step. Print every location as
  # plain text too, so the job log keeps the complete report without a workflow
  # permission change or another compiler analysis pass.
  if [[ -s "$repo_root/swiftlint-analyzer-findings.json" ]]; then
    python3 - "$repo_root/swiftlint-analyzer-findings.json" <<'PYREPORT'
import json
import sys


def escape(value, *, property=False):
    value = str(value).replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    return value.replace(":", "%3A").replace(",", "%2C") if property else value


with open(sys.argv[1]) as report:
    for finding in json.load(report):
        path = finding["file"]
        line = finding["line"]
        column = finding.get("character", 1)
        level = finding["severity"].lower()
        message = f'{finding["reason"]} ({finding["rule_id"]})'
        print(f"{path}:{line}:{column}: {level}: {message}")
        print(f"::{level} file={escape(path, property=True)},line={line},col={column}::{escape(message)}")
PYREPORT
  fi
  if [[ "$analyzer_status" -ne 0 ]]; then
    return "$analyzer_status"
  fi
}

analyze_imports() {
  if [[ ! -s "$changed_files" ]]; then
    echo "SwiftLint unused-import analysis: no changed shipping Swift files"
    return 0
  fi

  export SWIFTLINT_ANALYZER_BIN="$swiftlint_bin"
  export SWIFTLINT_ANALYZER_COMPILER_LOG="$compiler_log"

  # Parse the compiler log once per batch, preserving exact input paths.
  # shellcheck disable=SC2016 # Variables expand in the nested bash process.
  xargs -0 -n 16 -P "$parallel_jobs" bash -c '
    export SCRIPT_INPUT_FILE_COUNT="$#"
    i=0
    for file in "$@"; do
      export "SCRIPT_INPUT_FILE_$i=$PWD/$file"
      i=$((i + 1))
    done
    "$SWIFTLINT_ANALYZER_BIN" analyze --use-script-input-files \
      --only-rule unused_import \
      --strict \
      --compiler-log-path "$SWIFTLINT_ANALYZER_COMPILER_LOG" \
      --reporter github-actions-logging \
      --quiet
  ' _ < "$changed_files"
}

if [[ "$platform" == ios ]] || {
  [[ "$platform" == macos && -n "$diff_base" && -n "${SWIFTLINT_ANALYZER_DIFF_BASE:-}" ]] &&
    bash scripts/reuse-swiftlint-analysis.sh
}; then
  analyze_imports
  exit 0
fi

# The module scan needs all declarations together. Independent import batches
# can use the remaining workers while that scan runs. Keep one-worker runs
# serial and preserve the module exit status even if both scans fail.
if [[ "$parallel_jobs" -eq 1 || ! -s "$changed_files" ]]; then
  analyze_module
  analyze_imports
else
  analyze_module &
  module_pid=$!
  parallel_jobs=$((parallel_jobs - 1))
  import_status=0
  analyze_imports || import_status=$?
  wait "$module_pid"
  exit "$import_status"
fi
