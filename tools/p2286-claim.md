# P2286 claim

Owner: Claude Code session (worldofsurf, quakedoll / cc), claimed 2026-12-12T05:14Z UTC.
Task (Lex): audit all WorldofSurf QuakeC for the fteqcc precedence trap (`x = a && b` stores a; = binds tighter than
&& and ||), decide per site whether it is a real bug, fix them, and test. May add an fteqcc warning for the pattern.
Root: FTESurf-worktrees/qcprec-20261212-cc (engine/ for fteqcc, wos/).
Files: WOS src/** sites from the audit (cl_quakepile/cl_quakecrash/cl_quakeplayer, cl_triggers, sh_uikit, m_friends,
sv_saveloc, and any others found), BACKLOG.md, PATCHNOTES.md; engine qclib/qcc_pr_comp.c only if adding the warning.
Status (2026-12-12T05:46Z UTC): done; WOS QC + tools + notes in this commit. Rides the next release (client + lobby qw/cs).
