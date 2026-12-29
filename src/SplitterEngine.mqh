//+------------------------------------------------------------------+
//| SplitterEngine.mqh - detect manual trades, split them into legs,  |
//| and manage breakeven / ladder / trailing stops for every group.   |
//+------------------------------------------------------------------+
#ifndef SPLITTER_ENGINE_MQH
#define SPLITTER_ENGINE_MQH

#include <Trade\Trade.mqh>

#define TS_RETRY_MS        5000  // wait after a failed modify before trying again
#define TS_MISSING_LIMIT   40    // timer cycles to wait for a closed leg's history

CTrade g_trade;
ulong  g_waiting[];             // manual trades seen without an SL yet

datetime ServerNow()
  {
   return MQLInfoInteger(MQL_TESTER) ? TimeCurrent() : TimeTradeServer();
  }

void Notify(const string msg, const bool problem)
  {
   Print("[TradeSplitter] ", msg);
   if(MQLInfoInteger(MQL_TESTER))
      return;
   if(problem)
      Alert("TradeSplitter: ", msg);
   if(InpPushNotify)
      SendNotification("TradeSplitter: " + msg);
  }

//--- waiting-for-SL list ---------------------------------------------
int WaitingIndex(const ulong ticket)
  {
   for(int i = 0; i < ArraySize(g_waiting); i++)
      if(g_waiting[i] == ticket)
         return i;
   return -1;
  }

void AddWaiting(const ulong ticket)
  {
   int sz = ArraySize(g_waiting);
   ArrayResize(g_waiting, sz + 1);
   g_waiting[sz] = ticket;
  }

void RemoveWaiting(const ulong ticket)
  {
   int idx = WaitingIndex(ticket);
   if(idx < 0)
      return;
   int sz = ArraySize(g_waiting);
   g_waiting[idx] = g_waiting[sz - 1];
   ArrayResize(g_waiting, sz - 1);
  }

//--- take-profit targets ----------------------------------------------
double LegMultiple(const double &mults[], const int k)
  {
   int n = ArraySize(mults);
   if(n == 0)
      return k + 1.0;
   if(k < n)
      return mults[k];
   double last = mults[n - 1];
   double step = last - (n >= 2 ? mults[n - 2] : 0.0);
   if(step <= 0)
      step = last;
   return last + step * (k - n + 1);
  }

ENUM_TP_MODE ResolveTpMode(const string sym, const double manualTp, const double atr)
  {
   ENUM_TP_MODE mode = InpTpMode;
   if(mode == TP_AUTO)
      mode = manualTp > 0 ? TP_FROM_MANUAL_TP : TP_PIPS;
   if(mode == TP_ATR && atr <= 0)
     {
      Print("[TradeSplitter] ", sym, ": ATR not available yet - TPs use R multiples instead");
      mode = TP_RR;
     }
   return mode;
  }

double TpDistance(const string sym, const ENUM_TP_MODE mode, const double &mults[], const int k,
                  const double risk, const double firstDist, const double atr)
  {
   switch(mode)
     {
      case TP_RR:
         return LegMultiple(mults, k) * risk;
      case TP_PIPS:
         return LegMultiple(mults, k) * PipSize(sym);
      case TP_ATR:
         return LegMultiple(mults, k) * atr;
      default:
         return firstDist * (k + 1);
     }
  }

