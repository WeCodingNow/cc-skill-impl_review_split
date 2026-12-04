---
name: impl-review-reviewer
description: Reviewer side of an implementation review that lasts until the feature is done. Invoke as `/impl-review-reviewer [feature session name]` from the feature checkout to create the review worktree and review the feature branch as a numbered stage under `.review/<n>/`; also invoke in any session whose checkout has `.claude/rules/role.md` marking it as the review worktree. Fixes findings as separate fix commits and spec commits, hands the fixes by message to a session developing the feature branch, and restacks onto the feature branch after that session folds them in.
argument-hint: [feature session name]
---

# Implementation review — reviewer side

A feature branch is developed by the user, who may run any number of Claude
sessions on it. A **feature session** is any of them. A separate Claude
session, the **reviewer**, reviews the feature branch and fixes the findings
in a long-lived review worktree. The reviewer hands each batch of fixes by
message to one feature session, chosen at handoff time; that session folds
the batch into the feature commits. A review repeats in numbered **stages**
until the feature is done.

- [Contract](#contract)
- [Entering the flow](#entering-the-flow)
- [Every turn starts with a restack check](#every-turn-starts-with-a-restack-check)
- [Review state](#review-state)
- [The review](#the-review)
- [Fixing the findings](#fixing-the-findings)
- [Handing the fixes off](#handing-the-fixes-off)
- [After the feature session reports back](#after-the-feature-session-reports-back)

## Contract

- The review branch `review/<name>` is checked out in the review worktree
  `<repo root>/.claude/worktrees/review-<name>`. `<name>` is the feature
  branch with `/` and `+` replaced by `-` and a leading `worktree-` removed.
- git-spice tracks the review branch with the feature branch as its base.
  Run it as `git-spice`; on this machine `gs` is Ghostscript.
- `.claude/rules/role.md` in the review worktree names the feature branch. It
  is untracked and marks every session in that checkout as the reviewer. It
  names no feature session, because any session developing the feature
  branch can take a handoff. Its expected contents are in
  [references/role-md.md](references/role-md.md).
- The review branch carries two kinds of commits, never mixed:
  - **fix commits** change source files only. Each ends with a `Fold-into:`
    line naming the feature-branch commit the fix belongs to. The feature
    session folds them into those commits.
  - **spec commits** change `.review/` only (the review itself, TODO ticks).
    They stay on the review branch.
- The feature session that takes a handoff is the only writer of
  `status: upstreamed` in that stage's `TODO.md`. That value means the
  stage's fixes live in the feature commits.
- git-spice skips a branch that is checked out in another worktree, so a
  feature session cannot restack the review branch. The reviewer restacks it.

## Entering the flow

The user types `/impl-review-reviewer [feature session name]` in a session
started in the feature checkout, on the feature branch. The optional name is
the session the user expects to receive the handoff. Keep it in the
conversation; it is not written to disk.

1. Run the setup script. It exits with an error when git-spice or `jq` is
   missing, when the repository is not initialized for git-spice, or when the
   feature branch is not tracked by it. Report any such error and stop.

   ```sh
   ${CLAUDE_SKILL_DIR}/scripts/setup-review-worktree.sh
   ```

   It prints `path=`, `branch=` and `feature=`.
2. Switch the session into the worktree with
   `EnterWorktree({ path: "<path= value>" })`.

A session that already runs in the review worktree skips these steps: its
`.claude/rules/role.md` names the feature branch.

## Every turn starts with a restack check

From the review worktree, with a clean working tree:

```sh
git merge-base --is-ancestor <feature branch> HEAD || git-spice branch restack
git-spice ll
```

`git-spice ll` shows the review branch directly above the feature branch.
A restack rewrites the review branch's shas and keeps subjects and content.
A fix commit whose content the feature session already folded in becomes
empty and the restack drops it; a spec commit stays. When a restack stops on
a conflict in a fix commit, resolve it by keeping the feature branch's
version of the lines.

The feature tip moves whenever the feature session commits, so a sha taken
from a message or an earlier `git log` is valid only until the next check.
Resolve a `Fold-into` target by its subject when its sha no longer exists.

## Review state

!`${CLAUDE_SKILL_DIR}/scripts/review-state.sh`

The block above is computed when the skill loads. It names the stage, says
whether the latest round is done, marks which review-branch history is
settled, gives the range the stage reviews, and prints the values for
`TODO.md` and for the handoff message. Take all of it as given: do not list
review-branch commits, compare trees or search history to work them out. A
session started outside the review worktree sees only a notice; after
`EnterWorktree`, after every restack or report from a feature session, and
after the spec commit that ticks the findings, print the block again:

```sh
${CLAUDE_SKILL_DIR}/scripts/review-state.sh
```

Stages are the integer directories under `.review/`. A stage is `new` after
the previous stage's `TODO.md` says `status: upstreamed` (or when none
exists, as stage `0`) and `resume` otherwise.

`.review/<n>/TODO.md` starts with a frontmatter block, followed by one
checkbox per finding ID (`B1`, `R1`, …):

```markdown
---
status: open
review-branch-head-at-start: "<sha> <subject>"
---
# TODO — stage <n>

- [ ] B1 <one-line summary>
```

A fuller example is in [references/todo-md.md](references/todo-md.md).

The refs are review-branch commits, each written as sha and subject: a
restack rewrites the sha and keeps the subject, and the block resolves the
sha first and the subject second. They record review-branch history only and
are never a review range: the review always covers the feature branch's
commits from the merge base to the feature tip, and the block prints that
range first.

- `review-branch-head-at-start` is the review branch's HEAD when the stage
  began; copy it from the block's frontmatter snippet. Review-branch commits
  at or below it were settled by earlier stages.
- `status: upstreamed` and `review-branch-folded-up-to: "<sha> <subject>"`
  are added by the feature session when it folds the stage's fixes in.
  `review-branch-folded-up-to` is the handoff's `review-tip`: the last
  review-branch commit whose fixes are in the feature commits.
- The commit that adds `status: upstreamed` closes the stage. It cannot name
  itself, so the block takes it from git as the commit that last touched the
  stage's `TODO.md`. Review-branch commits at or below it are a done deal;
  the next stage's review-branch bookkeeping starts above it.

A review covers the whole feature diff, from the merge base with the base
branch to the feature tip, whatever the stage. When announcing a review to
the user, name that feature range.

## The review

The review is a branch review as the `branch-review` skill defines it
(`~/.claude/skills/branch-review/SKILL.md`): its scope, one subagent per
angle, finding ratings and IDs, link format, and the file set
`00-overview.md`, `01-bugs.md`, `02-refactoring.md`, `03-style-docs.md`.
Where that skill says `.review/`, write `.review/<n>/`. Where it says base
branch and diff range, use the range from [Review state](#review-state);
`review-diff-range.sh` is not run. Ignore its worktree creation, fixing and
landing sections; this skill owns those.

Each stage is self-contained: every finding is explained in full as if no
other stage existed, and the analysis is made from the code as it is now.

After the findings are settled, a stage above `0` adds a section
`## Since the previous stage` to its `00-overview.md`, written from the
previous stage's files and the feature commits made since it:

- what the previous stage's fixes changed in the branch;
- **degradations**: findings in this stage caused by an earlier fix or by
  feature work since, each naming its cause;
- **decisions**: why a previous finding was deferred, rejected or resolved
  the way it was, where the reason affects what this stage reports.

The review ends when its files and `TODO.md` are committed in one spec
commit. Report the findings to the user and stop. Fixing starts when the user
asks for it.

## Fixing the findings

One fix commit per finding, made in the review worktree. Fan independent
findings out to parallel subagents:

- Each subagent edits and tests only its finding's files, and returns the
  list of paths it changed.
- A subagent runs no git commands. One worktree has one git index, which does
  not take concurrent `git add` and `git commit`.
- The orchestrator commits each finding itself, staging exactly the paths
  that finding's subagent returned.
- Findings that touch the same file or function run one at a time, in
  dependency order.

Fix commit message:

```
<type>: <subject>

<the problem, then the change>

Fold-into: <sha> <subject>
```

`Fold-into` names the feature-branch commit the fix belongs to: the commit
that introduced the code being changed (`git log -S`, `git blame`). Take the
sha and subject from `git log <feature branch>` at fix time. A fix that
belongs to several feature commits is split into one fix commit per target.
Do not add attribution trailers beyond what the harness instructs.

The checkbox ticks go in a separate spec commit after the fixes of a batch.
A fix commit never touches `.review/`.

When the repo's `pre-commit.d/00-check_feature_needs_rebase` hook blocks a
fix commit because `dev` moved, override that one commit:

```sh
GIT_HOOK_CHECK_FEATURE_NEEDS_REBASE_ALLOW_UNREBASED=true git commit ...
```

The feature branch rebases onto `dev` at its own landing.

## Handing the fixes off

When every fix of the stage and its spec commit are committed, send one
message to a feature session. Choose the recipient in this order:

1. the session name the user gave in this conversation, either as the
   argument of `/impl-review-reviewer` or in a later instruction;
2. otherwise, call `ListAgents`, show the user the sessions it lists, and ask
   which one takes the handoff.

Confirm the chosen name appears in `ListAgents`; if it does not, ask the user
again. The recipient may know nothing of this flow, so the message tells it
what to load and carries everything it needs:

```
SendMessage({ to: "<chosen session name>", message: <below> })
```

```
You are the feature-implementer counterpart in an implementation review.
Invoke the `impl-review-feature` skill (Skill tool) now and follow it; this
message is its input.

reviewer-session: <this session's name, the `to` for replies>
<the review state block's "Handoff fields", verbatim>
```

The "Handoff fields" block lists `feature-branch`, `review-branch`,
`review-worktree`, `stage`, `review-tip` (sha and subject of the spec commit
that ticks the findings) and the fixes oldest first, each with its
`Fold-into` target. Print the review state after that spec commit so the
block names it as `review-tip`.

Then tell the user which session received the handoff and stop. That session
asks the user before it rewrites anything, so a reply can take a while.

## After the feature session reports back

The reply from the session that took the handoff says the stage is
`upstreamed` and gives the new feature tip. Do the
[restack check](#every-turn-starts-with-a-restack-check), then print the
[review state](#review-state): it confirms the stage is upstreamed, marks the
history through the commit that marked it upstreamed as settled, and shows no fix commits left on
the review branch. Tell the user. The next review starts a new stage when the
user asks for one.
