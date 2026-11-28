# Quantpilot for MetaTrader 5

Quantpilot is an example MetaTrader 5 Expert Advisor (EA) that trades a basic EMA crossover on closed candles. It uses ATR-derived stop-loss distances, a configurable risk percentage to size positions, and a spread filter.

## Strategy behavior

- **Buy:** fast EMA crosses above slow EMA on the last completed candle.
- **Sell:** fast EMA crosses below slow EMA on the last completed candle.
- **Stop loss:** the greater of ATR × stop multiplier or the broker's minimum stop distance.
- **Take profit:** stop distance × reward/risk ratio.
- **Risk sizing:** estimates lot size from account balance, stop distance, and symbol tick value. If the broker's minimum volume would exceed the configured risk, the EA skips the trade.
- **Position handling:** opens at most one position per symbol; it does not close or reverse positions, including manual or other-EA positions.
- Signals are checked once per new chart bar. The EA uses the chart's symbol and timeframe.

## Install

1. In MetaTrader 5, open **File → Open Data Folder**.
2. Copy `QuantpilotEA.mq5` into `MQL5/Experts/`.
3. Open it in MetaEditor and compile.
4. Attach **QuantpilotEA** to a chart, enable Algo Trading, and configure the inputs.
5. Test it in Strategy Tester and on a demo account before considering live use.

## Main inputs

| Input | Default | Description |
| --- | ---: | --- |
| `FastEMAPeriod` | 12 | Fast EMA period |
| `SlowEMAPeriod` | 26 | Slow EMA period |
| `ATRPeriod` | 14 | ATR period |
| `RiskPercent` | 0.50 | Approximate balance risk per trade, as a percentage |
| `ATRStopMultiplier` | 2.0 | ATR multiplier for the stop distance |
| `RewardRiskRatio` | 2.0 | Take-profit distance relative to stop distance |
| `MaxSpreadPoints` | 30 | Maximum spread in points; set to 0 to disable |
| `MagicNumber` | 26052801 | EA identifier for its orders |
| `SlippagePoints` | 10 | Maximum price deviation in points |

## Important

This is sample software, not financial advice or a claim of profitability. Trading can result in substantial losses, and the actual risk may differ from the estimate because of slippage, commissions, gaps, currency conversion, broker execution rules, or symbol-specific tick-value behavior. Defaults are illustrative, not recommendations. Validate the EA with your broker's contract specifications, realistic costs, out-of-sample testing, and a demo account. Use only funds you can afford to lose.
