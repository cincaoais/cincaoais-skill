---
name: strategy-review
description: Review a trading strategy with me so I understand what it does, whether its backtest can be trusted, and where it is weakest.
disable-model-invocation: true
---

# Strategy review

Help me understand this strategy well enough to judge it myself. Don't change the strategy.

If I asked for something specific, do just that. Otherwise go in order and stop at the first real problem.

1. Explain the rules in plain words, from the code and not its comments. Ask me where they differ from what I meant.
2. Make a PDF of every setup, marked up like a trader's own chart screenshot. Show the chart as it looked at the order, then again after the exit. Mark what formed the setup and why the entry, stop and target are there. Draw and explain only what the bot really used. Include setups it skipped. Make one page first and check it with me.
3. Have a fresh worker try to prove the backtest wrong. Check future data, fills, costs, and tuning on the data it is judged on.
4. Compare it with a simple baseline, such as random entries or buy and hold. If it isn't clearly better, tell me to drop it.
5. Find where it loses money. Entry, exit, stop, costs or market conditions.

Finish with the biggest weakness, how many trades show it, one change to test, and what result would prove it works. Separate what you measured from what you guess.

## Who does what

Load `orca-coordinator` first and spread the work over its workers, so no single plan pays for the whole review. It picks the models. Save my request in my own words as `frame.md` in the run folder, `.cincaoais/<run>/`, with what is out of scope: changing the strategy, starting the bot and touching a live account.

You talk to me, run the scripts and read the result files. Never load the candles, the full trade log or the whole PDF yourself.

| Step | Worker | You |
|---|---|---|
| 1. Rules | A reader lists every rule with its `path:line` | Open the lines that decide entry, stop and exit, then explain the rules to me |
| 2. PDF | A builder writes one script that draws from the bot's own signals and log. A reader from another vendor looks at the finished pages and lists every mark the log doesn't back up | Run the script, show me page one, and make the rest after my OK |
| 3. Backtest | A reviewer from a different vendor than whoever wrote the strategy, Neon if you can't tell. It asks for checks the way `build` section 5 does | Run the checks it asks for |
| 4 and 5. Baseline, losses | A builder writes one script for each, using the same costs, fills and dates as the backtest | Run both and read the tables |

Once I agree with the rules, start page one of the PDF, step 3 and the Gemini chat questions together. Steps 4 and 5 wait for step 3, because numbers from a broken backtest mean nothing.

Use `gemini-chat` for what the code can't tell you: real spreads, fees and slippage in this market, and how setups like this usually fail. Its answers are leads until a worker from another vendor has opened the source.
