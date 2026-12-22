# Blinded eval (`max`)

Prove which agent instructions left after `agent-docs.md` earn their place in context: run the same tasks with more and less instruction text, grade the results blind, and delete the larger text set unless it clearly wins.

## Set up

1. Pick one or two representative tasks. Prefer replaying real merged changes: the base is the commit before the change, the task prompt is a plain description of the intent (never the diff), and the probe tests are the tests that change added, held out from the agent. If the repo has no such change with tests, pick a real task from the repo and write stress tests for it, held out the same way.
2. Define three conditions on the base commit, identical except for instruction text:
   - A: all instructions and skills as left by `agent-docs.md`.
   - B: domain only: the root file plus domain or area docs, no process or workflow skills.
   - C: the root file only: no skills, rules or extra docs.
3. Run the conditions on the agent that reads these files in this repo. The commands below are for Claude Code, which reads CLAUDE.md and `.claude/`; other agents read AGENTS.md or their own files.
4. Before any run, write `.toilet/preregistration.md`: tasks, probe or stress tests, a 0–10 rubric, conditions, model, 3 replicates, and the prune rule. Default rule: drop the larger text set unless its median score beats the smaller set by at least 2 points; ties go to the smaller set. Compare A with B and B with C. Record the file's hash and do not edit it once runs start.

Show the tasks, rubric, conditions, prune rule and the run count (tasks × 3 conditions × 3 replicates), and wait for the user's OK.

## Run

For each task, condition and replicate, in random order:

1. Build an isolated copy with no history past the base, in a new directory under the temp root from SKILL.md step 0 (`$(cat .toilet/tmp-root)`): `git archive <base> | tar -x -C <dir>`, apply the condition's instruction files, remove the held-out probe tests, then `git init && git add -A && git commit -m base`. Do not use git worktrees: they share the repo's history, so the agent can find the real change.
2. From that directory run, with identical flags every time. The stream goes to the repo's `.toilet/runs/` by absolute path, because the working directory is the copy; create that folder first.

   ```bash
   claude -p "<task prompt>" --model <same model every run> \
     --output-format stream-json --verbose \
     --permission-mode acceptEdits --allowedTools "Bash(<build command>:*)" "Bash(<test command>:*)" \
     --disallowedTools "Bash(taskkill:*)" "Bash(Stop-Process:*)" "Bash(pkill:*)" "Bash(killall:*)" \
       "Read(~/.claude/plugins/**)" "Grep(~/.claude/plugins/**)" "Glob(~/.claude/plugins/**)" \
     --permission-prompts none --max-budget-usd <cap> \
     > "<repo root>/.toilet/runs/<run-id>.jsonl"
   ```

   Do not add `--bare`: it skips CLAUDE.md discovery, which removes the text under test. The deny rules
   stop runs from killing processes outside their copy and from reading installed copies of the repo's
   own plugin, which hold later code. A Bash `cat` can still reach the plugin cache; the leak audit
   catches it.
3. Save each run's final diff and built artifacts.

## Leak audit

From each run's stream, list every file read (Read, Grep and Glob calls), every Skill call, and the plugins and MCP servers in the `system/init` event. User-level CLAUDE.md, personal skills and plugins load in every condition; record them as a constant. Flag any run that read instruction files outside its condition, installed plugin copies included, found the held-out tests, or took the answer from git history or the network. Rerun or exclude flagged runs and say which.

## Grade blind

1. Probe tests: copy the held-out tests into each run's final tree, run them, and record the pass rate.
2. Judge: strip branch names, SHAs, condition-revealing paths and agent notes. Keep the agent's edits to instruction files in the diff, under a neutral path; if a condition has no such file to edit, leave doc updates out of the rubric. Give each run a random ID and shuffle. From an empty directory under the temp root, so no repo instructions load, run a judge on a different model from the runs with `claude -p --model <other model>`, giving it the task, the rubric, and one run's anonymized diff and built artifacts. Record a 0–10 score with a one-line reason.
3. Unblind only after every score is recorded.

## Report and delete

Write `.toilet/report.md` and show it:

- Per condition: median and range of rubric score, probe pass rate, cost (`total_cost_usd`), and number of turns.
- Instruction files and skills no run ever opened.
- Where extra text helped, hurt or made no difference, with transcript evidence.
- The prune rule's verdict for each comparison, applied exactly as preregistered.

Then, on the `toilet-audit` branch, delete everything that fails the rule. For each failure mode that recurs in the transcripts, add a test, lint or hook, never new prose.
