// The bundle's start. On the page it runs the viewer; loaded as a worker by the page
// itself it only unpacks LZMA (archive/unpacker.ts). main.ts is evaluated on import, so
// a worker never touches the document.
import { serve, useWorkers } from './archive/unpacker.js';

if (typeof document === 'undefined') serve();
else {
    useWorkers((document.currentScript as HTMLScriptElement | null)?.src ?? null);
    void import('./main.js');
}
