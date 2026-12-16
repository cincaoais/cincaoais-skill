---
name: toilet
description: >
  Cleans a repo so agents read the code instead of stale prose. Old comments, specs, R&D results
  and docs make agents trust outdated information. Four levels: low strips comments, medium also
  deletes stale docs, high also turns agent instructions (CLAUDE.md, AGENTS.md, rules, skills) into
  lints, tests and hooks, and max also runs a blinded eval to prove which remaining instructions
  earn their context. Use when the user types /toilet or asks to clean up comments, docs, specs,
  slop or agent instructions. Scope is the path the user gives, else the whole repo.
argument-hint: "[low|medium|high|max] [path]"
hooks:
  PreToolUse:
    - matcher: "Bash|PowerShell"
      hooks:
        - type: command
          command: 'bash "${CLAUDE_PLUGIN_ROOT}/skills/toilet/commit-guard.sh"'
---

# Toilet

Remove stale prose so the code is the only source of truth. Do not refactor, rename, or change what the product does. `high` and `max` add checks (types, lints, tests, hooks), never product behavior.

## 0. Pick a level

If the user or the calling skill named a level, use it. Otherwise ask with AskUserQuestion, one option per level:

- `low`: comments and docstrings.
- `medium`: also stale docs and Markdown.
- `high`: also agent instructions turned into checks.
- `max`: also a blinded eval of the instructions left, which takes many agent runs.

Each level includes everything below it. A step marked with a level runs only at that level and above; unmarked steps run at every level.

Before any edit, in the repo root, snapshot what step 13 cleans back to and make one temp root outside the repo. Every temporary directory the run needs goes under that root.

```bash
mkdir -p .toilet
ex=$(git rev-parse --git-path info/exclude); grep -qxF .toilet/ "$ex" || echo .toilet/ >> "$ex"
git status --porcelain --ignored > .toilet/before.txt
mktemp -d > .toilet/tmp-root
```

At `high` and `max`, also write the current branch name to `.toilet/active` (`git branch --show-current > .toilet/active`), then create the branch `toilet-audit` and commit each step on it separately.

If `.toilet/` already exists, an earlier run stopped before step 13. Tell the user, run step 13's cleanup from that run's files but ask before deleting anything, because the user may have added files since, then start over.

## 1. Inventory first

Show the user the full list before any edit: files to delete, Markdown files to shorten, files to strip comments from, and files left alone with the reason. At `high` and `max`, read `${CLAUDE_SKILL_DIR}/agent-docs.md` first and add its inventory. Wait for the user's OK.

## 2. Strip comments and docstrings

Remove all comments and docstrings. Keep only:

- Tool directives: `# noqa`, `# type: ignore`, `// eslint-disable`, `// prettier-ignore`, `@ts-expect-error`, pragmas, shebangs, encoding lines.
- License headers.
- Comments about behavior of an outside system we cannot change (vendor, broker, platform, protocol), and only after checking the code still matches.

A comment that states a rule (`do not remove`, `call X before Y`, `keep in sync with Z`) is an ENFORCEABLE claim. At `high` and `max`, leave it to step 7, which turns it into a check before deleting it. Below `high`, delete it and list it in the report as an unenforced rule.

## 3. Our own confusing code

When a comment explains confusing code of our own, delete it and list the symbol as a refactor candidate (rename, extract, or type) in the report. Do not refactor.

## 4. Strip with a parser

Use a parser or tokenizer, never regex; for Python use `tokenize` or `ast`. Never change string literals. If removing a docstring leaves an empty body, insert `pass` or `...`.

## 5. Delete stale docs (`medium`)

Delete specs, plans, R&D results, notes and documentation folders. At `high` and `max`, leave specs and architecture docs to step 7, which turns their enforceable rules into checks before deleting them.

## 6. Shorten Markdown (`medium`)

Shorten every remaining Markdown file to a short plain explanation: what it is and how to run it. No history, no rationale. Leave agent instruction files (CLAUDE.md, AGENTS.md, GEMINI.md, and files under `.claude/` and `.cursor/rules/`) to step 7; below `high`, list them as left alone.

## 7. Agent instructions (`high`)

Follow `${CLAUDE_SKILL_DIR}/agent-docs.md`.

## 8. Leave runtime and legal files alone

Do not change files the code or tooling loads at runtime (configs, prompt or template files, skill files, fixtures, package metadata) or license and notice files such as THIRD_PARTY_NOTICES.md. List them instead. Step 7 brings agent instructions into scope, including skills the repo ships; prompt and template files the product loads at runtime stay off-limits at every level.

## 9. Deslop

If the `cursor-team-kit:deslop` skill is available, run it on the changed code to remove AI slop.

## 10. Prove nothing broke

Run the repo's tests, linter and build, and quote the output. If there are none, at least import or compile every changed file.

## 11. Eval (`max`)

Follow `${CLAUDE_SKILL_DIR}/eval.md`.

## 12. Large repos

For a large repo, split the work across Orca workers per the `orca-coordinator` skill, with pi for small bounded slices, one disjoint set of files per worker. Workers commit on their own branches, never on the branch the run started from; merge each into `toilet-audit`. As you create each worker's worktree and branch, append a `<path><TAB><branch>` line to `.toilet/created`.

## 13. Clean up, then report

At `high` and `max`, delete `.toilet/active` first. Read everything the report needs from `.toilet/` (at `max`, `.toilet/report.md`), then remove what the run left behind:

1. Each worktree in `.toilet/created`: `orca worktree rm --worktree path:<path> --delete-branch` for an Orca worktree, else `git worktree remove <path>`. Then delete each listed branch that still exists with `git branch -d`, run from the branch the workers merged into. Never pass `--force` or `-D`: a refusal means uncommitted or unmerged work, so report it. Keep `toilet-audit`; it is the result.
2. The temp root: `rm -rf "$(cat .toilet/tmp-root)"`.
3. Paths new since the snapshot: `git status --porcelain --ignored | grep -vxFf .toilet/before.txt`. Delete every new `!!` path (caches, build output). A new `??` path is untracked but not ignored and may be the user's: list these and ask before deleting.
4. `rm -rf .toilet`.

If the run works in a worktree Orca created for it, it cannot remove its own folder: give the user `orca worktree rm --worktree path:<path> --delete-branch` to run after merging `toilet-audit`.

Report the level, counts deleted and shortened, kept comments with reason, unenforced rules, refactor candidates, files left alone, the test output, the paths cleanup deleted, and anything it refused to delete. At `high` and `max`, add bytes removed per file and the checks added; at `max`, add the eval report and the judgment calls left for the user.
