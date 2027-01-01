// Preload only in fixture child processes. Fail the test even if the hook
// would otherwise catch the network error and return an allow verdict.
const originalFetch = globalThis.fetch;
globalThis.fetch = (input, init) => {
  const url = new URL(input?.url ?? input);
  if (url.origin !== process.env.ACP_STUB_ORIGIN) {
    console.error('Unexpected fetch outside the test gateway');
    process.exit(70);
  }
  return originalFetch(input, { ...init, redirect: 'error' });
};
