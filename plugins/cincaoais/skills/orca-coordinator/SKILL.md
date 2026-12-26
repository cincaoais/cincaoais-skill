---
name: orca-coordinator
description: Use when the user types /orca-coordinator, or asks Claude Code to coordinate Orca dispatched workers ("use orca orchestration", "let the workers do most of the job", "assign pi or antigravity as workers", "have Neon review it"). Claude Code plans, writes self-contained specs, runs the simple checks and verifies; Gemini on Antigravity reviews, reads and takes mid-level tasks; Sonnet on Antigravity builds code when it has quota; pi takes only very light jobs.
---

# Orca coordinator

## 0. Load Orca's guide first

Invoke Orca's `orchestration` skill and run `orca skills get orchestration` before any Orca command; skip both if this session already did. Its version-matched guide is the authority on commands, flags, concurrency, waking and recovery. This skill adds the user's preferences, which win in two places: always pass `--model` to Antigravity, and always pass a spec file. The plugin's hook blocks a start without them.

## 1. Roles

Claude Code is the only coordinator. It plans, writes self-contained specs, runs every command or test that has a clear answer, answers worker questions, verifies results and decides. None of that goes to a worker. It does not build. Gemini on Antigravity reviews, reads and takes mid-level tasks. Sonnet on Antigravity builds when it has quota. Whoever judges the work is from a different vendor than whoever did it. Vendor means who made the model, not which harness runs it: Gemini judges what Claude did, with Sonnet only as a finder, and Sonnet judges what Gemini did.

Claude reads at most 2-3 source files itself, plus sizes and listings to plan the split; bigger reads go to a scout worker.

## 2. Pick the worker agent and model

Run `agy models` once per run and use its full ids, level included; the ids below are Dec 2026 examples. Start them with `--agent antigravity --model <id>`. Antigravity meters two separate buckets, Gemini and Claude/GPT. Before planning, read what each plan has left: `agy usage` for both buckets, and `orca account list --json | jq .result.rateLimits.claude` for Claude Code, where `usedPercent` is what is gone. Print nothing else from that JSON: it holds account emails. Among workers good enough for the job, use the plan with the most left; when it is close, take the table's first choice.

| Task | First choice | Fallback |
|---|---|---|
| Commands, tests and checks with a clear answer | Claude Code itself, as one script that saves its output | None: this is the coordinator's own work |
| A very light, fast job that needs no judgement | The light worker, section 7 | `gemini-helium-low` |
| Reading: scouts, digests, mapper cards | `gemini-helium-medium` | `gemini-4-hydrogen-medium` |
| Code changes | `claude-sonnet-5-5-medium`; `-high` for tricky logic, risk or execution code | `gemini-4-hydrogen-high`, then the light worker with the types, signatures and edge cases written out |
| Gemini chat research | Per the `gemini-chat` skill's "Who runs it" table | |
| Finders in a split review (`build` section 5) | `claude-sonnet-5-5-medium` | Claude Code Sonnet: `--agent claude --model claude-sonnet-5-6 --effort medium`, two at most because it spends the coordinator's own quota. After that no finders: Neon reviews alone |
| Review checks that need judgement | `claude-sonnet-5-5-medium` | Claude Code Sonnet as above, then `gemini-helium-medium` |
| Judging what Gemini did: its research, Gemini chat included, and its code | `claude-sonnet-5-5-medium`; `-high` for risk code. Keep about a fifth of Antigravity's Claude/GPT bucket back for this | Claude Code Sonnet as above, then `gemini-4-neon-medium` with a note that the check was weaker |
| Every other review and audit | `gemini-4-neon-medium` for a small change, `-high` for a large one or risk code. Use `-xhigh` only when the user asks: others run the checks, so the reviewer only directs and judges. Not `gemini-pro-orchestrator-neon`: its internal Neon-to-Hydrogen handoff spends tokens and loses context | `gemini-4-carbon-high`, then the light worker with a smaller scope |

