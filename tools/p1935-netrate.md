# P1935 — World of Surf gameplay rate and snapshot audit

## What the numbers mean

- `net_graph 2` shows the nominal movement **Tick**, outgoing and incoming UDP packets per second (**Out** and **In**), sequence gaps not explained by the server (**Loss**), and intentionally omitted replies reported by the server (**Choke**). QuakeWorld ties replies to received client commands, so both directions, CPU/render pacing, and the server's reply budget matter. An incoming packet count alone is not the server's movement tick rate. A sequence gap alone does not locate loss on the uplink vs the downlink. Besides the rate limiter, merging multiple client packets into one reply can create server-reported choke.
- `cl_netfps` targets the map's tick rate. World of Surf client gamecode matches it to `pm_ticrate` (66.67 Hz at 0.015 s; 100 Hz at 0.01 s). With default non-threaded input, it cannot make up for a client rendering too slowly. Raising `rate` is not a fix for that. A blocked render or low server frame rate can also cause uneven delivery. A local in-process listen server uses the engine's internal `NA_LOOPBACK`, which bypasses this rate cap; a dedicated server connected via the IP `127.0.0.1` does not.
- `rate` is a client request for gameplay **download** byte budget. The server's `sv_maxrate` is a per-client cap on server-to-client gameplay. `cmd rate` prints the effective policy after both. `rate 0` means no client cap; `sv_maxrate 0` means no server cap. Only with both at 0 is it unlimited. This is not a link-speed measurement or total wire throughput. The file-download limit (`sv_maxdrate`) is separate and unchanged.
- 200,000 B/s is a deliberate finite default, not a protocol maximum or a constant allocation. One typical 1,428-byte UDP datagram per tick is about 95 KB/s at 66.67 Hz and 143 KB/s at 100 Hz, before outer overhead and extras. Higher rates don't send anything extra when there are no updates to send. Monitor egress and latency under peak occupancy; keep a lower cap if the link requires it. Do not default public servers to unlimited.

## What changed

- Client and server now start at 200,000 B/s. The public lobby config sets the same cap, so the server-side policy can be applied without rebuilding the pinned lobby executable. A client on an older executable can use `rate 200000` manually. A higher client setting on a server that still caps at 50,000 will not help.
- On standard World of Surf startup, an exact archived `rate 30000` from the old default is migrated once, preserving other custom rates. Autoexec and final command-line settings take precedence; a custom `quake.rc` or `hexen.rc` owns its own config order. The migration marker persists on ordinary config save; disabling config saves disables persistence.
- No movement, lag compensation, packet format, MTU or input-thread changes. `net_graph` no longer counts a skipped reply as both loss and choke.

## Reproduction and results

Linux client plus dedicated server on the actual `surf_gigapede` BSP in an isolated network namespace; a local UDP relay logged datagram sizes and direction. Direct QW UDP with replacement deltas; external networking and reporting unavailable. Not a live lobby, full race, WAN, or Windows test.

| Arm | Server movement | Client to server | Server to client |
|---|---:|---:|---:|
| Unmodified map, old defaults, local spawn | ~66.67 Hz | 66.7 pps | 66.7 pps, ~3.7 KB/s |
| Stress: 1,260-byte UDP replies, old client rate 30k | ~66.67 Hz | 66.75 pps | 23.88 pps |
| Stress: request 1,000,000, old server cap 50k | ~66.67 Hz | 66.75 pps | 39.75 pps |
| Stress: client and server 200k | ~66.67 Hz | 66.75 pps | 66.75 pps |
| Stress: unlimited | ~66.67 Hz | 66.75 pps | 66.75 pps |
| Unmodified map, deliberately slowed client, even unlimited | ~66.67 Hz | ~40–42 pps | ~40–42 pps |
| Unmodified map, new defaults | ~66.67 Hz | 66.75 pps | 66.75 pps |

The stress fixture fills spare space after building the normal snapshot with QW NOPs, only in the test server. It changes bandwidth, not tick pacing, and produced no overflows in the measured arms. The config-only deployment path worked with this older-default server. In the slowed client control, `cl_threadedphysics 1` recovered 66.67 pps both ways, but this option is not a new default: the test did not validate ranked input timing, frame stalls or threading behavior across platforms. The test did not reproduce Lex's exact problem on the unmodified local map. The numbers are packet counts divided by controlled wall-duration windows, not a claim of identical inter-arrival intervals.

The 100 Hz `bhop_eazy` control received ~100 pps. The compiled recorder fixture (`python tools/test_netgraph_choke.py` in the engine tree) passed 9/9, with four old-behavior failures against the previous source. A real GL `net_graph` on Wayland showed yellow choke with 0% loss at 30k, then zero choke with the higher cap and a low-render-rate client. An independent arm dropping every tenth downstream packet gave red loss (~10.1%) and 0% choke. The startup test saved the migrated value and marker on clean quit without unrelated post-startup settings; the pre-fix build left the old config untouched. Restart preserved a subsequently explicit 30k.

## Player check on the affected lobby

Run `cmd rate` while connected, then `net_graph 2`, and record FPS, Tick, In, Out, Loss and Choke at the affected spot. If Out is near 66.7 and In is down with high choke, verify the effective cap and lobby load. If both metrics are near FPS and choke is low, retest with more rendering headroom. If loss is high even without choke, compare a dedicated server on local UDP with the real connection. Report the lobby and spot if the discrepancy persists.

No live changes in this patch's test run. Apply the lobby cap as a staged config change or follow the lobby-native verification/re-pin process if swapping the server executable. The engine source pin is not a deployed binary pin.
