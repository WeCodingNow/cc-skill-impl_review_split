# Implementation review split

Two Claude Code skills that run an implementation review as a standing
collaboration between two Claude sessions on one machine: a **reviewer**
session that reviews a feature branch in its own worktree and fixes what it
finds there, and a **feature** session that folds those fixes into the
feature branch's own commits. The review lasts as long as the feature does,
in numbered stages, and the two sessions coordinate entirely by messages.

- [How the review works](#how-the-review-works)
- [The skills](#the-skills)
- [Repository layout](#repository-layout)
- [Requirements](#requirements)
- [Installing](#installing)
- [Starting a review](#starting-a-review)

## How the review works

The workflow keeps review churn off the branch the feature session develops
in:

- The **feature branch** stays checked out in the main repository
  directory. The user develops it there, in any number of Claude sessions.
- The **review branch** `review/<name>` lives in its own worktree under
  `.claude/worktrees/review-<name>`, and git-spice tracks it stacked
  directly above the feature branch.

A review runs in numbered **stages**, each a directory `.review/<n>/` on the
review branch: the findings, a `TODO.md` checklist, and one fix commit per
finding. Each fix commit carries a `Fold-into:` line naming the
feature-branch commit the fix belongs to. When a stage's fixes are done, the
reviewer hands them to a feature session by message; that session folds them
into the feature commits (a history rewrite it makes only with the user's
approval), marks the stage `upstreamed` on the review branch, and replies.
The reviewer restacks onto the new feature tip, and the next stage starts
from there.

Two kinds of commits live on the review branch and never mix: **fix
commits** change source files and get folded into the feature branch;
**spec commits** change `.review/` only and stay on the review branch.

## The skills

- [`reviewer/SKILL.md`](reviewer/SKILL.md) — `impl-review-reviewer`. Creates
  the review worktree, writes the stage's review per the `branch-review`
  skill, fixes the findings with parallel subagents, hands the fixes to a
  feature session by message, and restacks the review branch after each
  fold.
- [`feature/SKILL.md`](feature/SKILL.md) — `impl-review-feature`. Takes a
  handoff from the reviewer: verifies the fix list against the repository,
  asks the user for approval, squashes each fix into the feature commit its
  `Fold-into` line names, marks the stage `upstreamed`, and replies.

Both are written to be loaded by the Skill tool; each states its own
invocation conditions in its frontmatter description.

## Repository layout

- [`reviewer/SKILL.md`](reviewer/SKILL.md) — the reviewer skill.
- [`reviewer/scripts/setup-review-worktree.sh`](reviewer/scripts/setup-review-worktree.sh)
  — creates (or refreshes) the review worktree and review branch, tracked by
  git-spice above the feature branch, and writes the worktree's
  `.claude/rules/role.md` so every session started there is the reviewer.
- [`reviewer/scripts/review-state.sh`](reviewer/scripts/review-state.sh) —
  prints the review's state as a markdown block: the next stage number, the
  settled history, the review range, and the values for `TODO.md` and the
  handoff message. The reviewer skill injects it at load time.
- [`reviewer/references/todo-md.md`](reviewer/references/todo-md.md) — the
  format of a stage's `TODO.md`, with examples of an open and an upstreamed
  stage.
- [`reviewer/references/role-md.md`](reviewer/references/role-md.md) — the
  expected contents of the review worktree's `.claude/rules/role.md`.
- [`feature/SKILL.md`](feature/SKILL.md) — the feature-side skill.
- [`install.py`](./install.py) — configuration plus entry point; delegates to
  the vendored engine.
- [`vendor/extension-installer/`](./vendor/extension-installer/) — the
  installer engine, vendored as a git submodule.
- `SKILL.md.old` — the whole workflow as it was written before the split
  into two skills, kept for reference.

## Requirements

- **git-spice**, invoked as `git-spice` (on this machine `gs` is
  Ghostscript). The repository must be initialized for it, with the feature
  branch tracked.
- **jq**, used by the setup script.
- **Claude Code** with the `ListAgents`, `SendMessage` and `EnterWorktree`
  tools, and the `retroactive-amend` and `branch-review` skills, which the
  two skills build on.

## Installing

Run the installer to symlink both skills into a skills directory:

```sh
./install.py --global   # into ~/.claude/skills
./install.py            # into ./.claude/skills of the current directory,
                        # assumed to be a Claude-powered project
./install.py --uninstall --global   # remove the links --global created
```

The installer is driven by the [`vendor/extension-installer`](./vendor/extension-installer/)
engine, a git submodule of this repo; the configuration it runs lives at the
top of [`install.py`](./install.py), and installs [`reviewer/`](./reviewer/)
as `impl-review-reviewer` and [`feature/`](./feature/) as
`impl-review-feature` — the names their `allowed-tools` frontmatter
references the scripts by. On install, an existing correct symlink is left
alone; anything else already at a destination is backed up, never
overwritten. On uninstall, only a symlink pointing at this repo is removed;
anything else is refused. `./install.py --global --check` reports whether
the installed links match the repo. The scripts resolve their own paths
through `CLAUDE_SKILL_DIR` at runtime, so they work through the symlinks.

## Starting a review

1. Check out the feature branch in the main repository directory.
2. In a Claude session there, run `/impl-review-reviewer`. The skill creates
   the review worktree, enters it, and writes the stage 0 review.
3. Ask it to fix the findings; it commits the fixes and hands them to a
   feature session, which folds them into the feature commits.
4. Repeat as stages for as long as the feature develops. When the review is
   done, the workflow in the reviewer skill lands the folded branch and
   removes the review worktree.
