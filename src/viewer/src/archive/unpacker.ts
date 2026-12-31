// LZMA off the page's thread. The workers run this same bundle (the page's CSP allows
// scripts from the site only, so no blob: worker); main.ts sees it is in one and calls
// serve(). Without workers (a test, an old browser) the work is done in place.
import { Bytes } from '../bytes.js';
import { lzmaDecode, lzmaProps } from './lzma.js';

interface Job { id: number; stream: Bytes; props: Bytes; size: number }
interface Reply { id: number; bytes?: Bytes; error?: string }
interface Waiting { resolve: (b: Bytes) => void; reject: (e: Error) => void; job: Job }

const SMALL = 32 * 1024;        // not worth the trip
const LIMIT = 4;

let script: string | null = null;
const idle: Worker[] = [];
const queue: Waiting[] = [];
const running = new Map<number, Waiting>();
let workers = 0, nextId = 0, broken = false;

// The URL of the running bundle: only known while its script tag executes.
export function useWorkers(url: string | null): void { script = url; }

function pump(): void {
    while (queue.length > 0) {
        let w = idle.pop();
        if (w === undefined) {
            if (script === null || broken || workers >= Math.min(LIMIT, Math.max(1, (navigator.hardwareConcurrency || 2) - 1))) break;
            try { w = new Worker(script); } catch { broken = true; break; }
            workers++;
            const worker = w;
            w.onmessage = (e: MessageEvent<Reply>) => {
                const done = running.get(e.data.id);
                running.delete(e.data.id);
                idle.push(worker);
                if (e.data.bytes !== undefined) done?.resolve(e.data.bytes);
                else done?.reject(new Error(e.data.error ?? 'could not unpack'));
                pump();
            };
            w.onerror = () => {         // the script could not load: do what it had, and the rest, here
                broken = true;
                for (const r of running.values()) queue.push(r);
                running.clear();
                pump();
            };
        }
        const next = queue.shift()!;
        running.set(next.job.id, next);
        w.postMessage(next.job, [next.job.stream.buffer]);
    }
    if (broken || script === null)
        for (const q of queue.splice(0)) {
            // A buffer already handed to a worker that died is gone.
            if (q.job.stream.byteLength === 0) { q.reject(new Error('could not unpack')); continue; }
            try { q.resolve(lzmaDecode(q.job.stream, lzmaProps(q.job.props), q.job.size)); } catch (e) { q.reject(e as Error); }
        }
}

export function unpackLzma(stream: Bytes, props: Bytes, size: number): Promise<Bytes> {
    if (script === null || broken || size < SMALL)
        return new Promise((resolve) => resolve(lzmaDecode(stream, lzmaProps(props), size)));
    return new Promise((resolve, reject) => {
        queue.push({ resolve, reject, job: { id: nextId++, stream: stream.slice(), props: props.slice(), size } });
        pump();
    });
}

export function serve(): void {
    const scope = self as unknown as { onmessage: (e: MessageEvent<Job>) => void; postMessage(m: Reply, t: Transferable[]): void };
    scope.onmessage = ({ data }) => {
        try {
            const bytes = lzmaDecode(data.stream, lzmaProps(data.props), data.size);
            scope.postMessage({ id: data.id, bytes }, [bytes.buffer]);
        } catch (e) {
            scope.postMessage({ id: data.id, error: (e as Error).message }, []);
        }
    };
}
