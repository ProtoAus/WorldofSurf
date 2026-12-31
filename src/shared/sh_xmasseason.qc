// P3039: the one Christmas date rule, for ClientQC and the menu (r_christmas 2 = auto).
// 1 Dec to 8 Jan by the player's own date. Lex ended the first one early, on 29 Dec 2026,
// so auto stays off until December 2027. r_christmas 1 (on) and 0 (off) do not ask.
float() Xmas_InSeason =
{
	local string d;
	local float m, day;
	d = "";
	if (cvar_type("r_christmas_date")) d = cvar_string("r_christmas_date");    // "MMDD" pretends that date (tests)
	if (strlen(d) != 4)
	{
		if (stof(strftime(TRUE, "%Y%m")) < 202712) return FALSE;    // year and month only: a float holds no 8 digits
		d = strftime(TRUE, "%m%d");
	}
	m = stof(substring(d, 0, 2));
	day = stof(substring(d, 2, 2));
	return (m == 12) || (m == 1 && day <= 8);
};
