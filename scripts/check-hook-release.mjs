// Read-only: compare trusted release inputs as bytes; never run installer code.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const hash = data => createHash('sha256').update(data).digest('hex');
export function verify(sh, standalone, govern, decide, version) {
  const failures = [];
  const check = (ok, name) => { if (!ok) failures.push(name); };
  const body = marker => sh.match(new RegExp(`<< '${marker}'\\n([\\s\\S]*?\\n)${marker}\\n`))?.[1];
  check(/^\d+\.\d+\.\d+$/.test(version) && govern.includes(`const PLUGIN_VERSION = "${version}";`), 'upstream version');
  check(sh.match(/^# Plugin ([\d.]+):[^\n]*\nACP_PIN_GOVERN_REF="[a-f0-9]{40}"$/m)?.[1] === version, 'plugin version / pin');
  check(sh.match(/^ACP_PIN_GOVERN_SHA="([a-f0-9]{64})"$/m)?.[1] === hash(govern), 'hook checksum');
  check(body('GOVERN') === govern, 'bundled hook');
  check(body('DECIDE') === decide, 'embedded engine');
  check(standalone === decide, 'standalone engine');
  if (failures.length) throw Error(`Release differs from plugin ${version}: ${failures.join(', ')}`);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [, , root, candidate] = process.argv;
  const read = path => readFileSync(path, 'utf8');
  const decide = read(join(root, 'bin/decide.mjs'));
  const version = JSON.parse(read(join(root, 'plugin.json'))).version;
  // Before the website deploy, check the proposed source against the same
  // requirements. The publish job always runs against the actual mirror.
  const sh = read(join(candidate ?? '.', 'install.sh'));
  if (candidate) {
    const checksum = read(join(candidate, '_data/install.yml')).match(/^sha256: ([a-f0-9]{64})$/m)?.[1];
    if (hash(sh) !== checksum) throw Error('Candidate installer checksum mismatch');
  }
  verify(sh, candidate ? decide : read('decide.mjs'), read(join(root, 'bin/govern.mjs')), decide, version);
  console.log(`${candidate ? 'Website candidate' : 'Release mirror'} matches plugin ${version}`);
}
