import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { verify } from '../scripts/check-hook-release.mjs';

const version = '1.2.3';
const govern = `const PLUGIN_VERSION = "${version}";\n`;
const decide = 'engine\n';
const sha = createHash('sha256').update(govern).digest('hex');
const sh = `# Plugin ${version}: test
ACP_PIN_GOVERN_REF="${'a'.repeat(40)}"
ACP_PIN_GOVERN_SHA="${sha}"
cat << 'DECIDE'
${decide}DECIDE
cat << 'GOVERN'
${govern}GOVERN
`;
const check = (text, engine = decide) => verify(text, engine, govern, decide, version);
test('matching release passes', () => check(sh));
for (const [field, before, after] of [
  ['plugin version', version, '1.2.2'], ['hook checksum', sha, '0'.repeat(64)],
  ['bundled hook', govern, 'old\n'], ['embedded engine', decide, 'old\n'],
]) test(`rejects stale ${field}`, () => assert.throws(() => check(sh.replace(before, after)), new RegExp(field)));
test('rejects stale standalone engine', () => assert.throws(() => check(sh, 'old\n'), /standalone engine/));
