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

The same unlock gives two choices: `bat` (baseball bat, 72 units) and `stick`
(long wooden stick, 112 units, also `longstick`). `adminstick` is the separate
160-unit jousting lance. `give weapon_bat` etc. work too. `drop` puts it away.
The lengths are nominal straight reach from the body, not distances between
player centres. You can clip a shoulder with the end of the barrel.

Left click swings from right to left, right click the reverse. After 130 ms
of wind-up the server sweeps the weapon for 240 ms, not during recovery.
It checks the hull, then head, torso, arms and legs with simple hitboxes.
These follow position, facing and duck height, not each client skin's animated
bones. The first contact launches a **visual ragdoll** along the swing. No
health, physical velocity, camera, run or map changes. A player can't be
knocked again for two seconds. Timed runners don't swing or receive hits.

The server sends the whoosh and confirmed whack to nearby players. Both are
original sounds shipped with the game. `cl_weapon_sfx 0` mutes them and
`sfx_lobby 0` mutes other players' swings. `cl_ragdoll_remote_crashes 0`
disables the launch without silencing the strike.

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
   Check your own launches in third person. The camera should not cut.
2. Check a solid wall blocks the contact, and a quick repeat doesn't spawn a
   second ragdoll. Check both `give adminstick` and `cmd weapon 5` are refused
   on an unauthorized client, including one connected over loopback TCP/IP.
3. With an authorized player, check a 145-unit gap: the ordinary stick misses,
   the lance hits. Both miss at 190. At 102 the bat misses and the long stick
   hits. Revoke authorization while equipped and check it drops.
4. An active timed runner must neither be a target nor see stick ragdolls.
   Existing ragdoll settings still apply. A hit never deals map or player damage.
