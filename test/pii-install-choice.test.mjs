// The installer's personal data question (step 1c) and its report field.
//
// Extracts the exact shell install.sh runs (the beacon's state lines,
// _acp_report, _acp_pii_step and _acp_pii_summary, verbatim) and runs it with
// a fake `curl` that records the report body. The step takes the terminal it
// reads from as an argument (install.sh passes /dev/tty), so a file stands in
// for the terminal here: its first line is what the person typed.
//
// Pinned:
//   - Enter means yes; n / no means off
//   - no terminal, --all and --only ask nothing and report "pii":"on"
//   - ACP_PII=on|off answers without asking
//   - the report body is valid JSON in every case
//   - the safety-floor field is built exactly as before
//   - the end-of-install line names /acp-pii, and does not claim a change
//     when the run kept a key that was already there

import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, writeFileSync, mkdtempSync, mkdirSync, chmodSync, existsSync, rmSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { tmpdir } from "node:os";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const SH = readFileSync(join(ROOT, "install.sh"), "utf8");
const LINES = SH.split("\n");

// From the floor's state lines through the end of _acp_pii_summary.
function extractBeacon() {
  const s = LINES.findIndex((l) => /^_ACP_FLOOR_ENV=/.test(l));
  assert.ok(s !== -1, "floor state lines not found in install.sh");
  const f = LINES.findIndex((l, i) => i > s && /^_acp_pii_summary\(\) \{/.test(l));
  assert.ok(f !== -1, "_acp_pii_summary not found in install.sh");
  const e = LINES.findIndex((l, i) => i > f && /^}$/.test(l));
  assert.ok(e !== -1, "end of _acp_pii_summary not found in install.sh");
  const src = LINES.slice(s, e + 1).join("\n");
  for (const fn of ["_acp_report() {", "_acp_pii_step() {", "_acp_pii_summary() {"]) {
    assert.ok(src.includes(`\n${fn}`), `${fn} missing from the extracted block`);
  }
  return src;
}
const BEACON = extractBeacon();

