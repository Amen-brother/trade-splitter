//+------------------------------------------------------------------+
//| SplitterUtils.mqh - price/lot normalisation and parsing helpers   |
//+------------------------------------------------------------------+
#ifndef SPLITTER_UTILS_MQH
#define SPLITTER_UTILS_MQH

// Parses "2655, 2660 2670" style lists into positive numbers. Junk entries are dropped.
int ParseDoubles(const string text, double &out[])
  {
   string s = text;
   StringReplace(s, ",", " ");
   StringReplace(s, ";", " ");
   string parts[];
   int count = StringSplit(s, ' ', parts);
   ArrayResize(out, 0);
   for(int i = 0; i < count; i++)
     {
      string p = parts[i];
      StringTrimLeft(p);
      StringTrimRight(p);
      if(p == "")
         continue;
      double v = StringToDouble(p);
      if(v <= 0)
         continue;
      int sz = ArraySize(out);
      ArrayResize(out, sz + 1);
      out[sz] = v;
     }
   return ArraySize(out);
  }

double NormalizePrice(const string sym, const double price)
  {
   double tick = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   int digits  = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double p = price;
   if(tick > 0)
      p = MathRound(p / tick) * tick;
   return NormalizeDouble(p, digits);
  }

double NormalizeLot(const string sym, const double lot)
  {
   double step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   double vmin = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   if(step <= 0)
      step = 0.01;
   double v = MathFloor(lot / step + 1e-9) * step;
   v = MathMax(v, vmin);
   if(vmax > 0)
      v = MathMin(v, vmax);
   int dig = (int)MathMax(0, MathCeil(-MathLog10(step) - 1e-9));
   return NormalizeDouble(v, dig);
  }

double SpreadPrice(const string sym)
  {
   MqlTick t;
   if(!SymbolInfoTick(sym, t))
      return 0;
   return MathMax(0, t.ask - t.bid);
  }

// Price at which a position of direction dir would close right now.
double ClosePrice(const string sym, const int dir)
  {
   MqlTick t;
   if(!SymbolInfoTick(sym, t))
      return 0;
   return dir > 0 ? t.bid : t.ask;
  }

// A stop is "better" when it locks in more: higher for buys, lower for sells. 0 = no stop.
bool IsBetterSL(const int dir, const double candidate, const double current)
  {
   if(candidate <= 0)
      return false;
   if(current <= 0)
      return true;
   return dir > 0 ? candidate > current : candidate < current;
  }

// Broker stop level: SL/TP must be at least this far from the closing price.
bool StopDistanceOk(const string sym, const int dir, const double sl, const double tp)
  {
   double price = ClosePrice(sym, dir);
   if(price <= 0)
      return false;
   double minDist = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL) * SymbolInfoDouble(sym, SYMBOL_POINT);
   if(sl > 0 && dir * (price - sl) <= minDist)
      return false;
   if(tp > 0 && dir * (tp - price) <= minDist)
      return false;
   return true;
  }

// Broker freeze level: existing SL/TP that close to price cannot be modified.
bool FreezeOk(const string sym, const int dir, const double curSl, const double curTp)
  {
   double freeze = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL) * SymbolInfoDouble(sym, SYMBOL_POINT);
   if(freeze <= 0)
      return true;
   double price = ClosePrice(sym, dir);
   if(curSl > 0 && MathAbs(price - curSl) <= freeze)
      return false;
   if(curTp > 0 && MathAbs(price - curTp) <= freeze)
      return false;
   return true;
  }

bool SymbolAllowed(const string sym, const string list)
  {
   if(StringLen(list) == 0)
      return true;
   string parts[];
   int count = StringSplit(list, ',', parts);
   for(int i = 0; i < count; i++)
     {
      string p = parts[i];
      StringTrimLeft(p);
      StringTrimRight(p);
      if(p != "" && StringCompare(p, sym, false) == 0)
         return true;
     }
   return false;
  }

string Px(const string sym, const double price)
  {
   if(price <= 0)
      return "none";
   return DoubleToString(price, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS));
  }

string TicketStr(const ulong ticket)
  {
   return IntegerToString((long)ticket);
  }

#endif
