// Coloured triangles and lines laid over the map for one frame: the run line, players
// and zones. In front of the map they are drawn as given, behind it at 15%, so they can
// be followed through walls and still read as behind them. They write no depth.
import { mat4, vec3 } from 'gl-matrix';
import { Gpu, Program } from './gl.js';
import { MARK_FRAGMENT, MARK_VERTEX } from './shaders.js';

export interface Color { r: number; g: number; b: number; a: number }

const BEHIND = 0.15;
const WORDS = 4;            // position, colour in bytes

class List {
    public f = new Float32Array(4096 * WORDS);
    public u = new Uint8Array(this.f.buffer);
    public n = 0;
    public put(p: vec3, c: Color): void {
        const at = this.n++ * WORDS;
        if (at + WORDS > this.f.length) {
            const f = new Float32Array(this.f.length * 2);
            f.set(this.f);
            this.f = f;
            this.u = new Uint8Array(f.buffer);
        }
        this.f[at] = p[0]; this.f[at + 1] = p[1]; this.f[at + 2] = p[2];
        const b = at * 4 + 12;
        this.u[b] = c.r * 255; this.u[b + 1] = c.g * 255; this.u[b + 2] = c.b * 255; this.u[b + 3] = c.a * 255;
    }
}

export class Marks {
    private triangles = new List();
    private lines = new List();
    private program: Program;
    private vao: WebGLVertexArrayObject;
    private buffer: WebGLBuffer;

    constructor(private gpu: Gpu) {
        const gl = gpu.gl;
        this.program = gpu.program('marks', MARK_VERTEX, MARK_FRAGMENT, [], ['a_Pos', 'a_Color']);
        this.vao = gl.createVertexArray()!;
        gl.bindVertexArray(this.vao);
        this.buffer = gpu.buffer(gl.ARRAY_BUFFER, 16, gl.DYNAMIC_DRAW);
        gl.enableVertexAttribArray(0);
        gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 16, 0);
        gl.enableVertexAttribArray(1);
        gl.vertexAttribPointer(1, 4, gl.UNSIGNED_BYTE, true, 16, 12);
        gl.bindVertexArray(null);
    }

    public triangle(a: vec3, b: vec3, c: vec3, col: Color): void {
        this.triangles.put(a, col); this.triangles.put(b, col); this.triangles.put(c, col);
    }

    public line(a: vec3, b: vec3, col: Color): void { this.lines.put(a, col); this.lines.put(b, col); }

    public draw(clip: mat4): void {
        const gl = this.gpu.gl;
        gl.useProgram(this.program.handle);
        gl.uniformMatrix4fv(this.program.at.u_Clip, false, clip);
        gl.bindVertexArray(this.vao);
        gl.bindBuffer(gl.ARRAY_BUFFER, this.buffer);
        gl.enable(gl.BLEND);
        gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
        gl.depthMask(false);
        gl.disable(gl.CULL_FACE);
        for (const [list, kind] of [[this.triangles, gl.TRIANGLES], [this.lines, gl.LINES]] as const) {
            if (list.n === 0) continue;
            gl.bufferData(gl.ARRAY_BUFFER, list.f.subarray(0, list.n * WORDS), gl.DYNAMIC_DRAW);
            gl.depthFunc(gl.GREATER);
            gl.uniform1f(this.program.at.u_Alpha, BEHIND);
            gl.drawArrays(kind, 0, list.n);
            gl.depthFunc(gl.LEQUAL);
            gl.uniform1f(this.program.at.u_Alpha, 1);
            gl.drawArrays(kind, 0, list.n);
            list.n = 0;
        }
        gl.depthMask(true);
    }
}
