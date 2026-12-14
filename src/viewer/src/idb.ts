// The viewer's one IndexedDB database: remembered folders (handles.ts) and the
// per-entry records of what store.ts keeps. One record per key, so two tabs
// writing at once each change only their own entries.

const DB = 'ftesurf-viewer';
export const FOLDERS = 'folders', META = 'meta';

let db: Promise<IDBDatabase> | null = null;

function open(): Promise<IDBDatabase> {
    db ??= new Promise((res, rej) => {
        const q = indexedDB.open(DB, 2);
        q.onupgradeneeded = () => {
            for (const s of [FOLDERS, META])
                if (!q.result.objectStoreNames.contains(s)) q.result.createObjectStore(s);
        };
        q.onsuccess = () => res(q.result);
        q.onerror = () => rej(q.error);
        q.onblocked = () => rej(new Error('IndexedDB blocked'));
    });
    db.catch(() => { db = null; });
    return db;
}

export function idb<T>(os: string, mode: IDBTransactionMode, f: (s: IDBObjectStore) => IDBRequest<T>): Promise<T> {
    return open().then((d) => new Promise<T>((res, rej) => {
        const r = f(d.transaction(os, mode).objectStore(os));
        r.onsuccess = () => res(r.result);
        r.onerror = () => rej(r.error);
    }));
}

// Every [key, value] whose key starts with `prefix`.
export function idbEntries<T>(os: string, prefix: string): Promise<[string, T][]> {
    return open().then((d) => new Promise((res, rej) => {
        // Only small metadata rows, never texture bytes. One transaction gives
        // both arrays the same ordered snapshot without a task per asset.
        const tx = d.transaction(os, 'readonly');
        const store = tx.objectStore(os);
        const range = IDBKeyRange.bound(prefix, prefix + '￿');
        const keys = store.getAllKeys(range), values = store.getAll(range);
        tx.oncomplete = () => res(keys.result.map((key, i) => [String(key), values.result[i] as T]));
        tx.onabort = () => rej(tx.error);
    }));
}
