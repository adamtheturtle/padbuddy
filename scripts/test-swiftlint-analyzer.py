"""Check module scope, PR range selection, and diagnostic preservation."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]

STUB = r'''#!/usr/bin/env python3
import json, os, pathlib, sys
args = sys.argv[1:]
files = []
for i in range(int(os.environ.get("SCRIPT_INPUT_FILE_LIST_COUNT", "0"))):
    files += pathlib.Path(os.environ[f"SCRIPT_INPUT_FILE_LIST_{i}"]).read_text().splitlines()
for i in range(int(os.environ.get("SCRIPT_INPUT_FILE_COUNT", "0"))):
    files.append(os.environ[f"SCRIPT_INPUT_FILE_{i}"])
fd = os.open(os.environ["TEST_ANALYZER_LOG"], os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
os.write(fd, (json.dumps({"args": args, "files": files}) + "\n").encode())
os.close(fd)
if os.environ.get("TEST_OVERLAP"):
    import time
    module = "--output" in args
    pathlib.Path("module" if module else "imports").touch()
    other = pathlib.Path("imports" if module else "module")
    for _ in range(500):
        if other.exists():
            break
        time.sleep(0.01)
    else:
        sys.exit(3)
if "unused_import" in args and os.environ.get("TEST_IMPORT_FAILURE"):
    sys.exit(1)
if "--output" in args:
    if os.environ.get("TEST_NO_REPORT") == "1":
        sys.exit(2)
    count = int(os.environ.get("TEST_FINDINGS", "0"))
    findings = [{"file": "PadBuddy/First.swift", "line": i + 1, "character": 1,
                 "severity": "error", "reason": "an analyzer finding", "rule_id": "unused_declaration"}
                for i in range(count)]
    pathlib.Path(args[args.index("--output") + 1]).write_text(json.dumps(findings))
    sys.exit(2 if count else 0)
'''


class AnalyzerTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        (self.root / "scripts").mkdir()
        self.script = self.root / "scripts/run-swiftlint-analyzer.sh"
        shutil.copy2(REPO / "scripts/run-swiftlint-analyzer.sh", self.script)
        self.sources = {"PadBuddy/First.swift", "PadBuddy/Views/Other View.swift"}
        for name in self.sources | {"PadBuddyTests/Test.swift"}:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("// initial\n")
        (self.root / ".swiftlint.yml").write_text("included:\n  - PadBuddy\n  - PadBuddyTests\n")
        (self.root / ".swiftlint-analyzer-baseline.json").write_text("[]")
        (self.root / "compiler.log").touch()
        self.tool = self.root / "fake-swiftlint"
        self.tool.write_text(STUB)
        self.tool.chmod(0o755)
        self.log = self.root / "calls.jsonl"
        self.git("init", "-q")
        self.commit("initial")
        self.base = self.git("rev-parse", "HEAD").strip()
        self.env = os.environ.copy()
        for name in ("SWIFTLINT_IMPORT_PLATFORM", "SWIFTLINT_ANALYZE_ALL_IMPORTS", "SWIFTLINT_ANALYZER_DIFF_BASE", "SWIFTLINT_ANALYZER_JOBS"):
            self.env.pop(name, None)
        self.env.update(SWIFTLINT_BIN=str(self.tool), TEST_ANALYZER_LOG=str(self.log))

    def git(self, *args):
        return subprocess.check_output(["git", "-c", "commit.gpgsign=false", "-c", "user.name=Test", "-c", "user.email=test@example.com", *args], cwd=self.root, text=True, stderr=subprocess.DEVNULL)

    def commit(self, message):
        self.git("add", "-A")
        self.git("commit", "-qm", message)

    def run_analyzer(self, **environment):
        self.log.unlink(missing_ok=True)
        return subprocess.run([str(self.script), "compiler.log"], cwd=self.root,
                              env=self.env | environment, capture_output=True, text=True)

    def calls(self):
        calls = [json.loads(line) for line in self.log.read_text().splitlines()]
        return sorted(calls, key=lambda call: "unused_import" in call["args"])

    def test_reuse_only_on_verified_merge_and_still_check_imports(self):
        helper = "scripts/reuse-swiftlint-analysis.sh"
        shutil.copy2(REPO / helper, self.root / helper)
        (self.root / "PadBuddy/First.swift").write_text("// edit\n")
        self.commit("tested")
        tested = self.git("rev-parse", "HEAD").strip()
        gh = self.root / "gh"
        gh.write_text("""#!/bin/sh
