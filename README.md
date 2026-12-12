# branch-review

A [Claude Code](https://claude.com/claude-code) skill that defines what a
**branch review** is — the diff of the current branch against its base
branch, never the whole codebase — and the expected output format for one.

It does *not* perform the review itself; that's the built-in `/code-review`
or `/review` tools' job (dimensions, effort, subagents,
`--comment`/`--fix`). This skill only pins down scope and format, so those
tools' output lands somewhere consistent and re-discoverable.

- [What it provides](#what-it-provides)
- [Installation](#installation)
- [Usage](#usage)
- [Files](#files)

## What it provides

1. **`scripts/review-diff-range.sh`** — resolves the base branch (tries
   `dev` → `main` → `master`, matching the worktree → dev → main
   convention) and prints the commit log and diffstat for the range.
2. **Output format** (documented in `SKILL.md`): a structured review
   written **directly under `.review/`** — one review per branch, so no
   numbered subdirectory (and no branch-name segment, since `.review/` is
   already branch-scoped) — split into:
   - `00-overview.md` — summary, stats, the rating definitions, and a
     consequence × likelihood count table
   - `01-bugs.md` — logic errors, missing functionality, contract violations
   - `02-refactoring.md` — duplication, naming, architecture suggestions
   - `03-style-docs.md` — typos, dead code, doc/style issues
   - `.review/TODO.md` — tracks this review's open items
3. **A `Stop` hook** (`hooks/ensure-review-specs.sh`, wired via frontmatter):
   while the skill is active, if the repo has no `.review/` by the time
   Claude finishes, it nudges to write the findings there first. Absorbed from
   the former standalone `cc-hook-review-specs` project.
4. **A stop point after the specs**: the review ends once `.review/` is
   committed and the findings are reported. Fixing them is a separate task,
   run on the same review branch once you've read the review and asked for it.

Each issue carries two ratings: a consequence (CRITICAL/HIGH/MEDIUM/LOW:
what happens if the branch lands unchanged and the finding triggers) and a
likelihood (ORDINARY/HIGH/LOW/HAND-CRAFTED: how much of the input triggers
it), plus a clickable relative markdown link to the affected file/lines, an
explanation, impact, and a suggested fix. Reviews are self-contained (no
references to prior reviews).

## Installation

```bash
./install.py --global   # ~/.claude: skills/branch-review, hooks/ensure-review-specs.sh
./install.py            # the current directory's project: ./.claude
```

The installer lays two symlinks: `skills/branch-review` pointing at this
checkout, and `hooks/ensure-review-specs.sh` pointing at the hook script
inside it. `./install.py --global --check` verifies the installed state and
changes nothing. The symlinks point at this checkout, so after moving the
repository, re-run the installer to re-point them. `python3` must be on
`PATH`.

The `Stop` hook fires through the skill's own frontmatter, whose command is
the installed hook path (`${HOME}/.claude/hooks/ensure-review-specs.sh`); no
settings-file entry is needed. The hook is active only while the skill is
loaded: the skill is **manual-invoke-only** (`disable-model-invocation:
true`), so you run `/branch-review` explicitly, and that is also what scopes
the hook to a review session you started.

## Usage

Every review lives on its own `review/*` branch. That branch is
created in the current checkout (`scripts/create-review-branch.sh`) or in a
separate worktree (`scripts/create-review-worktree.sh`). The agent asks which
one is wanted, unless the request already says (for example "review in a
worktree").

Run `/branch-review` to pull in the scope/format convention (and activate the
`Stop` hook), then drive the actual review with a built-in tool
(`/code-review`, `/review`). `scripts/review-diff-range.sh`
can also be run directly to resolve a branch review's diff range.

## Files

- [`SKILL.md`](./SKILL.md) — the skill definition (frontmatter + scope/format instructions).
- [`scripts/review-diff-range.sh`](./scripts/review-diff-range.sh) — resolves base branch + diff range.
- [`scripts/track-review-branch.sh`](./scripts/track-review-branch.sh) — called by both creation scripts; tracks the review branch in git-spice, stacked on the feature branch, when git-spice is installed and the repository and feature branch are tracked.
- [`hooks/ensure-review-specs.sh`](./hooks/ensure-review-specs.sh) — `Stop` hook that nudges to write findings into `.review/`.
- [`install.py`](./install.py) — the installer entry point.
- `vendor/extension-installer` — the shared installer engine.
