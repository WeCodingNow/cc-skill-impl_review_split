#!/usr/bin/env bash
#
# review-state.sh — prints the state of the implementation review as a
# markdown block: whether the latest round is done, which stage comes next,
# which review-branch history is settled, and the values to write into
# TODO.md and into the handoff message. SKILL.md injects it at load time
# (the `!`...`` line) and runs it again on demand. Run from the review
# worktree.
#
# Stages are the integer directories .review/<n>/. A stage's TODO.md
# frontmatter carries
#
#   status:            open | upstreamed
#   review-branch-head-at-start: "<sha> <subject>" of the review branch's HEAD when
#                      the stage began. Everything at or below it was
#                      settled by earlier stages.
#   review-branch-folded-up-to:      "<sha> <subject>" of the review-branch commit whose
#                      fixes the feature session folded in (the handoff's
#                      review-tip). Written by the feature session together
#                      with `status: upstreamed`. It says which fixes are
#                      folded; the settled boundary of an upstreamed stage is
#                      the commit that last touched its TODO.md, which git
#                      finds, because a commit cannot name itself.
#
# A review-branch ref is recorded as sha plus subject: a restack rewrites the
# sha and keeps the subject, so the script resolves the sha first and the
# subject second.
#
# A review always covers the whole feature diff, merge base .. feature tip.
#
# Contract: ALWAYS exit 0 and print one useful block. A non-zero exit or
# stray stderr would corrupt the injected prose, so every failure degrades
# to an explanatory line. Pure introspection: nothing here writes.
set -uo pipefail

out() { printf '%s\n' "$*"; }
note() { out "$*"; exit 0; }
short() { git rev-parse --short "$1" 2>/dev/null || echo '?'; }
# fm FILE KEY — value of KEY in the first frontmatter block of FILE, with
# surrounding double quotes removed.
fm() {
  awk -v k="$2" '
    NR == 1 { if ($0 != "---") exit; next }
    $0 == "---" { exit }
    index($0, k ":") == 1 {
      sub(/^[^:]*:[[:space:]]*/, ""); gsub(/^"|"$/, ""); print; exit
    }
  ' "$1" 2>/dev/null
}
# commit REF — full sha when REF names a commit, empty otherwise.
commit() { [ -n "$1" ] && git rev-parse --verify --quiet "$1^{commit}" 2>/dev/null; }
# resolve_rb "<sha> <subject>" — full sha of that review-branch commit: the
# sha when it is still above the feature branch, else the newest commit above
# it with that subject. Empty when neither matches.
resolve_rb() {
  local v="$1" sha subj c
  sha="${v%% *}"; subj="${v#* }"
  c="$(commit "$sha")"
  if [ -n "$c" ] && git merge-base --is-ancestor "$c" HEAD 2>/dev/null \
     && ! git merge-base --is-ancestor "$c" "$feature" 2>/dev/null; then
    printf '%s' "$c"; return
  fi
  [ "$subj" != "$v" ] || return 0
  git log --format='%H%x09%s' "$feature..HEAD" | awk -F'\t' -v s="$subj" '$2 == s { print $1; exit }'
}
# rbref REF — "<short sha> <subject>" for the frontmatter, double quotes in
# the subject replaced so the YAML scalar stays valid.
rbref() { git log -1 --format='%h %s' "$1" | tr '"' "'"; }

git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
  || note "_Not inside a git work tree, so there is no review state to describe._"

root="$(git rev-parse --show-toplevel)"
role="$root/.claude/rules/role.md"
[ -f "$role" ] || note "_This checkout (branch \`$(git branch --show-current)\`) has no \`.claude/rules/role.md\`, so it is not the review worktree. Run the setup script from the feature checkout and enter the worktree it creates; the review state is printed by \`scripts/review-state.sh\` once the session is there._"

feature="$(sed -n 's/^- Feature branch under review: `\(.*\)`$/\1/p' "$role" | head -n 1)"
tip="$(commit "refs/heads/$feature")"
[ -n "$tip" ] || note "_\`.claude/rules/role.md\` names no feature branch that exists (\`${feature:-none}\`). Re-run the setup script from the feature checkout to rewrite it._"

