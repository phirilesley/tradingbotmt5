# MT5 Trading Bot Research Project

This repository now contains two compiled Expert Advisors and their editable source:

- `DerivDualHorizonEA`: the original EMA/RSI dual-horizon trend bot.
- `StructureSpikeConfluenceEA`: Bot 1 of the three-bot plan, using transparent structure, pullback, M/W pattern, and spike/rejection confluence. See `BOT1_STRATEGY.md`.

Both bots are experimental and demo-first. Neither guarantees profit.

## Deriv Dual-Horizon EA

This is a demo-first MetaTrader 5 Expert Advisor for one symbol at a time. It combines:

- intraday signals: M15 EMA crossover, H1 trend filter, RSI confirmation;
- swing signals: H1 EMA crossover, H4 trend filter, RSI confirmation;
- ATR-based stop-loss and take-profit;
- lot size calculated from account equity and stop distance;
- daily equity-loss and peak-to-equity drawdown stops;
- break-even and ATR trailing-stop management;
- uncapped profit, while limiting trades and downside.

It is deterministic automation, not a predictive AI model. It does not guarantee profit or a daily income.

## Safe starting configuration for the $10,000 demo

The source defaults are intentionally conservative:

- `DemoAccountsOnly = true`
- `RiskPerTradePct = 0.25` (about $25 initial risk per trade on $10,000 equity)
- `MaxDailyLossPct = 1.50` (safety stop near $150 below the day's starting equity)
- `MaxAccountDrawdownPct = 10.0`
- `MaxTradesPerDay = 0` (unlimited qualifying entries; daily loss controls still apply)
- one open EA position per chart symbol
- no daily profit ceiling or fixed trade-count ceiling

Deriv offers instruments with different price scales, spreads, sessions, and contract behavior. Start on one instrument and confirm that `MaxSpreadPoints`, trading hours, minimum volume, stop distance, and backtest data are suitable for that exact symbol. The defaults should not be assumed suitable for every synthetic index, commodity, cryptocurrency, or FX pair.

## Install

1. In MT5, choose **File > Open Data Folder**.
2. Open `MQL5/Experts` and copy `DerivDualHorizonEA.mq5` there.
3. Open the file in MetaEditor and press **Compile**.
4. In MT5, refresh **Navigator > Expert Advisors**.
5. Open the chart for the chosen Deriv symbol and attach the EA.
6. Keep `DemoAccountsOnly` enabled and enable Algo Trading.

Do not share your broker password, email password, 2FA codes, or payment credentials.

## Test before leaving it running

Use **View > Strategy Tester**:

1. Select this EA and the exact Deriv symbol.
2. Choose **Every tick based on real ticks** where available.
3. Test several market conditions and at least 12 months where data permits.
4. Inspect drawdown, trade count, profit factor, losing streaks, and the equity curve—not only net profit.
5. Run a forward demo test for at least 100 trades and several months.

A backtest can overstate performance. Do not optimize many parameters until the historical curve looks perfect; that commonly produces an overfit bot that fails in new data.

## Important behavior

- The EA does not force trades or chase a dollar target. Unlimited trade count means it may take every qualifying new-bar signal, not that it opens orders continuously without a setup.
- Profit is not capped; trades occur only when the configured setup appears.
- It counts and manages only positions with its own magic number on the chart symbol.
- It allows one EA position per symbol, so intraday and swing modes cannot fight each other.
- The daily loss check uses equity, including open profit/loss.
- The peak-equity drawdown reference is persisted in an MT5 terminal global variable.
- The daily starting equity is persisted in MT5 terminal global variables, so restarting MT5 during the same broker-server day does not reset the loss baseline.
- There is no economic-calendar filter in version 1. Avoid attaching it to news-sensitive FX instruments until such a filter is added and tested.

## Before any live use

Keep `DemoAccountsOnly = true` throughout testing. When testing is complete, open the EA's **Inputs** tab on the live chart and deliberately change `DemoAccountsOnly` to `false`; recompilation is not required. The protection exists to prevent accidentally attaching an unproven configuration to a live account. Only make that change after credible out-of-sample and forward-demo evidence, and begin with the smallest practical live size.
