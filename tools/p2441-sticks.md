# Stick controls and server setup

P2445: In a public lobby the wooden stick is an account item. A Story medal
(including one earned before the update) or an operator gift unlocks it. The
first Story chapter simply being open does not count. Open Admin → Accounts,
find the linked account and click **Manage…** under Inventory / badges.
Choose **Give Wooden stick** and confirm with the button of the same name.
**Revoke Wooden stick** removes it until you explicitly give it back. Allow
the next inventory refresh.
Click **Draw stick** on the in-game unlock card, click the item in your lobby
inventory (page 2 by default), or type `stick`. This is a prop, not a badge or
permanent equipment slot. Offline practice still works. It never grants
admin-stick access.

The same unlock gives two choices: `bat` (baseball bat, 58 units) and `stick`
(long wooden stick, 96 units, also `longstick`). `adminstick` is the separate
160-unit jousting lance. `give weapon_bat` etc. work too. `drop` puts it away.
The lengths are nominal straight reach from the body, not distances between
player centres. You can clip a shoulder with the end of the barrel.

Left click swings from right to left, right click the reverse. The bat and
long stick rest on the right shoulder; right click stands the stick up and
switches shoulders before coiling. After 180 ms the server sweeps the weapon
for 140 ms (P2457), not during the follow-through or recovery. A swing takes
0.72 s. Riding a ramp, Ragdoll Man braces with the glove on the ramp side and
holds the stick in the other, on that hand's shoulder, and swings one-handed
(P2464, his look only; the server sweeps the same path either way).
It checks the hull, then head, torso, arms and legs with simple hitboxes.
These follow position, facing and duck height, not each client skin's animated
bones. The first contact sends a **ragdoll** along the swing, faster the
farther out along the shaft it lands: 58 x the square root of (contact
distance + 14), so ~220 at the hands, ~440 at the bat's tip, ~570 at the long
stick's and ~730 at the lance's (P2464), plus 0.59 of that upward. If the
crashing player was holding a stick, it leaves their hands and tumbles on its
own (cl_ragdoll_gear 0 hides it, as it hides held props). The hitter
and nearby players see it too, but only the victim gets the crash camera.
Move the mouse to orbit. After the first 0.4 seconds, press a new key or
click to get back up. A held key doesn't count. Another hit can't restart
that camera. No damage, physical push or timer changes. There's a two-second
hit cooldown even if you get up early. Timed runners can't swing or be hit.

The server sends the whoosh and confirmed whack to nearby players. Both are
original sounds shipped with the game. `cl_weapon_sfx 0` mutes them and
`sfx_lobby 0` mutes other players' swings. The spark burst marks the actual
hit even with sound muted. `cl_ragdoll_sparks 0` hides it.

`cl_ragdoll_remote_crashes 0` disables stick launches on your screen without
silencing the strike. Regular crash preferences still apply: `hud_crash_hold 0`
returns automatically, `cl_surf_camera 2` keeps first person, and `hud_jokes`
controls the optional joke screen. With pile-up on, the body can stay behind
when you get up.

A non-lobby listen host can use all three. Dedicated servers deny admin sticks by
default. To allow one linked account, set `sv_adminstick_account` in the
server configuration to the lowercase SHA-256 hex digest of the **lowercase
public-key hex text** for that account (ASCII, no trailing newline). Use only
a verified public key, never a private key, nickname, badge or network address.
Clear the setting to revoke access. It grants no other privileges.

## Multiplayer check

1. On a disposable server, enable remote player ragdolls on the viewing client.
   Face +X. Place the victim 57 units ahead and 37 to the right, off the
   crosshair, and a third player nearby. Hit with the bat in both directions
   at least two seconds apart. Each should hear one whoosh, then one whack,
   and see the launch in opposite directions. Try a miss (only the whoosh).
   Look for sparks only on contact. Wait five seconds. Check both other
   players still see the fallen body while the victim orbits it. Have the
   victim press a key. The live player should reappear for everyone.
2. Check a solid wall blocks the contact, and a quick repeat doesn't spawn a
   second ragdoll. Check both `give adminstick` and `cmd weapon 5` are refused
   on an unauthorized client, including one connected over loopback TCP/IP.
3. With an authorized player, check a 145-unit gap: the ordinary stick misses,
   the lance hits. Both miss at 190. At 102 the bat misses and the long stick
   hits. Revoke authorization while equipped and check it drops.
4. An active timed runner must neither be a target nor see stick ragdolls.
   Existing ragdoll settings still apply. A hit never deals map or player damage.
