// Where a point is in the map's tree, and which clusters can be seen from which.
import { Bytes, need, viewOf } from '../bytes.js';
import { BspFile, Lump } from './bsp.js';

const MAX_CLUSTERS = 65536;
const MAX_DEPTH = 4096;

export class Visibility {
    public readonly clusters: number;
    public readonly leafCluster: Int32Array;
    public readonly leafArea: Int32Array;
    private leafSolid: Uint8Array;
    private node: Int32Array;               // plane, front child, back child
    private plane: Float32Array;            // normal, distance
    private vis: Bytes;
    private row = -2;
    private bits: Uint8Array;               // the current row, unpacked
    private budget = 60_000_000;            // nodes leavesIn may still visit

    constructor(bsp: BspFile) {
        const planes = viewOf(bsp.lump(Lump.Planes));
        this.plane = new Float32Array(Math.floor(planes.byteLength / 20) * 4);
        for (let i = 0; i < this.plane.length / 4; i++)
            for (let k = 0; k < 4; k++) this.plane[i * 4 + k] = planes.getFloat32(i * 20 + k * 4, true);

        const stride = bsp.wide ? 48 : 32, nodes = viewOf(bsp.lump(Lump.Nodes));
        const n = Math.floor(nodes.byteLength / stride);
        this.node = new Int32Array(n * 3);
        for (let i = 0; i < n; i++) for (let k = 0; k < 3; k++) this.node[i * 3 + k] = nodes.getInt32(i * stride + k * 4, true);

        const wideLeaf = bsp.lumpVersion(Lump.Leaves) === 2;
        const size = bsp.lumpVersion(Lump.Leaves) === 1 ? 32 : 56, leaves = viewOf(bsp.lump(Lump.Leaves));
        const m = Math.floor(leaves.byteLength / size);
        this.leafCluster = new Int32Array(m);
        this.leafArea = new Int32Array(m);
        this.leafSolid = new Uint8Array(m);
        for (let i = 0; i < m; i++) {
            const p = i * size;
            this.leafSolid[i] = leaves.getInt32(p, true) & 1;
            this.leafCluster[i] = wideLeaf ? leaves.getInt32(p + 4, true) : leaves.getInt16(p + 4, true);
            this.leafArea[i] = wideLeaf ? leaves.getInt32(p + 8, true) & 0x1ffff : leaves.getUint16(p + 6, true) & 0x1ff;
        }
        // Checked once here, so that no walk below needs to.
        for (let i = 0; i < n; i++) {
            need(this.node[i * 3] >= 0 && this.node[i * 3] * 4 < this.plane.length, 'the map’s tree is damaged');
            for (let k = 1; k < 3; k++) {
                const c = this.node[i * 3 + k];
                need(c < 0 ? ~c < m : c < n, 'the map’s tree is damaged');
            }
        }

        this.vis = bsp.lump(Lump.Visibility);
        let count = this.vis.length >= 4 ? viewOf(this.vis).getUint32(0, true) : 0;
        if (count > MAX_CLUSTERS || 4 + count * 8 > this.vis.length) count = 0;     // no visibility: everything is seen
        this.clusters = count;
        this.bits = new Uint8Array((count + 7) >> 3);
    }

    public leafAt(x: number, y: number, z: number): number {
        let n = this.node.length > 0 ? 0 : -1;
        for (let depth = 0; n >= 0; depth++) {
            if (depth > MAX_DEPTH) return 0;
            const p = this.node[n * 3] * 4;
            const d = x * this.plane[p] + y * this.plane[p + 1] + z * this.plane[p + 2] - this.plane[p + 3];
            n = this.node[n * 3 + (d >= 0 ? 1 : 2)];
        }
        return ~n;
    }

    public clusterAt(x: number, y: number, z: number): number { return this.leafCluster[this.leafAt(x, y, z)] ?? -1; }

    public solid(leaf: number): boolean { return this.leafSolid[leaf] !== 0; }

    // The open leaves a box reaches. A box over a very large part of the map stops early:
    // null, which its user takes as "everywhere".
    public leavesIn(lo: ArrayLike<number>, hi: ArrayLike<number>): number[] | null {
        const found: number[] = [];
        const stack = this.node.length > 0 ? [0] : [];
        for (let steps = 0; stack.length > 0; steps++) {
            if (steps > 20000 || --this.budget < 0) return null;
            const n = stack.pop()!;
            if (n < 0) {
                if (this.leafCluster[~n] >= 0) found.push(~n);
                continue;
            }
            const p = this.node[n * 3] * 4;
            let near = -this.plane[p + 3], far = near;
            for (let k = 0; k < 3; k++) {
                const a = this.plane[p + k];
                near += a * (a >= 0 ? lo[k] : hi[k]);
                far += a * (a >= 0 ? hi[k] : lo[k]);
            }
            if (far >= 0) stack.push(this.node[n * 3 + 1]);
            if (near < 0) stack.push(this.node[n * 3 + 2]);
        }
        return found;
    }

    // Unpacks the row of `from`; null when everything may be seen (outside the map, or
    // no visibility data). A run of zero bytes is stored as 0 and its length.
    public seenFrom(from: number): Uint8Array | null {
        if (from < 0 || from >= this.clusters) return null;
        if (from === this.row) return this.bits;
        this.row = from;
        this.bits.fill(0);
        let p = viewOf(this.vis).getUint32(4 + from * 8, true);
        for (let out = 0; out < this.bits.length;) {
            if (p >= this.vis.length) { this.bits.fill(255); break; }
            const x = this.vis[p++];
            if (x !== 0) this.bits[out++] = x;
            else {
                const run = this.vis[p++];
                if (!(run > 0)) { this.bits.fill(255); break; }
                out += run;
            }
        }
        return this.bits;
    }

    // Where the way from a to b first meets solid world, and the open leaf before it.
    public firstSolid(a: ArrayLike<number>, b: ArrayLike<number>): { at: number[]; leaf: number } | null {
        const stack: [number, number, number][] = this.node.length > 0 ? [[0, 0, 1]] : [];
        const pl = this.plane;
        for (let steps = 0, leaf = 0; stack.length > 0 && steps < 8192; steps++) {
            const [n, from, to] = stack.pop()!;
            if (n < 0) {
                if (this.leafSolid[~n] !== 0) return { at: [0, 1, 2].map((k) => a[k] + (b[k] - a[k]) * from), leaf: leaf || ~n };
                leaf = ~n;
                continue;
            }
            const p = this.node[n * 3] * 4;
            const da = a[0] * pl[p] + a[1] * pl[p + 1] + a[2] * pl[p + 2] - pl[p + 3];
            const db = b[0] * pl[p] + b[1] * pl[p + 1] + b[2] * pl[p + 2] - pl[p + 3];
            const s = da + (db - da) * from, e = da + (db - da) * to;
            const front = this.node[n * 3 + 1], back = this.node[n * 3 + 2];
            if (s >= 0 && e >= 0) stack.push([front, from, to]);
            else if (s < 0 && e < 0) stack.push([back, from, to]);
            else {
                const mid = Math.max(from, Math.min(to, da / (da - db)));
                stack.push([s >= 0 ? back : front, mid, to], [s >= 0 ? front : back, from, mid]);
            }
        }
        return null;
    }

    public clear(a: ArrayLike<number>, b: ArrayLike<number>): boolean { return this.firstSolid(a, b) === null; }
}

export function sees(row: Uint8Array | null, cluster: number): boolean {
    return row === null || cluster < 0 || (row[cluster >> 3] & (1 << (cluster & 7))) !== 0;
}
