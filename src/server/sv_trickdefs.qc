// P2600. Catalogue indices are map-local, stable IDs are for UI and scores.
float trick_n, trick_live;
.float trick_gate;              // trigger_multiple: 1-based brush index
.float trick_goal, trick_next, trick_warps, trick_retry;
.float trick_start, trick_exit, trick_launch, trick_phase;
.float trick_pageat, trick_favat, trick_queryat, trick_serial;
.float trick_nhit, trick_started, trick_lasttick;
.float trick_ramp, trick_rampat;    // last required ramp and its latest contact tick (or seconds)
.float trick_markring, trick_tabat, trick_stepsfor, trick_pubat, trick_routesent;   // P2618
.float trick_listseq, trick_listn;      // P2801: the browser's search this player's tr_found holds
.float trick_leftid;                    // P2802: the route the last start exit was on, 0 for none
.vector trick_leftat, trick_leftang;
void(entity t) Trick_Bind;
void() Trick_Ready;
void(entity p, entity t) Trick_Touch;
void(entity p) Trick_Help;
void(entity p) Trick_Command;
void(entity p) TrStats_Forget;
void(entity p) TrLine_Free;
void(entity p) TrLine_Pump;
void(entity p) Trick_Reset;
void(entity p) Trick_SaveMark;    // P2618: sv_saveloc.qc, a save on the start brush
void(entity p) Trick_MarkForget;