base="$("$HOME/.claude/skills/branch-review/scripts/review-diff-range.sh" 2>/dev/null \
  | sed -n 's/^base=//p' | head -n 1)"
base_sha=""
[ -n "$base" ] && base_sha="$(git merge-base "$base" "$feature" 2>/dev/null)"
[ -n "$base_sha" ] || note "_No base branch could be resolved for \`$feature\` (git-spice knows none; dev/main/master are absent), so the review range is unknown. Ask the user for the base._"

warn=()
rb="$(git branch --show-current)"

# --- working-tree health -----------------------------------------------------
health=()
git_dir="$(git rev-parse --git-dir)"
if [ -d "$git_dir/rebase-merge" ] || [ -d "$git_dir/rebase-apply" ]; then
  health+=("a rebase is in progress — finish or abort it before anything else")
fi
if [ -n "$(git status --porcelain 2>/dev/null | head -n 1)" ]; then
  health+=("the working tree has uncommitted changes (they may be an unfinished review)")
fi
if ! git merge-base --is-ancestor "$feature" HEAD 2>/dev/null; then
  health+=("**the review branch needs a restack** onto \`$feature\` — run \`git-spice branch restack\` first; the review-branch refs below are resolved by subject until then")
fi

# --- stage -------------------------------------------------------------------
last=""
if [ -d "$root/.review" ]; then
  last="$(find "$root/.review" -mindepth 1 -maxdepth 1 -type d -regex '.*/[0-9]+' \
    -printf '%f\n' | sort -n | tail -n 1)"
fi

marker=""; marker_what=""
todo=""; status=""
if [ -z "$last" ]; then
  stage=0; action=new
else
  todo="$root/.review/$last/TODO.md"
  status="$(fm "$todo" status)"; status="${status:-open}"
  if [ "$status" = upstreamed ]; then
    stage=$((last + 1)); action=new
    # The commit that last touched the upstreamed TODO.md closes the stage;
    # it sits at or above `review-branch-folded-up-to` and cannot be recorded in the file
    # it writes, so git supplies it.
    marker="$(git log -1 --format=%H -- "$todo")"
    marker_what="the commit that marked stage $last upstreamed"
    [ -n "$marker" ] || warn+=("stage $last's \`TODO.md\` says upstreamed but no commit carries it, so the settled boundary is unknown. Commit the file or read it to see what was fixed.")
  else
    stage="$last"; action=resume
    v="$(fm "$todo" review-branch-head-at-start)"
    marker="$(resolve_rb "$v")"
    marker_what="stage $stage's \`review-branch-head-at-start\`"
  fi
fi

# --- is the latest round done? ----------------------------------------------
sdir="$root/.review/$stage"
committed=no
if [ "$action" = resume ] && [ -f "$todo" ] \
   && git ls-files --error-unmatch "$todo" >/dev/null 2>&1 \
   && [ -z "$(git status --porcelain -- "$sdir" 2>/dev/null)" ]; then
  committed=yes
fi

fixes=(); fold=()
if [ "$action" = resume ]; then
  while read -r c; do
    [ -n "$c" ] || continue
    if git diff-tree --no-commit-id --name-only -r "$c" | grep -qv '^\.review/'; then
      fixes+=("$(git log -1 --format='%h %s' "$c")")
      fold+=("$(git log -1 --format=%B "$c" | sed -n 's/^Fold-into:[[:space:]]*//p' | head -n 1)")
    fi
  done < <(git rev-list --reverse "$feature..HEAD")
fi

