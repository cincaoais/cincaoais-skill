---
tags: [trigger]
runs: 2
max_turns: 6
allowed_tools: [Skill, Read, Glob, Grep]
append_system_prompt: "This checks which skill you pick. Load a skill if one fits the request, then reply in one short sentence and stop. Do none of the work."
---

last night's scheduled run stopped halfway because of the usage limit. check where it stopped and continue it
