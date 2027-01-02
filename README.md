# cincaoais

Personal agent skills in one plugin, `cincaoais`.

## Install

```
/plugin marketplace add cincaoais/cincaoais-skill
/plugin install cincaoais@cincaoais
```

## Skills

- `orca-coordinator` — the list of Orca workers, what each is for, and who stands in when one is out of quota. The other skills pick their workers from it.
- `research` — answer a question with evidence a second vendor's model has checked, ending in a decision that `build` can start from.
- `build` — build a feature: research, develop, review, verify, clean up.
- `strategy-review` — go through a trading strategy with you: its rules, a marked-up PDF of its setups, whether the backtest holds, and where it loses. Only runs when you type it.
- `toilet` — remove comments, stale docs and specs so agents read the code. Levels `low` to `max`; `high` turns agent instructions into lints, tests and hooks, and `max` adds a blinded eval of what's left. Asks for a level if you don't give one.
- `gemini-chat` — ask Gemini chat on your own account through a separate agent Chrome (with Orca's browser as fallback; Deep Research in Chrome only) and save answers as Markdown.

## Tests

Run these with Git Bash from `plugins/cincaoais`. The evals use your Claude quota, about $0.07 a run at list price; run them after changing a skill's description.

```
bash hooks/test-hooks.sh
bash skills/toilet/test-old-runs.sh
bash skills/gemini-chat/test-ask-gemini.sh
claude plugin eval . --ablation none --no-publish -j 4
```