// Fills tps[] for every leg and returns the leg count. TPs are kept in order and
// at least InpMinTpSpreads spreads apart so a quiet market can't squash them together.
int BuildTargets(const string sym, const int dir, const double entry, const double risk,
                 const double manualTp, const double &overrideTps[], double &tps[])
  {
   int overrides = ArraySize(overrideTps);
   int n = overrides >= 2 ? (int)MathMin(overrides, TS_MAX_LEGS) : InpLegs;
   ArrayResize(tps, n);
   if(overrides >= 2)
     {
      for(int k = 0; k < n; k++)
         tps[k] = NormalizePrice(sym, overrideTps[k]);
      if(InpLastLegRunner)
         tps[n - 1] = 0;
      return n;
     }

   double atr = AtrValue(sym);
   ENUM_TP_MODE mode = ResolveTpMode(sym, manualTp, atr);
   double mults[];
   if(mode == TP_RR)
      ParseDoubles(InpTpRR, mults);
   else
      if(mode == TP_PIPS)
         ParseDoubles(InpTpPips, mults);
      else
         if(mode == TP_ATR)
            ParseDoubles(InpTpAtr, mults);
   double firstDist = manualTp > 0 ? MathAbs(manualTp - entry) : risk;
   double minStep = InpMinTpSpreads * SpreadPrice(sym);
   double prev = 0;
   for(int k = 0; k < n; k++)
     {
      double dist = TpDistance(sym, mode, mults, k, risk, firstDist, atr);
      if(k == 0 && InpTp1Pips > 0 && manualTp <= 0)
         dist = InpTp1Pips * PipSize(sym);
      dist = MathMax(dist, prev + minStep);
      prev = dist;
      tps[k] = NormalizePrice(sym, entry + dir * dist);
     }
   if(InpLastLegRunner)
      tps[n - 1] = 0;
   return n;
  }

//--- opening legs -----------------------------------------------------
string LegComment(const ulong groupId, const int k)
  {
   return "TS" + TicketStr(groupId) + "/" + IntegerToString(k + 1);
  }

// Drops a TP the broker would reject (price already past it or too close).
double UsableTp(const LegGroup &g, const int k)
  {
   double tp = g.tps[k];
   if(tp > 0 && !StopDistanceOk(g.symbol, g.dir, 0, tp))
     {
      Notify(StringFormat("%s group %s: TP%d %s is too close or already passed - leg has no TP",
                          g.symbol, TicketStr(g.id), k + 1, Px(g.symbol, tp)), true);
      return 0;
     }
   return tp;
  }

ulong OpenLeg(const LegGroup &g, const int k, const double lot, const double sl)
  {
   double tp = UsableTp(g, k);
   string comment = LegComment(g.id, k);
   bool ok = g.dir > 0 ? g_trade.Buy(lot, g.symbol, 0, sl, tp, comment)
                       : g_trade.Sell(lot, g.symbol, 0, sl, tp, comment);
   uint rc = g_trade.ResultRetcode();
   if(!ok || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_PLACED))
     {
      Notify(StringFormat("%s group %s: leg %d failed to open (%u %s)", g.symbol, TicketStr(g.id),
                          k + 1, rc, g_trade.ResultRetcodeDescription()), true);
      return 0;
     }
   return g_trade.ResultOrder();
  }

void SetFirstLegTp(const LegGroup &g, const double sl)
  {
   if(!PositionSelectByTicket(g.tickets[0]))
      return;
   double tp = UsableTp(g, 0);
   if(MathAbs(PositionGetDouble(POSITION_TP) - tp) < SymbolInfoDouble(g.symbol, SYMBOL_POINT) / 2)
      return;
   if(!g_trade.PositionModify(g.tickets[0], sl, tp))
      Notify(StringFormat("%s group %s: could not set TP1 on the original trade (%u)", g.symbol,
                          TicketStr(g.id), g_trade.ResultRetcode()), true);
  }

string TargetsText(const LegGroup &g)
  {
   string s = "";
   for(int k = 0; k < g.n; k++)
      s += (k > 0 ? " / " : "") + Px(g.symbol, g.tps[k]);
   return s;
  }

