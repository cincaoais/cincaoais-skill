---
tags: [trigger]
runs: 2
max_turns: 6
allowed_tools: [Skill, Read, Glob, Grep]
append_system_prompt: "This checks which skill you pick. Load a skill if one fits the request, then reply in one short sentence and stop. Do none of the work."
---

have Neon review the login module before we merge, and let helium read through the risky parts
