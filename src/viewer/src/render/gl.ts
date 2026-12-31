// The graphics context and the few things everything drawn with it needs: programs,
// textures from decoded images, and what this browser's card can do.
import { decodeBlocks } from '../material/bc.js';
import { Image, Packing, VTF_CLAMP_S, VTF_CLAMP_T, VTF_POINT } from '../material/vtf.js';

export type GL = WebGL2RenderingContext;

export interface Program { handle: WebGLProgram; at: Record<string, WebGLUniformLocation | null> }

// Past this much texture memory new textures leave out their largest levels.
const FULL = 900 << 20, TIGHT = 1500 << 20;

export interface TextureOptions { srgb: boolean; cube?: boolean; clamp?: boolean; sharp?: boolean }

export class Gpu {
    public readonly maxSize: number;
    public bytes = 0;                       // of textures, roughly
    private sizes = new Map<WebGLTexture, number>();
    public readonly multiDraw: any;
    private s3tc: any; private s3tcSrgb: any; private bptc: any;
    private aniso: any; private anisoMax = 1;
    private programs = new Map<string, Program>();
    public readonly white: WebGLTexture;
    public readonly flat: WebGLTexture;     // a normal map that says nothing
    public readonly blackCube: WebGLTexture;

    constructor(public readonly gl: GL) {
        this.maxSize = Math.min(8192, gl.getParameter(gl.MAX_TEXTURE_SIZE));
        this.s3tc = gl.getExtension('WEBGL_compressed_texture_s3tc');
        this.s3tcSrgb = gl.getExtension('WEBGL_compressed_texture_s3tc_srgb');
        this.bptc = gl.getExtension('EXT_texture_compression_bptc');
        this.multiDraw = gl.getExtension('WEBGL_multi_draw');
        this.aniso = gl.getExtension('EXT_texture_filter_anisotropic');
        if (this.aniso) this.anisoMax = Math.min(8, gl.getParameter(this.aniso.MAX_TEXTURE_MAX_ANISOTROPY_EXT));
        this.white = this.plain([255, 255, 255, 255]);
        this.flat = this.plain([128, 128, 255, 255]);
        this.blackCube = this.texture({ width: 1, height: 1, packing: 'rgba', flags: 0,
            layers: Array.from({ length: 6 }, () => [Uint8Array.of(0, 0, 0, 255)]) }, { srgb: false, cube: true });
    }

    // The largest level worth uploading now.
    public get largest(): number {
        return Math.min(this.maxSize, this.bytes > TIGHT ? 256 : this.bytes > FULL ? 1024 : 4096);
    }

    public plain(rgba: number[]): WebGLTexture {
        return this.texture({ width: 1, height: 1, packing: 'rgba', flags: 0, layers: [[Uint8Array.from(rgba)]] }, { srgb: false });
    }

    private format(packing: Packing, srgb: boolean): number | null {
        if (packing === 'bc7') return this.bptc ? (srgb ? this.bptc.COMPRESSED_SRGB_ALPHA_BPTC_UNORM_EXT : this.bptc.COMPRESSED_RGBA_BPTC_UNORM_EXT) : null;
        const e = srgb ? this.s3tcSrgb : this.s3tc;
        if (!e) return null;
        const n = { bc1: 'DXT1', bc2: 'DXT3', bc3: 'DXT5' }[packing as 'bc1' | 'bc2' | 'bc3'];
        return srgb ? e[`COMPRESSED_SRGB_ALPHA_S3TC_${n}_EXT`] : e[`COMPRESSED_RGBA_S3TC_${n}_EXT`];
    }