// Turns an open position into a group.
// includeOriginal = true : leg 1 is that position (its TP is set to TP1), legs 2..n are new trades.
// includeOriginal = false: the position is left untouched (another EA owns it) and all n legs are
//                          new copies; slOverride supplies their SL when the original has none.
bool CreateGroup(const ulong ticket, const double &overrideTps[], const double legLot,
                 const bool includeOriginal = true, const double slOverride = 0)
  {
   if(!PositionSelectByTicket(ticket))
      return false;
   string sym = PositionGetString(POSITION_SYMBOL);
   int dir = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
   double entry = PositionGetDouble(POSITION_PRICE_OPEN);
   double sl = slOverride > 0 ? slOverride : PositionGetDouble(POSITION_SL);
   // Another EA's TP belongs to its own logic, so it never sets our spacing.
   double manualTp = includeOriginal ? PositionGetDouble(POSITION_TP) : 0;
   if(manualTp > 0 && dir * (manualTp - entry) <= 0)
      manualTp = 0;
   double risk = dir * (entry - sl);
   if(sl <= 0 || risk <= 0)
     {
      Notify(StringFormat("%s #%s: SL %s is on the wrong side of entry - not split", sym,
                          TicketStr(ticket), Px(sym, sl)), true);
      MarkSkipped(ticket);
      return false;
     }

   LegGroup g;
   InitGroup(g);
   g.id = ticket;
   g.symbol = sym;
   g.dir = dir;
   g.entry = entry;
   g.risk = risk;
   double tps[];
   g.n = BuildTargets(sym, dir, entry, risk, manualTp, overrideTps, tps);
   for(int k = 0; k < g.n; k++)
     {
      g.tps[k] = tps[k];
      g.closed[k] = false;
     }
   int first = includeOriginal ? 1 : 0;
   if(includeOriginal)
      g.tickets[0] = ticket;
   SaveGroup(g); // persisted before opening, so a crash mid-way never duplicates twice

   if(includeOriginal)
      SetFirstLegTp(g, sl);
   g_trade.SetTypeFillingBySymbol(sym);
   double lot = NormalizeLot(sym, legLot);
   int opened = first;
   for(int k = first; k < g.n; k++)
     {
      g.tickets[k] = OpenLeg(g, k, lot, sl);
      if(g.tickets[k] == 0)
         g.closed[k] = true;
      else
         opened++;
      SaveGroup(g);
     }
   AddGroup(g);
   string what = includeOriginal ? "split into" : "copied (original untouched) into";
   Notify(StringFormat("%s %s #%s %s %d/%d legs (%.2f lot each) | SL %s | TP %s", sym,
                       dir > 0 ? "BUY" : "SELL", TicketStr(ticket), what, opened, g.n, lot,
                       Px(sym, sl), TargetsText(g)), opened < g.n);
   return true;
  }

// Panel entry: opens leg 1 at market, then splits it like a manual trade.
bool OpenPanelGroup(const string sym, const int dir, const double lot, const double sl, const double &tps[])
  {
   g_trade.SetTypeFillingBySymbol(sym);
   double nlot = NormalizeLot(sym, lot);
   double tp1 = ArraySize(tps) > 0 ? NormalizePrice(sym, tps[0]) : 0;
   double nsl = NormalizePrice(sym, sl);
   bool ok = dir > 0 ? g_trade.Buy(nlot, sym, 0, nsl, tp1, "TS/1")
                     : g_trade.Sell(nlot, sym, 0, nsl, tp1, "TS/1");
   uint rc = g_trade.ResultRetcode();
   if(!ok || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_PLACED))
     {
      Notify(StringFormat("%s panel order failed (%u %s)", sym, rc, g_trade.ResultRetcodeDescription()), true);
      return false;
     }
   ulong ticket = g_trade.ResultOrder();
   if(!PositionSelectByTicket(ticket))
     {
      Notify(StringFormat("%s panel order #%s filled but position not found - not split", sym, TicketStr(ticket)), true);
      return false;
     }
   double overrides[];
   if(ArraySize(tps) >= 2)
      ArrayCopy(overrides, tps);
   return CreateGroup(ticket, overrides, nlot);
  }

//--- detecting manual trades -----------------------------------------
#define TS_ATR_WAIT_SEC   10    // max wait for ATR to load before using fallbacks
#define TS_AUTO_SL_RETRY  3000  // ms between auto-SL attempts after a failure

ulong g_autoSlRetryAtMs = 0;

