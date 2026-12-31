// The canvas, its camera and the frame loop's drawing. The run drives the camera, or the
// mouse does (free flight).
import { vec3 } from 'gl-matrix';
import { Camera } from './render/camera.js';
import { Gpu } from './render/gl.js';
import { Input } from './render/input.js';
import { Marks } from './render/marks.js';
import { MapScene } from './render/scene.js';

const DEG = Math.PI / 180;
const NEAR = 4;

export class View {
    public readonly gpu: Gpu;
    public readonly camera = new Camera();
    public readonly input: Input;
    public readonly marks: Marks;
    public scene: MapScene | null = null;
    public freeOn = false;
    public holdTime: number | null = null;      // the scene clock pinned (watchHold), for pixel comparisons
    public onMarks: ((marks: Marks, eye: vec3) => void) | null = null;
    private sceneTime = 0;

    constructor(public readonly canvas: HTMLCanvasElement) {
        const gl = canvas.getContext('webgl2', { alpha: false, antialias: true, depth: true, stencil: false, powerPreference: 'high-performance' });
        if (gl === null) throw new Error('This browser has no WebGL 2.');
        this.gpu = new Gpu(gl);
        this.input = new Input(canvas);
        this.marks = new Marks(this.gpu);
    }

    public placeEye(x: number, y: number, z: number, pitch: number, yaw: number): void { this.camera.place(x, y, z, pitch, yaw); }

    // A point of the map to CSS pixels, or null behind the camera.
    public project(x: number, y: number, z: number, out: vec3): vec3 | null {
        const m = this.camera.clip;
        const w = m[3] * x + m[7] * y + m[11] * z + m[15];
        if (w <= 1) return null;
        const cx = m[0] * x + m[4] * y + m[8] * z + m[12], cy = m[1] * x + m[5] * y + m[9] * z + m[13];
        return vec3.set(out, (cx / w * 0.5 + 0.5) * this.canvas.clientWidth, (0.5 - cy / w * 0.5) * this.canvas.clientHeight, w);
    }

    public setScene(scene: MapScene | null): void {
        this.scene?.destroy();
        this.scene = scene;
    }

    public frame(dtMs: number, hfovDeg: number): void {
        const dpr = Math.min(window.devicePixelRatio || 1, 2);
        const w = Math.max(1, Math.round(this.canvas.clientWidth * dpr));
        const h = Math.max(1, Math.round(this.canvas.clientHeight * dpr));
        if (this.canvas.width !== w || this.canvas.height !== h) {
            this.canvas.width = w;
            this.canvas.height = h;
        }
        // Source's fov is horizontal at 4:3; the game widens it with the screen.
        const fovY = 2 * Math.atan(Math.tan(hfovDeg * DEG / 2) * 0.75), aspect = w / h;
        if (this.freeOn) this.camera.fly(this.input, dtMs);
        this.camera.update(fovY, aspect, NEAR);
        this.sceneTime = this.holdTime ?? this.sceneTime + dtMs;
        const gl = this.gpu.gl;
        gl.viewport(0, 0, w, h);
        if (this.scene !== null) {
            this.scene.render({ camera: this.camera, fovY, aspect, seconds: this.sceneTime / 1000 });
            this.onMarks?.(this.marks, this.camera.eye);
            this.marks.draw(this.camera.clip);
        } else {
            gl.clearColor(0, 0, 0, 1);
            gl.clear(gl.COLOR_BUFFER_BIT);
        }
        this.input.afterFrame();
    }
}
