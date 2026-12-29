//+------------------------------------------------------------------+
//| SplitterTesterSim.mqh - Strategy Tester only.                     |
//| Opens fake source trades so the splitter has something to copy:   |
//|  - "manual" trades (magic 0): no SL, SL added a few seconds later |
//|    (or left for the EA's auto SL when an auto-SL mode is on)      |
//|  - "other EA" trades (SIM_EA_MAGIC): alternately with and without |
//|    their own SL; the sim closes them itself after a while, the    |
//|    way the other EA would.                                        |
//| Source mode decides which kinds are opened; Both alternates.      |
//+------------------------------------------------------------------+
#ifndef SPLITTER_TESTER_SIM_MQH
#define SPLITTER_TESTER_SIM_MQH

#define SIM_SL_DELAY_SEC   10
#define SIM_EA_MAGIC       555
#define SIM_EA_HOLD_SEC    7200

void SimCloseOldEaTrades()
  {
   CTrade other;
   other.SetExpertMagicNumber(SIM_EA_MAGIC);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0 || PositionGetInteger(POSITION_MAGIC) != SIM_EA_MAGIC)
         continue;
      if(TimeCurrent() - (datetime)PositionGetInteger(POSITION_TIME) >= SIM_EA_HOLD_SEC)
         other.PositionClose(t);
     }
  }

bool SimNextIsEa(const int count)
  {
   if(InpSource == SRC_EA)
      return true;
   if(InpSource == SRC_MANUAL)
      return false;
   return count % 2 == 1;
  }

void TesterSimulate()
  {
   static datetime lastOpen = 0;
   static ulong pending = 0;
   static int count = 0;
   CTrade manual;
   manual.SetExpertMagicNumber(0);
   manual.SetTypeFillingBySymbol(_Symbol);

   SimCloseOldEaTrades();
   if(pending != 0)
     {
      if(TimeCurrent() - lastOpen < SIM_SL_DELAY_SEC)
         return;
      if(PositionSelectByTicket(pending))
        {
         int dir = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
         double entry = PositionGetDouble(POSITION_PRICE_OPEN);
         double dist = entry * InpTestSlPct / 100.0;
         double sl = NormalizePrice(_Symbol, entry - dir * dist);
         double tp = (count % 2 == 0) ? NormalizePrice(_Symbol, entry + dir * 1.5 * dist) : 0;
         manual.PositionModify(pending, sl, tp);
        }
      pending = 0;
      return;
     }
   if(TimeCurrent() - lastOpen < InpTestEverySec || PositionsTotal() > 0)
      return;
   int dir = (count % 2 == 0) ? 1 : -1;
   bool asEa = SimNextIsEa(count);
   count++;
   lastOpen = TimeCurrent(); // also on failure, so a closed market isn't hammered every tick

   if(asEa)
     {
      CTrade other;
      other.SetExpertMagicNumber(SIM_EA_MAGIC);
      other.SetTypeFillingBySymbol(_Symbol);
      double price = dir > 0 ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double dist = price * InpTestSlPct / 100.0;
      bool withSl = (count % 4) < 2;
      double sl = withSl ? NormalizePrice(_Symbol, price - dir * dist) : 0;
      double tp = NormalizePrice(_Symbol, price + dir * 2.0 * dist);
      if(dir > 0)
         other.Buy(0.01, _Symbol, 0, sl, tp, "sim EA");
      else
         other.Sell(0.01, _Symbol, 0, sl, tp, "sim EA");
      return;
     }
   // With an auto-SL mode on, leave the SL off so the EA's auto SL is what gets tested.
   if((dir > 0 ? manual.Buy(0.01, _Symbol) : manual.Sell(0.01, _Symbol)) && InpSlMode == SL_WAIT)
      pending = manual.ResultOrder();
  }

#endif
