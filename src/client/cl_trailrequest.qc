/* Serialize native saves and following state changes across a round trip.
   Capture viewer pictures at request time. Separate terminal save stats also
   survive a raw load replacing the ordinary latest-event stat. */
#define TR_REQUESTS 8
string tr_req_cmd[TR_REQUESTS];
float tr_req_raw[TR_REQUESTS], tr_req_tick[TR_REQUESTS], tr_req_end[TR_REQUESTS];
float tr_req_rn[TR_REQUESTS];   // P1756: tr_rep_n of each
float tr_req_save[TR_REQUESTS];
float tr_req_head, tr_req_n, tr_req_at, tr_req_dispatch;
float tr_req_opsave;            // P1547: tr_req_wait is a WOP_SAVE's (-1 until its command carries it)
float wop_opsave;               // P1547: WarpOp_Save took the save being dispatched
/* P3080: a save pressed while an earlier one on a command is unanswered used to wait here for that answer, so at
   300 ms it was made a round trip late, wherever the body was by then, and a load pressed after it waited too.
   Both ride commands, in order, so the new one goes at once; the older ones wait here for their own tickets
   (oldest first), each with the line it was pressed on. Never any without tr_req_wait, the newest. */
#define TR_OPSAVES 8
float tr_op_want;                       // the list's count once every one of them has landed
float tr_op_n, tr_op_tag[TR_OPSAVES], tr_op_raw[TR_OPSAVES], tr_op_rn[TR_OPSAVES], tr_op_tick[TR_OPSAVES], tr_op_end[TR_OPSAVES];
float() WarpOp_SaveReady;               // cl_warpop.qc
float() WarpOp_Token;
float() WarpOp_Cnt;
float() WarpOp_SavesOut;
float() Rewind_Waiting;
void() Trail_RequestSend;
float() WarpOp_AnyPending;              // cl_warpop.qc

// P3080: the oldest n of them are answered, or never will be.
void(float n) Trail_OpSaveDrop =
{
	local float i;
	for (i = 0; i < tr_op_n; i = i + 1)
	{
		if (i < n)
		{
			if (tr_op_raw[i] >= 1)
				buf_del(tr_op_raw[i]);
			continue;
		}
		tr_op_tag[i - n] = tr_op_tag[i];
		tr_op_raw[i - n] = tr_op_raw[i];
		tr_op_rn[i - n] = tr_op_rn[i];
		tr_op_tick[i - n] = tr_op_tick[i];
		tr_op_end[i - n] = tr_op_end[i];
	}
	tr_op_n = max(0, tr_op_n - n);
};

// P3080: the save being waited for steps back so the next one can go now. FALSE: it has to wait its turn.
float() Trail_OpSavePark =
{
	if (!tr_req_opsave || tr_op_n >= TR_OPSAVES || !WarpOp_Token() || !WarpOp_SaveReady())
		return FALSE;
	tr_op_want = (tr_op_n ? tr_op_want : WarpOp_Cnt() + WarpOp_SavesOut()) + 1;
	tr_op_tag[tr_op_n] = tr_req_wait;
	tr_op_raw[tr_op_n] = tr_rep_raw;
	tr_op_rn[tr_op_n] = tr_rep_n;
	tr_op_tick[tr_op_n] = tr_rep_tick;
	tr_op_end[tr_op_n] = tr_rep_end;
	tr_op_n = tr_op_n + 1;
	tr_rep_raw = tr_rep_n = 0;
	tr_req_wait = tr_req_opsave = 0;
	return TRUE;
};

// P3080: a load was answered: their lines are the attempt's before it, and the saves came after it (an earlier
// one's answer is taken first). Each is written from the line as it is now, as the newest one's is.
void() Trail_OpSaveRebase =
{
	local float i;
	for (i = 0; i < tr_op_n; i = i + 1)
	{
		if (tr_op_raw[i] >= 1)
			buf_del(tr_op_raw[i]);
		tr_op_raw[i] = tr_op_rn[i] = 0;
	}
};

// P3080: the ticket of a save that had none yet: the oldest such, as commands carry them in order.
float(float tag) Trail_OpSaveTag =
{
	local float i;
	for (i = 0; i < tr_op_n; i = i + 1)
		if (tr_op_tag[i] == -1)
		{
			tr_op_tag[i] = tag;
			return TRUE;
		}
	return FALSE;
};

