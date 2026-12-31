// Does a player carry the labels a gate asks for?
// Both sides are lists of "name:value" entries, each closed by a newline.
// The wished names and values may hold * (any characters, also none) and
// ? (exactly one character). Big and small letters count as the same.
// For each wish we first look for the label with the very same name and test
// its value. Only if there is none do we try the wished name as a pattern;
// the value then counts as empty.
// We work with places inside the two lists and never cut out a string.

// Does the text from t up to tend fit the pattern from p up to pend?
// After a mismatch only the last * takes one character more. Earlier ones
// never need another try, so the time stays within pattern times text.
float(string pat, float p, float pend, string txt, float t, float tend) Label_Fits =
{
	local float c, d, star, again;

	star = -1;	// place in the pattern after the last *, -1 = none yet
	again = 0;	// place in the text where that * stops for now
	while (t < tend)
	{
		c = -1;	// pattern used up: equal to no character
		if (p < pend)
			c = str2chr(pat, p);

		if (c == 42)	// *
		{
			p = p + 1;
			if (p == pend)
				return TRUE;	// a * at the end takes all the rest
			star = p;
			again = t;
			continue;
		}

		// make A to Z small
		d = str2chr(txt, t);
		if (c >= 65 && c <= 90)
			c = c + 32;
		if (d >= 65 && d <= 90)
			d = d + 32;

		if (c == 63 || c == d)	// ? or the same character
		{
			p = p + 1;
			t = t + 1;
			continue;
		}

		if (star < 0)
			return FALSE;
		again = again + 1;
		t = again;
		p = star;
	}

	// the text is used up, so only * may be left in the pattern
	while (p < pend)
	{
		if (str2chr(pat, p) != 42)
			return FALSE;
		p = p + 1;
	}
	return TRUE;
};

// Is one wish fulfilled? Its name goes from w up to wcolon, its value from
// behind the colon up to wend, where the newline is.
float(string wanted, float w, float wcolon, float wend, string has) Label_Wish =
{
	local float h, hlen, hcolon, v, p, q;

	hlen = strlen(has);

	// The label with the very same name. The colon is compared too, so a
	// longer name that only begins the same is not taken for it.
	for (h = 0; h < hlen; h = strstrofs(has, "\n", h) + 1)
	{
		if (strncasecmp(wanted, has, wcolon - w + 1, w, h) == 0)
		{
			v = h + wcolon - w + 1;
			// the same value, newline included, needs no pattern test
			if (strncasecmp(wanted, has, wend - wcolon, wcolon + 1, v) == 0)
				return TRUE;
			return Label_Fits(wanted, wcolon + 1, wend, has, v, strstrofs(has, "\n", v));
		}
	}

	// a plain name can fit no other label
	p = strstrofs(wanted, "*", w);
	q = strstrofs(wanted, "?", w);
	if ((p < 0 || p > wcolon) && (q < 0 || q > wcolon))
		return FALSE;

	// the value counts as empty now
	if (!Label_Fits(wanted, wcolon + 1, wend, "", 0, 0))
		return FALSE;

	// any label will do whose name fits the pattern
	h = 0;
	while (h < hlen)
	{
		hcolon = strstrofs(has, ":", h);
		if (Label_Fits(wanted, w, wcolon, has, h, hcolon))
			return TRUE;
		h = strstrofs(has, "\n", hcolon) + 1;
	}
	return FALSE;
};

// TRUE when the labels in has fulfil every wish in wanted, or, with any set,
// at least one of them. Nothing wanted gives FALSE.
float(string wanted, string has, float any) Label_Pass =
{
	local float w, wlen, wcolon, wend, ok;

	wlen = strlen(wanted);
	if (wlen == 0)
		return FALSE;

	w = 0;
	while (w < wlen)
	{
		wcolon = strstrofs(wanted, ":", w);
		wend = strstrofs(wanted, "\n", wcolon);
		ok = Label_Wish(wanted, w, wcolon, wend, has);

		// stop as soon as the answer is certain
		if (any)
		{
			if (ok)
				return TRUE;
		}
		else
		{
			if (!ok)
				return FALSE;
		}
		w = wend + 1;
	}

	// here either no wish was fulfilled (any) or all of them were
	if (any)
		return FALSE;
	return TRUE;
};