    public texture(image: Image, o: TextureOptions, layer = 0): WebGLTexture {
        const gl = this.gl;
        const t = gl.createTexture()!;
        const target = o.cube ? gl.TEXTURE_CUBE_MAP : gl.TEXTURE_2D;
        gl.bindTexture(target, t);
        const levels = image.layers[layer].length;
        // Source files may stop their mip chain anywhere.
        gl.texParameteri(target, gl.TEXTURE_MAX_LEVEL, levels - 1);
        const half = image.packing === 'half', packed = image.packing !== 'rgba' && !half;
        let format = packed ? this.format(image.packing, o.srgb) : null;
        if (packed && format === null && image.packing === 'bc7') throw new Error('this browser cannot show BC7 textures');
        // A compressed base level must be whole blocks in some implementations.
        if (format !== null && (image.width % 4 !== 0 || image.height % 4 !== 0) && image.packing !== 'bc7') format = null;
        gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
        let size = 0;
        for (let face = 0; face < (o.cube ? 6 : 1); face++) {
            const to = o.cube ? gl.TEXTURE_CUBE_MAP_POSITIVE_X + face : gl.TEXTURE_2D;
            for (let l = 0; l < levels; l++) {
                const w = Math.max(1, image.width >> l), h = Math.max(1, image.height >> l);
                let data = image.layers[o.cube ? face : layer][l];
                if (format !== null) gl.compressedTexImage2D(to, l, format, w, h, 0, data);
                else if (half) gl.texImage2D(to, l, gl.RGBA16F, w, h, 0, gl.RGBA, gl.HALF_FLOAT, new Uint16Array(data.byteOffset & 1 ? data.slice().buffer : data.buffer, data.byteOffset & 1 ? 0 : data.byteOffset, w * h * 4));
                else {
                    if (packed) data = decodeBlocks(data, image.packing, w, h);
                    gl.texImage2D(to, l, o.srgb ? gl.SRGB8_ALPHA8 : gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, data);
                }
                size += data.length;
            }
        }
        const point = (image.flags & VTF_POINT) !== 0 || o.sharp;
        gl.texParameteri(target, gl.TEXTURE_MAG_FILTER, point ? gl.NEAREST : gl.LINEAR);
        gl.texParameteri(target, gl.TEXTURE_MIN_FILTER, levels > 1 ? (point ? gl.NEAREST_MIPMAP_LINEAR : gl.LINEAR_MIPMAP_LINEAR) : point ? gl.NEAREST : gl.LINEAR);
        gl.texParameteri(target, gl.TEXTURE_WRAP_S, o.cube || o.clamp || image.flags & VTF_CLAMP_S ? gl.CLAMP_TO_EDGE : gl.REPEAT);
        gl.texParameteri(target, gl.TEXTURE_WRAP_T, o.cube || o.clamp || image.flags & VTF_CLAMP_T ? gl.CLAMP_TO_EDGE : gl.REPEAT);
        if (this.aniso && levels > 1 && !point && !o.cube) gl.texParameterf(target, this.aniso.TEXTURE_MAX_ANISOTROPY_EXT, this.anisoMax);
        this.bytes += size;
        this.sizes.set(t, size);
        return t;
    }

    public release(textures: WebGLTexture[]): void {
        for (const t of textures) {
            this.gl.deleteTexture(t);
            this.bytes -= this.sizes.get(t) ?? 0;
            this.sizes.delete(t);
        }
    }

    // Compiled once per set of defines. Uniforms are looked up by their names here, so a
    // name the compiler dropped is null, which every uniform call accepts.
    public program(name: string, vertex: string, fragment: string, defines: string[], attributes: string[]): Program {
        const key = `${name} ${defines.join(' ')}`;
        const known = this.programs.get(key);
        if (known !== undefined) return known;
        const gl = this.gl, handle = gl.createProgram()!;
        const head = `#version 300 es\nprecision highp float;\nprecision highp int;\nprecision highp sampler2DArray;\n${defines.map((d) => `#define ${d}\n`).join('')}`;
        const shaders = ([[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]] as const).map(([kind, source]) => {
            const s = gl.createShader(kind)!;
            gl.shaderSource(s, head + source);
            gl.compileShader(s);
            gl.attachShader(handle, s);
            return s;
        });
        attributes.forEach((a, i) => gl.bindAttribLocation(handle, i, a));
        gl.linkProgram(handle);
        if (!gl.getProgramParameter(handle, gl.LINK_STATUS) && !gl.isContextLost())
            throw new Error(`shader ${key}: ${shaders.map((s) => gl.getShaderInfoLog(s) ?? '').join('')}${gl.getProgramInfoLog(handle) ?? ''}`.slice(0, 600));
        for (const s of shaders) gl.deleteShader(s);
        const at: Program['at'] = {};
        gl.useProgram(handle);
        const count = gl.getProgramParameter(handle, gl.ACTIVE_UNIFORMS) ?? 0;
        for (let i = 0; i < count; i++) {
            const u = gl.getActiveUniform(handle, i)!.name.replace(/\[0\]$/, '');
            at[u] = gl.getUniformLocation(handle, u);
        }
        const p = { handle, at };
        this.programs.set(key, p);
        return p;
    }

    public buffer(target: number, data: ArrayBufferView | number, usage: number = this.gl.STATIC_DRAW): WebGLBuffer {
        const b = this.gl.createBuffer()!;
        this.gl.bindBuffer(target, b);
        if (typeof data === 'number') this.gl.bufferData(target, data, usage);
        else this.gl.bufferData(target, data, usage);
        return b;
    }
}
