---
name: impl-review-feature
description: Feature-implementer side of an implementation review. Invoke when a message from a reviewer Claude session says to, or when the user asks to take a review handoff. Any session developing the feature branch can take it. The handoff carries a stage number, a review branch and a list of fix commits, each with a `Fold-into` target on the feature branch. Folds those fixes into the feature commits after the user approves, marks the review stage as upstreamed in the review worktree, and replies to the reviewer session.
---

# Implementation review — feature side

The user develops the feature branch and may run several Claude sessions on
it; this session is one of them, chosen to take a handoff. A separate Claude
session, the **reviewer**, reviews that branch in a review worktree and sends
batches of fixes by message. The message that loaded this skill is such a
batch. This session folds it into the feature commits.

- [Contract](#contract)
- [Read the handoff](#read-the-handoff)
- [Get the user's approval](#get-the-users-approval)
- [Fold the fixes in](#fold-the-fixes-in)
- [Mark the stage and reply](#mark-the-stage-and-reply)

## Contract

- The review branch `review/<name>` is checked out in the review worktree,
  with git-spice tracking it above the feature branch. Run git-spice as
  `git-spice`; on this machine `gs` is Ghostscript.
- The review branch has **fix commits** (source files only, each with a
  `Fold-into: <sha> <subject>` line naming a commit of the feature branch)
  and **spec commits** (`.review/` only). Fix commits are folded into the
  feature branch. Spec commits stay on the review branch and are not
  upstreamed.
- A review stage is the directory `.review/<n>/` in the review worktree. Its
  `TODO.md` frontmatter has `status: open|upstreamed`. This session is the
  only writer of `upstreamed`.
- git-spice skips a branch that is checked out in another worktree, so a
  restack run from here leaves the review branch where it is. The reviewer
  restacks it.

## Read the handoff

The message gives `reviewer-session`, `feature-branch`, `review-branch`,
`review-worktree`, `stage`, `review-tip` (a sha and subject)
and the list of fixes. Check them
against the repository before using them, since shas go stale:

```sh
git branch --show-current            # must equal feature-branch
git log --oneline <feature-branch>   # the Fold-into targets
git log --oneline <feature-branch>..<review-branch>
```

If this session's checkout is not on the feature branch, or a fix named in the
message is not on the review branch, reply to the reviewer with what differs
and stop; the user can then point the reviewer at a session that is on the
feature branch.
For each fix, resolve its target: the `Fold-into` sha when it is still on the
feature branch, otherwise the commit whose subject matches. If no commit
matches, report that fix to the reviewer instead of guessing.

Reply to the reviewer with `SendMessage({ to: "<reviewer-session>", … })`.

## Get the user's approval

Folding rewrites the feature branch's history, so it waits for the user.
Tell the user, in a short list: the stage number, each fix with its resolved
target commit, and any fix whose target is missing. Ask whether to fold them
in. Do nothing else until the user agrees; an instruction to apply the fixes
retroactively is that agreement.

## Fold the fixes in

Use the `retroactive-amend` skill for the rewrite rules, in particular that
every rewritten commit still builds and stands on its own. For each fix,
oldest first:

```sh
git cherry-pick --no-commit <fix sha>
git commit --fixup=<target sha>
```

Then squash all fixups at once:

```sh
GIT_SEQUENCE_EDITOR=true git rebase -i --autosquash --autostash <base>
```

`<base>` is the feature branch's git-spice base (`git-spice ll`). When a
cherry-pick or the rebase conflicts, resolve it so the fix's intent survives
and the later feature commits keep their own changes. When the working tree
has uncommitted changes of the user's, `--autostash` carries them across.

Then restack what sits above the feature branch:

```sh
git-spice upstack restack
```

It reports `review/<name>: checked out in another worktree, skipping`. That is
expected, and the reviewer restacks that branch. Branches stacked above the
feature branch that are not checked out elsewhere are restacked.

Compare the feature tree before and after the rewrite: it differs exactly by
the fixes' changes.

## Mark the stage and reply

Record the result in the review worktree, so the reviewer finds it in the
stage's own file. Edit `.review/<stage>/TODO.md` there: set
`status: upstreamed` and add `review-branch-folded-up-to: "<review-tip sha and subject>"`
to the frontmatter, copying the handoff's `review-tip` line, with double
quotes around the value. It names the last review-branch commit whose fixes
are in the feature commits. The commit made here is not recorded in the
file; the reviewer finds it as the last commit touching `TODO.md` and treats
review-branch history through it as settled. Commit that file alone on the
review branch, from this session:

```sh
git -C <review-worktree> add .review/<stage>/TODO.md
git -C <review-worktree> commit -m "docs(review): mark stage <stage> upstreamed"
```

The commit, rather than a working-tree edit, keeps the reviewer's tree clean
for its restack. Run it only when `git -C <review-worktree> status --short`
shows no changes; when it does, tell the reviewer in the reply and let it
make the edit.

Reply to the reviewer:

```
Stage <stage> is upstreamed into <feature-branch> (feature tip now
<new tip sha>). The fix
commits are folded into: <target subject>, …. `.review/<stage>/TODO.md` says
`status: upstreamed`. Restack the review branch onto the feature branch.
```

Tell the user the fixes are folded in and the reviewer has been informed.
