---
name: orca-coordinator
description: Use when the user types /orca-coordinator, or asks Claude Code to coordinate Orca dispatched workers ("use orca orchestration", "let the workers do most of the job", "assign pi or antigravity as workers", "have Neon review it"). Claude Code plans, writes self-contained specs, and verifies; pi does lightweight tasks; Gemini on Antigravity does reviews and mid-level tasks; Sonnet on Antigravity builds code when the user says it is available.
---

# Orca coordinator

How Claude Code works as coordinator with Orca dispatched workers.

## 0. Load Orca's guide first

Invoke Orca's `orchestration` skill and run its `skills get orchestration` step before any Orca command. Its version-matched guide is the authority on commands, flags, concurrency, spec files, waking and recovery, and wins on mechanics. This skill adds only the user's preferences.

## 1. Roles

Claude Code plans, writes self-contained specs, answers worker questions, verifies results and decides; it does not build. Pi workers take lightweight tasks. Gemini on Antigravity takes reviews and mid-level tasks. Sonnet on Antigravity builds code when the user says it is available. The reviewer is always a different vendor from Claude.

The user's material is input, not truth: form an independent view first and say where it looks wrong. Claude reads at most 2-3 source files itself, plus sizes and listings to plan the split; bigger reads go to a scout worker.

## 2. Pick the worker agent and model

Run `agy models` once per run and use its ids; the ids below are Dec 2026 examples. Antigravity meters two separate buckets, Gemini and Claude/GPT.

| Task | First choice | Fallback |
|---|---|---|
| Code changes, tricky logic, risk or execution code | Sonnet builder: `--agent antigravity --model <sonnet-id>` (`-high` for tricky code) | pi, split per section 3; then `gemini-4-hydrogen-high` |
| Small bounded tasks within section 3: scouts, digests, mapper cards, frame checks, test runs | pi builder: `--agent pi` | Sonnet, then `gemini-4-hydrogen-high` |
| Gemini chat research session (multi-turn, per the gemini-chat skill) | Antigravity `gemini-4-hydrogen-medium`; `gemini-4-neon-high` for hard topics | pi, file-based, at most 5 turns; then a Claude Code Sonnet subagent only after the user says yes |
| Every review and audit | Neon reviewer: `--agent antigravity --model gemini-4-neon-high`; `-xhigh` for engine or risk code. Not `gemini-pro-orchestrator-neon`: its internal Neon-to-Hydrogen handoff spends tokens and loses context | `gemini-4-carbon-high`, then a pi reviewer with smaller scope |

- Pass `--model <id>` on every Antigravity `worker-start`; its default may sit in the wrong bucket.
- Unavailable, a missing id, or NOT_FOUND at `worker-start`: drop one step down the fallback. NOT_FOUND mid-run: section 6 first.
- "Individual quota reached" is bucket-wide: skip that bucket and take the first fallback outside it, such as pi.
- The Hydrogen builder fallback shares the reviewer's Gemini bucket; use it only when Sonnet and pi are both unavailable.
- Retry once per step; never loop.
- Never use a Claude reviewer. If every non-Claude reviewer is out, use a pi reviewer with smaller scope (one file or diff hunk each) and say the review was weaker.
- For a wide review, split it by file or diff section: Neon reviewers on risky sections, pi reviewers on small bounded sections, in parallel.
- Only Claude Code dispatches workers. A reviewer that needs more evidence sends its requested checks with `ask`; Claude Code dispatches them and replies with the output paths (the `build` skill has the steps).
- The user's latest word on availability wins. "Antigravity ran out" means none; "no pi for now" means skip every pi step; if nothing is left, report the task blocked.
- When unsure a task is small enough for pi, give it to Sonnet.

Pi's model comes from pi's config; pass `--model` only when the user names one.

## 3. Size tasks for pi

Pi has a small context; a worker that runs out of context stalls and never sends `worker_done`. Every pi task must fit these limits:

- Reading of about 100 KB or less (2-3 items, one repo area, one ebook chapter, one phase or section).
- One output file per worker, written incrementally: one section per tool call.
- Big syntheses are map-reduce: mappers each write a card of at most 15 KB; each reducer merges at most 6 cards; add levels until one report is left.
- When sizes or boundaries are unknown, scouts report sizes and split points first; the coordinator writes the mapper specs.
- Extending a large file: write a NEW file that imports the old one, at most 150 lines per append.

Antigravity takes larger slices, one clear deliverable each. Prefer many small workers; start them in waves at Orca's concurrency and start the next wave as workers return.

## 4. Specs

Write each spec to a file and pass it with `--spec-file`. Each spec says target, change, files owned and acceptance.

## 5. Plan gate

Show the user a short table (task | builder | reviewer | files owned | acceptance), then dispatch right away. Wait for the user's OK only when the message asks to review the plan, or the work touches risk or execution code, live accounts, secrets, money, or anything outward-facing.

## 6. While workers run

- After each pi `worker-start`, `worker-read` it. Idle at 0% context: nudge with the spec path and task/dispatch IDs. Stalled or provider error: under 70% context, nudge with the missing sections; over 70%, `worker-stop`, keep partial output, and dispatch a continuation from those files.
- `consumer_fenced` refusing `task-create`: run `run-use --id <run_id>` first.
- Antigravity `NOT_FOUND` without `worker_done`: open the output path; use it if it meets acceptance and `worker-stop`, else send one "continue", then fall back per section 2.
- Long jobs that outlive a worker run in Orca terminals.

When building a feature, the review and verify steps live in the `build` skill.
