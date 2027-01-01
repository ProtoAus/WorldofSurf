"""Tick-weighted summaries and a small index back to the native momsurf outputs."""
from array import array
from collections import Counter, defaultdict
import csv
import json
import math
import re

import momstep


def distribution(values):
    ordered = sorted(values)
    return {str(p): ordered[math.ceil(len(ordered) * p / 100) - 1] for p in (50, 95, 99, 100)}


class Sample:
    def __init__(self):
        self.velocity = array('d')
        self.position = array('d')
        self.speed = array('d')
        self.ground = self.gained = self.lost = self.large = 0

    def add(self, r):
        delta = r['sp_ours'] - r['sp_mom']
        self.velocity.append(r['dv'])
        self.position.append(r['do'])
        self.speed.append(delta)
        self.ground += r['ground_mom'] != r['ground_ours']
        self.gained += delta > 10
        self.lost += delta < -10
        self.large += r['dv'] > 10

    def summary(self):
        return dict(n=len(self.speed), velocity=distribution(self.velocity),
                    position=distribution(self.position), speed=distribution(map(abs, self.speed)),
                    mean_speed_delta=math.fsum(self.speed) / len(self.speed), ground=self.ground,
                    velocity_over_10=self.large, faster_over_10=self.gained, slower_over_10=self.lost)


def projection(a, b):
    # Independent of the WOS result. For free air with nontrivial input
    # acceleration the final speed projected onto wish is often the air cap.
    if (b.wish_x is None or int(a.flags) & 1 or int(b.flags) & 1
            or abs(b.vz - a.vz + 12) > .001 or math.hypot(b.vx - a.vx, b.vy - a.vy) < 1):
        return None
    length = math.hypot(b.wish_x, b.wish_y)
    if length < .001:
        return None
    return round((b.vx * b.wish_x + b.vy * b.wish_y) / length, 2)


def cohort(row, tick):
    if row['skip']:
        return 'excluded'
    if tick.wish_x is None:
        return 'no_wish'
    fwd, side, _ = momstep.command(tick)
    if (fwd or side) and momstep.exact_yaw(tick, fwd, side) is None:
        return 'uncertain_yaw'
    return 'matched'


def ramp(r):
    return r['kind'] == 'air' and r['contact'] in (1, 2) and 0 < r['cnz'] < .7


def phase(r, prev):
    # Contact is WOS's observation. Momentum does not supply a ramp flag.
    if r['kind'] != 'air':
        return 'leave_ground' if r['kind'] == 'jump' else r['kind']
    if r['contact'] == 3:
        return 'ambiguous_contact'
    if ramp(r):
        return 'ride' if prev and ramp(prev) else 'board'
    if r['contact']:
        return 'other_contact'
    return 'departure' if prev and ramp(prev) else 'air'


COLUMNS = ('map', 'demo', 'tick', 'cohort', 'phase', 'skip', 'contact', 'cnz', 'gnz',
           'ground_mom', 'ground_ours', 'sp_before', 'sp_mom', 'sp_ours', 'dv', 'dvz', 'do')


class Report:
    def __init__(self, stream):
        self.groups = defaultdict(Sample)
        self.skips = Counter()
        self.runs = []
        self.writer = csv.DictWriter(stream, COLUMNS, extrasaction='ignore')
        self.writer.writeheader()

    def add(self, name, key, rep, out, log):
        warning = bool(re.search(rb'solid with a missing model file|static props checked \([1-9]|'
                                 rb'non-solid \(no \.phy\)|Unable to load models/', log))
        rows = momstep.compare(rep, out, .05)
        ticks = rep['ticks']
        sample = Sample()
        counts = Counter()
        projected = Counter()
        prev = None
        for r in rows:
            if not r['inrun']:
                continue
            i = r['tick']
            tick = ticks[i]
            label = cohort(r, tick)
            value = projection(ticks[i - 1], tick)
            if value is not None:
                projected[value] += 1
            event = phase(r, prev)
            prev = r
            counts[label] += 1
            self.groups['all'].add(r)
            self.groups[label].add(r)
            if r['skip']:
                for reason in r['skip'].split(','):
                    self.skips[reason] += 1
                    self.groups['skip_' + reason].add(r)
            if label == 'matched':
                sample.add(r)
                self.groups[event].add(r)
                if not warning:
                    self.groups['no_model_warning'].add(r)
                if r['sp_before'] >= 2000:
                    self.groups['high_speed'].add(r)
                if r['sp_before'] >= 260:
                    self.groups['moving'].add(r)
                    self.groups['moving_' + event].add(r)
                elif r['sp_before'] < .01 and r['sp_mom'] < .01:
                    self.groups['horizontal_stop'].add(r)
                if event == 'ride':
                    self.groups['rising' if tick.vz > 0 else 'not_rising'].add(r)
                if event == 'air' and abs(tick.vz - ticks[i - 1].vz + 12) < .01:
                    self.groups['ballistic_air'].add(r)
            if r['dv'] > 10 or r['do'] > 1 or r['ground_mom'] != r['ground_ours']:
                self.writer.writerow(dict(r, map=name, demo=key, cohort=label, phase=event))
        self.runs.append(dict(map=name, demo=key, model_warning=warning, counts=counts,
                              projection_count=sum(projected.values()), projections=projected.most_common(3),
                              matched=sample.summary() if sample.speed else None))

    def save(self, path):
        groups = {k: v.summary() for k, v in self.groups.items()}
        report = dict(groups=groups, skip_reasons=self.skips, demos=self.runs)
        path.write_text(json.dumps(report, indent=2, allow_nan=False) + '\n')
        for name in ('all', 'excluded', 'no_wish', 'uncertain_yaw', 'matched', 'moving', 'air', 'board', 'ride',
                     'departure', 'land', 'ground', 'leave_ground', 'high_speed'):
            if name in groups:
                g = groups[name]
                print(f"{name:18} {g['n']:8d}  |dv| p95 {g['velocity']['95']:9.3f} p99 "
                      f"{g['velocity']['99']:9.3f}  ground disagreements {g['ground']}")
