// P2592: forward declarations for the Source entity, lobby and player hooks.
float trick_n, trick_live;
.int trick_bits;                 // on the trigger only
.int trick_now, trick_prev;      // on the player only
.float trick_goal, trick_next, trick_warps, trick_retry;
void(entity t) Trick_Bind;
void() Trick_Ready;
void(entity p, entity t) Trick_Touch;
void(entity p) Trick_Help;
void(entity p) Trick_Command;