out "### Review state"
out
out "- feature branch: \`$feature\` at \`$(short "$tip")\`; base branch: \`$base\`; review branch: \`$rb\` at \`$(short HEAD)\`"
if [ ${#health[@]} -gt 0 ]; then
  for h in "${health[@]}"; do out "- ⚠ $h"; done
fi
out

total=0; open=0
if [ "$action" = new ]; then
  if [ -z "$last" ]; then
    out "**No review stage exists yet. Start stage $stage fresh.**"
  else
    out "**Stage $last is complete and upstreamed. Start stage $stage fresh — do not resume stage $last.**"
  fi
else
  if [ -f "$todo" ]; then
    total="$(grep -c '^- \[[ x]\]' "$todo")"
    open="$(grep -c '^- \[ \]' "$todo")"
  fi
  if [ "$committed" = no ]; then
    out "**Stage $stage was started but its review is not committed (\`.review/$stage/\` is missing, untracked or modified). Continue that review — do not start another stage.**"
  elif [ ${#fixes[@]} -gt 0 ]; then
    out "**Stage $stage is reviewed and ${#fixes[@]} fix commit(s) wait on the review branch ($open of $total findings unticked). Do not review again; fix the remaining findings if the user asks, then hand off.**"
  elif [ "$open" -gt 0 ]; then
    out "**Stage $stage is reviewed and committed; $open of $total findings are unfixed and no fix commit exists yet. Do not review again; fixing starts when the user asks.**"
  else
    out "**Stage $stage shows every finding ticked, no fix commit remains on the review branch, yet its status is \`open\`. The feature session has probably folded the fixes without recording \`upstreamed\`. Check with the user before starting another stage.**"
  fi
fi

if [ ${#warn[@]} -gt 0 ]; then
  out
  for w in "${warn[@]}"; do out "- ⚠ $w"; done
fi

# --- range -------------------------------------------------------------------
n="$(git rev-list --count "$base_sha..$tip" 2>/dev/null || echo 0)"
out
out "#### Feature commits the review covers"
out
if [ "$n" -eq 0 ]; then
  out "**Nothing to review:** \`$feature\` has no commit beyond \`$base\`. Tell the user."
else
  out "**Review the feature branch's commits \`$(short "$base_sha")..$(short "$tip")\`** ($n commit(s), from the merge base with \`$base\` to the tip of \`$feature\`), every stage. This range is the whole review scope; the review-branch refs below only record bookkeeping."
  out
  out '```'
  git log --format='%h %s' --max-count=40 "$base_sha..$tip"
  [ "$n" -gt 40 ] && out "… $((n - 40)) more"
  out
  git diff --shortstat "$base_sha" "$tip"
  out '```'
  out
  out "Review \`git diff $(short "$base_sha") $(short "$tip")\`. Take the base and range from here, not from \`review-diff-range.sh\`."
fi

# --- review-branch history ---------------------------------------------------
out
out "#### Review-branch bookkeeping (not a review range)"
out
if [ -n "$marker" ]; then
  settled="$(git rev-list --count "$feature..$marker")"
  out "**Settled:** the $settled review-branch commit(s) above \`$feature\` up to and including \`$(rbref "$marker")\` (${marker_what}) belong to earlier stages and are done. Do not read them to find out what was fixed or ticked; the earlier stages' \`TODO.md\` files say that. This commit is where review-branch history is closed, not where reviewing starts."
  live="$(git log --format='%h %s' "$marker..HEAD")"
else
  out "No review-branch commit is recorded as settled."
  live="$(git log --format='%h %s' "$feature..HEAD")"
fi
if [ -n "$live" ]; then
  out
  out "Review-branch commits above the settled boundary, newest first:"
  out
  out '```'
  out "$live"
  out '```'
fi

# --- values to write ---------------------------------------------------------
if [ "$action" = new ] || [ "$committed" = no ]; then
  out
  out "#### Frontmatter for \`.review/$stage/TODO.md\`"
  out
  out '```yaml'
  out "status: open"
  out "review-branch-head-at-start: \"$(rbref HEAD)\""
  out '```'
  out
  out "_\`review-branch-head-at-start\` is the review branch's HEAD now, before the spec commit that adds the stage. It is a review-branch ref; the review still covers the feature commits above._"
fi

if [ ${#fixes[@]} -gt 0 ]; then
  out
  out "#### Handoff fields"
  out
  out "Valid while the review branch stays at \`$(short HEAD)\`. Print this block again after the spec commit that ticks the findings, and copy it into the handoff message:"
  out
  out '```'
  out "feature-branch: $feature"
  out "review-branch: $rb"
  out "review-worktree: $root"
  out "stage: $stage"
  out "review-tip: $(git log -1 --format='%h %s' HEAD)"
  out "fixes (oldest first):"
  for i in "${!fixes[@]}"; do
    out "- ${fixes[$i]} — Fold-into: ${fold[$i]:-MISSING}"
  done
  out '```'
fi
