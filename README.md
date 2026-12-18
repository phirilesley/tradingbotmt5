# Deriv MT5 research bots

Version 2 is experimental. All four programs start in signals-only mode with the demo restriction enabled. [The historical replay](RESULTS.md) includes losing periods and very small samples. There is no verified daily income or evidence for trading real money.

| Program | Entry rules | Default signal / trend |
| --- | --- | --- |
| [StructureSpikeConfluenceEA](BOT1_STRATEGY.md) | Directional candle plus an intact boundary, retracement or a fresh double-top or bottom break | M15 / H1 |
| [TrendPullbackEA](TrendPullbackEA.mq5) | H4 close relative to its 200 EMA, aligned H1 20/50 EMAs, pullback on the previous candle and recovery through its extreme | H1 / H4 |
| [MultiRegimeEA](MultiRegimeEA.mq5) | Retest after a 20-bar breakout, trend pullback, or a return inside a quiet range | M15 / H1 |
| [DerivDualHorizonEA](DerivDualHorizonEA.mq5) | Original 20/50 EMA crossover with 200 EMA and RSI confirmation | M15 / H1 and H1 / H4 |

The multi-strategy EA uses one rule at a time. A prior close outside the channel allows only a retest. Otherwise the ratio of net movement to total movement over 20 bars selects trend pullback at or above 0.30, or a range reversal at or below 0.18 with tightly spaced EMAs. It waits in between. A range reversal trades back inside the boundary and may counter the higher-timeframe trend. Signals use closed candles. No external indicators, machine learning service or DLL permissions are needed.

## Desktop demo setup

1. Use a dedicated USD hedging demo with no existing positions or pending orders. Remove older versions from charts before using v2. The strategy identifiers for the two existing bots carry over, and v1 has no shared lock. Avoid mixing other terminals, unrelated EAs or manual orders with these tests.
2. In MT5, open **File → Open Data Folder → MQL5 → Experts**. Create a folder for the suite. Copy the desired compiled `.ex5` files into it. To compile from source, put the `.mq5` files, [GuardedEngine.mqh](GuardedEngine.mqh) and [Rules.mqh](Rules.mqh) together there, then compile the `.mq5` files in MetaEditor. Refresh Navigator.
3. Use **View → Strategy Tester** first. Select one EA, the exact symbol, a USD 10,000 deposit, hedging mode and real ticks where available. The tester simulates orders even with `SignalsOnly=true`. The built-in economic calendar is bypassed in tests. Verify the data coverage and inspect the journal, costs, rejected orders, drawdown and trade count.
4. On a demo chart start with `DemoAccountsOnly=true` and `SignalsOnly=true`. Keep Algo Trading off. The chart shows the latest status and the Experts log records signals. This mode does not send orders or manage positions. Its budget illustration starts at current equity and does not maintain a trading lock.
5. For an intentional automatic demo test only, leave demo protection on, change `SignalsOnly` to false and enable the required MT5 algorithmic trading permissions. Start with one chart and monitor it. Check the position and broker-side stop after any fill. Disabling Algo Trading or removing an EA prevents further management and leaves existing positions open. Review the Trade tab immediately if you stop a test.

The redesigned inputs supersede v1 presets. Reload defaults and verify the symbol, mode and risk settings. The live-account guard also requires an exact symbol confirmation. Keep that field blank. Do not rely on any of these builds for live income.

## Coverage

Each EA trades only its chart. FX and metals use the exact names EURUSD, GBPUSD, USDJPY, AUDUSD, USDCAD, XAUUSD, XAGUSD, EURUSDmicro and XAUUSDmicro. Availability depends on the broker account. Only Structure Spike accepts the six listed Boom and Crash symbols. A symbol being accepted does not establish performance.

## Shared controls

- Planned risk defaults to 0.10% of equity per order and may be reduced. Aggregate risk to stops is limited to 0.30% before entry. A trade must also fit the remaining daily and peak budgets. Lots are rounded down. Minimum size, margin and broker price increments can prevent entry.
- An equity fall of 1% from the first monitored equity of a server day triggers a daily halt. A fall of 5% from monitored peak equity triggers a persistent halt. When first starting midday these baselines cannot reconstruct earlier losses. Deposits and withdrawals also affect them. Use a dedicated test account.
- On a halt, active v2 instances attempt to close the suite's tagged positions across symbols and retry outstanding closures. They leave manual positions and unrelated orders alone. The four reserved magic numbers are 26121801 through 26121804. Do not reuse them. Inspect any unresolved close in MT5 immediately.
- An exclusive file handle serializes risk checks and entry requests within this terminal. State is stored in terminal globals keyed by account and server. Other installations are independent. A fresh terminal, expired globals or missing chart connectivity can defeat continuity. Treat a peak halt as a reason to end the test and investigate.
- A pending order, missing stop or second position on the same instrument blocks entry. Only one conventional USD instrument is allowed at a time. The engine counts existing risk from current prices to stops, including manual trades. It cannot prevent independent trades opened elsewhere.
- A losing exit deal pauses entries for 30 minutes. Three consecutive losing exit deals within two hours pause entries until the rolling condition clears. No fixed trade-count or daily profit ceiling applies. Each order has a stop at roughly two ATR and a profit target twice the initial stop distance. Break-even and trailing start only after a favourable move of one initial risk distance. Costs can turn nominal break-even into a loss.
- FX and metals allow new entries from 07:00 to 21:00 server time on weekdays. The scheduled high-impact calendar window defaults to 30 minutes on either side. Calendar errors block new entries. Missing or unexpected events remain possible. Exits continue outside entry hours.
- Stops and limits are triggers and estimates. Price gaps, slippage, stale data, broker restrictions, commissions, swaps, unavailable trading permissions and disconnections can cause larger losses. The default round-trip reserve is USD 10 per lot and the deviation allowance is 10 points per side. Verify them against the specific contract.

## Reproduce the checks

Run `node --test tests/check.mjs` with Node 24. The offline checks extract the arithmetic rules from the local header and adapt the type syntax for JavaScript. Run only with your trusted copy of the source. These tests do not execute the compiled EAs.

On a Windows machine with the desktop demo connected, the official MetaTrader5 Python package and Node available, run the following commands from this folder. The reader requests historical rates only. It does not submit orders or export account credentials.

```powershell
py -B tests/history.py | node tests/replay.mjs
py -B tests/history.py --synthetics | node tests/replay.mjs
py -B tests/history.py --micro | node tests/replay.mjs
```

The reader expects the standard MT5 installation and sufficient chart history. Results may vary when history or contract settings change. No broker data is checked in.
