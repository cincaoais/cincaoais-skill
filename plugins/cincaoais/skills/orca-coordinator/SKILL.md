---
name: orca-coordinator
description: The list of Orca workers this PC can run, what the user gives each one, and who stands in when one is out of quota. Use when the user types /orca-coordinator, asks for Orca orchestration or workers ("use orca orchestration", "let the workers do most of the job", "assign pi or antigravity as workers", "have Neon review it"), or when another skill needs to pick a worker.
---

# Orca workers

This is a list, not a workflow. The user's request, or the skill doing the work, decides the steps. Orca's own `orchestration` skill has the commands.

## Workers

| Worker | Start with | Use it for | Limits |
|---|---|---|---|
| Neon | `--agent antigravity --model gemini-4-neon-medium`; `-high` for a large change or risk code | Reviews and audits | Gemini quota. `-xhigh` only when the user asks. Not `gemini-pro-orchestrator-neon`, which wastes tokens and loses context |
| Carbon | `--agent antigravity --model gemini-4-carbon-high` | Stand-in for Neon | Gemini quota |
| Hydrogen | `--agent antigravity --model gemini-4-hydrogen-medium`; `-high` for code | Gemini chat sessions, stand-in for Helium and Sonnet | Gemini quota |
| Helium | `--agent antigravity --model gemini-helium-medium`; `-low` for tiny jobs | Reading, searching, digests | Gemini quota |
| Sonnet | `--agent antigravity --model claude-sonnet-5-5-medium`; `-high` for tricky or risk code | Writing code, checking Gemini's work | Antigravity's Claude/GPT quota. Keep about a fifth for checking Gemini's work |
| Claude Code Sonnet | `--agent claude --model claude-sonnet-5-6 --effort medium` | Stand-in for Sonnet | Spends the quota of the session you are in, so two at most |
| pi | `--agent pi`; `--model` only when the user names one | Tiny jobs with nothing to decide, unless the user's prompt gives it more; then any job they name, or a bigger share of all of them | Costs API credit and may be removed, so nothing may depend on it. Reads about 100 KB, then stalls without reporting, so split bigger jobs into small ones |
| Gemini chat (`--task`) | `gemini-chat` skill (`ask-gemini.sh --task` with GitHub MCP) | Remote builder on a GitHub feature branch/PR, or research/Deep Research | Uses Gemini Pro web quota (separate from Antigravity/Claude/pi). One call at a time (shared lock). Cannot run local commands or tests; coordinator pulls the branch to test and have Sonnet review it |

The plugin's hook blocks a start without `--spec-file`, and an Antigravity start without `--model`. If an id is missing, `agy models` lists the current ones.

## Who gets which job

| Job | Used by | First choice | If it is out |
|---|---|---|---|
| Commands and tests with a clear answer | All | Claude Code itself, no worker | |
| Reader: code, sources, web search, finished pages | `research`, `build`, `strategy-review` | Helium | Hydrogen |
| Builder: code and scripts | `build`, `strategy-review`, `toilet` | Sonnet | Hydrogen `-high`, then Gemini chat (`--task` + GitHub MCP, on a branch/PR; coordinator tests locally), then pi with the types and edge cases written out |
| Reviewer | `build`, `strategy-review` | Neon | Carbon, then pi with one file at a time; say the review was weaker |
| Checker or reviewer of anything Gemini made, Gemini chat included | `research`, `build`, `gemini-chat` | Sonnet | Claude Code Sonnet, then Neon; say the check was weaker |
| Finder in a split review | `build` | Sonnet | Claude Code Sonnet, then none: Neon reviews alone. Never Gemini |
| Review check that needs judgement | `build` | Sonnet | Claude Code Sonnet, then Helium |
| Gemini chat session: a worker asks gemini.google.com and saves the answers as research leads | `research`, `strategy-review`, `gemini-chat` | Hydrogen; Neon `-high` for hard topics | pi, then the rest of the "Who runs it" table in `gemini-chat` |

Whoever checks the work comes from a different vendor than whoever did it. The vendor is who made the model: Sonnet on Antigravity is still Claude.

## Quota

- Antigravity has two separate quotas, Gemini and Claude/GPT. `agy usage` shows both. "Individual quota reached" means that whole quota is out, so pick a stand-in outside it.
- `orca account list --json | jq .result.rateLimits.claude` shows Claude Code's; `usedPercent` is what is gone. Print nothing else from it: it holds account emails.
- The user's prompt wins over both tables: who is available, who gets more work and who gets less. "Antigravity ran out" means both of its quotas.
- `NOT_FOUND` from a running Antigravity worker does not mean the work is lost. Open its output file before replacing it.

## Safety rules for workers

This PC also runs live programs. Copy these into the spec of every worker that runs commands:

- Put a `timeout` on anything that could hang, and never start a loop or background process without a limit.
- Never create a fake `sleep`, `kill`, `git` or other system command that calls the same name. One did, and it filled the PC's memory with 2,677 processes. Call the real one by full path.
- Do not stop, restart or type into any process, terminal or browser you did not start.