// Puts the automatic SL on a trade you opened without one. The next cycle then splits it.
bool ApplyAutoSL(const ulong ticket)
  {
   if(GetTickCount64() < g_autoSlRetryAtMs || !PositionSelectByTicket(ticket))
      return false;
   string sym = PositionGetString(POSITION_SYMBOL);
   int dir = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
   double tp = PositionGetDouble(POSITION_TP);
   double sl = AutoStopLoss(sym, dir, PositionGetDouble(POSITION_PRICE_OPEN));
   if(!StopDistanceOk(sym, dir, sl, 0))
      sl = AutoStopLoss(sym, dir, ClosePrice(sym, dir)); // price already ran toward it
   if(!StopDistanceOk(sym, dir, sl, 0) || !g_trade.PositionModify(ticket, sl, tp))
     {
      g_autoSlRetryAtMs = GetTickCount64() + TS_AUTO_SL_RETRY;
      Print("[TradeSplitter] ", sym, " #", TicketStr(ticket), " auto SL failed, retrying (",
            g_trade.ResultRetcode(), ")");
      return false;
     }
   Notify(StringFormat("%s #%s: no SL set - auto SL %s (%s)", sym, TicketStr(ticket), Px(sym, sl),
                       SlModeName()), false);
   return true;
  }

bool MagicListed(const long magic)
  {
   if(StringLen(InpEaMagics) == 0)
      return true;
   string parts[];
   int count = StringSplit(InpEaMagics, ',', parts);
   for(int i = 0; i < count; i++)
     {
      string p = parts[i];
      StringTrimLeft(p);
      StringTrimRight(p);
      if(p != "" && StringToInteger(p) == magic)
         return true;
     }
   return false;
  }

// Magic 0 = a manual trade; anything else (except our own legs) = another EA's trade.
bool IsSourceTrade(const long magic)
  {
   if(magic == InpMagic)
      return false;
   if(magic == 0)
      return InpSource == SRC_MANUAL || InpSource == SRC_BOTH;
   return (InpSource == SRC_EA || InpSource == SRC_BOTH) && MagicListed(magic);
  }

// Manual trades are always taken over as leg 1. Another EA's trade only if allowed.
bool OwnsOriginal(const long magic)
  {
   return magic == 0 || InpTouchEaTrade;
  }

bool GroupCapReached(const string sym, const ulong ticket)
  {
   if(InpMaxGroups <= 0 || ActiveGroupCount() < InpMaxGroups)
      return false;
   Notify(StringFormat("%s #%s: %d groups already open (max) - not copied", sym, TicketStr(ticket),
                       InpMaxGroups), true);
   MarkSkipped(ticket);
   return true;
  }

// A trade we must not modify still needs an SL for its copies.
bool CopyUntouched(const ulong ticket, const long age)
  {
   if(!PositionSelectByTicket(ticket))
      return false;
   string sym = PositionGetString(POSITION_SYMBOL);
   int dir = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
   double sl = PositionGetDouble(POSITION_SL);
   if(sl <= 0)
     {
      if(InpSlMode == SL_WAIT || age < InpSlGraceSec)
         return false;
      sl = AutoStopLoss(sym, dir, PositionGetDouble(POSITION_PRICE_OPEN));
      if(!StopDistanceOk(sym, dir, sl, 0))
         sl = AutoStopLoss(sym, dir, ClosePrice(sym, dir));
     }
   if(GroupCapReached(sym, ticket))
      return true;
   double none[];
   CreateGroup(ticket, none, PositionGetDouble(POSITION_VOLUME) * InpLegLotMult, false, sl);
   return true;
  }