case "$2" in
    */pulls) printf '%s\\t%s\\t%s\\n' "$GITHUB_SHA" "$TEST_HEAD" "$TEST_BASE" ;;
    */runs*status=*) exit 1 ;;
    */runs\\?*) echo 17 ;;
    */jobs\\?*) echo "$TEST_STATUS" ;;
    *) exit 1 ;;
esac
""")
        gh.chmod(0o755)
        env = dict(PATH=f"{self.root}:{os.environ['PATH']}", TEST_HEAD=tested,
                   GITHUB_REF="refs/heads/main", GITHUB_REPOSITORY="owner/app",
                   SWIFTLINT_IMPORT_PLATFORM="macos", SWIFTLINT_ANALYZER_DIFF_BASE=self.base)
        for event, base, status, expected in (
                ("push", self.base, "success", 1),
                ("pull_request", self.base, "success", 2),
                ("push", self.base, "failure", 2),
                ("push", tested, "success", 2)):
            with self.subTest(event=event, base=base, status=status):
                result = self.run_analyzer(**env, GITHUB_EVENT_NAME=event, GITHUB_SHA=tested,
                                           TEST_BASE=base, TEST_STATUS=status)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(len(self.calls()), expected)
                self.assertIn("unused_import", self.calls()[-1]["args"])
        (self.root / "PadBuddy/First.swift").write_text("// conflict resolution\n")
        self.commit("merged")
        result = self.run_analyzer(**env, GITHUB_EVENT_NAME="push", TEST_BASE=self.base,
                                   GITHUB_SHA=self.git("rev-parse", "HEAD").strip(), TEST_STATUS="success")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.calls()), 2)

    def test_full_pr_range_and_exact_file_scopes(self):
        for i, name in enumerate(sorted(self.sources)):
            (self.root / name).write_text(f"// changed {i}\n")
            self.commit(f"change {i}")
        result = self.run_analyzer(SWIFTLINT_ANALYZER_DIFF_BASE=self.base)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        self.assertEqual(len(calls), 2)
        self.assertIn("--use-script-input-file-lists", calls[0]["args"])
        expected = {str(self.root / name) for name in self.sources}
        self.assertEqual(set(calls[0]["files"]), expected)
        self.assertEqual(len(calls[0]["files"]), len(expected))
        imports = calls[1:]
        self.assertCountEqual(imports[0]["files"], expected)
        for call in imports:
            self.assertIn("--use-script-input-files", call["args"])
            self.assertIn("unused_import", call["args"])

    def test_docs_only_comparison_skips_analysis(self):
        (self.root / "README.md").write_text("Documentation\n")
        self.commit("docs")
        self.assertEqual(self.run_analyzer(SWIFTLINT_ANALYZER_DIFF_BASE=self.base).returncode, 0)
        self.assertFalse(self.log.exists())
        self.assertEqual(self.run_analyzer().returncode, 0)
        self.assertEqual(len(self.calls()), 1)

    def test_project_and_package_changes_force_module_scan(self):
        project = self.root / "PadBuddy.xcodeproj"
        project.mkdir()
        for path in [project / "project.xcproj", project / "Package.resolved",
                     self.root / ".swiftlint.yml", self.root / ".swiftlint-analyzer-baseline.json"]:
            before = self.git("rev-parse", "HEAD").strip()
            path.write_text("changed")
            self.commit(path.name)
            result = self.run_analyzer(SWIFTLINT_ANALYZER_DIFF_BASE=before)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("unused_declaration", self.calls()[0]["args"])

    def test_deletion_forces_module_scan(self):
        (self.root / sorted(self.sources)[0]).unlink()
        self.commit("delete")
        result = self.run_analyzer(SWIFTLINT_ANALYZER_DIFF_BASE=self.base)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.calls()), 1)

    def test_import_batches_analyze_each_changed_file_once(self):
        paths = [self.root / f"PadBuddy/Test {i}.swift" for i in range(33)]
        for path in paths:
            path.touch()
        self.commit("batch")
        result = self.run_analyzer(SWIFTLINT_ANALYZER_DIFF_BASE=self.base)
        self.assertEqual(result.returncode, 0, result.stderr)
        batches = self.calls()[1:]
        self.assertEqual(len(batches), 3)
        self.assertCountEqual([f for call in batches for f in call["files"]], list(map(str, paths)))

    def test_platform_imports_partition_the_diff_without_splitting_the_module(self):
        phone = self.root / "PadBuddy/Phone View.swift"
        phone.write_text("// Header\n\n#if os(iOS)\nimport SwiftUI\n#endif\n")
        mixed = self.root / "PadBuddy/Mixed.swift"
        mixed.write_text("#if os(iOS)\nimport UIKit\n#else\nimport AppKit\n#endif\n")
        shared = self.root / "PadBuddy/Shared.swift"
        shared.write_text("#if os(iOS)\nimport UIKit\n#endif\nimport Foundation\n")
        self.commit("platform imports")
        for platform, expected in [("macos", [mixed, shared]), ("ios", [phone])]:
            result = self.run_analyzer(SWIFTLINT_IMPORT_PLATFORM=platform, SWIFTLINT_ANALYZER_DIFF_BASE=self.base)
            self.assertEqual(result.returncode, 0, result.stderr)
            calls = self.calls()
            if platform == "macos":
                module = calls.pop(0)
                self.assertIn("unused_declaration", module["args"])
                self.assertIn(str(phone), module["files"])
            self.assertEqual(len(calls), 1)
            self.assertIn("unused_import", calls[0]["args"])
            self.assertCountEqual(calls[0]["files"], list(map(str, expected)))

    def test_extension_sources_are_shipping_inputs(self):
        for folder in ["WatchApp", "RecentPadsWidget"]:
            before = self.git("rev-parse", "HEAD").strip()
            path = self.root / folder / "Widget.swift"
            path.parent.mkdir()
            path.touch()
            self.commit(folder)
            result = self.run_analyzer(SWIFTLINT_ANALYZER_DIFF_BASE=before)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn(str(path), self.calls()[0]["files"])
            self.assertEqual(self.calls()[1]["files"], [str(path)])

    def test_full_import_audit_includes_unchanged_shipping_files(self):
        result = self.run_analyzer(SWIFTLINT_ANALYZE_ALL_IMPORTS="1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual({path for call in self.calls()[1:] for path in call["files"]},
                         {str(self.root / name) for name in self.sources})

    def test_default_workers_overlap_imports_with_the_module(self):
        (self.root / sorted(self.sources)[0]).write_text("// changed\n")
        self.commit("change source")
        result = self.run_analyzer(TEST_OVERLAP="1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.calls()), 2)

    def test_import_failures_and_module_status_survive_both_worker_modes(self):
        (self.root / sorted(self.sources)[0]).write_text("// changed\n")
        self.commit("change source")
        for workers in ("1", "4"):
            with self.subTest(workers=workers):
                result = self.run_analyzer(SWIFTLINT_ANALYZER_JOBS=workers, TEST_IMPORT_FAILURE="1")
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(len(self.calls()), 2)
                result = self.run_analyzer(SWIFTLINT_ANALYZER_JOBS=workers, TEST_IMPORT_FAILURE="1",
                                           TEST_FINDINGS="1")
                self.assertEqual(result.returncode, 2)
                self.assertIn("an analyzer finding", result.stdout)
                self.assertEqual(len(self.calls()), 1 if workers == "1" else 2)

    def test_invalid_base_fails_before_analyzer_runs(self):
        result = self.run_analyzer(SWIFTLINT_ANALYZER_DIFF_BASE="missing-reference")
        self.assertEqual(result.returncode, 64)
        self.assertIn("cannot resolve", result.stderr)
        self.assertFalse(self.log.exists())

    def test_invalid_worker_limits_fail_before_analyzer_runs(self):
        for count in ("", "0", "-1", "65", "many"):
            with self.subTest(count=count):
                result = self.run_analyzer(SWIFTLINT_ANALYZER_JOBS=count)
                self.assertEqual(result.returncode, 64)
                self.assertFalse(self.log.exists())

    def test_every_finding_and_failure_status_is_preserved(self):
        result = self.run_analyzer(TEST_FINDINGS="12")
        self.assertEqual(result.returncode, 2)
        self.assertEqual(sum(line.startswith("PadBuddy/First.swift:") for line in result.stdout.splitlines()), 12)
        self.assertEqual(len(self.calls()), 2)

    def test_a_failed_analyzer_cannot_reuse_a_stale_report(self):
        report = self.root / "swiftlint-analyzer-findings.json"
        report.write_text("stale report")
        result = self.run_analyzer(TEST_NO_REPORT="1")
        self.assertEqual(result.returncode, 2)
        self.assertNotIn("stale report", result.stdout)
        self.assertFalse(report.exists())


if __name__ == "__main__":
    unittest.main()
