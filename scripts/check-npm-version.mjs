import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

// Run inside the shared publish concurrency group, after approval, so a
// delayed tag sees the version published by the previous job.
export function requireNewer(version, latest) {
  const stable = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/;
  if (!stable.test(version) || !stable.test(latest)) throw Error('Expected stable npm versions');
  const current = latest.split('.').map(BigInt);
  const next = version.split('.').map(BigInt);
  const i = next.findIndex((n, i) => n !== current[i]);
  if (i < 0 || next[i] < current[i]) throw Error(`${version} must be newer than latest (${latest})`);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const pkg = new URL('../packages/install/package.json', import.meta.url);
  requireNewer(JSON.parse(readFileSync(pkg, 'utf8')).version, process.argv[2]);
}
