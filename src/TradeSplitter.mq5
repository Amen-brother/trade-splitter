//+------------------------------------------------------------------+
//| TradeSplitter.mq5                                                 |
//| Attach to ONE chart. Every new manual trade (any symbol) is split |
//| into several legs with their own TPs; after TP1 the remaining     |
//| legs go to breakeven, optionally laddering / trailing the SL.     |
//+------------------------------------------------------------------+
#property copyright "kwame"
#property version   "1.00"
#property description "Splits each manual trade into 2-10 legs (TP1/TP2/TP3...), moves SL to breakeven after TP1."
#property description "Attach to one chart only - it manages trades on every symbol. Needs a hedging account."

#include "SplitterTypes.mqh"

input group "Splitting"
input int              InpLegs              = 3;             // Legs per trade (2-10)
input double           InpLegLotMult        = 1.0;           // Extra leg lot = your lot x this
input string           InpSymbols           = "";            // Only these symbols (comma list, blank = all)
input int              InpNewTradeWindowSec = 180;           // Seconds a new trade has to get its SL
input int              InpMaxGroups         = 10;            // Max open groups (0 = no limit)

input group "Which trades to copy"
input ENUM_TRADE_SOURCE InpSource           = SRC_MANUAL;    // Trades to copy
input string           InpEaMagics          = "";            // EA magic numbers to copy (comma list, blank = all EAs)
input bool             InpTouchEaTrade      = false;         // Let this EA change the other EA's trade (TP1/BE)

input group "Pips & ATR"
input double           InpGoldPip           = 0.10;          // Gold pip size in $ (0.10 => 50 pips = $5)
input ENUM_TIMEFRAMES  InpAtrTf             = PERIOD_M15;    // ATR / swing timeframe
input int              InpAtrPeriod         = 14;            // ATR period

input group "Auto SL (only when you don't set one)"
input ENUM_SL_MODE     InpSlMode            = SL_PIPS;       // Auto SL method
input int              InpSlGraceSec        = 3;             // Seconds to wait for your own SL first
input double           InpSlPips            = 50;            // SL pips (also the fallback)
input double           InpSlAtrMult         = 1.5;           // SL = ATR x this
input int              InpSwingBars         = 20;            // Swing: look back this many bars
input double           InpSwingBufferPips   = 5;             // Swing: extra pips beyond the swing

input group "Take profits"
input ENUM_TP_MODE     InpTpMode            = TP_AUTO;       // How TPs are set
input string           InpTpRR              = "1,2,3";       // R multiples for TP1,TP2,TP3...
input string           InpTpPips            = "50,100,150,200"; // Pips for TP1,TP2,TP3... (more legs continue the step)
input string           InpTpAtr             = "1,2,3";       // ATR multiples for TP1,TP2,TP3...
input double           InpTp1Pips           = 0;             // Fixed TP1 in pips (0 = use the mode)
input double           InpMinTpSpreads      = 3.0;           // TPs at least this many spreads apart
input bool             InpLastLegRunner     = false;         // Last leg has no TP (use with trailing)

input group "Stop management"
input bool             InpBreakevenOnTp1    = true;          // Move SL to breakeven when TP1 hits
input double           InpBeSpreadMult      = 1.0;           // Breakeven buffer = spread x this
input double           InpBeExtraPips       = 0;             // Extra breakeven buffer (pips)
input bool             InpLadderSL          = true;          // After TP2 hits, SL -> TP1 (and so on)
input ENUM_TRAIL_START InpTrailStart        = TRAIL_OFF;     // Trailing stop starts
input double           InpTrailR            = 1.0;           // Trailing distance (x initial SL distance)
input double           InpTrailStepR        = 0.1;           // Trailing step (x initial SL distance)

input group "Panel & alerts"
input bool             InpShowPanel         = true;          // Show BUY/SELL panel on this chart
input double           InpPanelLot          = 0.01;          // Default panel lot per leg
input bool             InpPanelConfirm      = true;          // Ask before sending panel orders
input bool             InpPushNotify        = false;         // Push notifications to the MT5 phone app

input group "Execution"
input long             InpMagic             = 770077;        // Magic number for the extra legs
input int              InpSlippagePoints    = 50;            // Max slippage (points)
input int              InpTimerMs           = 250;           // Check interval (ms)

input group "Strategy Tester only"
input bool             InpTestSimulate      = false;         // Simulate manual trades in the tester
input double           InpTestSlPct         = 0.15;          // Simulated SL distance (% of price)
input int              InpTestEverySec      = 3600;          // Simulated trade spacing (s)

#include "SplitterUtils.mqh"
#include "SplitterGroups.mqh"
#include "SplitterMarket.mqh"
#include "SplitterEngine.mqh"
#include "SplitterPanel.mqh"
#include "SplitterTesterSim.mqh"

int OnInit()
  {
   if(InpLegs < 2 || InpLegs > TS_MAX_LEGS)
     {
      Print("[TradeSplitter] Legs must be 2-", TS_MAX_LEGS);
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpLegLotMult <= 0 || InpNewTradeWindowSec < 5 || InpTrailR <= 0 || InpTrailStepR < 0
      || InpGoldPip <= 0 || InpSlPips <= 0 || InpSlAtrMult <= 0 || InpAtrPeriod < 1 || InpSlGraceSec < 0)
     {
      Print("[TradeSplitter] Invalid inputs (lot multiplier, window, pips, ATR or trailing values)");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpMagic == 0)
     {
      Print("[TradeSplitter] Magic number for the extra legs must not be 0 (0 = manual trades)");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpMaxGroups < 0)
     {
      Print("[TradeSplitter] Max open groups must be 0 or more");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     {
      Alert("TradeSplitter needs a HEDGING account - a netting account merges the legs into one position.");
      return INIT_FAILED;
     }
   EngineInit();
   WarmUpAtr();
   if(InpShowPanel && !MQLInfoInteger(MQL_TESTER))
      PanelCreate();
   EventSetMillisecondTimer(MathMax(100, InpTimerMs));
   string src = InpSource == SRC_MANUAL ? "manual trades" : InpSource == SRC_EA ? "other EAs' trades" : "manual + other EAs' trades";
   Print("[TradeSplitter] Started. Copying ", src, ". Managing ", ActiveGroupCount(),
         " existing group(s). Symbols: ", InpSymbols == "" ? "all" : InpSymbols);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   ReleaseAtr();
   PanelDestroy();
  }

void RunCycle()
  {
   ScanForNewManual();
   ManageAll();
  }

void OnTimer()
  {
   RunCycle();
   PanelRefresh();
  }

void OnTick()
  {
   if(InpTestSimulate && MQLInfoInteger(MQL_TESTER))
      TesterSimulate();
   RunCycle();
  }

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD || trans.type == TRADE_TRANSACTION_POSITION)
      RunCycle();
  }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id == CHARTEVENT_OBJECT_CLICK)
      PanelOnClick(sparam);
  }