void ScanForNewManual()
  {
   ulong candidates[];
   ulong copies[];
   long  copyAges[];
   datetime now = ServerNow();
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      long magic = PositionGetInteger(POSITION_MAGIC);
      if(ticket == 0 || !IsSourceTrade(magic))
         continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      if(!SymbolAllowed(sym, InpSymbols) || IsKnownTicket(ticket))
         continue;
      long age = (long)(now - (datetime)PositionGetInteger(POSITION_TIME));
      if(age > InpNewTradeWindowSec)
        {
         if(WaitingIndex(ticket) >= 0)
            Notify(StringFormat("%s #%s: no SL added within %d s - not split", sym, TicketStr(ticket),
                                InpNewTradeWindowSec), true);
         MarkSkipped(ticket);
         RemoveWaiting(ticket);
         continue;
        }
      if(NeedsAtr() && age < TS_ATR_WAIT_SEC && AtrValue(sym) <= 0)
         continue; // ATR still loading for this symbol
      if(!OwnsOriginal(magic))
        {
         int c = ArraySize(copies);
         ArrayResize(copies, c + 1);
         ArrayResize(copyAges, c + 1);
         copies[c] = ticket;
         copyAges[c] = age;
         continue;
        }
      if(PositionGetDouble(POSITION_SL) <= 0)
        {
         if(InpSlMode != SL_WAIT && age >= InpSlGraceSec && ApplyAutoSL(ticket))
            continue;
         if(WaitingIndex(ticket) < 0)
           {
            AddWaiting(ticket);
            Notify(StringFormat("%s #%s: waiting for you to set an SL (up to %d s)", sym, TicketStr(ticket),
                                InpNewTradeWindowSec), false);
           }
         continue;
        }
      int sz = ArraySize(candidates);
      ArrayResize(candidates, sz + 1);
      candidates[sz] = ticket;
     }

   // Positions are opened only after the scan, so the position list never shifts mid-loop.
   for(int i = 0; i < ArraySize(copies); i++)
     {
      if(CopyUntouched(copies[i], copyAges[i]))
         RemoveWaiting(copies[i]);
      else
         if(WaitingIndex(copies[i]) < 0)
            AddWaiting(copies[i]);
     }

   double none[];
   for(int i = 0; i < ArraySize(candidates); i++)
     {
      RemoveWaiting(candidates[i]);
      if(!PositionSelectByTicket(candidates[i]))
         continue;
      if(GroupCapReached(PositionGetString(POSITION_SYMBOL), candidates[i]))
         continue;
      CreateGroup(candidates[i], none, PositionGetDouble(POSITION_VOLUME) * InpLegLotMult);
     }
  }

//--- managing groups ---------------------------------------------------
ENUM_LEG_EXIT ClassifyExit(const ulong posId, const int dir, const double tp, const string sym)
  {
   if(!HistorySelectByPosition(posId))
      return LEG_EXIT_UNKNOWN;
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
     {
      ulong deal = HistoryDealGetTicket(i);
      long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
         continue;
      long reason = HistoryDealGetInteger(deal, DEAL_REASON);
      if(reason == DEAL_REASON_TP)
         return LEG_EXIT_TP;
      if(reason == DEAL_REASON_SL || reason == DEAL_REASON_SO)
         return LEG_EXIT_OTHER;
      // Closed by hand at (or beyond) its TP counts as a TP hit.
      double px = HistoryDealGetDouble(deal, DEAL_PRICE);
      double tol = 2 * SpreadPrice(sym);
      if(tp > 0 && dir * (px - tp) >= -tol)
         return LEG_EXIT_TP;
      return LEG_EXIT_OTHER;
     }
   return LEG_EXIT_UNKNOWN;
  }

void OnTargetHit(LegGroup &g, const int legNumber)
  {
   if(legNumber <= g.stage)
      return;
   if(g.stage == 0)
      g.beOffset = SpreadPrice(g.symbol) * InpBeSpreadMult + InpBeExtraPips * PipSize(g.symbol);
   g.stage = legNumber;
   bool remaining = false;
   for(int k = 0; k < g.n; k++)
      if(!g.closed[k] && k != legNumber - 1)
         remaining = true;
   string action = "";
   if(!remaining)
      action = "";
   else
      if(InpLadderSL && legNumber >= 2 && g.tps[legNumber - 2] > 0)
      action = "SL -> TP" + IntegerToString(legNumber - 1);
   else
      if(InpBreakevenOnTp1)
         action = "SL -> breakeven";
   Notify(StringFormat("%s group %s: TP%d hit%s", g.symbol, TicketStr(g.id), legNumber,
                       action == "" ? "" : " | " + action + " on remaining legs"), false);
  }

