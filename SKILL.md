---
name: branch-review
description: Defines what a "branch review" is (the diff of the current branch against its base branch, not the whole codebase) and the expected output format for one — review files written directly under `.review/` (one review per branch), findings rated on consequence and likelihood and split across files, clickable relative links, self-contained explanations. The analysis itself is done by parallel subagents, one per angle (bugs, refactoring, style/docs). The review ends when its specs are committed; fixing the findings is a separate task the user asks for.
# disable-model-invocation: true
allowed-tools:
  - Bash(git diff *)
  - Bash(git log *)
  - Bash(git rev-parse *)
  - Bash(git branch --show-current)
  - Bash(ls *)
  - Bash(test *)
  - Bash(echo *)
  - Bash(mkdir -p .review)
  - Bash(*/.claude/skills/branch-review/scripts/review-diff-range.sh)
  - Bash(*/.claude/skills/branch-review/scripts/create-review-worktree.sh)
  - Bash(*/.claude/skills/branch-review/scripts/create-review-branch.sh)
hooks:
  Stop:
    - hooks:
        - type: command
          command: ${HOME}/.claude/skills/branch-review/hooks/ensure-review-specs.sh
---

# Branch review: scope and output format

A **branch review** is scoped to the diff between the current branch and
its base branch — never the whole codebase as it stands on the branch.
Reviewing the whole codebase requires saying so explicitly; it's a
different, much larger task than a branch review.

**One branch = one review.** A branch review lives on its own review branch,
cut from the feature branch's current tip, and its findings go in that
branch's `.review/`.

**The review worktree is optional; the review branch is not.** Before creating
anything, find out whether the review needs a worktree. If the user's request
already says (for example "review in a worktree", or "review here"), follow
it. Otherwise ask with `AskUserQuestion`, offering "Review branch in the
current checkout" (recommended) and "Review branch in a separate worktree",
and wait for the answer. Do not assume either answer.

Without a worktree, create just the review branch in the current checkout,
and switch to it:
```sh
${CLAUDE_SKILL_DIR}/scripts/create-review-branch.sh
```
It prints `branch=` and `origin=` (the feature branch). Then skip to the
`.review` `mkdir` below.

Both creation scripts also register the review branch with git-spice,
stacked on the feature branch, when git-spice is installed, the repository
is initialized for it and the feature branch is tracked (or is the trunk).
The last output line, `git_spice=`, says whether the branch was tracked or
skipped and why. Do not run `git-spice branch track` yourself.

With a worktree:
A branch review is normally invoked from inside the feature branch's own
worktree — and `EnterWorktree` refuses to create a *new* worktree while a
worktree session is already active. Work around this by creating the review
worktree manually, while still checked out on the feature branch, so it
branches from the feature branch's current tip with nothing further to fix up.

`git worktree add`'s path is relative to CWD, and CWD here is already the
feature branch's own worktree — a bare relative path would nest the review
worktree inside *that* worktree's `.claude` dir instead of alongside every
other worktree. Create it with:
```sh
${CLAUDE_SKILL_DIR}/scripts/create-review-worktree.sh
```
This resolves the main repo root via `--git-common-dir` (always the shared
main `.git` dir, regardless of which worktree you're in) and creates the
worktree there instead of under CWD, then prints `path=` and `branch=`.
Switch the session into it with `EnterWorktree`'s `path` parameter (the
printed `path=` value, not `name`) — that works even from inside another
worktree session:
```
EnterWorktree({ path: "<path= value printed above>" })
```
Before beginning to conduct the review (after entering the worktree, if one
was created, or switching to the review branch), if `.review` does not exist, create it:
```sh
mkdir -p .review
```

**A branch review ends when its specs are committed.** Writing the review
is the entire task: commit `.review/` on the review branch (without a
worktree, commit only where the git rules allow committing without
asking, and otherwise leave the specs uncommitted), report to
the user what was found, and end the turn there. Fixing the findings is a
separate task on the same branch, and the user starts it — a review that
was asked for is not also a request to fix anything. This holds however
small, obvious, or safe an individual fix looks, and whether or not the
user is likely to want it: an unrequested fix costs the user the chance to
read the findings and decide which ones to act on, and on which terms.
`Fixing the findings` below describes that later task; do not act on it
until the user asks for it.

