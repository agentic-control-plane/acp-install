import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const checker = fileURLToPath(new URL('../scripts/assert-windows-install.mjs', import.meta.url));

test('Windows check requires the current existing-key summary, not a generic success message', t => {
  const home = mkdtempSync(join(tmpdir(), 'acp-summary-test-'));
  t.after(() => rmSync(home, {recursive: true, force: true}));
  mkdirSync(join(home, '.acp'));
  mkdirSync(join(home, '.claude'));
  writeFileSync(join(home, '.acp', 'govern.mjs'), '// fixture only\n'.repeat(100));
  const entry = [{hooks:[{command:'node ~/.acp/govern.mjs'}]}];
  writeFileSync(join(home, '.claude', 'settings.json'), JSON.stringify({hooks:{PreToolUse:entry, PostToolUse:entry}}));
  const file = join(home, 'install.log');
  const run = text => {
    writeFileSync(file, text);
    return spawnSync(process.execPath, [checker, file, '0'], {encoding:'utf8', env:{...process.env, HOME:home, USERPROFILE:home}});
  };
  const start = '[Claude Code] hooks + MCP registered directly\r\nKeeping the existing key.\r\n';
  const summary = 'ACP setup summary\r\nHooks installed for: Cursor, Claude Code, Codex\r\nActivity not verified. Run a tool.';
  const pass = run(start + summary);
  assert.equal(pass.status, 0, pass.stdout + pass.stderr);
  for (const text of ['', start + "You're all set", start + summary.replace('Claude Code', 'pi'), start + summary.replace('Activity not verified.', ''), start.replace('Keeping the existing key.', '') + summary]) {
    assert.equal(run(text).status, 1);
  }
});