// Updates closed/stage flags. Returns false once every leg is gone.
bool RefreshLegs(LegGroup &g)
  {
   bool anyOpen = false;
   bool changed = false;
   for(int k = 0; k < g.n; k++)
     {
      if(g.closed[k])
         continue;
      if(g.tickets[k] == 0)
        {
         g.closed[k] = true;
         changed = true;
         continue;
        }
      if(PositionSelectByTicket(g.tickets[k]))
        {
         anyOpen = true;
         g.missing[k] = 0;
         continue;
        }
      ENUM_LEG_EXIT ex = ClassifyExit(g.tickets[k], g.dir, g.tps[k], g.symbol);
      if(ex == LEG_EXIT_UNKNOWN && ++g.missing[k] < TS_MISSING_LIMIT)
        {
         anyOpen = true; // history not synced yet - check again next cycle
         continue;
        }
      g.closed[k] = true;
      changed = true;
      if(ex == LEG_EXIT_TP)
         OnTargetHit(g, k + 1);
     }
   if(changed)
      SaveGroup(g);
   return anyOpen;
  }

double TrailCandidate(const LegGroup &g, const double curSl)
  {
   if(InpTrailStart == TRAIL_OFF || g.stage < (int)InpTrailStart || g.risk <= 0)
      return 0;
   double price = ClosePrice(g.symbol, g.dir);
   if(price <= 0)
      return 0;
   double cand = price - g.dir * InpTrailR * g.risk;
   if(curSl > 0 && g.dir * (cand - curSl) < InpTrailStepR * g.risk)
      return 0;
   return cand;
  }

double TargetStop(const LegGroup &g, const double legEntry, const double curSl)
  {
   double target = 0;
   if(InpBreakevenOnTp1 && g.stage >= 1)
      target = legEntry + g.dir * g.beOffset;
   if(InpLadderSL && g.stage >= 2)
     {
      double lvl = g.tps[g.stage - 2];
      if(lvl > 0 && IsBetterSL(g.dir, lvl, target))
         target = lvl;
     }
   double trail = TrailCandidate(g, curSl);
   if(IsBetterSL(g.dir, trail, target))
      target = trail;
   return target;
  }

void ProtectLeg(LegGroup &g, const int k)
  {
   ulong ticket = g.tickets[k];
   if(!PositionSelectByTicket(ticket))
      return;
   double curSl = PositionGetDouble(POSITION_SL);
   double curTp = PositionGetDouble(POSITION_TP);
   double target = NormalizePrice(g.symbol, TargetStop(g, PositionGetDouble(POSITION_PRICE_OPEN), curSl));
   if(!IsBetterSL(g.dir, target, curSl))
      return;
   if(MathAbs(target - curSl) < SymbolInfoDouble(g.symbol, SYMBOL_POINT) / 2)
      return;
   if(!StopDistanceOk(g.symbol, g.dir, target, 0) || !FreezeOk(g.symbol, g.dir, curSl, curTp))
      return; // too close to price right now; retry on a later cycle
   if(!g_trade.PositionModify(ticket, target, curTp))
     {
      Print("[TradeSplitter] ", g.symbol, " #", TicketStr(ticket), " SL modify failed: ",
            g_trade.ResultRetcode(), " ", g_trade.ResultRetcodeDescription());
      g.retryAtMs = GetTickCount64() + TS_RETRY_MS;
     }
  }

void ManageAll()
  {
   for(int i = ArraySize(g_groups) - 1; i >= 0; i--)
     {
      if(!RefreshLegs(g_groups[i]))
        {
         Print("[TradeSplitter] ", g_groups[i].symbol, " group ", TicketStr(g_groups[i].id), " finished");
         DeleteGroupStore(g_groups[i].id);
         RemoveGroupAt(i);
         continue;
        }
      if(GetTickCount64() < g_groups[i].retryAtMs)
         continue;
      for(int k = 0; k < g_groups[i].n; k++)
         if(!g_groups[i].closed[k])
            ProtectLeg(g_groups[i], k);
     }
  }

void EngineInit()
  {
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(InpSlippagePoints);
   g_trade.SetAsyncMode(false);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);
   ArrayResize(g_waiting, 0);
   LoadGroups();
   CleanupSkipMarks();
  }

int ActiveGroupCount()  { return ArraySize(g_groups); }
int WaitingCount()      { return ArraySize(g_waiting); }

#endif
