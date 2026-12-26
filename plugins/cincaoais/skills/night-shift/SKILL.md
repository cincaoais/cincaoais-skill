---
name: night-shift
description: >
  Plans, schedules, runs and closes out work that runs while nobody is watching: overnight, at a set
  time, or after the user leaves. Use when the user asks to start work later ("run this at 2am",
  "set it as an Orca automation", "do it while I sleep"), when a session was started by an Orca
  automation or told nobody is watching, or when a scheduled run stopped part-way (usage limit,
  restart, crash) and has to be continued. Not for reminders or for checks that repeat on a schedule.
argument-hint: "[run folder]"
---

# Night shift

Nobody can answer during the run, so everything it needs is decided and written down before it starts. The script
`${CLAUDE_SKILL_DIR}/night-shift.sh` handles times, the automation, claiming the run and the log. Run it with Git Bash.

A run is one folder, `.cincaoais/<run>/` unless the user names another: `RUN.md`, `log.tsv`, `REPORT.md`.

## Schedule a run

1. Copy `${CLAUDE_SKILL_DIR}/runbook.md` to `<run folder>/RUN.md` and fill in every blank: the goal in the user's words,
   what is out of scope, and a finish line that can be checked. Keep it to one page. Dates
   and times go only in the lines that ask for them, so a new date is one edit.
2. Ask the user now about anything the run would have to ask later: choices, live actions, spending, sign-ins.
3. Check that every input exists. If an input comes from another run, give the step to take when that run failed.
4. Give each step a fallback worker. Usage limits are the most common reason these runs stopped.
5. From the project's Orca worktree, run `night-shift.sh schedule <run folder>`. Pass on every `WARNING` line.
6. Tell the user the start time, what must stay on (this PC on mains power, Orca open), and that this session can close.

To move a run, edit `START` and `LATEST_START`, remove the old automation with the command `schedule`
printed, and run `schedule` again.

## Run it

A runbook without a `START=` line was not written for this skill: follow its own first steps instead of the script.

1. Run `night-shift.sh start <run folder>` before anything else and obey its last line:
   - `START`: read `RUN.md` and begin.
   - `RESUME`: read the log, check that the last logged step really finished, and continue after it.
   - `STOP <reason>`: change nothing and end. If the reason is that it is too late, write that in `REPORT.md` first. In
     the other cases the run is still planned, belongs to another session or has its report already.
2. Load the skills the steps need, such as `cincaoais:build`, `cincaoais:research` or `cincaoais:orca-coordinator`. Their
   questions to the user are answered by `RUN.md`. If it has no answer, take the choice that is easiest to undo and log it. If none can
   be undone, skip that step and put it under "Needs you". Do the same with any choice that would change the goal, scope
   or finish line, even if it is easy to undo.
3. After each step run `night-shift.sh log <run folder> "<step>" "<result>" "<evidence path>"`. It adds the time, so never
   type one yourself.
4. When `RUN.md` disagrees with the code, a file or the live state, trust what you can check now and log the difference.
   That corrects facts; the goal, scope and finish line never change during a run.
5. Save a check's whole output to a file and read its exit code. Never pipe a check into `tail` or `head`: that hides a
   failure.
6. When a worker's quota runs out, take the step's fallback at once and log it. Do not wait for a reset.
7. Do only the live actions `RUN.md` allows. When a stop condition is met, stop and report.

## After a pause

Claude Code continues by itself when a usage limit resets, which can be days later. After any pause, or after the
conversation was summarized, run `night-shift.sh start <run folder>` and read `RUN.md` again. When it prints `GAP`,
work out the plan again from the time now: replace cutoffs that have passed with the same length of time from now,
check quotas and branches again, and do the steps that were skipped only because of the old time. If the pause made
a live action unsafe, skip it and report it.

## Close out

1. Close the workers, terminals and browsers this run started, and no others.
2. Write `REPORT.md`, answer first, in plain words: **Done** (with evidence), **Not done** (and what was not tested),
   **Needs you** (or "nothing"), **Safe to close** (yes or no, and why).
3. Run `night-shift.sh finish <run folder>`. It refuses until the report has all four parts.
