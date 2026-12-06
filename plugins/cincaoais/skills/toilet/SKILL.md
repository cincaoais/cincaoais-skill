---
name: toilet
description: >
  Cleans a repo so agents read the code instead of stale prose. Old comments, specs, R&D results
  and docs make agents trust outdated information. Use when the user types /toilet or asks to clean
  up comments, docs, specs or slop. Scope is the path the user gives, else the whole repo.
---

# Toilet

Remove stale prose so the code is the only source of truth. Do not refactor, rename, or change behavior.

## 1. Inventory first

Show the user the full list before any edit: files to delete, Markdown files to shorten, files to strip comments from, and files left alone with the reason. Wait for the user's OK.

## 2. Strip comments and docstrings

Remove all comments and docstrings. Keep only:

- Tool directives: `# noqa`, `# type: ignore`, `// eslint-disable`, `// prettier-ignore`, `@ts-expect-error`, pragmas, shebangs, encoding lines.
- License headers.
- Comments about behavior of an outside system we cannot change (vendor, broker, platform, protocol), and only after checking the code still matches.

## 3. Our own confusing code

When a comment explains confusing code of our own, delete it and list the symbol as a refactor candidate (rename, extract, or type) in the report. Do not refactor.

## 4. Strip with a parser

Use a parser or tokenizer, never regex; for Python use `tokenize` or `ast`. Never change string literals. If removing a docstring leaves an empty body, insert `pass` or `...`.

## 5. Delete stale docs

Delete specs, plans, R&D results, notes and documentation folders.

## 6. Shorten Markdown

Shorten every remaining Markdown file, including CLAUDE.md and AGENTS.md, to a short plain explanation: what it is and how to run it. No history, no rationale.

## 7. Leave runtime and legal files alone

Do not change files the code or tooling loads at runtime (configs, prompt or template files, skill files, fixtures, package metadata) or license and notice files such as THIRD_PARTY_NOTICES.md. List them instead.

## 8. Deslop

If the `cursor-team-kit:deslop` skill is available, run it on the changed code to remove AI slop.

## 9. Prove nothing broke

Run the repo's tests, linter and build, and quote the output. If there are none, at least import or compile every changed file.

## 10. Large repos

For a large repo, split the work across Orca workers per the `orca-coordinator` skill, with pi for small bounded slices, one disjoint set of files per worker.

## 11. Report

Report counts deleted and shortened, kept comments with reason, refactor candidates, files left alone, and the test output.