**Only `.review/` matters for the branch review**. The review branch can be
branched off the feature branch at any point, and a review is not always made
at the end of developing a feature — so there is no need to ensure that all
_other_ specs are handled; only the documents in `.review/`, which the review
itself creates, are the review's responsibility.

- [This review](#this-review)
- [Core Principles](#core-principles)
- [Output location and format](#output-location-and-format)
  - [`00-overview.md`](#00-overviewmd)
  - [`01-bugs.md`](#01-bugsmd)
  - [`02-refactoring.md`](#02-refactoringmd)
  - [`03-style-docs.md`](#03-style-docsmd)
- [How to write each issue](#how-to-write-each-issue)
  - [Rating guidelines](#rating-guidelines)
  - [Issue IDs](#issue-ids)
- [Clickable link format](#clickable-link-format)
- [Self-contained explanations](#self-contained-explanations)
- [Review completeness checklist](#review-completeness-checklist)
- [Fixing the findings](#fixing-the-findings)

## This review

Current branch: !`git branch --show-current`

Existing `.review/`: !`test -d .review && echo "present — a review already exists on this branch; you're revising it" || echo "none yet — this will be a fresh review"`

Resolve the base branch and the diff range with:

```sh
${CLAUDE_SKILL_DIR}/scripts/review-diff-range.sh
```

Where git-spice tracks the repository, the base is the declared downstack
base of the nearest tracked branch that HEAD contains — the branch under
review when it is tracked itself, or the feature branch a review branch was
cut from. Otherwise the base is the first of `dev` → `main` → `master` that
exists (the worktree → dev → main convention — `dev` is the shared
integration branch). The script prints the resolved base, how it was
resolved, the commit log, and a diffstat for the range.

Do the analysis with parallel subagents, one per angle, each given the
resolved diff range above and told to read every changed file in full (not
just the diff). One subagent per angle, run concurrently:

- **Bugs** — logic errors, missing functionality, incorrect behavior,
  contract violations, silent failures, misleading error messages
- **Refactoring** — duplication, naming issues, missing-but-not-broken
  features, architecture suggestions, missing background tasks
- **Style & docs** — typos, dead code, doc comment errors, missing Debug
  impls, style inconsistencies

Wait for all three subagents to return before writing anything. Aggregate
their findings yourself first — a finding one subagent flagged may overlap,
duplicate, or contradict one from another angle (e.g. a "refactoring"
suggestion that's really a bug, or a naming nitpick that's actually masking
a real logic error) — resolve that cross-over and settle each finding into
the single angle it belongs to. Only after aggregating do you write the
resolved findings into `.review/01-bugs.md` through
`.review/03-style-docs.md` below.

## Core Principles

**Reviews are standalone.** Every review must be fully self-contained. Never reference, carry over, or assume familiarity with previous reviews. A reader with zero context must understand every issue. If a similar issue appears in multiple places, explain it fully each time — do not say "same as above" or "see previous review."

**Reviews are fresh.** Do not rely on the results of any prior review. Re-examine all code independently. Prior reviews may have missed issues or had incorrect analysis — your job is to produce an accurate, complete review from scratch.

**Links must be clickable.** Every file path reference must be a markdown link that opens the file when clicked in VSCode or similar editors.

## Output location and format

Write the review **directly under `.review/`** in the repo root. The files
below live at `.review/00-overview.md`, `.review/01-bugs.md`, and so on.
`.review/` is scoped to this branch — tracked in git on the branch, and dropped
before landing to `dev`.

Maintain `.review/TODO.md` tracking this review's open items, so
unresolved findings are easy to pick back up.

Write exactly these files under `.review/`:

### `00-overview.md`

```markdown
# Code Review: <branch_name> vs <base_branch>

**Reviewer:** Claude Code\
**Date:** <YYYY-MM-DD>\
**Scope:** Full <branch_name> branch relative to <base_branch>\
**Stats:** <N> commits, <M> files changed, ~<X> additions, ~<Y> deletions

## Summary

<2-3 paragraph summary of what the branch introduces. Cover the main features, the architecture, and call out anything well-done.>

However, there are several issues that should be addressed.

## How findings are rated

Every finding carries two ratings, written `<CONSEQUENCE>/<LIKELIHOOD>`.

**Consequence** is what happens if the branch lands on `dev` unchanged and
the finding triggers:

- **CRITICAL** — data is lost or corrupted, or the process aborts.
- **HIGH** — a query fails with an error or returns a wrong result, or a
  feature the branch claims is absent.
- **MEDIUM** — the query is correct but pays memory or time it need not;
  or the code misleads its next reader (a doc, test, comment or name states
  something false about the code); or the next change to this area has to
  be made in several places.
- **LOW** — nothing a user or the next author would do differently.

**Likelihood** is how much of the input triggers it. For a finding with a
runtime effect the input is user queries; for one without, it is the
readers of that place or the changes to that area:

- **ORDINARY** — every input triggers it.
- **HIGH** — more than a tenth of inputs trigger it.
- **LOW** — less than a tenth of inputs trigger it.
- **HAND-CRAFTED** — only input crafted to hit it triggers it.

## Issue Summary

Count of findings per consequence (rows) and likelihood (columns):

| Consequence | ORDINARY | HIGH | LOW | HAND-CRAFTED |
|-------------|----------|------|-----|--------------|
| CRITICAL    | <N>      | <N>  | <N> | <N>          |
| HIGH        | <N>      | <N>  | <N> | <N>          |
| MEDIUM      | <N>      | <N>  | <N> | <N>          |
| LOW         | <N>      | <N>  | <N> | <N>          |

| ID | Consequence | Likelihood | Finding |
|----|-------------|------------|---------|
| B1 | <CONSEQUENCE> | <LIKELIHOOD> | <short title> |
| R1 | <CONSEQUENCE> | <LIKELIHOOD> | <short title> |
| —  | <CONSEQUENCE> | <LIKELIHOOD> | <style category>, <N> items |

Detailed findings are in the following files:
- [Bug Issues](./01-bugs.md)
- [Refactoring Suggestions](./02-refactoring.md)
- [Style & Documentation Issues](./03-style-docs.md)
```

### `01-bugs.md`

Logic errors, missing functionality, incorrect behavior, contract violations, silent failures, misleading error messages.

### `02-refactoring.md`

Code duplication, naming issues, missing features that aren't bugs but would improve the codebase, architecture suggestions, missing background tasks.

### `03-style-docs.md`

Typos, dead code, doc comment errors, missing Debug implementations, style inconsistencies.

## How to write each issue

Every issue must follow this structure:

```markdown
## <ID>. <CONSEQUENCE>/<LIKELIHOOD> -- <Short title>

**File:** [<repo_relative_path>](<relative_path_from_review_file>), lines <start>-<end>

<Explanation of the problem. Include relevant code snippets.>

**Impact:** <What goes wrong if this isn't fixed, and what input triggers it — the sentence that justifies both ratings.>

**Suggested fix:**
<Code or description of the fix.>
```

### Rating guidelines

Each finding is rated on two axes; the overview's "How findings are rated"
section carries the definitions verbatim, so a reader of the review never
has to open this skill.

**Consequence** answers "what happens if the branch lands on `dev`
unchanged and this triggers?":

- **CRITICAL** — data is lost or corrupted, or the process aborts (a
  panic, an assertion, an out-of-memory kill).
- **HIGH** — a query fails with an error or returns a wrong result, or a
  feature the branch's commits or CHANGELOG claim is absent.
- **MEDIUM** — the query is correct but pays memory or time it need not;
  or the code misleads its next reader: a doc, test, comment or name
  states something false about the code; or the next change to this area
  has to be made in several places.
- **LOW** — nothing a user or the next author would do differently:
  wording, formatting, dead code, a name that is merely unhelpful.

**Likelihood** answers "how much of the input triggers it?". For a
finding with a runtime effect the input is user queries. For a finding
with no runtime effect (a doc error, duplication, a test-only gap) the
input is the readers of that place or the changes to that area:

- **ORDINARY** — every input triggers it.
- **HIGH** — more than a tenth of inputs trigger it.
- **LOW** — less than a tenth of inputs trigger it.
- **HAND-CRAFTED** — only input crafted to hit it triggers it: a
  hand-built plan, a value no client sends, a sequence of statements
  nobody issues by accident.

Rate the consequence for the case where the finding does trigger, and
let likelihood carry how rare that is. A latent panic reachable only from
a hand-built plan is `CRITICAL/HAND-CRAFTED`, not `LOW`; a typo every
reader sees is `LOW/ORDINARY`, not `MEDIUM`. The two axes are independent:
never lower a consequence because the trigger is rare, and never raise one
because the trigger is common.

A style or documentation finding is `LOW` unless the text states something
false about the code, which is `MEDIUM`. A refactoring finding is `MEDIUM`
when the next change pays for it and `LOW` otherwise; a missing feature
filed under refactoring is rated by what happens to the query that needs
it, like a bug.

### Issue IDs

Use prefixed sequential IDs per file:
- Bugs: B1, B2, B3, ...
- Refactoring: R1, R2, R3, ...
- Style/Docs: (use table format, no IDs needed)

## Clickable link format

All file path references must be markdown links. Review files live at
`.review/`, which is 1 directory level deep from the repo root. Use relative
paths:

```
[crates/foo/src/bar.rs](../crates/foo/src/bar.rs)
```

The `../` prefix navigates from the review file up to the repo root.

Apply this to every file reference:
- In `**File:**` lines
- In code comments that reference other files
- In tables (make the file column clickable)

For files in the `test/` or `examples/` directories at the repo root, the format is the same: `[test/foo.py](../test/foo.py)`.

## Self-contained explanations

Every issue explanation must stand alone. Do not:
- Reference other issues by ID and assume the reader knows the details ("same root cause as B1")
- Say "as mentioned above" or "see previous review"
- Use shorthand that requires reading another file in the review

If two issues share a root cause, explain the root cause in both. Repetition is better than forcing the reader to cross-reference.

## Review completeness checklist

Before finishing, verify:
- [ ] Every changed file has been read in full (not just the diff)
- [ ] Every file path reference is a clickable markdown link with the correct `../` relative path
- [ ] Every issue has: file link, line numbers, explanation, impact, and suggested fix
- [ ] Every issue carries both ratings, `<CONSEQUENCE>/<LIKELIHOOD>`, and its Impact line names the trigger that justifies them
- [ ] The overview's "How findings are rated" section carries the definitions verbatim
- [ ] No issue references another issue or prior review for its full explanation
- [ ] The overview file has accurate counts and matches the detail files
- [ ] `.review/TODO.md` is updated
- [ ] Review files are written directly under `.review/`
- [ ] The specs are committed (where committing is allowed), the findings are reported to the user, and
      the turn ends there — no finding has been fixed

## Fixing the findings

This is a separate task, done only once the user has read the review and
asked for the fixes. Reaching the end of the checklist above is not that
request.

Fixes land on the review branch, never back on the feature branch: one
atomic, Conventional-Commits-style commit per fix, checking off each
resolved item in `.review/TODO.md` as its commit lands. Fix what the
review found, along with any closely-related issue noticed along the way.

When every fix is in, the review branch's job is done — drop
`.review/` in one final commit, then fold the branch back into the
feature branch it came from (the feature branch hasn't moved in the
meantime, so this is a plain fast-forward, not a merge commit). The review
branch (and its worktree, if one was created) can then be removed; nothing
about the review — not even its specs — needs to outlive it.

With a worktree: because the worktree was entered
via `path`, `ExitWorktree` won't delete it — leave it with
`ExitWorktree({ action: "keep" })`, then `git worktree remove <path>` +
`git branch -d <branch>` from the main working directory.

Without a worktree: `git switch <feature branch>`, fast-forward it to the
review branch with `git merge --ff-only <review branch>`, then
`git branch -d <review branch>`.

**A `dev`-rebase warning during fix commits is not a decision point.** This
repo's `pre-commit.d/00-check_feature_needs_rebase` hook nudges any
worktree branch to stay rebased onto `dev`'s current tip, and will block a
fix commit here the moment `dev` gains a commit the review branch doesn't
have. On a review branch that nudge is always wrong to act on: the fork
point predates the entire feature branch's history, so `git rebase dev`
would replay every feature-branch commit — not just this review's fixes —
risking unrelated conflicts and breaking the fast-forward rejoin above (a
rebased history no longer has the feature branch's current tip as an
ancestor). The real rebase onto `dev` happens exactly once, later, on the
feature branch itself, when it lands via `land-to-dev.sh`. When this hook
fires here, use its own documented override for that one commit instead of
rebasing or asking the user:
```sh
GIT_HOOK_CHECK_FEATURE_NEEDS_REBASE_ALLOW_UNREBASED=true git commit -m "..."
```
