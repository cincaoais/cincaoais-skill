# cincaoais

Personal agent skills in one plugin, `cincaoais`.

## Install

```
/plugin marketplace add cincaoais/cincaoais-skill
/plugin install cincaoais@cincaoais
```

## Skills

- `orca-coordinator` — Claude Code coordinates Orca workers and runs the simple checks; Sonnet on Antigravity builds, Gemini on Antigravity reviews and reads, and pi is an optional light worker.
- `research` — answer a question with evidence a second vendor's model has checked, ending in a decision that `build` can start from.
- `build` — build a feature: research, develop, review, verify, clean up.
- `strategy-review` — go through a trading strategy with you: its rules, a marked-up PDF of its setups, whether the backtest holds, and where it loses. Only runs when you type it.
- `night-shift` — plan, schedule, run and close out work that runs while nobody is watching, and pick it up again after a usage limit.
- `toilet` — remove comments, stale docs and specs so agents read the code. Levels `low` to `max`; `high` turns agent instructions into lints, tests and hooks, and `max` adds a blinded eval of what's left. Asks for a level if you don't give one.
- `gemini-chat` — ask Gemini chat on your own account through Orca's browser (Deep Research, and the fallback, in a separate agent Chrome) and save answers as Markdown.

## Tests

Run these with Git Bash from `plugins/cincaoais`. The evals use your Claude quota, about $0.07 a run at list price; run them after changing a skill's description.

```
bash hooks/test-hooks.sh
bash skills/toilet/test-old-runs.sh
bash skills/night-shift/test-night-shift.sh
bash skills/gemini-chat/test-ask-gemini.sh
claude plugin eval . --ablation none --no-publish -j 4
```
