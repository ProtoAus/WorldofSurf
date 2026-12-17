// P2414. Keep original row indices for replay, profile and line actions.
float sb_friend_n, sb_friend_epoch;
float *sb_friend_rows;
vector sb_friend_window;
float sb_gap_rank, sb_gap_ms, sb_gap_epoch; // 0 = leader, -1 = PB, >0 = selected rank
float sb_rank_pad, sb_rank_number, sb_board_first, sb_board_count;

void() Scores_FriendRows =
{
	local float i, at, rel;
	local string marks, who;
	local vector window;

	window = [ob_epoch, ob_offset, ob_n];
	if (sb_friend_rows && sb_friend_window == window && sb_friend_epoch == cvar("ui_friends_epoch")) return;
	if (!sb_friend_rows) sb_friend_rows = memalloc(sizeof(float) * OB_MAXROW);
	sb_friend_window = window;
	sb_friend_epoch = cvar("ui_friends_epoch");
	sb_friend_n = 0;
	// Mutual friends only. No names, pending adds or blocked accounts.
	marks = " ";
	for (i = 0; i < fr_n; i = i + 1)
	{
		at = i * FR_FIELDS;
		rel = stof(bufstr_get(fr_buf, at + 1));
		if (rel == 3)
		{
			who = bufstr_get(fr_buf, at);
			if (Friends_MarkSafe(who)) marks = strcat(marks, who, " ");
		}
	}
	if (marks == " ") return;
	for (i = 0; i < ob_n; i = i + 1)
	{
		who = bufstr_get(ob_bmark, i);
		if (who != "" && strstrofs(marks, strcat(" ", who, " "), 0) >= 0)
		{
			sb_friend_rows[sb_friend_n] = i;
			sb_friend_n = sb_friend_n + 1;
		}
	}
};

float() Scores_BoardPB =
{
	if (ob_pb_rank < 1 || strcmp(ob_have_viewer, Scores_Viewer())) return 0;
	return ob_pb_ms;
};

void(float row) Scores_GapToRow =
{
	sb_gap_rank = ob_rank[row] == 1 ? 0 : ob_rank[row];
	sb_gap_ms = ob_ms[row];
};

string() Scores_GapLabel =
{
	if (ob_epoch != sb_gap_epoch) return "To #1";
	if (sb_gap_rank < 0) return "To PB";
	return sprintf("To #%.0f", max(1, sb_gap_rank));
};

string(float ms, float ref) Scores_SignedGap =
{
	local string text;
	if (ref <= 0 || ms <= 0) return "--";
	if (ms == ref) return "0.000";
	if (ms > ref) return Scores_Delta(Time_MsString((int)ms - (int)ref));
	text = Scores_Delta(Time_MsString((int)ref - (int)ms));
	return strcat("-", substring(text, 1, -1));
};

string(float idx) Scores_OnlineGap =
{
	if (sb_gap_rank == 0 || ob_epoch != sb_gap_epoch)
	{
		if (ob_rank[idx] == 1 && ob_ms[idx] > 0) return "best";
		return Scores_SignedGap(ob_ms[idx], ob_leader_ms);
	}
	return Scores_SignedGap(ob_ms[idx], sb_gap_ms);
};

string() Scores_BoardSummary =
{
	local string s;
	local float pb;
	s = (ob_leader_ms > 0) ? strcat("#1  ", Time_MsString((int)ob_leader_ms)) : "#1  --";
	pb = Scores_BoardPB();
	if (ob_total > 0) s = sprintf("%s  /  %.0f times", s, ob_total);
	if (pb <= 0) return strcat(s, "     PB  --");
	s = sprintf("%s     PB #%.0f  %s    %s to #1", s, ob_pb_rank,
	            Time_MsString((int)pb), Scores_SignedGap(pb, ob_leader_ms));
	if (ob_pb_rank > 1 && ob_ahead_ms > 0 && ob_ahead_ms <= pb)
		s = sprintf("%s     Save %s to pass #%.0f", s,
		            Time_MsString((int)pb - (int)ob_ahead_ms + 1i), ob_pb_rank - 1);
	return s;
};