- Neon, Carbon, Hydrogen and Helium share the Gemini bucket, and the user wants it to last. Run what you can yourself, give one worker several small jobs of the same kind, and use the lowest level that fits.
- Unavailable, a missing id, or NOT_FOUND at `worker-start`: drop one step down the fallback. NOT_FOUND mid-run: section 6 first.
- "Individual quota reached" is bucket-wide: skip that bucket and take the first fallback outside it.
- Never repeat a failed start unchanged: fix the cause or take the next fallback.
- If only the light worker is left for a review, give it one file or diff hunk at a time and say the review was weaker. Use freebuff only when the user names it; it allows one session at a time.
- Split a review of more than about 300 changed lines: Neon takes the risky parts and the verdict, finders take the rest, all started together. Never use a Gemini model as a finder: it spends the bucket the split is meant to save.
- Only Claude Code dispatches workers. A reviewer that needs more evidence sends its requested checks with `ask`; the `build` skill has the steps.
- The user's latest word on availability wins. "Antigravity ran out" means none of its models. If nothing is left for a task, report it blocked.

## 3. Size tasks

- One clear deliverable and one kind of job per worker: read, build or test. Workers given two kinds stalled before writing anything.
- One output file per worker, started within the first few tool calls and written one section at a time.
- Big syntheses are map-reduce: mappers each write a card of at most 15 KB; each reducer merges at most 6 cards; add levels until one report is left. Merged research keeps the source of every claim.
- When sizes or boundaries are unknown, one scout reports sizes and split points first; the coordinator writes the mapper specs.
- Start independent workers together, up to Orca's concurrency, and the next wave as they return.

## 4. Specs

Write each spec to `.cincaoais/<run>/specs/<item>.md` and start the worker with `--environment local --spec-file <absolute path>`. It starts with the goal in the user's words and what is out of scope, copied from the run's `frame.md` or `RUN.md` (write `frame.md` first if there is neither). Then it says target, change, files owned, acceptance, and the absolute output path.

This PC also runs live programs. Every spec that runs commands includes these rules:

- Put a `timeout` on anything that could hang, and never start a loop or background process without a limit.
- Never create a fake `sleep`, `kill`, `git` or other system command that calls the same name. One did, and it filled the PC's memory with 2,677 processes. Call the real one by full path.
- Do not stop, restart or type into any process, terminal or browser the worker did not start.

## 5. Plan gate

Show the user a short table (task | builder | reviewer | files owned | acceptance), then dispatch right away. Wait for the user's OK only when the message asks to review the plan, or the work touches risk or execution code, live accounts, secrets, money, or anything outward-facing. Research always waits for the user's yes to its frame; in a scheduled run, an approved frame or `RUN.md` is that yes.

## 6. While workers run

- Keep `.cincaoais/<run>/STATUS.md` current, at most 15 lines: done, running, next, needs the user. Update it when a worker starts or ends. When the user asks how it is going, answer from it in plain words.
- `consumer_fenced` refusing `task-create`: run `run-use --id <run_id>` first.
- Antigravity `NOT_FOUND` without `worker_done`: open the output path; use it if it meets acceptance and `worker-stop`, else send one "continue", then fall back per section 2.
- Long jobs that outlive a worker run in Orca terminals.
- Close each worker you started once its result is read or its quota is out: `worker-release` when it has settled, else `worker-stop`, then `orca terminal close --terminal <handle>` for a tab that stays. Leave every other terminal alone.

When building a feature, the review and verify steps live in the `build` skill.

## 7. The light worker: pi

Start it with `--agent pi`, and `--model` only when the user names one. It costs API credit and the user may remove it, so nothing may depend on it. If `pi` is not installed or the user says no pi, take the next choice in section 2.

- Use it for a very light, fast job with nothing to decide, such as one small text edit or one short file to summarize. Use it for bigger work only when Antigravity is out of usage.
- In a split review it may answer one small question per worker, such as "is this earlier finding fixed?" or "would this test still pass without the fix?". Its answer is a hint: Neon or Claude Code confirms it.
- Never give it the coordinator's work: planning, running checks or verifying.
- Its context is small, and a worker that runs out stalls without sending `worker_done`. Keep its reading under about 100 KB. To extend a large file, have it write a new file that imports the old one, at most 150 lines per append.
- After each start, `worker-read` it; its last line shows its context use, such as `53.7%/128k`. Idle at 0%: nudge with the spec path and task/dispatch IDs. Stalled or provider error: under 70%, send "write the report now from what you have" with the missing sections; over 70%, `worker-stop`, keep partial output, and dispatch a continuation from those files.
