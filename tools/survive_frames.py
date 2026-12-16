#!/usr/bin/env python3
"""Draw the survival ragdoll's get-up as stick figures, frame by frame.

Reads the `rsf` lines cl_survive.qc's RS_Rec prints at hud_joke_debug 4 (from
ftesurf/logs/qconsole.log or a condump) and writes one sheet per view: side
(along the way he faces when he gets up) and front. Takes the last run in the log.

  python3 tools/survive_frames.py <log> <out-prefix> [every-nth-frame]
"""
import re
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

BONES = ["Hip", "UpperLeg_L", "LowerLeg_L", "Foot_L", "UpperLeg_R", "LowerLeg_R", "Foot_R", "Spine1", "Spine2",
         "Neck", "Head", "UpperArm_L", "LowerArm_L", "Hand_L", "UpperArm_R", "LowerArm_R", "Hand_R"]
LINKS = [("Hip", "Spine1"), ("Spine1", "Spine2"), ("Spine2", "Neck"), ("Neck", "Head"),
         ("Hip", "UpperLeg_L"), ("UpperLeg_L", "LowerLeg_L"), ("LowerLeg_L", "Foot_L"),
         ("Hip", "UpperLeg_R"), ("UpperLeg_R", "LowerLeg_R"), ("LowerLeg_R", "Foot_R"),
         ("Spine2", "UpperArm_L"), ("UpperArm_L", "LowerArm_L"), ("LowerArm_L", "Hand_L"),
         ("Spine2", "UpperArm_R"), ("UpperArm_R", "LowerArm_R"), ("LowerArm_R", "Hand_R")]
STATE = {3: "pose", 5: "stand", 6: "idle", 7: "dying"}


def runs(path):
    """Split the rsf lines into runs: a new run starts when t goes back to ~0 in the stand state."""
    out, cur, last = [], [], None
    for line in open(path, errors="replace"):
        i = line.find("rsf ")
        if i < 0:
            continue
        nums = [float(x) for x in re.findall(r"-?\d+(?:\.\d+)?(?:e-?\d+)?", line[i + 4:])]
        if len(nums) != 5 + 17 * 3:
            continue
        st, t = int(nums[0]), nums[1]
        if cur and st == 5 and last is not None and (last[0] != 5 or t < last[1] - 0.5):
            out.append(cur)
            cur = []
        cur.append(nums)
        last = (st, t)
    if cur:
        out.append(cur)
    return out


def main():
    log, prefix = sys.argv[1], sys.argv[2]
    step = int(sys.argv[3]) if len(sys.argv) > 3 else 2
    rs = runs(log)
    if not rs:
        sys.exit("no rsf lines (hud_joke_debug 4 on, and a get-up?)")
    run = rs[-1]
    gz, hx, hy = run[0][2], run[0][3], run[0][4]
    rx, ry = hy, -hx  # his right when he started getting up
    pts = []
    for n in run[::step]:
        p = {b: (n[5 + 3 * k], n[6 + 3 * k], n[7 + 3 * k]) for k, b in enumerate(BONES)}
        pts.append((int(n[0]), n[1], p))
    ox, oy = run[0][5], run[0][6]  # hip at the start
    for view in ("side", "front"):
        cols = 8
        rows = (len(pts) + cols - 1) // cols
        fig, axs = plt.subplots(rows, cols, figsize=(cols * 2, rows * 2.3), squeeze=False)
        for ax in axs.flat:
            ax.axis("off")
        for ax, (st, t, p) in zip(axs.flat, pts):
            def proj(b):
                x, y, z = p[b][0] - ox, p[b][1] - oy, p[b][2] - gz
                return ((x * hx + y * hy) if view == "side" else (x * rx + y * ry)), z
            ax.axhline(0, color="#888", lw=1)
            for a, b in LINKS:
                (x1, z1), (x2, z2) = proj(a), proj(b)
                left = "_L" in a + b
                ax.plot([x1, x2], [z1, z2], color="#c33" if left else ("#36c" if "_R" in a + b else "#222"), lw=2)
            hx_, hz_ = proj("Head")
            ax.plot([hx_], [hz_], "o", color="#222", ms=7)
            ax.set_xlim(-35, 35)
            ax.set_ylim(-5, 65)
            ax.set_aspect("equal")
            ax.set_title(f"{STATE.get(st, st)} {t:.2f}s", fontsize=8)
        fig.suptitle(f"{view} view ({'facing right' if view == 'side' else 'his right to the right'}); red = left limbs, blue = right", fontsize=10)
        fig.tight_layout()
        fig.savefig(f"{prefix}-{view}.png", dpi=70)
        print(f"{prefix}-{view}.png: {len(pts)} frames, {run[0][1]:.2f}-{run[-1][1]:.2f} s")


if __name__ == "__main__":
    main()