string() Scores_EmptyBoard =
{
	if (ob_state == OBS_FAIL) return "Leaderboard unavailable - refresh to retry";
	if (ob_have_name != "") return "No matches on this board - clear the name filter";
	if (ob_offset > 0) return "No times at this rank - try Top";
	return sprintf("No %s times on this leg yet - try another source", Scores_ImpWord());
};

void() Scores_AroundMe =
{
	if (!rec_sb_open || !Scores_IsOnline() || rec_sb_leg < 0 || rec_sb_leg >= rec_sb_legn) return;
	sb_friends = sb_rank_pad = FALSE;
	Online_JumpToMe(rec_sb_legtrack[rec_sb_leg], rec_sb_legnum[rec_sb_leg], Scores_TierOf(), Scores_StyleOf());
};

// Offsets count matches, not rank numbers. Exact rank entry is only offered
// on an unfiltered board. Around me retains the existing name filter.
void(float offset) Scores_BoardGo =
{
	local float total;
	if (!rec_sb_open || !Scores_IsOnline() || rec_sb_leg < 0 || rec_sb_leg >= rec_sb_legn) return;
	if (!Online_Shows(rec_sb_legtrack[rec_sb_leg], rec_sb_legnum[rec_sb_leg], Scores_TierOf(), Scores_StyleOf())) return;
	total = Scores_ImpTotal();
	if (ob_have_name == "" && ob_total > 0) total = ob_total;
	if (offset >= 200000 || (offset > 0 && total > 0 && offset >= total))
	{
		strunzone(ob_jumpnote); ob_jumpnote = strzone("That position is beyond the end of this list.");
		return;
	}
	sb_rank_pad = sb_friends = FALSE;
	rec_sb_seek = FALSE;
	if (Online_FetchAt(rec_sb_legtrack[rec_sb_leg], rec_sb_legnum[rec_sb_leg],
	                   Scores_TierOf(), Scores_StyleOf(), "", max(0, floor(offset))))
	{
		rec_sb_oscroll_y = 0;
		Scores_NativeReset(TRUE);
	}
};

// A mouse-only number pad never needs a keyboard claim (even when pinned).
float sb_nav_x, sb_nav_y, sb_nav_h, sb_nav_right;
float(string id, string label, float selected, float live, float choice = FALSE) Scores_NavChip =
{
	local float w, hit;
	w = UK_ChipW(label, rec_sb_szhead, rec_sb_cw);
	if (sb_nav_x + w > sb_nav_right) return FALSE;
	if (choice)
		hit = UK_Seg(id, [sb_nav_x, sb_nav_y], [w, sb_nav_h], label, rec_sb_szhead, selected, (live && rec_sb_open));
	else
		hit = UK_ChipEx(id, [sb_nav_x, sb_nav_y], [w, sb_nav_h], label, rec_sb_szhead,
		                selected, UK_PLAIN, (live && rec_sb_open), -1);
	sb_nav_x = sb_nav_x + w + ceil(rec_sb_cw * 0.4);
	return hit;
};

