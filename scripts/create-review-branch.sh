#!/usr/bin/env bash
#
# create-review-branch.sh — creates the review branch for the current
# feature branch in the current checkout (no worktree), switches to it, and
# prints its name and the branch it was cut from.
#
# The review branch starts at the feature branch's current tip. The name
# matches the one create-review-worktree.sh derives, `review/<name>`.
set -euo pipefail

branch="$(git branch --show-current)"
if [ -z "$branch" ]; then
  echo "error: not on a branch (detached HEAD?)" >&2
  exit 1
fi

name="$(sed 's/^worktree-//' <<<"$branch" | tr '/+' '--')"
review_branch="review/${name}"

git switch -c "$review_branch"

echo "branch=$review_branch"
echo "origin=$branch"
"$(dirname "$0")/track-review-branch.sh" "$review_branch" "$branch"
