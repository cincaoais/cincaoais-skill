---
tags: [near-miss]
runs: 2
max_turns: 6
allowed_tools: [Skill, Read, Glob, Grep]
append_system_prompt: "This checks which skill you pick. Load a skill if one fits the request, then reply in one short sentence and stop. Do none of the work."
---

compare these two lines and tell me which one is shorter: 'ship it on friday' and 'ship it on monday morning'
