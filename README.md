# TradeSplitter

**Take one trade in MetaTrader 5. It becomes several, each with its own take profit, and the stop loss looks after itself.**

![MQL5](https://img.shields.io/badge/MQL5-MetaTrader_5-1f6feb) ![Account](https://img.shields.io/badge/account-hedging_only-orange)

I built this for signals that come with three targets. Opening three trades by hand, typing three TPs and then moving every stop is slow, and it's easy to get wrong. With TradeSplitter you open one trade and the EA does the rest.

It runs on **one chart** and handles **every symbol** on the account, including trades opened from your phone.

## What happens to a trade

```mermaid
flowchart LR
    A[You open 1 trade] --> B[EA adds legs 2 and 3]
    B --> C[Same SL, separate TPs]
    C --> D[TP1 hits: SL to breakeven]
    D --> E[TP2 hits: SL to TP1]
    E --> F[TP3 hits: done]
```

Example: buy 0.05 lots of gold at 4000.00 with the default settings and no SL or TP.

| Leg | Lots | SL | TP |
|---|---|---|---|
| 1 (yours) | 0.05 | 3995.00 | 4005.00 (50 pips) |
| 2 | 0.05 | 3995.00 | 4010.00 (100 pips) |
| 3 | 0.05 | 3995.00 | 4015.00 (150 pips) |

On gold, 1 pip is $0.10 by default, so 50 pips is a $5 move.

> **Each leg uses your full lot size.** Three legs means three times the exposure. Set `InpLegLotMult` lower, or open a smaller trade, to keep the risk the same.

## Features

- **2 to 10 legs** per trade (3 by default)
- **Your own TP sets the spacing.** Set 35 pips and the legs go to 35, 70 and 105. Leave it blank and the pips list is used
- **Other TP modes:** R multiples, a fixed pips list, or ATR multiples
- **Automatic SL, only if you don't set one:** pips, ATR or recent swing
- **Stop management:** breakeven at TP1, then a step up at each later TP, with an optional trailing stop
- **Works beside other EAs:** copy manual trades only, EA trades only, or both, and filter by magic number
- **On-chart panel** with BUY and SELL buttons

## Install

1. In MT5, open **File > Open Data Folder**, then `MQL5\Experts`.
2. Make a `TradeSplitter` folder and copy everything from [`src`](src) into it.
3. Open `TradeSplitter.mq5` in MetaEditor and press **F7**.
4. Drag the EA onto any one chart and turn on **Algo Trading**.

It needs a **hedging** account, because each leg is a separate position.

## Main settings

| Input | Default | What it does |
|---|---|---|
| `InpLegs` | 3 | Legs per trade |
| `InpLegLotMult` | 1.0 | Extra leg lot = your lot x this |
| `InpSource` | Manual only | Which trades to copy |
| `InpEaMagics` | blank | EA magic numbers to copy (blank = all) |
| `InpTpMode` | Auto | How the TPs are set |
| `InpTpPips` | 50,100,150,200 | Pips for TP1, TP2, TP3... |
| `InpSlPips` | 50 | Automatic SL when you don't set one |
| `InpBreakevenOnTp1` | true | Move SL to breakeven at TP1 |
| `InpLadderSL` | true | Step the SL up at each later TP |
| `InpTrailStart` | Off | When the trailing stop starts |
| `InpMaxGroups` | 10 | Most trades managed at once |

## Testing

Run in the Strategy Tester on gold, 19 to 31 October 2026, using simulated entries. The configs are in [`tests`](tests).

| Checked | Not checked yet |
|---|---|
| Splitting, breakeven, SL steps, trailing | Live or demo trading |
| TP spacing, automatic SL (pips, ATR, swing) | The on-chart panel |
| Manual, EA and combined copy modes | Recovery after a restart |

The tests check that orders are handled correctly. They say nothing about profit: this tool manages trades, it doesn't find them.

## Code layout

| File | Role |
|---|---|
| `TradeSplitter.mq5` | Inputs and event handlers |
| `SplitterEngine.mqh` | Finds, splits and manages trades |
| `SplitterMarket.mqh` | Pip size, ATR, automatic SL |
| `SplitterGroups.mqh` | Trade groups, saved between restarts |
| `SplitterPanel.mqh` | On-chart panel |
| `SplitterTypes.mqh`, `SplitterUtils.mqh` | Types and helpers |
| `SplitterTesterSim.mqh` | Simulated trades, tester only |

## Risk

Trading leveraged products can lose you money quickly. Try this on a demo account first. It isn't financial advice.
