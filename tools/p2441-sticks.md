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

Use `stick` or `adminstick` in the console (also `give weapon_stick` or
`give weapon_adminstick`). `drop` puts it away. With the normal weapon mouse
controls, left and right click swing in opposite directions. Aim at a player:
contact is a forward trace on the swing, not a sweep through the scenery.

A non-lobby listen host can use both. Dedicated servers deny admin sticks by
default. To allow one linked account, set `sv_adminstick_account` in the
server configuration to the lowercase SHA-256 hex digest of the **lowercase
public-key hex text** for that account (ASCII, no trailing newline). Use only
a verified public key, never a private key, nickname, badge or network address.
Clear the setting to revoke access. It grants no other privileges.

## Two-client check

1. On a disposable server, enable remote player ragdolls on the viewing client.
   Stand two untimed, walking players 100 units apart. The second client should
   see the held staff. Hit with each button at least two seconds apart. Look
   for opposite swings and two remote ragdolls, unchanged target health and
   movement. The target keeps playing normally, without a forced camera cut.
2. Check a solid wall blocks the contact, and a quick repeat doesn't spawn a
   second ragdoll. Check both `give adminstick` and `cmd weapon 5` are refused
   on an unauthorized client, including one connected over loopback TCP/IP.
3. With an authorized player, check a 238-unit gap: the ordinary stick misses,
   the admin stick hits. Both miss at 370. The reaches are 160 and 320 units
   to the hull. Revoke authorization while equipped and check it drops.
4. An active timed runner must neither be a target nor see stick ragdolls.
   Existing ragdoll settings still apply. A hit never deals map or player damage.
