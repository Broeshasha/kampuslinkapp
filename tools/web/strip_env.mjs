// Advisor 19 Dec: the website must never ship a .env file.
// Deletes every file named ".env" (or ".env.*") under build/web, then FAILS (exit 1) if any is still there.
// Runs after `flutter build web` (tools/web/build_web.sh) and again before every wrangler upload (wrangler.jsonc).
import { readdirSync, rmSync, existsSync } from 'node:fs';
import { join } from 'node:path';

const root = process.argv[2] || 'build/web';
const isEnv = (name) => name === '.env' || name.startsWith('.env.');

function walk(dir, out = []) {
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const p = join(dir, e.name);
    if (e.isDirectory()) walk(p, out);
    else if (isEnv(e.name)) out.push(p);
  }
  return out;
}

if (!existsSync(root)) {
  console.error(`strip_env: ${root} does not exist (build first)`);
  process.exit(1);
}
for (const p of walk(root)) rmSync(p, { force: true });
const left = walk(root);
if (left.length) {
  console.error(`strip_env: FAILED, still there: ${left.join(', ')}`);
  process.exit(1);
}
console.log(`strip_env: OK, no .env file under ${root}`);
