// Mouse, touch and keys on the canvas, gathered between two frames.
export class Input {
    public buttons = 0;         // of the pointer that went down on the canvas
    public dx = 0;
    public dy = 0;
    public wheel = 0;
    private keys = new Set<string>();
    private pointer = -1;
    private x = 0;
    private y = 0;

    constructor(canvas: HTMLCanvasElement) {
        canvas.style.touchAction = 'none';
        canvas.addEventListener('pointerdown', (e) => {
            if (this.pointer >= 0) return;
            this.pointer = e.pointerId;
            this.buttons = e.pointerType === 'mouse' ? e.buttons : 1;
            this.x = e.clientX;
            this.y = e.clientY;
            canvas.setPointerCapture(e.pointerId);
        });
        canvas.addEventListener('pointermove', (e) => {
            if (e.pointerId !== this.pointer) return;
            this.dx += e.clientX - this.x;
            this.dy += e.clientY - this.y;
            this.x = e.clientX;
            this.y = e.clientY;
            if (e.pointerType === 'mouse') this.buttons = e.buttons;
        });
        const up = (e: PointerEvent) => {
            if (e.pointerId !== this.pointer) return;
            this.pointer = -1;
            this.buttons = 0;
        };
        canvas.addEventListener('pointerup', up);
        canvas.addEventListener('pointercancel', up);
        canvas.addEventListener('wheel', (e) => { this.wheel += e.deltaY; e.preventDefault(); }, { passive: false });
        window.addEventListener('keydown', (e) => {
            const t = e.target as HTMLElement | null;
            if (e.ctrlKey || e.metaKey || e.altKey || t?.closest?.('input, select, textarea')) return;
            this.keys.add(e.code);
        });
        window.addEventListener('keyup', (e) => this.keys.delete(e.code));
        window.addEventListener('blur', () => this.keys.clear());
    }

    public down(code: string): boolean { return this.keys.has(code); }
    public afterFrame(): void { this.dx = this.dy = this.wheel = 0; }
}
