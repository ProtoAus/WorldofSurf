import { Pose } from './playback.js';
import { Fit, Rec } from './rec.js';

// An overhead view of the recording, not map geometry. Build the path once;
// keep teleports as breaks and bound the work the canvas does each frame.
export class RoutePreview {
    private path = new Path2D();
    private x = 0;
    private y = 0;
    private spanX = 1;
    private spanY = 1;

    constructor(rec: Rec) {
        let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
        let active = false;
        const stride = Math.max(1, Math.ceil(rec.n / 4000));
        for (let i = 0; i < rec.n; i++) {
            const x = rec.o[3 * i], y = -rec.o[3 * i + 1];
            minX = Math.min(x, minX); maxX = Math.max(x, maxX);
            minY = Math.min(y, minY); maxY = Math.max(y, maxY);
            if (i % stride === 0 || !active || i === rec.n - 1 || rec.fit[i] === Fit.Snap) {
                if (active) this.path.lineTo(x, y); else this.path.moveTo(x, y);
            }
            active = rec.fit[i] !== Fit.Snap;
        }
        this.x = (minX + maxX) / 2; this.y = (minY + maxY) / 2;
        this.spanX = Math.max(1, maxX - minX); this.spanY = Math.max(1, maxY - minY);
    }

    public draw(g: CanvasRenderingContext2D, w: number, h: number, pose: Pose): void {
        if (w <= 0 || h <= 0) return;
        const scale = Math.min(w * 0.88 / this.spanX, h * 0.62 / this.spanY, 8);
        g.save();
        g.translate(w / 2 - this.x * scale, h / 2 - this.y * scale);
        g.scale(scale, scale);
        g.strokeStyle = '#8fd4ff';
        g.lineWidth = 2 / scale;
        g.lineJoin = 'round';
        g.stroke(this.path);
        g.beginPath();
        g.arc(pose.x, -pose.y, 6 / scale, 0, 2 * Math.PI);
        g.fillStyle = '#fff3ae';
        g.fill();
        g.restore();
    }
}
