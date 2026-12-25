/*
  sh_pad.qc -- P2689: what the menu and the game share about controllers: which kind the last button came
  from, and what its buttons are called.  A button is an ordinary key here, named GP_* by the engine
  (keys.c); names follow places, so GP_A is the lowest of the four whatever its label.
*/
float(float devid) gp_getlayout = #0:gp_getlayout;
void(float devid, float low, float high, float ms) gp_rumble = #0:gp_rumble;   // heavy and light motor, 0..65535
string(string s, float n, string sep) Gfx_Field;       // sh_gfx.qc

#define PAD_PLAYSTATION 3       // enum controllertype_e (input.h)
#define PAD_NINTENDO    4
#define PAD_LT_DOWN     1       // IE_JOYAXIS's axis: the left stick
#define PAD_RT_RIGHT    3       // the right one
#define PAD_RT_DOWN     4

float pad_layout;               // the last controller's kind, 0 before its first button
float pad_last;                 // the last press was a controller's, not a key's
float pad_dev;                  // the last controller

void() Pad_Register =
{
	registercvar("pad_rumble", "0.6", 32);          // P2692: archive; 0 is off
	registercvar("pad_airback", "1", 32);           // P2715: the share of a pull back that counts in the air
};

float(string k) Pad_Name = { return !strncmp(k, "GP_", 3); };
float(float scan) Pad_Key = { return Pad_Name(keynumtostring(scan)); };

// A stick pushed one way is a key too, for menus. It moves you or turns the view, so it is no bind.
float(string k) Pad_Stick = { return !strncmp(k, "GP_LTHUMB_", 10) || !strncmp(k, "GP_RTHUMB_", 10); };

void(float evtype, float scan, float devid) Pad_Track =
{
	if (evtype != IE_KEYDOWN) return;
	pad_last = Pad_Key(scan);
	if (!pad_last) return;
	pad_layout = 1;
	pad_dev = devid;
	if (checkbuiltin(gp_getlayout)) pad_layout = max(1, gp_getlayout(devid));
};

// "xbox|playstation|nintendo", the one the player holds
string(string names) Pad_Pick =
{
	local float i;
	i = (pad_layout == PAD_PLAYSTATION) ? 1 : ((pad_layout == PAD_NINTENDO) ? 2 : 0);
	return Gfx_Field(names, i, "|");
};

string(string k) Pad_Label =
{
	k = substring(k, 3, -1);
	if (k == "A")          return Pad_Pick("A|Cross|B");
	if (k == "B")          return Pad_Pick("B|Circle|A");
	if (k == "X")          return Pad_Pick("X|Square|Y");
	if (k == "Y")          return Pad_Pick("Y|Triangle|X");
	if (k == "LSHOULDER")  return Pad_Pick("LB|L1|L");
	if (k == "RSHOULDER")  return Pad_Pick("RB|R1|R");
	if (k == "LTRIGGER")   return Pad_Pick("LT|L2|ZL");
	if (k == "RTRIGGER")   return Pad_Pick("RT|R2|ZR");
	if (k == "LTHUMB")     return "L stick";
	if (k == "RTHUMB")     return "R stick";
	if (k == "VIEW")       return Pad_Pick("View|Create|Minus");
	if (k == "MENU")       return Pad_Pick("Menu|Options|Plus");
	if (k == "DPAD_UP")    return "D-pad up";
	if (k == "DPAD_DOWN")  return "D-pad down";
	if (k == "DPAD_LEFT")  return "D-pad left";
	if (k == "DPAD_RIGHT") return "D-pad right";
	if (k == "GUIDE")      return "Guide";
	if (k == "SHARE")      return "Share";
	if (k == "TOUCHPAD")   return "Touchpad";
	if (k == "PADDLE1")    return "R4";
	if (k == "PADDLE2")    return "L4";
	if (k == "PADDLE3")    return "R5";
	if (k == "PADDLE4")    return "L5";
	return k;
};
