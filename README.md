# cincaoais

Personal agent skills in one plugin, `cincaoais`.

## Install

```
/plugin marketplace add cincaoais/cincaoais-skill
/plugin install cincaoais@cincaoais
```

## Skills

- `orchestrate` — plan with the strong model, run work on cheaper parallel subagents.
- `orca-coordinator` — Claude Code coordinates Orca workers: pi for light tasks, Gemini on Antigravity for review.
- `build` — build a feature: research, develop, review, verify, clean up.
- `toilet` — remove comments, stale docs and specs so agents read the code. Levels `low` to `max`; `high` turns agent instructions into lints, tests and hooks, and `max` adds a blinded eval of what's left. Asks for a level if you don't give one.
- `gemini-chat` — ask Gemini chat on your own account through Orca's browser (Deep Research, and the fallback, in a separate agent Chrome) and save answers as Markdown.
