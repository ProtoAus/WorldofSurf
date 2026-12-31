// Most Source maps end with an uncompressed ZIP lump. All geometry, lightmaps
// and entities are then in the prefix. Never use a partial archive or request
// the map twice. Other layouts keep the normal complete-file path.
const HEADER = 8 + 64 * 16 + 4;
const PAK = 40;

export function geometryEnd(header: DataView, total: number): number | null {
    if (header.byteLength < HEADER || header.getUint32(0, true) !== 0x50534256) return null;
    const pk = 8 + 16 * PAK;
    const start = header.getUint32(pk, true);
    const size = header.getUint32(pk + 4, true);
    if (start < HEADER || size < 22 || start + size !== total ||
        header.getUint32(pk + 8, true) || header.getUint32(pk + 12, true)) return null;
    for (let i = 0; i < 64; i++) {
        if (i === PAK) continue;
        const offset = header.getUint32(8 + 16 * i, true), length = header.getUint32(12 + 16 * i, true);
        if (length && (offset < HEADER || offset + length > start)) return null;
    }
    return start;
}

export async function readMap(response: Response, total: number, progress: (bytes: number) => void,
        geometry: (bytes: ArrayBuffer, end: number) => void): Promise<ArrayBuffer> {
    if (!response.body) return response.arrayBuffer();
    // Only preallocate a bounded, known-length transfer. A compressed response's
    // decoded byte count can differ from Content-Length; never truncate it.
    const bytes = total >= HEADER && total <= 256 * 1024 * 1024 && !response.headers.has('content-encoding')
        ? new Uint8Array(total) : null;
    if (!bytes) {
        // Unknown size, HTTP compression or a very large map: let the browser
        // assemble the contiguous buffer instead of retaining JS chunks plus a Blob.
        let got = 0;
        const meter = new TransformStream<Uint8Array, Uint8Array>({ transform(chunk, controller) {
            got += chunk.byteLength;
            progress(got);
            controller.enqueue(chunk);
        }});
        return new Response(response.body.pipeThrough(meter)).arrayBuffer();
    }
    const reader = response.body.getReader();
    const started = performance.now();
    let got = 0, end: number | null | undefined;
    while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        if (got + value.length > bytes.length) {
            // A CORS response can hide Content-Encoding. Keep the decoded
            // bytes already read, and fall back to ordinary stream assembly.
            const chunks: BlobPart[] = [bytes.subarray(0, got), value as Uint8Array<ArrayBuffer>];
            got += value.length;
            progress(got);
            while (true) {
                const next = await reader.read();
                if (next.done) return new Blob(chunks).arrayBuffer();
                chunks.push(next.value as Uint8Array<ArrayBuffer>);
                got += next.value.length;
                progress(got);
            }
        }
        bytes.set(value, got);
        got += value.length;
        progress(got);
        if (end === undefined && got >= HEADER) end = geometryEnd(new DataView(bytes.buffer), total);
        if (end != null && got >= end) {
            // Skip the extra scene on fast connections and near-complete files.
            const remaining = (performance.now() - started) * (total - got) / got;
            if (remaining > 350) geometry(bytes.buffer, end);
            end = null;
        }
    }
    if (got !== total) throw new Error('incomplete map download');
    return bytes.buffer;
}
