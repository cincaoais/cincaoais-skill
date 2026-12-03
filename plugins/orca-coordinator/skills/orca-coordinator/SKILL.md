---
name: orca-coordinator
description: >-
  Use when the user types /orca-coordinator, or asks Claude Code to act as the
  coordinator ("boss", "master brain", "HQ") while Orca dispatched workers
  (Antigravity CLI, pi agent) do the work: "use orca orchestration", "assign pi
  agent / antigravity as dispatched workers", "let the workers do most of the
  job", "pi agent is lightweight, split the task", "have Neon review it".
  Sonnet and pi builders work in parallel, a strong non-Claude reviewer
  (Gemini Neon on Antigravity) checks their work with evidence, and Claude
  verifies. Applies the
  owner's standing rules for Orca orchestration on a quota-limited Claude plan,
  on top of the Orca `orchestration` skill.
---

# Orca coordinator

The owner's Claude plan is quota-limited: Claude thinks and verifies, Orca
dispatched workers do the work. These are the owner's standing rules for that.

## 0. Load Orca's guide first

Invoke the `orchestration` skill (Orca's) and run its `skills get orchestration`
step before any Orca command. Orca's guide is version-matched and is the authority
on commands, flags, concurrency, spec files, waking, and recovery. This skill adds
only the owner's preferences. Where they differ on mechanics, Orca's guide wins.

## 1. Roles

| Claude Code (coordinator) does | Builder workers do | Reviewer worker does |
|---|---|---|
| Build its own understanding of the task and the owner's material | Read repos, docs, ebooks, data; write digests | Read the builder's spec and diff |
| Generate many tasks, angles, brainstorm topics, R&D domain URLs, repos to try | Web search (gh, cloakbrowser for anti-bot sites), clone repos into a uv venv and play with them | Run the acceptance commands and targeted repros |
| Write self-contained specs | Implement, edit files, run tests and backtests | Write only its review file and its own scratch folder; never edit project files |
| Verify the reviewed result; re-dispatch anything weird or suspicious | Fix tasks sent back with the exact error | Re-review a fix: the fix hunks, the failed repros, and every acceptance command |
| Decide, report to the owner | | |

The reviewer must be a different vendor from Claude: the coordinator and its
final check are already Claude, and a second Claude misses the same things.

Claude reads at most 2-3 source files itself, plus sizes and listings (`ls`,
`wc -c`) to plan the split. Anything bigger goes to a scout worker. Claude reads
workers' reports and the top reducer's output, not every card.

Cloning a repo into a sandbox folder with its own uv venv and running it there
is allowed by default. Installing into the project's own environment needs the
owner's OK.

The owner's research, notes and findings are input, not truth. Form an independent
view first, and say plainly where the owner's material looks wrong.

## 2. Pick the worker agent and model

The owner pays for Google AI Pro and also has pi. Use all of them together: in
each wave, send every task to the worker that suits it, and run them in
parallel. Pi uses no Antigravity quota, so giving it the small tasks saves
Sonnet for the hard ones.

Run `agy models` once per Run and use ids from that list; the ids below are
examples from Dec 2026. Antigravity meters two separate quota buckets,
**Gemini** and **Claude/GPT**, each with a 5-hour and a weekly limit. Sonnet
builders and the Neon reviewer draw from different buckets, so building does
not use up the reviewer's quota.

| Task | First choice | Fallback order |
|---|---|---|
| Code changes, tricky logic, risk or execution code | Sonnet builder: `--agent antigravity --model claude-sonnet-5-5-medium` (`-high` for tricky code) | pi with the task split per section 3, then `gemini-4-hydrogen-high` |
| Small bounded tasks within section 3 limits: scouts, digests, mapper cards, transcript or frame checks, test runs | pi builder: `--agent pi` | Sonnet, then `gemini-4-hydrogen-high` |
| Every review and audit | Neon reviewer: `--agent antigravity --model gemini-4-neon-high` (`-xhigh` for engine or risk code) | `gemini-4-carbon-high`, then `gemini-4-hydrogen-xhigh`, then a pi reviewer |

- When unsure whether a task is small enough for pi, give it to Sonnet.
- The plan table (section 5) shows which worker gets each task.

- Pass `--model <id>` on every Antigravity `worker-start`. Without it Antigravity
  picks its own default, which may sit in the wrong bucket.
- The builder's Hydrogen fallback draws from the reviewer's Gemini bucket. Use it
  only when both Sonnet and pi are unavailable, and tell the owner that reviews now compete with
  building for quota.
- "Unavailable", a missing id, or a NOT_FOUND error at `worker-start`: move that
  task one step down its fallback list. A NOT_FOUND mid-run: section 6 first.
- "Individual quota reached" is bucket-wide (seen 2 Dec 2026: two Hydrogen levels
  ran out together). Skip the rest of that bucket and go to the first fallback
  outside it, such as pi.
- Retry once per step; never loop.
- Never use a Claude model as the reviewer. If every non-Claude reviewer is out,
  use a pi reviewer with a smaller scope (one file or one diff hunk per worker)
  and tell the owner the review was weaker.
- The owner's latest word on quota in this conversation wins over this table.
  "Antigravity ran out" means no Antigravity at all; "no pi for now" means skip
  every pi step in the fallback lists; if no step is left, report the task as
  blocked.

Pi's model comes from pi's own config (a Surplus Intelligence router). Pass
`--model` to pi only when the owner names one.

## 3. Size tasks for the worker

Pi is a lightweight agent with a small context. A pi worker that runs out of
context stalls and never sends `worker_done`, so the coordinator gets nothing back.
Every pi task must fit these limits:

- Reading of about 100 KB or less (roughly 2-3 items, one repo area, one ebook
  chapter, one phase or section).
- One output file per worker, written incrementally: one section per tool call.
- Big syntheses are map-reduce: many mappers each write a card of at most 15 KB;
  each reducer merges at most 6 cards; add reducer levels until one report is
  left.
- When sizes or boundaries are unknown, the first wave is scouts that report
  sizes and split points; the coordinator writes the mapper specs from them.
- Extending a large file: write a NEW file that imports the old one, at most 150
  lines per append.

Antigravity workers can take larger slices, but still one clear deliverable each.

Prefer many small workers over a few big ones. Start them in waves at the
concurrency Orca's guide sets, and start the next wave as workers return.

## 4. Spec recipe

Write each spec to a file and pass it with `--spec-file`. Every spec has these
parts, in this order:

1. **Target**: exact files, folders, URLs or repos to read or change.
2. **Change / question**: the concrete deliverable, with no vague steps (workers
   are weaker models).
3. **Constraints**: do-not-touch list, repo rules, sealed data, no installs unless
   allowed.
4. **Ownership**: the only files or folder this worker may write. Parallel workers
   get disjoint files, never a shared one.
5. **Acceptance**: the exact command and expected output, or the exact output path
   and required sections. Say whether a non-zero exit means failure or is itself
   the deliverable.
6. **Worker rules line** (verbatim): "Never draft in chat; write to the output
   file one section per tool call. Do not end your turn before sending
   worker_done."

## 5. Plan gate

Show the owner a short table (task | builder | reviewer | files owned |
acceptance), then
dispatch right away. Wait for the owner's OK first only when the owner's message
asks to review the plan, or the work touches risk or execution code, live
accounts, secrets, money, or anything outward-facing (push, publish, send).

## 6. While workers run

- After each pi `worker-start`, read the worker (`worker-read`) and confirm it is
  working. If it sits idle at 0% context, see
  [references/pi-recovery.md](references/pi-recovery.md).
- Stalls, provider errors, a new session refusing `task-create`: follow
  `references/pi-recovery.md`.
- An Antigravity worker that stops on `NOT_FOUND (code 404)` without
  `worker_done` may still have written its output (seen twice with Neon on 3 Dec
  2026). Open the output path first. If it meets the acceptance, use it and stop
  the worker (`worker-stop`). If not, send one "continue" message, then fall back
  per section 2.
- Answer worker questions briefly when the task or the owner's instructions settle
  them; otherwise ask the owner.
- Long jobs that must outlive a worker (downloads, demo runs) run in Orca
  terminals, not separate windows.

## 7. Review before verify

Every builder deliverable that changes code, numbers or a report the owner acts
on gets one reviewer worker after its `worker_done`. Skip the review only for
pure reads and digests that no decision rests on.

Before starting the reviewer, the coordinator writes the change to a patch file
in the run folder (the folder that holds this Run's spec files):

- Builders do not commit, so use the working tree: `git diff HEAD -- <paths>`.
  Append the contents of the new files listed by
  `git ls-files --others --exclude-standard -- <paths>`.
- With no git, list the changed files with their sizes.

The reviewer spec follows section 4, with these specifics:

1. **Target**: the builder's spec file, the patch file, and the builder's
   acceptance commands. On a re-review, also the previous review file and its
   patch; the new patch is cumulative, so compare the two to find the fix hunks.
2. **Question**: does the change do what the spec says, proven by running it?
   The reviewer checks behavior, not style:
   - run every acceptance command;
   - for each suspected problem, write a small repro or test in its scratch
     folder, run it, and quote the result; a suspicion with no evidence is
     labeled "unproven";
   - for trading code, always check lookahead, bar-close timing on broker time,
     fill and cost assumptions, and use of sealed data.
3. **Constraints**: read-only except its ownership paths. Scratch files go only
   in its scratch folder, never in project source folders.
4. **Ownership**: `REVIEW-<task>.md` and the scratch folder `scratch/review-<task>/`,
   both in the run folder. Each parallel reviewer and each re-review round gets
   its own pair (`REVIEW-<task>-r2.md`, `scratch/review-<task>-r2/`).
5. **Acceptance**: the review file has these parts.
   - First line `Verdict: PASS` or `Verdict: FAIL`.
   - A `Commands run` section with each command, its exit code and the quoted
     output. A review without it is rejected, whatever its verdict.
   - One entry per finding: severity (high, medium or low), `file:line`,
     evidence, suggested fix.
   - The verdict is FAIL if any acceptance command fails or could not be run, or
     any finding is high. PASS is allowed only after every acceptance command ran,
     and on a re-review only after every earlier failed repro ran and passed.
   - A deliverable whose acceptance is an output path and sections (a report, a
     doc) replaces `Commands run` with `Evidence checked`: each required section
     and each number or claim checked, with a quote and its source. Code and
     numbers deliverables always have at least one runnable acceptance command.

On FAIL:

1. Bundle the findings by file owner: one fix task per builder, with the
   evidence pasted in.
2. Save a new patch file, then start a fresh reviewer for round 2
   (`REVIEW-<task>-r2.md`). It checks the fix hunks, re-runs the failed repros,
   and re-runs every acceptance command.
3. Allow at most two fix rounds, so the last review is r3. If r3 still fails,
   stop and report to the owner with every review file. Do not start a third
   fix round.

On PASS, go to section 8. A PASS lowers the risk; it does not replace Claude's
own check.

## 8. Verify, never trust

- Check each `worker_done` against its acceptance: run the command, open the
  output at its exact path (workers sometimes rename files).
- Anything weird or suspicious: send it back or re-dispatch. Do not fix it
  yourself.
- Critical results (numbers that drive a decision, correctness of an engine): have
  a second worker recompute independently, without importing the code under test,
  and compare.
- Torn between options: dispatch both, test both, keep the better one, and say
  why. Make routine decisions yourself; ask the owner only for decisions that are
  really theirs.

## 9. Timed starts

When the owner says to start later ("at midnight", "at 5.10 pm"):

1. Do the thinking now: plan table, spec files on disk, shown to the owner.
2. Schedule a one-time CronCreate job (not recurring) for the next occurrence of
   that time. Its prompt only starts the first wave from the spec files already
   written. If CronCreate is unavailable, use an Orca automation instead.
3. The owner's times are Malaysia time (UTC+8) unless they say otherwise. Get the
   current time from the shell (`date`) and state the fire time in both UTC+8 and
   UTC in the reply.

## 10. Close out

- Release settled workers. Close leftover worker tabs and new worktrees nobody
  will use: the owner's PC runs low on memory when Orca keeps processes around.
- Report to the owner, short:
  - per task: outcome and evidence (command + output, or file path);
  - what is unverified or still open;
  - what needs the owner (decisions, installs, logins);
  - anything done that the owner did not ask for.
- Commits and anything outward-facing stay with the coordinator, and only with the
  owner's OK.

## Red flags

| Thought | Do instead |
|---|---|
| "It's faster if I just read these ten files myself" | Dispatch a scout worker; read its report |
| "One pi worker can handle the whole review" | Split by repo, chapter, phase or section |
| "The worker said tests pass" | Run the acceptance command yourself |
| "Quick fix, I'll edit it myself" | Send the worker a fix task with the exact error |
| "Antigravity failed, so the run is blocked" | Move down the role's fallback list in section 2 |
| "The builder says tests pass, skip the review" | The reviewer still runs; Claude still verifies |
| "Neon is out, I'll have Claude Sonnet review it" | Never a Claude reviewer; use the next non-Claude fallback |
| "Reviewer said PASS, so it's done" | Run the acceptance command yourself (section 8) |
| "The owner's notes say X, so X" | Check X against the sources first |
