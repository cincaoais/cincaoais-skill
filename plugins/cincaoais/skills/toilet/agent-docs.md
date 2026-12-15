# Agent instructions (`high` and `max`)

Turn every rule in agent-facing text that a check can enforce into that check, then cut the rest to the judgment no check can capture. Prose is a suggestion; a failing check is a fact.

Keep working files in `.toilet/` and add that path to `.git/info/exclude`. Never commit them.

## Inventory

1. Find every agent-facing text in scope: CLAUDE.md and CLAUDE.local.md at any depth, AGENTS.md, GEMINI.md, `.claude/rules/`, `.claude/skills/`, `.claude/commands/`, `.claude/agents/`, `.cursor/rules/`, `.cursorrules`, `.github/copilot-instructions.md`, REVIEW.md, skills the repo ships, every architecture, spec or ADR Markdown file, and code comments that state a rule (from step 2). Note user-level files (`~/.claude/CLAUDE.md`, `~/.claude/skills/`) and enabled plugins, but do not edit them.
2. For each file record the path, bytes, approximate tokens (bytes / 4), and when it loads: always, on demand, path-scoped, or only when referenced.
3. If available, run `MSYS_NO_PATHCONV=1 claude -p "/skill-doctor"` (without the prefix, Git Bash turns `/skill-doctor` into a file path) and record each skill's usage and context cost.
4. Split every file into single claims and classify each:
   - RESTATES: repeats what code, types, config or file names already say. Delete it, unless it records why something non-obvious is so and the code does not.
   - ENFORCEABLE: could be a type, lint rule, compiler flag, test, CI step or Claude Code hook. Name the mechanism, convert it, then delete it.
   - JUDGMENT: needs judgment no check can capture. Keep it only if it fits in one or two lines.
   - STALE or CONFLICTING: wrong today, or contradicts another claim or the code. Flag it for the user.
5. Write `.toilet/inventory.md`: one table per file (claim, class, action, mechanism) and total bytes per class.

Show the totals and the STALE or CONFLICTING list with the step 1 inventory.

## Convert and prune

For each ENFORCEABLE claim, most impactful first:

1. Implement the check with the repo's existing tooling. Prefer a type, then a lint, then a test, then a CI script, then a Claude Code hook. Add a new tool only if nothing existing can express the rule, and say so.
2. Prove it bites: add a deliberate violation, confirm the check fails with an error that tells an agent how to fix it, then revert the violation.
3. Only then delete the prose.

Then delete RESTATES claims, cut JUDGMENT claims to the fewest words, and restructure the root file so it holds only what checks cannot catch. Move guidance that matters to one part of the codebase into path-scoped rules or nested files. Delete each spec and architecture doc once its rules are checks; move any JUDGMENT claim worth keeping into the root file or a path-scoped rule first.

Show before and after bytes per file and the list of new checks, and wait for the user's OK.
