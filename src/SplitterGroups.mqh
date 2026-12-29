//+------------------------------------------------------------------+
//| SplitterGroups.mqh - in-memory group list + persistence           |
//| Groups are stored in terminal Global Variables so a restart or    |
//| EA reload resumes management and never duplicates a trade twice. |
//+------------------------------------------------------------------+
#ifndef SPLITTER_GROUPS_MQH
#define SPLITTER_GROUPS_MQH

LegGroup g_groups[];

string GvPrefix()                 { return "TS" + IntegerToString(InpMagic) + "."; }
string GroupKey(const ulong id)   { return GvPrefix() + TicketStr(id) + "."; }
string SkipKey(const ulong ticket){ return GvPrefix() + "skip." + TicketStr(ticket); }

void InitGroup(LegGroup &g)
  {
   g.id = 0;
   g.symbol = "";
   g.dir = 0;
   g.n = 0;
   g.stage = 0;
   g.entry = 0;
   g.risk = 0;
   g.beOffset = 0;
   g.retryAtMs = 0;
   for(int k = 0; k < TS_MAX_LEGS; k++)
     {
      g.tickets[k] = 0;
      g.tps[k] = 0;
      g.closed[k] = true;
      g.missing[k] = 0;
     }
  }

void SaveGroup(const LegGroup &g)
  {
   string key = GroupKey(g.id);
   GlobalVariableSet(key + "dir", g.dir);
   GlobalVariableSet(key + "stage", g.stage);
   GlobalVariableSet(key + "entry", g.entry);
   GlobalVariableSet(key + "risk", g.risk);
   GlobalVariableSet(key + "be", g.beOffset);
   for(int k = 0; k < g.n; k++)
     {
      string idx = IntegerToString(k);
      GlobalVariableSet(key + "t" + idx, (double)g.tickets[k]);
      GlobalVariableSet(key + "p" + idx, g.tps[k]);
      GlobalVariableSet(key + "c" + idx, g.closed[k] ? 1.0 : 0.0);
     }
   GlobalVariableSet(key + "n", g.n);
   GlobalVariablesFlush();
  }

string FindGroupSymbol(const LegGroup &g)
  {
   for(int k = 0; k < g.n; k++)
     {
      if(g.closed[k] || g.tickets[k] == 0)
         continue;
      if(PositionSelectByTicket(g.tickets[k]))
         return PositionGetString(POSITION_SYMBOL);
     }
   return "";
  }

bool ReadGroup(const ulong id, LegGroup &g)
  {
   string key = GroupKey(id);
   if(!GlobalVariableCheck(key + "n"))
      return false;
   InitGroup(g);
   g.id = id;
   g.n = (int)MathMin(TS_MAX_LEGS, MathMax(0, GlobalVariableGet(key + "n")));
   g.dir = (int)GlobalVariableGet(key + "dir");
   g.stage = (int)GlobalVariableGet(key + "stage");
   g.entry = GlobalVariableGet(key + "entry");
   g.risk = GlobalVariableGet(key + "risk");
   g.beOffset = GlobalVariableGet(key + "be");
   for(int k = 0; k < g.n; k++)
     {
      string idx = IntegerToString(k);
      g.tickets[k] = (ulong)GlobalVariableGet(key + "t" + idx);
      g.tps[k] = GlobalVariableGet(key + "p" + idx);
      g.closed[k] = GlobalVariableGet(key + "c" + idx) > 0.5;
     }
   g.symbol = FindGroupSymbol(g);
   return g.symbol != "" && (g.dir == 1 || g.dir == -1);
  }

void DeleteGroupStore(const ulong id)
  {
   GlobalVariablesDeleteAll(GroupKey(id));
   GlobalVariablesFlush();
  }

void AddGroup(const LegGroup &g)
  {
   int sz = ArraySize(g_groups);
   ArrayResize(g_groups, sz + 1);
   g_groups[sz] = g;
  }

void RemoveGroupAt(const int idx)
  {
   int sz = ArraySize(g_groups);
   if(idx < 0 || idx >= sz)
      return;
   for(int i = idx; i < sz - 1; i++)
      g_groups[i] = g_groups[i + 1];
   ArrayResize(g_groups, sz - 1);
  }

bool IsKnownTicket(const ulong ticket)
  {
   return GlobalVariableCheck(GroupKey(ticket) + "n") || GlobalVariableCheck(SkipKey(ticket));
  }

void MarkSkipped(const ulong ticket)
  {
   GlobalVariableSet(SkipKey(ticket), 1);
  }

// Rebuilds the group list from Global Variables; drops groups whose legs are all gone.
void LoadGroups()
  {
   ArrayResize(g_groups, 0);
   string pre = GvPrefix();
   ulong stale[];
   int total = GlobalVariablesTotal();
   for(int i = 0; i < total; i++)
     {
      string name = GlobalVariableName(i);
      int len = StringLen(name);
      if(StringFind(name, pre) != 0 || StringSubstr(name, len - 2) != ".n")
         continue;
      ulong id = (ulong)StringToInteger(StringSubstr(name, StringLen(pre), len - StringLen(pre) - 2));
      if(id == 0)
         continue;
      LegGroup g;
      if(ReadGroup(id, g))
         AddGroup(g);
      else
        {
         int s = ArraySize(stale);
         ArrayResize(stale, s + 1);
         stale[s] = id;
        }
     }
   for(int i = 0; i < ArraySize(stale); i++)
      DeleteGroupStore(stale[i]);
  }

// Skip marks only matter while their position is open.
void CleanupSkipMarks()
  {
   string pre = GvPrefix() + "skip.";
   string drop[];
   int total = GlobalVariablesTotal();
   for(int i = 0; i < total; i++)
     {
      string name = GlobalVariableName(i);
      if(StringFind(name, pre) != 0)
         continue;
      ulong ticket = (ulong)StringToInteger(StringSubstr(name, StringLen(pre)));
      if(!PositionSelectByTicket(ticket))
        {
         int s = ArraySize(drop);
         ArrayResize(drop, s + 1);
         drop[s] = name;
        }
     }
   for(int i = 0; i < ArraySize(drop); i++)
      GlobalVariableDel(drop[i]);
  }

#endif
