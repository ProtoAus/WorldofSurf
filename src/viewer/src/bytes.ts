// Reading untrusted files. Everything is a Uint8Array over the bytes it came in;
// a DataView made from it throws on any read outside them, and part() does the
// same for a range. No reader may trust a count or an offset without one of these.
export type Bytes = Uint8Array<ArrayBuffer>;

export class BadFile extends Error {}

export function need(ok: boolean, why: string): asserts ok {
    if (!ok) throw new BadFile(why);
}

export function viewOf(b: Bytes): DataView {
    return new DataView(b.buffer, b.byteOffset, b.byteLength);
}

export function part(b: Bytes, offset: number, length: number): Bytes {
    need(offset >= 0 && length >= 0 && offset + length <= b.length, 'the file is damaged or incomplete');
    return b.subarray(offset, offset + length);
}

// A NUL-terminated name of at most `max` bytes, Latin-1: map compilers wrote
// whatever code page their author used, and only equality matters here.
export function cstring(b: Bytes, offset: number, max = 512): string {
    let s = '';
    for (let i = offset; i < b.length && i < offset + max && b[i] !== 0; i++) s += String.fromCharCode(b[i]);
    return s;
}

export function text(b: Bytes): string {
    return new TextDecoder().decode(b);
}
