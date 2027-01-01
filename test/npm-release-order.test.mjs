import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { requireNewer } from '../scripts/check-npm-version.mjs';

test('all installer tags share one non-cancelling publish job lock', () => {
  const workflow = readFileSync(new URL('../.github/workflows/publish-install.yml', import.meta.url), 'utf8');
  const job = workflow.split(/^  publish:\s*$/m)[1].split(/^  [\w-]+:\s*$/m)[0];
  assert.match(job, /^    concurrency:\n      group: acp-install-npm-publish\n      cancel-in-progress: false$/m);
  assert.match(job, /npm view .*dist-tags.latest --prefer-online[\s\S]+check-npm-version.mjs "\$latest"[\s\S]+npm publish --provenance/);
});

test('overlapping releases cannot move latest backwards in either execution order', () => {
  for (const order of [['0.1.9', '0.1.10'], ['0.1.10', '0.1.9']]) {
    let latest = '0.1.8';
    for (const version of order) {
      if (latest === '0.1.10') assert.throws(() => requireNewer(version, latest), /newer/);
      else { requireNewer(version, latest); latest = version; }
    }
    assert.equal(latest, '0.1.10');
  }
});

test('reject missing, malformed, prerelease, duplicate and older tags', () => {
  for (const version of [undefined, '', '0.1.03', '1.0.0-rc.1', '0.1.5', '0.0.99']) {
    assert.throws(() => requireNewer(version, '0.1.5'));
  }
  assert.throws(() => requireNewer('0.1.5', undefined));
});
