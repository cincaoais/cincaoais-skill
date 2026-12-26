---
tags: [trigger]
runs: 2
max_turns: 6
allowed_tools: [Skill, Read, Glob, Grep]
append_system_prompt: "This checks which skill you pick. Load a skill if one fits the request, then reply in one short sentence and stop. Do none of the work."
---

is it worth moving our shop's search from plain SQL to a search engine? look into it and tell me what you would pick and why
