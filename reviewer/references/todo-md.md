# `.review/<n>/TODO.md`

- [Purpose](#purpose)
- [Example of an open stage](#example-of-an-open-stage)
- [Example of an upstreamed stage](#example-of-an-upstreamed-stage)
- [Frontmatter fields](#frontmatter-fields)
- [Body](#body)

## Purpose

`TODO.md` is the stage's checklist and its record of where the stage stands
relative to the review branch's history. The
[review state script](../scripts/review-state.sh) reads the frontmatter to
tell which review-branch commits are settled and whether the stage is done.

## Example of an open stage

Written by the reviewer in the spec commit that adds the stage. The reviewer
ticks boxes in later spec commits as fix commits land.

```markdown
---
status: open
review-branch-head-at-start: "3e76f2f docs(review): close stage 0"
---
# TODO — stage 1

Findings from the branch review of `alandreev/tntp-11386-slowlog` against
`master` (2026-12-04).

**Bugs** — [01-bugs.md](./01-bugs.md)

- [x] B1 — CONFIG SET accepts a negative `slowlog-max-len`
- [ ] B2 — redaction skips `AUTH` with an empty username

**Refactoring** — [02-refactoring.md](./02-refactoring.md)

- [ ] R1 — `slowlog_entry` builds the argument list twice

**Style and docs** — [03-style-docs.md](./03-style-docs.md)

- [x] S1 — `compatibility.md` lists SLOWLOG HELP as unsupported
```

## Example of an upstreamed stage

The same file after a feature session folded the stage's fixes in. That
session changes `status` and adds `review-branch-folded-up-to`, copied from the handoff's
`review-tip` line, and commits the file alone on the review branch.

```markdown
---
status: upstreamed
review-branch-head-at-start: "3e76f2f docs(review): close stage 0"
review-branch-folded-up-to: "9c1d4aa docs(review): tick stage 1 findings"
---
# TODO — stage 1

…
```

The commit that adds `status: upstreamed` closes the stage. The file cannot
name that commit, so the review state script takes it from git: the commit
that last touched this `TODO.md`. The next stage's `review-branch-head-at-start` is the
review branch's HEAD when it begins, which is that commit.

## Frontmatter fields

| field | written by | meaning |
| --- | --- | --- |
| `status` | reviewer (`open`), feature session (`upstreamed`) | `upstreamed` means the stage's fixes live in the feature commits |
| `review-branch-head-at-start` | reviewer | review-branch HEAD when the stage began; commits at or below it were settled by earlier stages |
| `review-branch-folded-up-to` | feature session | the last review-branch commit whose fixes are in the feature commits |

- A ref is a double-quoted `"<sha> <subject>"`. Quotes keep the `: ` inside
  conventional-commit subjects valid YAML.
- A restack rewrites shas and keeps subjects, so the script resolves a ref
  by sha first and by subject second.
- The fields name review-branch commits only. The feature range of a review
  is always the merge base with the base branch up to the feature tip, and
  the script prints it, so `TODO.md` does not record it.

## Body

One checkbox per finding ID (`B1`, `R1`, `S1`, …) with a one-line summary,
grouped by the review file that explains the finding. A box is ticked in a
spec commit after the fix commit for it lands; a fix commit never touches
`.review/`.
