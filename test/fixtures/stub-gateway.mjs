import { writeFileSync } from 'node:fs';
import { join } from 'node:path';

// The canonical hook only permits HTTP via a file in the throwaway HOME.
// Keep ACP_API_BASE for the legacy fallback. Never inherit developer credentials.
export function stubEnv(home, base, extra = {}) {
  const url = new URL(base);
  if (url.protocol !== 'http:' || url.hostname !== [127,0,0,1].join('.') || !url.port || url.origin !== base) {
    throw Error('Expected local stub gateway');
  }
  writeFileSync(join(home, '.acp', 'dev_base_override'), `${base}\n`, { flag: 'wx', mode: 0o600 });
  // Emulate a launcher session, not an unpriced plain CLI session.
  return { PATH: process.env.PATH, ...extra, HOME: home, ACP_KEY: 'test-token', ACP_BEARER_TOKEN: 'test-token',
    ACP_API_BASE: base, ACP_LOCAL: '', ACP_STUB_ORIGIN: base,
    NODE_OPTIONS: `--import=${new URL('./stub-fetch.mjs', import.meta.url).href}` };
}
