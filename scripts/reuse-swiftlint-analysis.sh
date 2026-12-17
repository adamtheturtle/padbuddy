#!/usr/bin/env bash
# A merge can have new conflict resolutions or a different base. Only reuse
# the whole-module pass when the pull request tested this exact source tree.
# The caller still checks imports against the actual push diff.
set -euo pipefail

[[ "${GITHUB_EVENT_NAME:-}" == push && "${GITHUB_REF:-}" == refs/heads/main ]] || exit 1
[[ "$(git rev-parse HEAD)" == "$GITHUB_SHA" ]] || exit 1
repo="repos/$GITHUB_REPOSITORY"
head=$(gh api "$repo/commits/$GITHUB_SHA/pulls" --jq \
  '.[] | select(.merged_at and .base.ref == "main" and .head.repo.full_name == .base.repo.full_name) | [.merge_commit_sha, .head.sha, .base.sha] | @tsv' |
  awk -v sha="$GITHUB_SHA" -v base="$SWIFTLINT_ANALYZER_DIFF_BASE" '$1 == sha && $3 == base {print $2}')
[[ "$head" =~ ^[0-9a-f]{40}$ ]] || exit 1
git merge-base --is-ancestor "$SWIFTLINT_ANALYZER_DIFF_BASE" "$head"
[[ "$(git rev-parse "$head^{tree}")" == "$(git rev-parse 'HEAD^{tree}')" ]] || exit 1
# Filtering by status=success can omit a just-completed successful run.
# Fetch the latest run for this commit and verify its conclusion directly.
run=$(gh api "$repo/actions/workflows/ci.yml/runs?event=pull_request&head_sha=$head&per_page=1" \
  --jq '.workflow_runs[0] | select(.conclusion == "success") | .id')
[[ "$run" =~ ^[0-9]+$ ]] || exit 1
passed=$(gh api "$repo/actions/runs/$run/jobs?per_page=100" --jq \
  '.jobs[] | select(.name == "Build (macOS)" and .conclusion == "success") |
   .steps[] | select(.name == "SwiftLint analyzer rules" and .conclusion == "success") | .conclusion')
[[ "$passed" == success ]] || exit 1
echo "Reusing successful SwiftLint module analysis from run $run for the identical tree."
