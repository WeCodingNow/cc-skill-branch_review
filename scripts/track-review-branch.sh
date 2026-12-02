#!/usr/bin/env bash
#
# track-review-branch.sh <review-branch> <feature-branch> — registers the
# review branch with git-spice, stacked on the feature branch it was cut
# from.
#
# Tracking happens only when git-spice is installed, the repository is
# initialized for it, and the feature branch is known to it (tracked, or
# the trunk). Otherwise the script does nothing. It always exits 0 on a
# skip and prints one `git_spice=` line saying what happened, so the
# caller's output shows the outcome either way.
set -euo pipefail

review_branch="${1:?usage: track-review-branch.sh <review-branch> <feature-branch>}"
feature_branch="${2:?usage: track-review-branch.sh <review-branch> <feature-branch>}"

if ! command -v git-spice >/dev/null 2>&1; then
  echo "git_spice=skipped (git-spice not installed)"
  exit 0
fi

# Fails when the repository is not initialized for git-spice.
if ! spice_json="$(git-spice log short --all --json --no-prompt 2>/dev/null)"; then
  echo "git_spice=skipped (repository not tracked by git-spice)"
  exit 0
fi

# Every line is one branch, tracked or trunk; ups/down mention others, so
# match the line's own top-level name.
if ! grep -qF "{\"name\":\"$feature_branch\"" <<<"$spice_json"; then
  echo "git_spice=skipped ($feature_branch is not tracked by git-spice)"
  exit 0
fi

git-spice branch track --no-prompt --base "$feature_branch" "$review_branch" >&2
echo "git_spice=tracked ($review_branch on $feature_branch)"
