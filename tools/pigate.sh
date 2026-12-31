#!/bin/sh
# The engine deploy gate on the Pi (AGENTS.md, the Pi engine paragraph), as one
# script since Patch 492:
#   sh pigate.sh <binary> <port> <dir holding p492voy.rec and surf_voyager.json>
# pm_dettest on bhop_eazy, surf_ace, surf_boreas, surf_pantheon, surf_axil and surf_sedona -- compare
# every line with the Windows build's; surf_ace's displacements reach the triangle path
# bhop_eazy lacks, surf_boreas's ramp props the convex pieces (Patch 764: proptrace must
# say a prop piece decided some traces, or its line compares nothing), pantheon's and
# axil's .phy hulls past 65,536 copied points (Patch 888: fixtrace must differ from
# proptrace and print a nonzero "wrapped N"; pantheon's "unwrapped decided" is 0 by
# geometry, a clip brush sits over ramp07), surf_sedona's prop creases (Patch 1255: picktrace).
# The lines new25 to new30 are the movement itself, one for each number.  The lines mover, srcmover,
# propmover, pinmover, fixmover, pickmover, surf24 and ride went with the older movement (Patch 3054);
# values of the other lines noted before Patch 3045 do not hold, it changed the box sweep.  A Windows
# run compares only with the game's cfg/ and the map's zone-file cvars in its rig: the walks read
# unpinned settings, and the Pi's surf_boreas zone file sets sv_maxvelocity 5000 --
# then pm_verify of a file the sweeper PASSed, made on a movement number from 25 on: set PASSMAP and
# PASSREC to one (the default is an older file), and of p492voy.rec (pmsrcver 2) through a throwaway
# overlay, since the Pi has no zone file for surf_voyager.  Every run up to number 24 must answer
# "REFUSE needs the older build", never FAIL: that is the control.  Port != 27698.
set -u
BIN="$1"
PORT="$2"
FIX="$3"
PASSMAP="${PASSMAP:-surf_boreas}"
PASSREC="${PASSREC:-data/runs/surf_boreas/main/0003107_proto-26c95e00_run.rec}"
GAME=/srv/nvme/ftesurf-server/game
OV=/tmp/pigate-ov.$$
echo "== $BIN md5 $(md5sum "$BIN" | cut -c1-32)"
cd "$GAME" || exit 2
for m in bhop_eazy surf_ace surf_boreas surf_pantheon surf_axil surf_sedona; do
  timeout 600 "$BIN" -basedir "$GAME" +set sv_public 0 +set sv_port "$PORT" +set rec_enable 0 \
    +set lobby_master "" +map "$m" +wait +wait +wait +pm_dettest +quit 2>&1 \
    | grep -a "pm_dettest [a-z]" | grep -av tickcensus | sed "s/^/$m /"
done
timeout 600 "$BIN" -basedir "$GAME" +set sv_public 0 +set sv_port "$PORT" +set rec_enable 0 \
  +set lobby_master "" +map "$PASSMAP" +wait +wait +wait +pm_verify "$PASSREC" +quit 2>&1 \
  | grep -a "VERIFY\|pmsrcver"

mkdir -p "$OV/ftesurf/maps/zones/local" "$OV/ftesurf/data/runs/surf_voyager/main" || exit 2
for e in "$GAME"/*; do
  n=$(basename "$e")
  [ "$n" = ftesurf ] || ln -s "$e" "$OV/$n"
done
for e in "$GAME"/ftesurf/*; do
  n=$(basename "$e")
  case "$n" in data|logs|maps) ;; *) ln -s "$e" "$OV/ftesurf/$n" ;; esac
done
cp "$FIX/surf_voyager.json" "$OV/ftesurf/maps/zones/local/"
cp "$FIX/p492voy.rec" "$OV/ftesurf/data/runs/surf_voyager/main/"
cd "$OV" || exit 2
timeout 900 "$BIN" -basedir "$OV" +set sv_public 0 +set sv_port "$PORT" +set rec_enable 0 \
  +set lobby_master "" +map surf_voyager +wait +wait +wait \
  +pm_verify data/runs/surf_voyager/main/p492voy.rec +quit 2>&1 | grep -a "VERIFY\|pmsrcver"
cd /
rm -r "$OV"   # links only; rm -r does not follow them
[ -e "$OV" ] && echo "OVERLAY LEFT AT $OV" || echo "overlay removed"
