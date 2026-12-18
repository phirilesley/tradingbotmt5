# Demo research results · 18 December 2026

**Keep these strategies in research.** None demonstrated dependable daily income. There were losing combinations, sparse signals and results that changed sign with costs. Do not add the rows together. Each row starts a separate simulated USD 10,000 account.

## What the results mean

The tables show simulated profit or loss in USD for each full period. A positive value is a gain for the entire period. A zero with no trades means no exposure. A fee reserve for sizing and a fee actually deducted from profit are separate assumptions.

- **A** uses spreads and slippage with no additional commission.
- **B** adds a hypothetical USD 10 round-trip commission per lot. This is a stress assumption, especially on micro and synthetic contracts. It is not a verified Deriv charge.
- **Wider** doubles the spread, slippage, sizing reserve and any charged commission. The spread and size filters can then exclude trades, which can change results in either direction. Counts shown apply to the standard spread columns.

[Deriv lists multiple account types](https://deriv.com/trading-platforms/deriv-mt5). Confirm actual symbol costs, commissions and financing against the intended account before drawing conclusions. Even a commission-free account can incur spreads and other costs.

## October 1, 2025 through December 17, 2026

This later period was examined after the two earlier windows. Micro contracts were added as an exploratory comparison after seeing the standard-size results. They have no independent validation here. The standard XAUUSD pullback test skipped 195 opportunities at the minimum lot or stop-distance checks. The engine did not round up the position to force a fill.

| Chart | Bot | Trades A | Net A | Wider A | Trades B | Net B | Wider B |
|---|---|---:|---:|---:|---:|---:|---:|
| EURUSD | Spike | 2 | +9.68 | 0.00 | 2 | +8.88 | 0.00 |
| EURUSD | Pullback | 66 | +26.24 | -9.55 | 66 | +3.94 | -10.55 |
| EURUSD | Multi | 32 | -15.25 | 0.00 | 32 | -26.75 | 0.00 |
| XAUUSD | Spike | 0 | 0.00 | 0.00 | 0 | 0.00 | 0.00 |
| XAUUSD | Pullback | 0 | 0.00 | 0.00 | 0 | 0.00 | 0.00 |
| XAUUSD | Multi | 7 | -37.36 | -37.61 | 7 | -38.06 | -39.01 |
| Boom 500 Index | Spike | 92 | +73.25 | +55.69 | 92 | -226.58 | -388.62 |
| Crash 500 Index | Spike | 95 | +36.84 | +25.30 | 95 | -398.89 | -499.99 |
| EURUSDmicro | Spike | 2 | +1.98 | 0.00 | 2 | -14.42 | 0.00 |
| EURUSDmicro | Pullback | 66 | +7.78 | -2.87 | 66 | -495.29 | -27.07 |
| EURUSDmicro | Multi | 32 | -3.76 | 0.00 | 32 | -257.44 | 0.00 |
| XAUUSDmicro | Spike | 31 | -46.80 | -39.72 | 31 | -140.34 | -169.72 |
| XAUUSDmicro | Pullback | 96 | +78.71 | +73.60 | 96 | -87.89 | -161.92 |
| XAUUSDmicro | Multi | 210 | +92.14 | +35.54 | 194 | -499.61 | -497.78 |

## January through September 2025

| Chart | Bot | Trades A | Net A | Wider A | Trades B | Net B | Wider B |
|---|---|---:|---:|---:|---:|---:|---:|
| EURUSD | Spike | 6 | +13.95 | -7.86 | 6 | +12.05 | -8.26 |
| EURUSD | Pullback | 52 | -1.70 | +18.64 | 52 | -15.40 | +14.84 |
| EURUSD | Multi | 73 | -19.18 | +17.60 | 73 | -50.67 | +16.20 |
| XAUUSD | Spike | 12 | -66.64 | -47.41 | 12 | -67.94 | -49.21 |
| XAUUSD | Pullback | 6 | +27.90 | +27.74 | 6 | +27.30 | +26.54 |
| XAUUSD | Multi | 81 | +21.15 | +9.21 | 81 | +12.25 | -1.99 |
| Boom 500 Index | Spike | 40 | +36.17 | +25.90 | 40 | -105.87 | -179.70 |
| Crash 500 Index | Spike | 41 | +8.56 | +7.33 | 41 | -169.91 | -237.76 |

## July through December 2024

| Chart | Bot | Trades A | Net A | Wider A | Trades B | Net B | Wider B |
|---|---|---:|---:|---:|---:|---:|---:|
| EURUSD | Spike | 1 | +7.92 | 0.00 | 1 | +7.62 | 0.00 |
| EURUSD | Pullback | 24 | -49.21 | -38.91 | 24 | -56.61 | -40.71 |
| EURUSD | Multi | 23 | -73.66 | 0.00 | 23 | -80.56 | 0.00 |
| XAUUSD | Spike | 13 | -11.43 | -13.29 | 13 | -12.93 | -14.29 |
| XAUUSD | Pullback | 17 | +37.89 | +22.62 | 17 | +36.19 | +19.62 |
| XAUUSD | Multi | 92 | -23.35 | +62.20 | 92 | -24.72 | +52.80 |
| Boom 500 Index | Spike | 36 | -42.62 | -11.29 | 36 | -145.89 | -144.97 |
| Crash 500 Index | Spike | 46 | +24.90 | +15.05 | 46 | -154.91 | -240.07 |

## Method and limitations

- The underlying bars came through a connected Deriv MT5 demo using the [official historical rates interface](https://www.mql5.com/en/docs/python_metatrader5/mt5copyratesrange_py). No orders were submitted. The reader checks date coverage and rejects long gaps. The terminal may synchronise missing history. Data begin in January 2024 for regular FX and gold, May 2024 for synthetic indices and July 2025 for micro symbols. History before each window warms up the indicators.
- This is an offline OHLC approximation. The Node adapter runs the arithmetic subset of Rules.mqh. It adapts MQL type and reference syntax to JavaScript. It does not execute the compiled EA or emulate the entire broker. Price history, account identifiers and credentials are excluded from the repository.
- Spike and Multi use M15 with H1 trend. Pullback uses H1 with H4 trend. The simulation uses closed bars, next-open entries, a prior 14-bar simple ATR, bid-based price bars, the prior bar spread with floors of 11 points for EURUSD, 18 for gold and 1 for synthetic indices. It charges 2 points of slippage per side on market entries and stop exits. It assumes target fills at the target, handles adverse gaps at the worse open, and prioritises the stop when both prices occur within one candle. Trailing changes occur after the close. Open positions are marked out at the end of each independent window.
- The sizing model reserves 10 points per side and USD 10 per lot, uses current contract sizes and minimums, and applies 0.10% planned risk, the loss budget and drawdown rules. Each symbol runs alone. There is no simulated competition between charts. The replay samples equity on bar boundaries. Intrabar drawdowns can be larger.
- No historical economic calendar, swaps, latency, broker rejections, partial fills, margin constraints, terminal outages or live fills were modelled. The legacy crossover received a compile check but was outside this three-strategy replay. No native Strategy Tester or forward-demo trading run has been completed. There is no claim of predictive accuracy.
- For reproduction see [the commands](README.md#reproduce-the-checks). Append `--no-fee` after `tests/replay.mjs` to reproduce A. The default prints B. The output also includes wins, sampled drawdown, profit factor and size or stop skips. Instruments and windows with small sample sizes cannot establish a reliable edge.
