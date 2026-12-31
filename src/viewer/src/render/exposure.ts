// How bright the picture is made on maps lit with more range than a screen shows: what
// was drawn is averaged on the card every few frames and the eye follows it slowly.
import { GL } from './gl.js';

const W = 1024, H = 512, LAST = 10;     // the middle of the picture; the level that is one texel
const EVERY = 6;                        // frames
// How bright a picture of so much linear light is made, fitted to the game at 25 places:
// a dark map stays dark and a bright one bright, only less so.
const wanted = (light: number) => 0.63 * Math.max(light, 1e-3) ** -0.29;

export class Exposure {
    public value = 1;
    private want = 1;
    private frame = 0;
    private at = 0;
    private texture: WebGLTexture;
    private target: WebGLFramebuffer;
    private pixel: WebGLBuffer;
    private fence: WebGLSync | null = null;
    private taken = 1;                  // the value of the picture being read

    constructor(private gl: GL, private lo: number, private hi: number) {
        this.texture = gl.createTexture()!;
        gl.bindTexture(gl.TEXTURE_2D, this.texture);
        gl.texStorage2D(gl.TEXTURE_2D, LAST + 1, gl.RGB8, W, H);
        this.target = gl.createFramebuffer()!;
        gl.bindFramebuffer(gl.FRAMEBUFFER, this.target);
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, this.texture, LAST);
        gl.bindFramebuffer(gl.FRAMEBUFFER, null);
        this.pixel = gl.createBuffer()!;
    }

    // After the map is drawn, before anything that is not part of it.
    public measure(): void {
        const gl = this.gl, now = performance.now();
        this.value += (this.want - this.value) * (1 - Math.exp(-Math.min(now - this.at, 250) / 400));
        this.at = now;
        if (this.fence !== null) {
            const s = gl.clientWaitSync(this.fence, 0, 0);
            if (s === gl.TIMEOUT_EXPIRED) return;
            gl.deleteSync(this.fence);
            this.fence = null;
            const c = new Uint8Array(4);
            gl.bindBuffer(gl.PIXEL_PACK_BUFFER, this.pixel);
            gl.getBufferSubData(gl.PIXEL_PACK_BUFFER, 0, c);
            gl.bindBuffer(gl.PIXEL_PACK_BUFFER, null);
            const seen = ((c[0] * 0.3 + c[1] * 0.59 + c[2] * 0.11) / 255) ** 2.2;
            this.want = Math.max(this.lo, Math.min(this.hi, wanted(seen / this.taken)));
        }
        if (this.frame++ % EVERY !== 0) return;
        const w = Math.min(W, gl.drawingBufferWidth), h = Math.min(H, gl.drawingBufferHeight);
        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D, this.texture);
        // A picture smaller than the texture is laid beside itself, so nothing old is averaged.
        for (let y = 0; y < H; y += h) for (let x = 0; x < W; x += w)
            gl.copyTexSubImage2D(gl.TEXTURE_2D, 0, x, y, (gl.drawingBufferWidth - w) >> 1, (gl.drawingBufferHeight - h) >> 1, Math.min(w, W - x), Math.min(h, H - y));
        gl.generateMipmap(gl.TEXTURE_2D);
        gl.bindFramebuffer(gl.FRAMEBUFFER, this.target);
        gl.bindBuffer(gl.PIXEL_PACK_BUFFER, this.pixel);
        gl.bufferData(gl.PIXEL_PACK_BUFFER, 4, gl.STREAM_READ);
        gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, 0);
        gl.bindBuffer(gl.PIXEL_PACK_BUFFER, null);
        gl.bindFramebuffer(gl.FRAMEBUFFER, null);
        this.fence = gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0);
        this.taken = this.value;
    }

    public destroy(): void {
        const gl = this.gl;
        if (this.fence !== null) gl.deleteSync(this.fence);
        gl.deleteTexture(this.texture);
        gl.deleteFramebuffer(this.target);
        gl.deleteBuffer(this.pixel);
    }
}