void() Trail_RequestReset =
{
	local float i;
	Trail_OpSaveDrop(tr_op_n);
	for (i = 0; i < TR_REQUESTS; i = i + 1)
	{
		if (tr_req_raw[i] >= 1)
			buf_del(tr_req_raw[i]);
		if (tr_req_cmd[i] != "")
			strunzone(tr_req_cmd[i]);
		tr_req_raw[i] = tr_req_rn[i] = 0;
		tr_req_cmd[i] = "";
	}
	tr_req_head = tr_req_n = tr_req_wait = tr_req_dispatch = tr_req_opsave = 0;
};

float() Trail_RequestBusy = { return tr_req_wait || tr_req_n; };
// P1547: busy only with a save that rides a command: a later op is carried after it, in order.
float() Trail_RequestOpSave = { return (tr_req_wait && tr_req_opsave && !tr_req_n); };

// P1547: the WOP_SAVE rode command `seq`; its ticket is that command's (SV_WarpOpCommand).
void(float seq) Trail_OpSaveCarried =
{
	local float tag;
	tag = FS_SaveOpTag(seq);
	if (Trail_OpSaveTag(tag))
		return;                         // P3080: an older one's
	if (tr_req_opsave && tr_req_wait == -1)
		tr_req_wait = tag;
	tr_ticket = tr_saveack = tag;
	if (tr_rep_ack == -1)
		tr_rep_ack = tag;
};
float() Trail_RequestDispatching = { return tr_req_dispatch; };

float(string c) Trail_Request =
{
	local float i, raw, tick, endt, ack, go, saving, curt, rn;
	if (tr_req_dispatch)
		return FALSE;
	saving = !strcmp(c, "sl_save");
	if (!saving)
	{
		if (!Trail_RequestBusy() || substring(c, 0, 3) != "sl_")
			return FALSE;
		// A release is never delayed; a queued hold is checked again at send.
		if (!strcmp(c, "sl_holdoff") || strstrofs(c, "sl_list", 0) == 0)
			return FALSE;
	}
	if (tr_req_n >= TR_REQUESTS)
	{
		print("^3save: pending save queue is full\n");
		return TRUE;
	}
	i = (tr_req_head + tr_req_n) % TR_REQUESTS;
	tr_req_save[i] = saving;
	// A go in flight is observed before saving the held body, not re-scrubbed.
	if (saving && !Rewind_Waiting())
	{
		raw = tr_rep_raw; tick = tr_rep_tick; endt = tr_rep_end; rn = tr_rep_n;
		ack = tr_rep_ack; go = tr_rep_go;
		tr_rep_raw = tr_rep_n = 0;
		c = SaveLoc_SaveCommand();
		if (!strcmp(c, "sl_save") && tr_on && tr_nsamp > 0)
		{
			curt = tr_cur_t;
			tr_cur_t = tr_lastt;
			Trail_RewindPrefix();
			tr_cur_t = curt;
		}
		tr_req_raw[i] = tr_rep_raw;
		tr_req_rn[i] = tr_rep_n;
		tr_req_tick[i] = tr_rep_tick;
		tr_req_end[i] = tr_rep_end;
		tr_rep_raw = raw; tr_rep_tick = tick; tr_rep_end = endt; tr_rep_n = rn;
		tr_rep_ack = ack; tr_rep_go = go;
	}
	tr_req_cmd[i] = strzone(c);
	tr_req_n = tr_req_n + 1;
	// Preserve 1 then 2 ordering even within one command-buffer pass.
	if (tr_req_n == 1 && !Rewind_Waiting())
	{
		i = !tr_req_wait;
		if (!i && saving && !strcmp(c, "sl_save"))
			i = Trail_OpSavePark();     // P3080
		if (i)
			Trail_RequestSend();
	}
	return TRUE;
};

void() Trail_RequestSend =
{
	local float i, saving, skip;
	local string c;
	i = tr_req_head;
	c = tr_req_cmd[i];
	saving = tr_req_save[i];
	skip = (!strcmp(c, "sl_hold") && !rec_sl_holding);
	tr_rep_raw = tr_req_raw[i];
	tr_rep_n = tr_req_rn[i];
	tr_rep_tick = tr_req_tick[i];
	tr_rep_end = tr_req_end[i];
	tr_req_raw[i] = tr_req_rn[i] = 0;
	if (!skip)
	{
		tr_req_dispatch = TRUE;
		wop_opsave = FALSE;
		SaveLoc_Cmd(c);
		tr_req_dispatch = FALSE;
		if (!strcmp(c, "sl_hold"))
		{
			rec_sl_holdack = rec_sl_sent;
			rec_sl_holdackat = 0;
		}
	}
	strunzone(c);
	tr_req_cmd[i] = "";
	tr_req_head = (i + 1) % TR_REQUESTS;
	tr_req_n = tr_req_n - 1;
	if (saving)
	{
		tr_req_wait = tr_saveack;
		tr_req_opsave = wop_opsave;
		tr_req_at = cltime;
	}
	wop_opsave = FALSE;
};

