// A real browser with its graphics card for the tools here, on Windows and Linux.
// puppeteer-core is not a dependency of the viewer: PUPPETEER_DIR names a directory it is
// installed in. BROWSER=<path> picks another program, FF=1 Firefox.
import { existsSync, rmSync } from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';

const puppeteer = createRequire(path.join(process.env.PUPPETEER_DIR ?? '.', 'x.js'))('puppeteer-core');
const windows = process.platform === 'win32', firefox = !!process.env.FF;
const known = firefox
    ? ['C:/Program Files/Mozilla Firefox/firefox.exe', '/usr/bin/firefox']
    : ['C:/Program Files/Google/Chrome/Application/chrome.exe', 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
        '/usr/bin/chromium', '/usr/bin/google-chrome-stable', '/usr/bin/google-chrome'];

// `profile`: a directory that outlives the browser; without one a new one is made and removed.
export async function launch({ profile, uncapped = false } = {}) {
    const executablePath = process.env.BROWSER ?? known.find((p) => existsSync(p));
    if (executablePath === undefined) throw new Error('no browser found; set BROWSER');
    const dir = profile ?? path.join(process.env.TEMP ?? os.tmpdir(), `viewer-profile-${process.pid}-${Date.now()}`);
    const browser = await puppeteer.launch({
        browser: firefox ? 'firefox' : 'chrome', executablePath, headless: true, userDataDir: dir, dumpio: !!process.env.SHOT_DUMPIO,
        args: firefox ? [] : [`--use-angle=${windows ? 'd3d11' : 'gl'}`, '--enable-gpu', '--ignore-gpu-blocklist', '--window-size=1400,1000',
            ...(uncapped ? ['--disable-gpu-vsync', '--disable-frame-rate-limit'] : [])],
        defaultViewport: { width: 1400, height: 1000 },
    });
    return { browser, close: async () => {
        await browser.close();      // a stray headless browser holds its profile and memory
        if (profile === undefined) rmSync(dir, { recursive: true, force: true, maxRetries: 5 });
    } };
}
