//+------------------------------------------------------------------+
//| SplitterTypes.mqh - shared enums and the leg-group record         |
//+------------------------------------------------------------------+
#ifndef SPLITTER_TYPES_MQH
#define SPLITTER_TYPES_MQH

#define TS_MAX_LEGS 10

enum ENUM_TP_MODE
  {
   TP_AUTO           = 0, // Auto: your TP sets the spacing, else the pips list
   TP_RR             = 1, // R multiples of the SL distance
   TP_FROM_MANUAL_TP = 2, // Equal steps of your own TP distance
   TP_PIPS           = 3, // Fixed pips
   TP_ATR            = 4  // ATR multiples
  };

enum ENUM_TRADE_SOURCE
  {
   SRC_MANUAL = 0, // Manual trades only
   SRC_EA     = 1, // Other EAs' trades only
   SRC_BOTH   = 2  // Manual + other EAs
  };

enum ENUM_SL_MODE
  {
   SL_WAIT  = 0, // Off - wait for me to set it
   SL_PIPS  = 1, // Fixed pips
   SL_ATR   = 2, // ATR multiple
   SL_SWING = 3  // Beyond recent swing high/low
  };

enum ENUM_TRAIL_START
  {
   TRAIL_OFF        = -1, // Off
   TRAIL_FROM_ENTRY = 0,  // From entry
   TRAIL_AFTER_TP1  = 1,  // After TP1 hits
   TRAIL_AFTER_TP2  = 2,  // After TP2 hits
   TRAIL_AFTER_TP3  = 3   // After TP3 hits
  };

enum ENUM_LEG_EXIT
  {
   LEG_EXIT_UNKNOWN,
   LEG_EXIT_TP,
   LEG_EXIT_OTHER
  };

// One signal = one group of legs. Leg 1 is the original trade; its ticket is the group id.
struct LegGroup
  {
   ulong             id;
   string            symbol;
   int               dir;        // +1 buy, -1 sell
   int               n;          // number of legs
   int               stage;      // highest leg number closed at its TP (0 = none yet)
   double            entry;      // leg 1 open price
   double            risk;       // initial |entry - SL| in price
   double            beOffset;   // price offset above/below entry used for breakeven
   ulong             tickets[TS_MAX_LEGS];
   double            tps[TS_MAX_LEGS];
   bool              closed[TS_MAX_LEGS];
   int               missing[TS_MAX_LEGS];
   ulong             retryAtMs;
  };

#endif
