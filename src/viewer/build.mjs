// Builds surfd/web/watch.js, the board's 3D run viewer, from src/entry.ts.
//   node build.mjs           minified, the file surfd serves
//   node build.mjs --dev     with an inline source map, for local debugging
//   node build.mjs --out F   somewhere else
import { build } from 'esbuild';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const at = process.argv.indexOf('--out');
const out = at > 0 ? path.resolve(process.argv[at + 1]) : path.join(here, '..', '..', 'surfd', 'web', 'watch.js');
const dev = process.argv.includes('--dev');
const licence = (name, file = 'LICENSE') => `/*! ${name}\n${readFileSync(path.join(here, 'node_modules', name, file), 'utf8')}*/`;

await build({
    entryPoints: [path.join(here, 'src', 'entry.ts')],
    outfile: out,
    bundle: true,
    format: 'iife',
    target: 'es2022',
    minify: !dev,
    sourcemap: dev ? 'inline' : false,
    legalComments: 'none',
    footer: { js: [licence('fflate'), licence('fzstd'), licence('gl-matrix', 'LICENSE.md')].join('\n') },
    logLevel: 'warning',
});

const bytes = readFileSync(out);
console.log(`${path.relative(process.cwd(), out)}: ${bytes.length} bytes, sha256 ${createHash('sha256').update(bytes).digest('hex').slice(0, 16)}`);
