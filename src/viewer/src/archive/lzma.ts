// LZMA1, as map lumps and packed files use it. Written from the format's public
// description (Igor Pavlov, "LZMA specification", public domain). One function and
// local variables only: a map can hold 100 MB of lightmaps behind this loop, and
// every range decoder step is therefore spelled out instead of called.
import { Bytes, need } from '../bytes.js';

// Offsets of the probability tables in one array.
const MATCH = 0;            // [state << 4 | posState]
const REP = 192;            // [state]
const REP_G0 = 204, REP_G1 = 216, REP_G2 = 228;
const REP0_LONG = 240;      // [state << 4 | posState]
const SLOT = 432;           // 4 trees of 64
const SPECIAL = 688;        // reverse trees for distance slots 4..13
const ALIGN = 816;          // one reverse tree of 16
const LEN = 832;            // match lengths
const REP_LEN = 1346;       // rep lengths
const LITERAL = 1860;       // 0x300 << (lc + lp)
// Within a length table: choice, choice2, 16 low trees of 8, 16 mid trees of 8, one high tree of 256.
const LOW = 2, MID = 130, HIGH = 258;

const TOP = 0x1000000;

export interface LzmaProps { lc: number; lp: number; pb: number }

export function lzmaProps(b: Bytes): LzmaProps {
    need(b.length >= 5 && b[0] < 225, 'bad LZMA properties');
    const d = b[0];
    const p = { lc: d % 9, lp: Math.floor(d / 9) % 5, pb: Math.floor(d / 45) };
    need(p.lc + p.lp <= 8, 'bad LZMA properties');
    return p;
}

