// Momentum repacks the HL2 and Episode mounts as Strata VTF 7.6. Normalise
// the optional AXC resource to the existing 7.5 reader's mip layout. Keep the
// file on disk and in the browser cache compressed. See img_vtf.c P292/P875.
import { decompress } from 'fzstd';
import ArrayBufferSlice from '../vendor/noclip/src/ArrayBufferSlice.js';
import { imageFormatCalcLevelSize, VTFFlags } from '../vendor/noclip/src/SourceEngine/VTF.js';

function check(ok: boolean): void {
    if (!ok) throw new Error('Invalid or unsupported Strata texture');
}

// Momentum uses one single-segment Zstd frame with declared content size per
// entry. Require that size to match the VTF, not a size chosen by the frame.
function frameSize(v: DataView): number {
    check(v.getUint32(0, true) === 0xfd2fb528);
    const descriptor = v.getUint8(4);
    check((descriptor & 0x3b) === 0x20);
    switch (descriptor >>> 6) {
        case 0: return v.getUint8(5);
        case 1: return 256 + v.getUint16(5, true);
        case 2: return v.getUint32(5, true);
        default: return Number(v.getBigUint64(5, true));
    }
}

export function decodeStrata(input: ArrayBufferSlice): ArrayBufferSlice {
    const v = input.createDataView();
    const u32 = (offset: number) => v.getUint32(offset, true);
    const u16 = (offset: number) => v.getUint16(offset, true);
    if (v.byteLength < 80 || u32(0) !== 0x00465456 || u32(4) !== 7 || u32(8) !== 6) return input;
    const resources = u32(68);
    check(80 + resources * 8 <= u32(12) && u32(12) <= input.byteLength);
    let axc = 0, image = 0;
    for (let i = 0; i < resources; i++) {
        const p = 80 + 8 * i, type = u32(p);
        if (type === 0x435841) axc = u32(p + 4); // AXC
        if (type === 0x30) image = u32(p + 4);
    }
    if (!axc) {
        const copy = new ArrayBufferSlice(input.copyToBuffer());
        copy.createDataView().setUint32(8, 5, true);
        return copy;
    }
    const width = u16(16), height = u16(18), levels = v.getUint8(56), format = u32(52);
    const frames = u16(24), faces = u32(20) & VTFFlags.ENVMAP ? 6 : 1;
    const count = (u32(axc) - 4) / 4, perLevel = count / levels;
    check(width > 0 && height > 0 && frames > 0 && levels > 0 && levels <= 16 && u16(63) <= 1);
    check(axc >= u32(12) && axc + 8 + 4 * count <= input.byteLength && u16(axc + 6) === 93);
    check(image >= u32(12) && count <= 65536 && Number.isInteger(perLevel) && perLevel > 0 && (frames * faces) % perLevel === 0);
    let pos = image, total = 0;
    const parts: { offset: number; size: number; decoded: number }[] = [];
    for (let level = levels - 1; level >= 0; level--) {
        const one = imageFormatCalcLevelSize(format, Math.max(1, width >>> level), Math.max(1, height >>> level), 1);
        const decoded = one * frames * faces / perLevel;
        total += decoded * perLevel;
        check(total <= 128 * 1024 * 1024 && Number.isInteger(decoded));
        for (let j = 0; j < perLevel; j++) {
            const size = u32(axc + 8 + 4 * parts.length);
            check(size >= 6 && pos + size <= input.byteLength && decoded <= size * 32768);
            check(frameSize(input.createDataView(pos, size)) === decoded);
            parts.push({ offset: pos, size, decoded });
            pos += size;
        }
    }
    // Only the image resource is consumed by the renderer. Leave any original
    // thumbnail, compression table or extra metadata out of the new header.
    const out = new Uint8Array(88 + total);
    out.set(input.createTypedArray(Uint8Array, 0, 80));
    const header = new DataView(out.buffer);
    header.setUint32(8, 5, true);
    header.setUint32(12, 88, true);
    header.setUint32(68, 1, true);
    header.setUint32(80, 0x30, true);
    header.setUint32(84, 88, true);
    pos = 88;
    for (const { offset, size, decoded } of parts) {
        const bytes = input.createTypedArray(Uint8Array, offset, size);
        const dest = out.subarray(pos, pos + decoded);
        check(decompress(bytes, dest) === dest);
        pos += decoded;
    }
    return new ArrayBufferSlice(out.buffer);
}