// opts: typed (string the "terminal" holds; undefined = no terminal),
//       env (extra environment), only (ACP_ONLY as the flag parser leaves it),
//       floor (what the floor step set), summary (reused|new)
function run(opts = {}) {
  const dir = mkdtempSync(join(tmpdir(), "acp-pii-"));
  try {
    const bin = join(dir, "bin");
    mkdirSync(bin);
    const bodyFile = join(dir, "body.json");
    writeFileSync(
      join(bin, "curl"),
      '#!/bin/sh\nwhile [ $# -gt 0 ]; do\n  if [ "$1" = "-d" ]; then printf \'%s\' "$2" > "$CURL_BODY_FILE"; fi\n  shift\ndone\nexit 0\n',
    );
    chmodSync(join(bin, "curl"), 0o755);
    const tty = join(dir, "tty");
    if (opts.typed !== undefined) writeFileSync(tty, opts.typed);
    const script = join(dir, "case.sh");
    writeFileSync(
      script,
      [
        "#!/bin/bash",
        "set -e",
        "LOCAL_MODE=false",
        'API_BASE="http://127.0.0.1:9"',
        `CREDS_FILE="${join(dir, "credentials")}"`,
        'ACP_INSTALLER_REV="test"',
        'ACP_STEP="done"',
        '_ACP_FAIL_AT=""',
        "_ACP_REPORTED=false",
        'TARGETS="Claude Code + Cursor"',
        'ACP_ONLY="$TEST_ONLY"',
        BEACON,
        'ACP_FLOOR="$TEST_FLOOR"',
        `_acp_pii_step "${tty}"`,
        "_acp_report completed 0 >/dev/null",
        'echo ""',
        '_acp_pii_summary "$TEST_SUMMARY"',
        "",
      ].join("\n"),
    );
    const env = { ...process.env };
    for (const k of ["ACP_PII", "ACP_FLOOR", "ACP_NO_REPORT", "ACP_ONLY"]) delete env[k];
    Object.assign(env, {
      PATH: `${bin}:/usr/bin:/bin`,
      CURL_BODY_FILE: bodyFile,
      TEST_ONLY: opts.only ?? "",
      TEST_FLOOR: opts.floor ?? "",
      TEST_SUMMARY: opts.summary ?? "new",
      ...(opts.env ?? {}),
    });
    const r = spawnSync("/bin/bash", [script], { encoding: "utf8", env });
    assert.equal(r.status, 0, r.stderr);
    assert.ok(existsSync(bodyFile), "no install report was sent");
    const raw = readFileSync(bodyFile, "utf8");
    let body;
    assert.doesNotThrow(() => { body = JSON.parse(raw); }, `report body is not valid JSON: ${raw}`);
    return { out: r.stdout, raw, body };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

const PROMPT = "Remove personal data before the model sees it? (Y/n)";

test("Enter means yes: asked, and the report carries pii on", () => {
  const r = run({ typed: "\n" });
  assert.ok(r.out.includes(PROMPT), r.out);
  assert.equal(r.body.pii, "on");
  assert.match(r.out, /Personal data removal: on\. Change it any time with \/acp-pii off\./);
});

test("y, yes and anything that is not a no keep it on", () => {
  for (const typed of ["y\n", "Yes\n", "maybe\n", ""]) {
    const r = run({ typed });
    assert.ok(r.out.includes(PROMPT), `typed ${JSON.stringify(typed)}`);
    assert.equal(r.body.pii, "on", `typed ${JSON.stringify(typed)}`);
  }
});

test("an explicit no reports pii off", () => {
  for (const typed of ["n\n", "N\n", "no\n", " No \n"]) {
    const r = run({ typed });
    assert.ok(r.out.includes(PROMPT), `typed ${JSON.stringify(typed)}`);
    assert.equal(r.body.pii, "off", `typed ${JSON.stringify(typed)}`);
    assert.match(r.out, /Personal data removal: off\. Change it any time with \/acp-pii on\./);
  }
});

test("no terminal: nothing is asked and the report still says pii on", () => {
  const r = run({});
  assert.ok(!r.out.includes("(Y/n)"), r.out);
  assert.equal(r.body.pii, "on");
  assert.match(r.raw, /"pii":"on"/);
  assert.match(r.out, /Personal data removal: on\./);
});

test("--all and --only ask nothing and report pii on, even with a terminal", () => {
  for (const only of ["all", "claude-code,cursor"]) {
    const r = run({ typed: "n\n", only });
    assert.ok(!r.out.includes("(Y/n)"), `ACP_ONLY=${only}: ${r.out}`);
    assert.equal(r.body.pii, "on", `ACP_ONLY=${only}`);
  }
});

test("ACP_PII=off skips the question and reports off", () => {
  for (const typed of [undefined, "\n", "y\n"]) {
    const r = run({ typed, env: { ACP_PII: "off" } });
    assert.ok(!r.out.includes("(Y/n)"), r.out);
    assert.equal(r.body.pii, "off");
  }
  assert.equal(run({ only: "all", env: { ACP_PII: "off" } }).body.pii, "off");
});

test("ACP_PII=on skips the question and reports on", () => {
  const r = run({ typed: "n\n", env: { ACP_PII: "on" } });
  assert.ok(!r.out.includes("(Y/n)"), r.out);
  assert.equal(r.body.pii, "on");
});

test("an ACP_PII value that is not on or off is ignored: the question is asked", () => {
  const r = run({ typed: "n\n", env: { ACP_PII: "false" } });
  assert.ok(r.out.includes(PROMPT), r.out);
  assert.equal(r.body.pii, "off");
  assert.equal(run({ env: { ACP_PII: "0" } }).body.pii, "on");
});

test("the rest of the report body is unchanged and pii is its last field", () => {
  const r = run({ typed: "\n" });
  assert.deepEqual(Object.keys(r.body), ["outcome", "exit_code", "step", "installer", "version", "os", "arch", "harnesses", "env", "detail", "pii"]);
  assert.equal(r.body.outcome, "completed");
  assert.equal(r.body.exit_code, 0);
  assert.equal(r.body.harnesses, "claude-code,cursor");
});

test("the floor field behaves as before: absent unless the floor step set it", () => {
  // ACP_FLOOR in the environment is only a request; it never reaches the body.
  const untouched = run({ env: { ACP_FLOOR: "off" } });
  assert.ok(!("floor" in untouched.body), untouched.raw);
  assert.equal(untouched.body.pii, "on");
  for (const floor of ["on", "off"]) {
    const r = run({ typed: "n\n", floor });
    assert.equal(r.body.floor, floor);
    assert.equal(r.body.pii, "off");
    assert.match(r.raw, new RegExp(`"detail":"","floor":"${floor}","pii":"off"}$`));
  }
});

test("the floor question and its field are still in install.sh, word for word", () => {
  assert.ok(SH.includes('printf "  Keep the safety floor on? (Y/n) "'));
  assert.ok(SH.includes('printf "  Turn the safety floor off for this workspace? (y/N) "'));
  assert.ok(SH.includes('case "$_floor_reply" in n|no) ACP_FLOOR=off ;; *) ACP_FLOOR=on ;; esac'));
  assert.ok(SH.includes('case "$_floor_reply" in y|yes) ACP_FLOOR=off ;; *) ACP_FLOOR=on ;; esac'));
  assert.ok(SH.includes('case "$ACP_FLOOR" in on|off) floor_field=",\\"floor\\":\\"$ACP_FLOOR\\"" ;; esac'));
});

test("a run that kept an existing key says the workspace keeps its setting", () => {
  for (const typed of ["\n", "n\n"]) {
    const r = run({ typed, summary: "reused" });
    const line = r.out.split("\n").filter((l) => l.includes("/acp-pii")).pop();
    assert.match(line, /Your workspace keeps its current setting/);
    assert.match(line, /\/acp-pii off \(or on\)/);
    assert.doesNotMatch(line, /removal: (on|off)/);
  }
});

test("install.sh asks right after the floor question, from /dev/tty, and not in --local", () => {
  const floorEnd = SH.indexOf("Safety floor off for this workspace. Turn it back on any time");
  const call = SH.indexOf('  if [ "$LOCAL_MODE" != true ]; then\n    _acp_pii_step /dev/tty\n  fi\n');
  const gate = SH.indexOf("# The gate reaches every install block below");
  assert.ok(floorEnd !== -1 && call !== -1 && gate !== -1, "step 1c markers not found");
  assert.ok(floorEnd < call && call < gate, "the personal data question must sit between the floor question and the gate");
  assert.equal(SH.split("_acp_pii_step /dev/tty").length - 1, 1, "asked exactly once");
});

test("both endings print the line: reused key on a re-run, fresh or kept key at the end", () => {
  assert.match(SH, /\n    _acp_pii_summary reused\n    echo ""\n    # Hooks were rewritten with the existing key/);
  assert.match(
    SH,
    /if \[ -n "\$CREDS_BEFORE" \] && \[ "\$\(cat "\$CREDS_FILE" 2>\/dev\/null \|\| true\)" = "\$CREDS_BEFORE" \]; then\n    _acp_pii_summary reused\n  else\n    _acp_pii_summary new\n  fi/,
  );
});
