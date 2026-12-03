#!/usr/bin/env bash
#
# setup-review-worktree.sh — creates (or refreshes) the review worktree for
# the feature branch checked out in the current directory.
#
# Run from the feature checkout, on the feature branch. The review worktree
# lives under the main repository's .claude/worktrees/ (resolved through
# --git-common-dir, which points at the shared .git directory from any
# worktree). The review branch is tracked by git-spice with the feature
# branch as its base. The worktree gets an untracked .claude/rules/role.md
# that marks every session started there as the reviewer and names the
# feature branch; its expected contents are described in
# ../references/role-md.md.
#
# Re-running with the worktree already present rewrites role.md only.
#
# Prints path=, branch= and feature= on success.
set -euo pipefail

die() { echo "error: $*" >&2; exit 1; }

command -v git-spice >/dev/null 2>&1 || die "git-spice is not installed"
command -v jq >/dev/null 2>&1 || die "jq is not installed"

feature="$(git branch --show-current)"
[ -n "$feature" ] || die "not on a branch (detached HEAD?)"
case "$feature" in
  review/*) die "on review branch $feature; run from the feature checkout" ;;
esac

spice_json="$(git-spice log short --all --json --no-prompt 2>/dev/null)" \
  || die "repository is not initialized for git-spice"
jq -e -s --arg b "$feature" 'any(.[]; .name == $b)' <<<"$spice_json" >/dev/null \
  || die "$feature is not tracked by git-spice"

name="$(sed 's/^worktree-//' <<<"$feature" | tr '/+' '--')"
root="$(git rev-parse --path-format=absolute --git-common-dir)"
root="${root%/.git}"
path="${root}/.claude/worktrees/review-${name}"
review="review/${name}"

if [ ! -d "$path" ]; then
  git worktree add "$path" -b "$review" >&2
  git-spice branch track --no-prompt --base "$feature" "$review" >&2
fi

exclude="$(git rev-parse --path-format=absolute --git-path info/exclude)"
grep -qxF '/.claude/rules/role.md' "$exclude" 2>/dev/null \
  || echo '/.claude/rules/role.md' >>"$exclude"

mkdir -p "$path/.claude/rules"
cat >"$path/.claude/rules/role.md" <<EOF
# Role of this checkout

This checkout is the **review worktree** of branch \`$review\`. Every Claude
session started here is the **reviewer**. Invoke the \`impl-review-reviewer\`
skill (Skill tool) before doing review work and follow it.

- Feature branch under review: \`$feature\`
EOF

echo "path=$path"
echo "branch=$review"
echo "feature=$feature"
