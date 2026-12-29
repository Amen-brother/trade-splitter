//+------------------------------------------------------------------+
//| SplitterPanel.mqh - on-chart panel: type SL/TPs, press BUY/SELL   |
//+------------------------------------------------------------------+
#ifndef SPLITTER_PANEL_MQH
#define SPLITTER_PANEL_MQH

#define TSP     "TSP_"
#define P_X     10
#define P_Y     90
#define P_W     250
#define P_H     200
#define P_ROW   26

string g_panelInfo = "";

void PanelStyle(const string n, const int x, const int y)
  {
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
  }

void PanelLabel(const string name, const string text, const int x, const int y, const color clr, const int size)
  {
   string n = TSP + name;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   PanelStyle(n, x, y);
   ObjectSetString(0, n, OBJPROP_FONT, "Segoe UI");
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
  }

void PanelEdit(const string name, const string text, const int x, const int y, const int w)
  {
   string n = TSP + name;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_EDIT, 0, 0, 0);
   PanelStyle(n, x, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, 20);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, C'45,45,52');
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, C'90,90,100');
   ObjectSetInteger(0, n, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, n, OBJPROP_READONLY, false);
   ObjectSetInteger(0, n, OBJPROP_ALIGN, ALIGN_LEFT);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
  }

void PanelButton(const string name, const string text, const int x, const int y, const int w, const color bg)
  {
   string n = TSP + name;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   PanelStyle(n, x, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, 28);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 10);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
   ObjectSetInteger(0, n, OBJPROP_STATE, false);
  }

void PanelCreate()
  {
   string bg = TSP + "bg";
   if(ObjectFind(0, bg) < 0)
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   PanelStyle(bg, P_X, P_Y);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, P_W);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, P_H);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'28,28,34');
   ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, bg, OBJPROP_COLOR, C'70,70,80');

   int x = P_X + 10, y = P_Y + 8, fx = P_X + 80, fw = P_W - 90;
   PanelLabel("title", "Trade Splitter  " + _Symbol, x, y, clrGold, 10);
   y += P_ROW + 4;
   PanelLabel("lLot", "Lot / leg", x, y + 2, clrSilver, 9);
   PanelEdit("lot", DoubleToString(InpPanelLot, 2), fx, y, fw);
   y += P_ROW;
   PanelLabel("lSl", InpSlMode == SL_WAIT ? "SL price" : "SL (blank=auto)", x, y + 2, clrSilver, 9);
   PanelEdit("sl", "", fx, y, fw);
   y += P_ROW;
   PanelLabel("lTp", "TP prices", x, y + 2, clrSilver, 9);
   PanelEdit("tps", "", fx, y, fw);
   y += P_ROW + 4;
   int bw = (P_W - 30) / 2;
   PanelButton("buy", "BUY", x, y, bw, C'0,128,64');
   PanelButton("sell", "SELL", x + bw + 10, y, bw, C'170,40,40');
   y += 36;
   PanelLabel("status", "Ready. Manual trades on any symbol are split too.", x, y, clrSilver, 8);
   PanelLabel("info", "", x, y + 18, clrSilver, 8);
   ChartRedraw();
  }

void PanelDestroy()
  {
   ObjectsDeleteAll(0, TSP);
   ChartRedraw();
  }

void PanelStatus(const string text, const color clr)
  {
   if(ObjectFind(0, TSP + "status") < 0)
      return;
   ObjectSetString(0, TSP + "status", OBJPROP_TEXT, text);
   ObjectSetInteger(0, TSP + "status", OBJPROP_COLOR, clr);
   ChartRedraw();
  }

void PanelRefresh()
  {
   if(ObjectFind(0, TSP + "info") < 0)
      return;
   string info = StringFormat("Active groups: %d   Waiting for SL: %d", ActiveGroupCount(), WaitingCount());
   if(info == g_panelInfo)
      return;
   g_panelInfo = info;
   ObjectSetString(0, TSP + "info", OBJPROP_TEXT, info);
   ChartRedraw();
  }

string PanelText(const string name)
  {
   return ObjectGetString(0, TSP + name, OBJPROP_TEXT);
  }

// Returns "" when the order is valid, otherwise a short reason for the status line.
string ValidatePanelOrder(const int dir, const double lot, const double sl, const double &tps[])
  {
   if(lot <= 0)
      return "Enter a lot size";
   if(sl <= 0)
      return "Enter an SL price";
   double price = dir > 0 ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(price <= 0)
      return "No price for " + _Symbol;
   if(dir * (price - sl) <= 0)
      return "SL is on the wrong side of price";
   if(ArraySize(tps) > TS_MAX_LEGS)
      return "Max " + IntegerToString(TS_MAX_LEGS) + " TPs";
   for(int i = 0; i < ArraySize(tps); i++)
      if(dir * (tps[i] - price) <= 0)
         return "TP" + IntegerToString(i + 1) + " is on the wrong side of price";
   return "";
  }

void PanelTrade(const int dir)
  {
   double lot = StringToDouble(PanelText("lot"));
   double sl = StringToDouble(PanelText("sl"));
   double tps[];
   ParseDoubles(PanelText("tps"), tps);
   if(sl <= 0 && InpSlMode != SL_WAIT)
     {
      double price = dir > 0 ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(price > 0)
         sl = AutoStopLoss(_Symbol, dir, price);
     }
   string err = ValidatePanelOrder(dir, lot, sl, tps);
   if(err != "")
     {
      PanelStatus(err, clrOrange);
      return;
     }
   string side = dir > 0 ? "BUY" : "SELL";
   if(InpPanelConfirm)
     {
      string legs = ArraySize(tps) >= 2 ? IntegerToString(ArraySize(tps)) : IntegerToString(InpLegs);
      string msg = StringFormat("%s %s: %s legs x %.2f lot\nSL %s\nTPs %s", side, _Symbol, legs, lot,
                                Px(_Symbol, sl), ArraySize(tps) > 0 ? PanelText("tps") : "auto");
      if(MessageBox(msg, "Trade Splitter - confirm", MB_OKCANCEL | MB_ICONQUESTION) != IDOK)
        {
         PanelStatus("Cancelled", clrSilver);
         return;
        }
     }
   if(OpenPanelGroup(_Symbol, dir, lot, sl, tps))
      PanelStatus(side + " group opened", clrLime);
   else
      PanelStatus("Order failed - see Experts tab", clrRed);
  }

void PanelOnClick(const string name)
  {
   if(name == TSP + "buy")
      PanelTrade(1);
   else
      if(name == TSP + "sell")
         PanelTrade(-1);
   else
      return;
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
   ChartRedraw();
  }

#endif
