// Patch 723: publish this server's exact-map ratings, not the client's catalogue.
// Each info value stays below QW's 64-byte large/blob boundary. Initial large
// serverinfo blobs are not delivered by all supported client/server pairs.
// P1371: zones TRUE (SV_ZoneLoad, after this map's file is read) lets the zone file's
// momentumTier/ksfTier replace the main track's row; MOM's source then reads "zone".
float sv_mapedit_next;
string sv_mapedit_rev;
filestream(searchhandle handle, float num) mapedit_search_open = #0:search_fopen;

// One exact-map pointer written atomically by mapupd. The stock tiers and zone
// ratings remain the baseline for every field the mapper did not edit.
float() SV_MapEditOpen =
{
	local float i, h, file;
	local string name, path;
	name = strtolower(mapname);
	if (strlen(name) < 1 || strlen(name) > 64) return -1;
	for (i = 0; i < strlen(name); ++i)
		if (strstrofs("abcdefghijklmnopqrstuvwxyz0123456789_-", substring(name, i, 1), 0) < 0)
			return -1;
	// A normal fopen lookup can miss a newly created file in an already indexed lobby.
	path = strcat("maps/mapupd/", name, ".txt");
	h = search_begin(path, FALSE, TRUE);
	if (h < 0) return -1;
	file = -1;
	if (search_getsize(h) && search_getfilename(h, 0) == path)
		file = mapedit_search_open(h, 0);
	search_end(h);
	return file;
};

string(float fh) SV_MapEditHead =
{
	local float i;
	local string rev;
	if (tokenize(fgets(fh)) != 4 || argv(0) != "mapedit" || argv(1) != strtolower(mapname)) return "";
	rev = argv(2);
	if (strlen(rev) != 32) return "";
	for (i = 0; i < 32; ++i)
		if (strstrofs("0123456789abcdef", substring(rev, i, 1), 0) < 0) return "";
	return rev;
};

float(string value, float letter) SV_MapEditValue =
{
	if (value == "-") return TRUE;
	if (letter) return strlen(value) == 1 && strstrofs("0YXSABCDFG?", value, 0) >= 0;
	return stof(value) >= 0 && stof(value) <= 10 && floor(stof(value)) == stof(value) && ftos(stof(value)) == value;
};

void() SV_MapEditApply =
{
	local float fh, i, track;
	local string rev, mom, css, unit, strafe, key, line, src;
	if (sv_mapedit_rev != "") strunzone(sv_mapedit_rev);
	sv_mapedit_rev = "";
	if (!cvar("lobby_enable")) return;
	fh = SV_MapEditOpen();
	if (fh < 0) return;
	rev = SV_MapEditHead(fh);
	if (rev != "")
	{
		sv_mapedit_rev = strzone(rev);
		for (i = 0; i < 100 && (line = fgets(fh)) != ""; ++i)
		{
			if (tokenizebyseparator(line, ",") != 5) continue;
			track = stof(argv(0));
			if (track < 0 || track > 99 || track != floor(track) || argv(0) != ftos(track)) continue;
			mom = argv(1); css = argv(2); unit = argv(3); strafe = argv(4);
			if (!SV_MapEditValue(mom, FALSE) || !SV_MapEditValue(css, FALSE) || !SV_MapEditValue(unit, TRUE)
			    || !SV_MapEditValue(strafe, TRUE) || (track ? css != "-" : unit != "-" || strafe != "-")) continue;
			key = sprintf("maprating_%g_0", track);
			line = infokey(world, key);
			src = mom != "-" ? "over" : "-";
			if (tokenizebyseparator(line, ",") == 7)
			{
				if (mom == "-") { mom = argv(2); src = argv(3); }
				if (css == "-") css = argv(4);
				if (unit == "-") unit = argv(5);
				if (strafe == "-") strafe = argv(6);
			}
			forceinfokey(world, key, sprintf("%g,0,%s,%s,%s,%s,%s", track, mom, src, css, unit, strafe));
		}
	}
	fclose(fh);
};

void(float zones) SV_MapTierInit =
{
	local float fh, n, i, start, stop, track, leg;
	local string line, value, prefix, row, row00, mom, src, ksf;

	for (i = 0; i <= 99; i = i + 1)
	{
		forceinfokey(world, sprintf("maprating_0_%g", i), "");
		if (i > 0) forceinfokey(world, sprintf("maprating_%g_0", i), "");
	}
	prefix = strzone(strcat("v1;", mapname, ";"));
	value = row00 = "";
	fh = fopen("maps/tiers.txt", FILE_READ);
	if (fh >= 0)
	{
		while ((line = fgets(fh)))
		{
			n = tokenize(line);
			if (n != 3) continue;
			if (strcmp(argv(0), "tiers")) continue;
			if (strcmp(argv(1), mapname)) continue;
			if (strlen(argv(2)) > 2047) continue;
			if (strstrofs(argv(2), prefix, 0) != 0) continue;
			value = strzone(argv(2));
			break;
		}
		fclose(fh);
	}
	if (value != "")
	{
		start = strlen(prefix);
		while ((stop = strstrofs(value, ";", start)) >= 0)
		{
			row = substring(value, start, stop - start);
			n = tokenizebyseparator(row, ",");
			track = stof(argv(0));
			leg = stof(argv(1));
			if (n == 7 && strlen(row) < 64)
			if (track >= 0 && track <= 99 && leg >= 0 && leg <= 99)
			if (track == floor(track) && leg == floor(leg))
			if (track == 0 || leg == 0)
			{
				forceinfokey(world, sprintf("maprating_%g_%g", track, leg), row);
				if (track == 0 && leg == 0)
				{
					if (row00 != "") strunzone(row00);
					row00 = strzone(row);
				}
			}
			start = stop + 1;
		}
		strunzone(value);
	}
	if (zones && zone_mapname == mapname && (zone_tier_mom > 0 || zone_tier_ksf > 0))
	{
		mom = src = ksf = "-"; line = "-,-";
		if (row00 != "" && tokenizebyseparator(row00, ",") == 7)
		{
			mom = argv(2); src = argv(3); ksf = argv(4);
			line = strcat(argv(5), ",", argv(6));
		}
		row = strcat("0,0,", zone_tier_mom > 0 ? ftos(zone_tier_mom) : mom, ",",
		             zone_tier_mom > 0 ? "zone" : src, ",",
		             zone_tier_ksf > 0 ? ftos(zone_tier_ksf) : ksf, ",", line);
		forceinfokey(world, "maprating_0_0", row);
	}
	if (row00 != "") strunzone(row00);
	SV_MapEditApply();
	// Marker last: missing/unknown data is explicit, never an old-map fallback.
	forceinfokey(world, "mapratings", strcat("v1:", mapname));
	strunzone(prefix);
};

void() SV_MapTierFrame =
{
	local float fh, changed, now;
	local string rev;
	if (!zone_loaded || !cvar("lobby_enable")) return;
	now = gettime(1);
	if (now < sv_mapedit_next && sv_mapedit_next - now <= 10) return;
	sv_mapedit_next = now + 10;
	rev = "";
	fh = SV_MapEditOpen();
	if (fh >= 0)
	{
		rev = SV_MapEditHead(fh);
		changed = strcmp(rev, sv_mapedit_rev) != 0;
		fclose(fh);
	}
	else changed = sv_mapedit_rev != "";
	if (changed) SV_MapTierInit(TRUE);
};