// `size` bytes from the raw stream after the properties. The window is the output
// itself, so the declared dictionary size is not needed. A short or damaged stream
// throws; it can never write more than `size` or run on past its input.
export function lzmaDecode(src: Bytes, { lc, lp, pb }: LzmaProps, size: number): Bytes {
    const out = new Uint8Array(size);
    if (size === 0) return out;
    need(src.length >= 5, 'short LZMA stream');
    const probs = new Uint16Array(LITERAL + (0x300 << (lc + lp))).fill(1024);
    const posMask = (1 << pb) - 1, litMask = (1 << lp) - 1;
    const last = src.length;
    let range = 0xffffffff;
    let code = ((src[1] << 24) | (src[2] << 16) | (src[3] << 8) | src[4]) >>> 0;
    let ip = 5, op = 0, state = 0;
    let r0 = 0, r1 = 0, r2 = 0, r3 = 0;
    let p = 0, bound = 0, v = 0, m = 0;

    while (op < size) {
        // Reads past the end give undefined, which acts as 0: checked once per symbol.
        if (ip > last + 8) need(false, 'short LZMA stream');
        const posState = op & posMask;

        p = MATCH + (state << 4) + posState;
        v = probs[p]; bound = (range >>> 11) * v;
        if (code < bound) {
            range = bound; probs[p] = v + ((2048 - v) >> 5);
            if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
            // A literal, after a match guided by the byte at the last distance.
            const prev = op > 0 ? out[op - 1] : 0;
            const base = LITERAL + 0x300 * (((op & litMask) << lc) + (prev >> (8 - lc)));
            m = 1;
            if (state >= 7) {
                let guide = out[op - r0 - 1], offs = 0x100;
                do {
                    guide <<= 1;
                    const bit = guide & offs;
                    p = base + offs + bit + m;
                    v = probs[p]; bound = (range >>> 11) * v;
                    if (code < bound) {
                        range = bound; probs[p] = v + ((2048 - v) >> 5);
                        m <<= 1; offs &= ~bit;
                    } else {
                        range -= bound; code -= bound; probs[p] = v - (v >> 5);
                        m = (m << 1) | 1; offs &= bit;
                    }
                    if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
                } while (m < 0x100);
            } else {
                do {
                    p = base + m;
                    v = probs[p]; bound = (range >>> 11) * v;
                    if (code < bound) {
                        range = bound; probs[p] = v + ((2048 - v) >> 5);
                        m <<= 1;
                    } else {
                        range -= bound; code -= bound; probs[p] = v - (v >> 5);
                        m = (m << 1) | 1;
                    }
                    if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
                } while (m < 0x100);
            }
            out[op++] = m;
            state = state < 4 ? 0 : state < 10 ? state - 3 : state - 6;
            continue;
        }
        range -= bound; code -= bound; probs[p] = v - (v >> 5);
        if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }

        let table = LEN;
        let repeat = false;
        p = REP + state;
        v = probs[p]; bound = (range >>> 11) * v;
        if (code < bound) {
            range = bound; probs[p] = v + ((2048 - v) >> 5);
            if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
        } else {
            range -= bound; code -= bound; probs[p] = v - (v >> 5);
            if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
            repeat = true;
            table = REP_LEN;
            need(op > 0, 'bad LZMA stream');
            p = REP_G0 + state;
            v = probs[p]; bound = (range >>> 11) * v;
            if (code < bound) {
                range = bound; probs[p] = v + ((2048 - v) >> 5);
                if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
                p = REP0_LONG + (state << 4) + posState;
                v = probs[p]; bound = (range >>> 11) * v;
                if (code < bound) {
                    range = bound; probs[p] = v + ((2048 - v) >> 5);
                    if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
                    out[op] = out[op - r0 - 1];
                    op++;
                    state = state < 7 ? 9 : 11;
                    continue;
                }
                range -= bound; code -= bound; probs[p] = v - (v >> 5);
                if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
            } else {
                range -= bound; code -= bound; probs[p] = v - (v >> 5);
                if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
                let dist = 0;
                p = REP_G1 + state;
                v = probs[p]; bound = (range >>> 11) * v;
                if (code < bound) {
                    range = bound; probs[p] = v + ((2048 - v) >> 5);
                    dist = r1;
                } else {
                    range -= bound; code -= bound; probs[p] = v - (v >> 5);
                    if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
                    p = REP_G2 + state;
                    v = probs[p]; bound = (range >>> 11) * v;
                    if (code < bound) {
                        range = bound; probs[p] = v + ((2048 - v) >> 5);
                        dist = r2;
                    } else {
                        range -= bound; code -= bound; probs[p] = v - (v >> 5);
                        dist = r3; r3 = r2;
                    }
                    r2 = r1;
                }
                if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
                r1 = r0; r0 = dist;
            }
        }

        // The length: which of the three trees, then the tree.
        let tree = 0, bits = 3, len = 0;
        p = table;
        v = probs[p]; bound = (range >>> 11) * v;
        if (code < bound) {
            range = bound; probs[p] = v + ((2048 - v) >> 5);
            tree = table + LOW + (posState << 3); len = 2 - 8;
        } else {
            range -= bound; code -= bound; probs[p] = v - (v >> 5);
            if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
            p = table + 1;
            v = probs[p]; bound = (range >>> 11) * v;
            if (code < bound) {
                range = bound; probs[p] = v + ((2048 - v) >> 5);
                tree = table + MID + (posState << 3); len = 10 - 8;
            } else {
                range -= bound; code -= bound; probs[p] = v - (v >> 5);
                tree = table + HIGH; len = 18 - 256; bits = 8;
            }
        }
        if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
        m = 1;
        for (let i = bits; i > 0; i--) {
            p = tree + m;
            v = probs[p]; bound = (range >>> 11) * v;
            if (code < bound) { range = bound; probs[p] = v + ((2048 - v) >> 5); m <<= 1; }
            else { range -= bound; code -= bound; probs[p] = v - (v >> 5); m = (m << 1) | 1; }
            if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
        }
        len += m;

        if (repeat) {
            state = state < 7 ? 8 : 11;
        } else {
            // A new distance: its slot, then the low bits by one of three routes.
            state = state < 7 ? 7 : 10;
            r3 = r2; r2 = r1; r1 = r0;
            tree = SLOT + (Math.min(len - 2, 3) << 6);
            m = 1;
            for (let i = 6; i > 0; i--) {
                p = tree + m;
                v = probs[p]; bound = (range >>> 11) * v;
                if (code < bound) { range = bound; probs[p] = v + ((2048 - v) >> 5); m <<= 1; }
                else { range -= bound; code -= bound; probs[p] = v - (v >> 5); m = (m << 1) | 1; }
                if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
            }
            const slot = m - 64;
            if (slot < 4) {
                r0 = slot;
            } else {
                let low = (slot >> 1) - 1, dist = (2 | (slot & 1)) << low >>> 0;
                tree = SPECIAL + dist - slot;
                let shift = 0;
                if (slot >= 14) {
                    let direct = 0;
                    for (let i = low - 4; i > 0; i--) {
                        range >>>= 1;
                        if (code >= range) { code -= range; direct = (direct << 1) | 1; } else direct <<= 1;
                        if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
                    }
                    dist = (dist + ((direct << 4) >>> 0)) >>> 0;
                    tree = ALIGN; low = 4;
                }
                m = 1;
                for (; shift < low; shift++) {
                    p = tree + m;
                    v = probs[p]; bound = (range >>> 11) * v;
                    if (code < bound) { range = bound; probs[p] = v + ((2048 - v) >> 5); m <<= 1; }
                    else { range -= bound; code -= bound; probs[p] = v - (v >> 5); m = (m << 1) | 1; dist += 1 << shift; }
                    if (range < TOP) { range = (range << 8) >>> 0; code = ((code << 8) | src[ip++]) >>> 0; }
                }
                r0 = dist;
                if (r0 >= 0xffffffff) need(false, 'LZMA stream ends early');
            }
        }

        if (r0 >= op) need(false, 'bad LZMA distance');
        let from = op - r0 - 1;
        const to = Math.min(op + len, size);
        while (op < to) out[op++] = out[from++];
    }
    return out;
}
