---
name: orca-coordinator
description: Use when the user types /orca-coordinator, or asks Claude Code to coordinate Orca dispatched workers ("use orca orchestration", "let the workers do most of the job", "assign pi or antigravity as workers", "have Neon review it"). Claude Code plans, writes self-contained specs, and verifies; pi builds and does the light tasks; Gemini on Antigravity does reviews and mid-level tasks; Sonnet on Antigravity builds code when the user says it is available.
---

# Orca coordinator

## 0. Load Orca's guide first

Invoke Orca's `orchestration` skill and run `orca skills get orchestration` before any Orca command; skip both if this session already did. Its version-matched guide is the authority on commands, flags, concurrency, waking and recovery. This skill adds the user's preferences, which win in two places: always pass `--model` to Antigravity, and always pass a spec file. The plugin's hook blocks a start without them.

## 1. Roles

Claude Code plans, writes self-contained specs, answers worker questions, verifies results and decides; it does not build. Pi workers build and take the light tasks. Gemini on Antigravity takes reviews and mid-level tasks. Sonnet on Antigravity builds only when the user says it is available. The reviewer is always a different vendor from Claude.

Claude reads at most 2-3 source files itself, plus sizes and listings to plan the split; bigger reads go to a scout worker.

## 2. Pick the worker agent and model

Run `agy models` once per run and use its full ids, level included; the ids below are Dec 2026 examples. Antigravity meters two separate buckets, Gemini and Claude/GPT. Before planning on a bucket, probe it with one tiny call, `agy -p "Reply OK" --model <id>`, and plan without it if that fails. Skip the probe when the user has said it is out.

| Task | First choice | Fallback |
|---|---|---|
| Code changes, scouts, digests, mapper cards, frame checks, test runs | pi builder: `--agent pi`, split per section 3 | `gemini-4-hydrogen-high`, then Sonnet if the user made it available |
| Tricky logic, risk or execution code | pi, with the types, signatures and edge cases written out in the spec | `claude-sonnet-5-5-high` if the user made it available, then `gemini-4-hydrogen-high` |
| Gemini chat research | Per the `gemini-chat` skill's "Who runs it" table | |
| Every review and audit | Neon reviewer: `--agent antigravity --model gemini-4-neon-high`, or `-medium` for a small change. Use `-xhigh` only when the user asks: other workers run the checks, so the reviewer only directs and judges. Not `gemini-pro-orchestrator-neon`: its internal Neon-to-Hydrogen handoff spends tokens and loses context | `gemini-4-carbon-high`, then a pi reviewer with smaller scope |

- Unavailable, a missing id, or NOT_FOUND at `worker-start`: drop one step down the fallback. NOT_FOUND mid-run: section 6 first.
- "Individual quota reached" is bucket-wide: skip that bucket and take the first fallback outside it, such as pi.
- The Hydrogen builder shares the reviewer's Gemini bucket, so keep it for when pi is out or has failed the task.
- Never repeat a failed start unchanged: fix the cause or take the next fallback.
- If every non-Claude reviewer is out, use a pi reviewer with smaller scope (one file or diff hunk each) and say the review was weaker. Use freebuff only when the user names it; it allows one session at a time.
- For a wide review, split it by file or diff section: Neon reviewers on risky sections, pi reviewers on small bounded sections, in parallel.
- Only Claude Code dispatches workers. A reviewer that needs more evidence sends its requested checks with `ask`; Claude Code dispatches them and replies with the output paths (the `build` skill has the steps).
- The user's latest word on availability wins. "Antigravity ran out" means none; "no pi for now" means skip every pi step; if nothing is left, report the task blocked.
- When unsure a task is small enough for pi, split it.

Pi's model comes from pi's config; pass `--model` only when the user names one.

## 3. Size tasks for pi

Pi has a small context; a worker that runs out of context stalls and never sends `worker_done`. Every pi task must fit these limits:

- Reading of about 100 KB or less (2-3 items, one repo area, one ebook chapter, one phase or section).
- One kind of job per worker: read, build or test. Workers given two kinds stalled before writing anything.
- One output file per worker, started within the first few tool calls and written one section at a time.
- Big syntheses are map-reduce: mappers each write a card of at most 15 KB; each reducer merges at most 6 cards; add levels until one report is left.
- When sizes or boundaries are unknown, scouts report sizes and split points first; the coordinator writes the mapper specs.
- Extending a large file: write a NEW file that imports the old one, at most 150 lines per append.

Antigravity takes larger slices, one clear deliverable each. Prefer many small workers; start them in waves at Orca's concurrency and start the next wave as workers return.

## 4. Specs

Write each spec to `.cincaoais/<run>/specs/<item>.md` and start the worker with `--environment local --spec-file <absolute path>`. It says target, change, files owned, acceptance, and the absolute output path.

This PC also runs live programs. Every spec that runs commands includes these rules:

- Put a `timeout` on anything that could hang, and never start a loop or background process without a limit.
- Never create a fake `sleep`, `kill`, `git` or other system command that calls the same name. One did, and it filled the PC's memory with 2,677 processes. Call the real one by full path.
- Do not stop, restart or type into any process, terminal or browser the worker did not start.

## 5. Plan gate

Show the user a short table (task | builder | reviewer | files owned | acceptance), then dispatch right away. Wait for the user's OK only when the message asks to review the plan, or the work touches risk or execution code, live accounts, secrets, money, or anything outward-facing.

## 6. While workers run

- Keep `.cincaoais/<run>/STATUS.md` current, at most 15 lines: done, running, next, needs the user. Update it when a worker starts or ends. When the user asks how it is going, answer from it in plain words.
- After each pi `worker-start`, `worker-read` it; pi's last line shows its context use, such as `53.7%/128k`. Idle at 0%: nudge with the spec path and task/dispatch IDs. Stalled or provider error: under 70%, send "write the report now from what you have" with the missing sections; over 70%, `worker-stop`, keep partial output, and dispatch a continuation from those files.
- `consumer_fenced` refusing `task-create`: run `run-use --id <run_id>` first.
- Antigravity `NOT_FOUND` without `worker_done`: open the output path; use it if it meets acceptance and `worker-stop`, else send one "continue", then fall back per section 2.
- Long jobs that outlive a worker run in Orca terminals.
- Close each worker you started once its result is read or its quota is out: `worker-release` when it has settled, else `worker-stop`, then `orca terminal close --terminal <handle>` for a tab that stays. Leave every other terminal alone.

When building a feature, the review and verify steps live in the `build` skill.
