//+------------------------------------------------------------------+
//| SplitterMarket.mqh - pip size, cached ATR, automatic stop loss    |
//+------------------------------------------------------------------+
#ifndef SPLITTER_MARKET_MQH
#define SPLITTER_MARKET_MQH

struct AtrCache
  {
   string            sym;
   int               handle;
  };

AtrCache g_atr[];

// Gold uses the signal-group convention (default $0.10 = 1 pip, so 50 pips = $5).
// 3/5-digit forex pairs: 1 pip = 10 points. Everything else: 1 pip = 1 point.
double PipSize(const string sym)
  {
   if(StringFind(sym, "XAU") >= 0)
      return InpGoldPip;
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double point = SymbolInfoDouble(sym, SYMBOL_POINT);
   return (digits == 3 || digits == 5) ? point * 10 : point;
  }

int AtrHandle(const string sym)
  {
   for(int i = 0; i < ArraySize(g_atr); i++)
      if(g_atr[i].sym == sym)
         return g_atr[i].handle;
   int h = iATR(sym, InpAtrTf, InpAtrPeriod);
   if(h == INVALID_HANDLE)
     {
      Print("[TradeSplitter] could not create ATR for ", sym, " (", GetLastError(), ")");
      return INVALID_HANDLE;
     }
   int sz = ArraySize(g_atr);
   ArrayResize(g_atr, sz + 1);
   g_atr[sz].sym = sym;
   g_atr[sz].handle = h;
   return h;
  }

// ATR of the last closed bar, or 0 while the indicator is still loading.
double AtrValue(const string sym)
  {
   int h = AtrHandle(sym);
   if(h == INVALID_HANDLE)
      return 0;
   double buf[];
   if(CopyBuffer(h, 0, 1, 1, buf) != 1)
      return 0;
   return buf[0];
  }

void ReleaseAtr()
  {
   for(int i = 0; i < ArraySize(g_atr); i++)
      IndicatorRelease(g_atr[i].handle);
   ArrayResize(g_atr, 0);
  }

bool NeedsAtr()
  {
   return InpTpMode == TP_ATR || InpSlMode == SL_ATR;
  }

// Starts ATR loading early for the chart symbol and any symbols in the filter list.
void WarmUpAtr()
  {
   if(!NeedsAtr())
      return;
   AtrHandle(_Symbol);
   string parts[];
   int count = StringSplit(InpSymbols, ',', parts);
   for(int i = 0; i < count; i++)
     {
      string p = parts[i];
      StringTrimLeft(p);
      StringTrimRight(p);
      if(p != "" && SymbolSelect(p, true))
         AtrHandle(p);
     }
  }

string SlModeName()
  {
   switch(InpSlMode)
     {
      case SL_ATR:
         return StringFormat("%.1fx ATR", InpSlAtrMult);
      case SL_SWING:
         return StringFormat("swing of %d bars", InpSwingBars);
      default:
         return StringFormat("%.0f pips", InpSlPips);
     }
  }

// Distance from refPrice to the automatic SL. Falls back to the pip distance when
// ATR is not loaded or the swing level is unusable.
double AutoStopDistance(const string sym, const int dir, const double refPrice)
  {
   double pip = PipSize(sym);
   if(InpSlMode == SL_ATR)
     {
      double atr = AtrValue(sym);
      if(atr > 0)
         return atr * InpSlAtrMult;
     }
   if(InpSlMode == SL_SWING)
     {
      int bars = (int)MathMax(2, InpSwingBars);
      int idx = dir > 0 ? iLowest(sym, InpAtrTf, MODE_LOW, bars, 0) : iHighest(sym, InpAtrTf, MODE_HIGH, bars, 0);
      if(idx >= 0)
        {
         double level = dir > 0 ? iLow(sym, InpAtrTf, idx) : iHigh(sym, InpAtrTf, idx);
         double d = dir * (refPrice - level) + InpSwingBufferPips * pip;
         if(level > 0 && d > 0)
            return d;
        }
     }
   return InpSlPips * pip;
  }

// Automatic SL price, never closer than the broker stop level plus the spread.
double AutoStopLoss(const string sym, const int dir, const double refPrice)
  {
   double dist = AutoStopDistance(sym, dir, refPrice);
   double minDist = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL) * SymbolInfoDouble(sym, SYMBOL_POINT)
                    + 2 * SpreadPrice(sym);
   return NormalizePrice(sym, refPrice - dir * MathMax(dist, minDist));
  }

#endif