// P1544: the load key's sl_load + sl_hold as the queue's whole tail go as one predicted command
// (SaveLoc_FifoLoad): 1 taken, 0 send them as queued, -1 wait a frame. Not with anything queued
// after them: those stringcmds would reach the server before the command carrying the load.
float() Trail_RequestFifoLoad =
{
	local float i, r;
	i = tr_req_head;
	if (tr_req_n != 2 || strcmp(tr_req_cmd[i], "sl_load"))
		return 0;
	if (strcmp(tr_req_cmd[(i + 1) % TR_REQUESTS], "sl_hold"))
		return 0;
	r = SaveLoc_FifoLoad();
	if (r <= 0)
		return r;
	strunzone(tr_req_cmd[i]);
	tr_req_cmd[i] = "";
	i = (i + 1) % TR_REQUESTS;
	strunzone(tr_req_cmd[i]);
	tr_req_cmd[i] = "";
	tr_req_head = (i + 1) % TR_REQUESTS;
	tr_req_n = 0;
	return 1;
};

// Before the latest-event load can clear/rebase the current visual history.
void() Trail_SaveAnswerFrame =
{
	local float op, i, ack, raw, rn, tick, endt, wait;
	if (!LT_StatsAreMine() || !tr_req_wait)
		return;
	// P3080: an older save's answer, with the line that save was pressed on. Any before it were answered too and
	// that answer never seen (two in one snapshot, a lost packet): their lines are not kept.
	ack = getstatf(STAT_FS_SLSAVEACK);
	for (i = 0; i < tr_op_n; i = i + 1)
		if (ack > 0 && tr_op_tag[i] == ack)
		{
			raw = tr_rep_raw; rn = tr_rep_n; tick = tr_rep_tick; endt = tr_rep_end;
			tr_rep_raw = tr_op_raw[i]; tr_rep_n = tr_op_rn[i]; tr_rep_tick = tr_op_tick[i]; tr_rep_end = tr_op_end[i];
			tr_op_raw[i] = 0;
			wait = tr_req_wait;
			tr_req_wait = ack;              // Trail_Save asks whose answer this is
			op = getstatf(STAT_FS_SLSAVEOP);
			if (FS_SlopOp(op) == SLOP_SAVED)
				Trail_Save(FS_SlopId(op), getstatf(STAT_FS_SLSAVETICK));
			Trail_ReplayClear();
			tr_req_wait = wait;
			tr_rep_raw = raw; tr_rep_n = rn; tr_rep_tick = tick; tr_rep_end = endt;
			Trail_OpSaveDrop(i + 1);
			return;
		}
	if (getstatf(STAT_FS_SLSAVEACK) != tr_req_wait)
		return;
	op = getstatf(STAT_FS_SLSAVEOP);
	if (FS_SlopOp(op) == SLOP_SAVED)
		Trail_Save(FS_SlopId(op), getstatf(STAT_FS_SLSAVETICK));
	else
		Trail_ReplayClear();
};

void() Trail_RequestFrame =
{
	local float r;
	if (!LT_StatsAreMine())
	{
		Trail_RequestReset();
		return;
	}
	if (tr_req_wait)
	{
		if (getstatf(STAT_FS_SLSAVEACK) != tr_req_wait)
		{
			if (cltime - tr_req_at > 5)
			{
				print("^3save: pending save lost its acknowledgement\n");
				Trail_RequestReset();
				Trail_ReplayClear();
			}
			return;
		}
		tr_req_wait = tr_req_opsave = 0;
		Trail_ReplayClear();
		if (tr_op_n)                    // P3080: the newest is answered and these were not
		{
			if (getstatf(STAT_FS_SAVECOUNT) < tr_op_want)   // else only the answer was lost: they are in the list
			print("^3save: no answer from the server -- if it is not in your list, save again\n");
			Trail_OpSaveDrop(tr_op_n);
		}
	}
	if (!Rewind_Waiting())
	while (tr_req_n && !tr_req_wait)
	{
		r = Trail_RequestFifoLoad();
		if (r < 0)
			return;
		if (!r)
		{
			// P1547: a load can ride behind a save on a command; a stringcmd queued after it would run
			// first if that command's packet were lost.
			if (WarpOp_AnyPending())
				return;
			Trail_RequestSend();           // load + hold stay in one command-buffer pass
		}
	}
};
