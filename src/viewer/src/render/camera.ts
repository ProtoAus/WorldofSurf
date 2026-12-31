// The camera in Source's own space: Z up, X forward at yaw 0, angles in degrees.
import { mat4, vec3 } from 'gl-matrix';
import { Input } from './input.js';

const DEG = Math.PI / 180;

export class Camera {
    public readonly eye = vec3.create();
    public pitch = 0;
    public yaw = 0;
    public readonly forward = vec3.create();
    public readonly right = vec3.create();
    public readonly up = vec3.create();
    public readonly clip = mat4.create();           // clip space from the world
    public readonly planes = new Float32Array(20);  // left, right, bottom, top, near; inside is positive
    private velocity = vec3.create();
    private speed = 1000;                           // units a second, set by the wheel

    public place(x: number, y: number, z: number, pitch: number, yaw: number): void {
        vec3.set(this.eye, x, y, z);
        this.pitch = pitch;
        this.yaw = yaw;
        vec3.zero(this.velocity);
    }

    // Free flight: drag looks around, WASD moves, Q and E change height
    // (the arrows and Space belong to the playback).
    public fly(input: Input, dtMs: number): void {
        const dt = Math.min(dtMs, 100) / 1000;
        if (input.buttons & 1) {
            this.yaw -= input.dx * 0.18;
            this.pitch = Math.max(-89, Math.min(89, this.pitch + input.dy * 0.18));
        }
        if (input.wheel !== 0) this.speed = Math.max(50, Math.min(20000, this.speed * Math.exp(-input.wheel * 0.0015)));
        this.aim();
        const axis = (plus: string, minus: string) => Number(input.down(plus)) - Number(input.down(minus));
        const want = vec3.create();
        vec3.scaleAndAdd(want, want, this.forward, axis('KeyW', 'KeyS'));
        vec3.scaleAndAdd(want, want, this.right, axis('KeyD', 'KeyA'));
        want[2] += axis('KeyE', 'KeyQ');
        if (vec3.squaredLength(want) > 0) vec3.normalize(want, want);
        const fast = input.down('ShiftLeft') || input.down('ShiftRight') ? 4 : 1;
        vec3.scale(want, want, this.speed * fast);
        vec3.lerp(this.velocity, this.velocity, want, 1 - Math.exp(-dt * 12));
        vec3.scaleAndAdd(this.eye, this.eye, this.velocity, dt);
    }

    private aim(): void {
        const sp = Math.sin(this.pitch * DEG), cp = Math.cos(this.pitch * DEG);
        const sy = Math.sin(this.yaw * DEG), cy = Math.cos(this.yaw * DEG);
        vec3.set(this.forward, cp * cy, cp * sy, -sp);
        vec3.set(this.right, sy, -cy, 0);
        vec3.set(this.up, sp * cy, sp * sy, cp);
    }

    // No far plane: depth runs out towards infinity, so no map is too large.
    public update(fovY: number, aspect: number, near: number): void {
        this.aim();
        clipFrom(this.clip, this, this.eye, fovY, aspect, near);
        planesOf(this.planes, this.clip);
    }
}

// From an eye elsewhere with the same view: the 3D skybox uses this too.
export function clipFrom(out: mat4, c: { forward: vec3; right: vec3; up: vec3 }, eye: vec3, fovY: number, aspect: number, near: number): void {
    const f = 1 / Math.tan(fovY / 2), g = f / aspect;
    const { forward: d, right: r, up: u } = c;
    const row = (k: number, v: vec3, s: number) => {
        out[k] = v[0] * s; out[4 + k] = v[1] * s; out[8 + k] = v[2] * s; out[12 + k] = -vec3.dot(v, eye) * s;
    };
    row(0, r, g);
    row(1, u, f);
    row(3, d, 1);
    // z = w - 2 near: -1 at the near plane, towards 1 far away.
    for (let k = 0; k < 4; k++) out[k * 4 + 2] = out[k * 4 + 3];
    out[14] -= 2 * near;
}

export function planesOf(out: Float32Array, m: mat4): void {
    for (let i = 0; i < 5; i++) {
        const k = i >> 1, s = i & 1 ? -1 : 1;
        for (let j = 0; j < 4; j++) out[i * 4 + j] = m[j * 4 + 3] + s * m[j * 4 + k];
        const l = Math.hypot(out[i * 4], out[i * 4 + 1], out[i * 4 + 2]) || 1;
        for (let j = 0; j < 4; j++) out[i * 4 + j] /= l;
    }
}

export function boxInside(p: Float32Array, lo: ArrayLike<number>, hi: ArrayLike<number>): boolean {
    for (let i = 0; i < 20; i += 4) {
        const x = p[i] >= 0 ? hi[0] : lo[0], y = p[i + 1] >= 0 ? hi[1] : lo[1], z = p[i + 2] >= 0 ? hi[2] : lo[2];
        if (p[i] * x + p[i + 1] * y + p[i + 2] * z + p[i + 3] < 0) return false;
    }
    return true;
}
