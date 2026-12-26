# <what this run does, in one line>

START=<YYYY-MM-DD HH:MM>
LATEST_START=<YYYY-MM-DD HH:MM, after which starting would do harm or be pointless>

## Goal
<the goal, in the user's own words>

## Out of scope
<what this run must not do or change, even if it looks useful>

## Finish line
<a command or file to check, and the result that proves the goal is reached>

## Already decided
- <date>: <a decision the user made, so the run does not ask again>

## Inputs
- <absolute path or branch>: <what it is>. If missing: <stop, or what to use instead>

## Steps
| # | Do | Who (first choice, then fallback) | Finished when |
|---|---|---|---|
| 1 | <one deliverable> | <worker and model, then ...> | <a command and the output that proves it> |

Start no new step after: <YYYY-MM-DD HH:MM, or how long after the start>

## Allowed live actions
<each push, deploy, restart, order or message this run may do, or "none">

## Stop the whole run if
- <a condition that makes going on unsafe>