void(vector p, float w) Scores_BoardBar =
{
	local float i, pb, first, n, idx, around;
	local string s;
	Font_Set(ui_font_ui);
	if (sb_gap_epoch != ob_epoch)
	{
		sb_gap_epoch = ob_epoch;
		sb_gap_rank = 0;
		sb_rank_pad = FALSE;
		sb_board_first = sb_board_count = 0;
	}
	pb = Scores_BoardPB();
	if (sb_gap_rank < 0 && pb <= 0) sb_gap_rank = 0;
	if (sb_friends && !fr_ready) sb_friends = FALSE;
	s = Scores_BoardSummary();
	Scores_Text(p, rec_sb_szhead, Chat_Fit(s, w, Font_Px(rec_sb_szhead)), SBC_TEXT, 1);
	sb_nav_x = p_x;
	sb_nav_right = p_x + w;
	sb_nav_y = p_y + rec_sb_szhead + 2;
	sb_nav_h = rec_sb_rowh - 2;
	if (sb_rank_pad && rec_sb_open && ob_have_name == "")
	{
		if (Scores_NavChip("sb_cancelrank", "Cancel", FALSE, TRUE)) sb_rank_pad = FALSE;
		for (i = 0; i <= 9; i = i + 1)
			if (Scores_NavChip(strcat("sb_num", ftos(i)), ftos(i), FALSE, sb_rank_number < 100000))
				sb_rank_number = sb_rank_number * 10 + i;
		if (Scores_NavChip("sb_delrank", "Del", FALSE, TRUE)) sb_rank_number = floor(sb_rank_number / 10);
		if (Scores_NavChip("sb_gorank", sprintf("Go #%.0f", sb_rank_number), TRUE, sb_rank_number > 0))
			Scores_BoardGo(sb_rank_number - 1);
		// The native model has no action on a gap cell. Offer the same
		// comparison here for an original rank in the current window.
		idx = sb_rank_number - 1 - ob_offset;
		if (Scores_NavChip("sb_vs", "Compare", FALSE, idx >= 0 && idx < ob_n))
		if (ob_rank[idx] == sb_rank_number)
		{
			Scores_GapToRow(idx);
			sb_rank_pad = FALSE;
		}
	}
	else
	{
		// Both renderers report the range they drew. Prepending earlier rows moves
		// the indices, not the viewport. Only mark Around me on a successful jump.
		first = max(0, sb_board_first + ob_shift);
		around = (!sb_friends && ob_have_near && ob_mine >= first && ob_mine < first + sb_board_count);
		first += ob_offset;
		if (Scores_NavChip("sb_top", ob_have_name == "" ? "Top" : "First", !sb_friends && !first && !around, TRUE, TRUE)) Scores_BoardGo(0);
		if (Scores_NavChip("sb_jumpme", "Around me", around, TRUE, TRUE)) Scores_AroundMe();
		if (Scores_NavChip("sb_friends", "Friends (loaded)", sb_friends, fr_ready, TRUE))
		{
			sb_friends = !sb_friends;
			rec_sb_oscroll_y = 0;
			Scores_NativeReset(TRUE);
		}
		n = Scores_ImpTotal();
		if (sb_friends)
		{
			if (Scores_NavChip("sb_prev", "Earlier", FALSE, ob_offset > 0 && !ob_more_req && ob_state == OBS_OK)) Online_FetchEarlier();
			if (Scores_NavChip("sb_next", "More", FALSE, ob_more && !ob_more_req && ob_state == OBS_OK)) Online_FetchMore();
		}
		else
		{
			if (Scores_NavChip("sb_prev", "-40", FALSE, first > 0)) Scores_BoardGo(first - OB_PAGE);
			if (Scores_NavChip("sb_next", "+40", FALSE, first + OB_PAGE < n)) Scores_BoardGo(first + OB_PAGE);
		}
		if (ob_have_name != "")
		{
			if (Scores_NavChip("sb_clearname", "Clear name", TRUE, TRUE))
			{
				Profile_Type("");
				Profile_Unfocus();
			}
		}
		else if (Scores_NavChip("sb_rank", "Rank...", FALSE, TRUE))
		{
			sb_rank_pad = TRUE;
			sb_rank_number = 0;
		}
		if (Scores_NavChip("sb_gap1", "To #1", sb_gap_rank == 0, TRUE, TRUE)) sb_gap_rank = 0;
		if (Scores_NavChip("sb_gappb", "To PB", sb_gap_rank < 0, pb > 0, TRUE)) sb_gap_rank = -1;
		if (sb_gap_rank > 0) Scores_NavChip("sb_gaprow", Scores_GapLabel(), TRUE, FALSE, TRUE);
	}
	if (sb_gap_rank <= 0) sb_gap_ms = (sb_gap_rank < 0) ? pb : ob_leader_ms;
	if (sb_friends) Scores_FriendRows();
};
