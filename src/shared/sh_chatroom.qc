// Public room history stores the sender's location as "[map S1] " in the body.
// Return the byte length of that prefix (including the space), or 0 for plain text.
float(string text) ChatRoom_TagLen =
{
	local float close, end, i, c, mapstyle;
	local string course;

	if (substring(text, 0, 1) != "[") return 0;
	close = strstrofs(text, "] ", 1);
	if (close < 2 || close > 76) return 0;       // 64-byte map plus " Spectating" and brackets
	if (substring(text, 1, 1) == "#")           // older room history had [#N] lobby tags
	{
		if (close < 3 || close > 5 || str2chr(text, 2) == '0') return 0;
		for (i = 2; i < close; i = i + 1)
		{
			c = str2chr(text, i);
			if (c < '0' || c > '9') return 0;
		}
		return close + 2;
	}

	end = strstrofs(text, " ", 1);
	if (end > close) end = close;              // the separator after the bracket, not a course
	if (end < 2 || end > 65) return 0;
	mapstyle = FALSE;
	for (i = 1; i < end; i = i + 1)
	{
		c = str2chr(text, i);
		if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')) continue;
		if (i == 1 || (c != '_' && c != '-' && c != '.' && c != '+')) return 0;
		if (c == '_' && i < end - 1) mapstyle = TRUE;
	}
	// Bare tags follow the public map roster's naming convention, not e.g. "[afk]" from the menu.
	if (end == close) return (mapstyle || substring(text, 0, 8) == "[lobby] ") ? close + 2 : 0;

	course = substring(text, end + 1, close - end - 1);
	if (course == "Spectating") return close + 2;
	if (strlen(course) < 2 || strlen(course) > 4) return 0;
	if (substring(course, 0, 1) != "S" && substring(course, 0, 1) != "B") return 0;
	if (str2chr(course, 1) == '0') return 0;
	for (i = 1; i < strlen(course); i = i + 1)
	{
		c = str2chr(course, i);
		if (c < '0' || c > '9') return 0;
	}
	return close + 2;
};
