# P1939 — network follow-ups to P1935 (SOL 6.2's rate audit)

Reviewed SOL's P1935 (200,000 B/s client/server defaults, one-time migration of a saved 30000, net_graph choke
split, lobby.cfg `sv_maxrate`) and landed it on main with these additions. Audit and capture data:
`FTESurf-worktrees/netrate-20261129-epic/artifacts/NETWORK-AUDIT.md` (SOL's root); P1939's rig and results:
`FTESurf-worktrees/netrate2-20261130-b7/` (OWNER.md, artifacts/).

## What changed

- **Released clients on lobbies.** P1935's client default only ships with a release, and the lower of client
  `rate` and `sv_maxrate` wins. `SV_RateLift` (sv_main.qc, 1 Hz) gives a real client whose userinfo rate is
  exactly `30000` and whose `*ver` has no `-patch-` tag or one below 1939 `forceinfokey(rate, lobby_ratelift)`.
  Server copy only, never the player's config. `lobby_ratelift 0` turns it off (lobby.cfg sets 200000).
- **`cmd rate`** prints `Choked replies since connect: N by rate, M merged` (engine server). *Rate* = the
  limiter withheld a reply: raise `rate`/`sv_maxrate`. *Merged* = two of the client's packets reached the
  server before one send pass (uplink jitter or bunching); QW sends one reply per pass, so this halves
  replies at any rate. Both show as the same yellow Choke on net_graph. Lobbies show the line after their
  next engine swap; local servers with the next release.
- **Phase stat 179** sends the shortest decimal that reads back as the same float (cached per player).
  Measured: 1 B a reply at a real spawn (carries are float noise like 0.0120000103), up to 8 B for exact
  values. A real reduction needs a negotiated binary stat: protocol change plus replay-equivalence gate.
- **`NET_GetRates`** divides by the bucket time (it multiplied: `cl_status` read 2.8 pps for 1.43 real).

## Player check

`cmd rate` in a lobby, then `net_graph 2`. Effective rate 200000 and Choke near 0 = fixed. Choke with
the "merged" count rising = the connection is bunching packets (Wi-Fi, upload saturated), not the rate.
Out (sent) below the tick with low FPS = client frame rate (P1936 floors only the caps).

## Rollback

Lobby: put back `ftesurf/qwprogs.dat.pre1939-<stamp>` and `cfg/lobby/lobby.cfg.pre1939-<stamp>`, restart
the lobbies; or `rcon set lobby_ratelift 0` for the lift alone (no restart).
