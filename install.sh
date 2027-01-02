#!/bin/bash
set -e

# ─────────────────────────────────────────────────────────────────────
# Agentic Control Plane — Universal Installer
#
# Source:    https://github.com/agentic-control-plane/acp-install
# License:   MIT
# Docs:      https://agenticcontrolplane.com
# Support:   https://github.com/agentic-control-plane/acp-install/issues
#
# What this script will do on your machine:
#
#   1. Detect which AI clients are installed
#        Claude Code · Cursor · OpenAI Codex CLI · OpenClaw · GitHub Copilot
#
#   1b. SHOW YOU THAT LIST and ask which of them to govern, naming the
#       files each one touches, before writing anything at all. Enter
#       takes everything found; `n` writes nothing and exits.
#
#   1c. Safety floor: force-push, destructive SQL handed to a database
#       client, curl|sh and recursive deletes outside your project wait
#       for a person, in every harness above. New workspaces start with it
#       on; an existing workspace keeps the setting it has. With a
#       terminal you are asked "Keep the safety floor on? (Y/n)"; `n`
#       turns it off (back on any time from the console's Policies page).
#       Turning the floor off always needs a typed answer: with no
#       terminal (curl|bash in CI, an agent re-running this) this install
#       does not change it, and ACP_FLOOR=off only changes the question to "Turn the safety
#       floor off for this workspace? (y/N)", read from the terminal.
#       --all/--only skip the Y/n question. --local prints the floor line
#       and asks nothing. Only a typed answer is reported (step 7).
#
#   1d. Enforcement: with a terminal you are asked "Enforce the starter
#       rules, or only record them? (enforce/audit) [enforce]". The gateway
#       sets the starting mode; the answer can only move a brand-new
#       workspace to audit, and never changes any other. No terminal, an
#       agent run, --all/--only and --local ask nothing.
#       ACP_ENFORCEMENT=audit only changes the question to "Ask for audit
#       (record only) on this workspace? (y/N)" and needs a terminal.
#       Only a typed answer is reported, as `enforcement` (step 7).
#
#   2. Write ~/.acp/govern.mjs (the hook dispatcher script — shared across clients)
#
#   3. Register PreToolUse + PostToolUse hooks in each detected client's config:
#        ~/.claude/settings.json      (Claude Code)
#        ~/.cursor/hooks.json         (Cursor)
#        ~/.codex/hooks.json          (Codex CLI)
#        ~/.copilot/hooks/acp.json    (GitHub Copilot — CLI and VS Code agent mode)
#
#   4. For Codex specifically:
#        - Enable [features].codex_hooks = true in ~/.codex/config.toml
#        - Add [mcp_servers.acp] block so `acp_check` / `acp_status` are
#          available for explicit questions ("am I allowed to X?")
#        - Write ~/.codex/AGENTS.md section confirming hooks already
#          govern every tool call (Bash and non-Bash alike)
#
#   5. Open your browser to authenticate and provision an ACP workspace
#
#   6. Save the API key to ~/.acp/credentials (chmod 600)
#
#   7. Tell ACP whether the install finished: one POST to
#      $API_BASE/install/report with the outcome, the step that failed,
#      OS/arch, which clients were chosen, the safety floor answer if you
#      typed one (step 1c; `floor` is absent otherwise), and the exit code — tied to
#      your workspace if a key is already on this machine. No paths, no
#      file contents, no command output. Skipped in --local mode; opt
#      out with ACP_NO_REPORT=1.
#      The report also says whether a person, a coding agent or a script
#      ran the installer, and which agent when it names itself.
#      It also carries the Node.js version, whether Node.js reached ACP,
#      and, when the sign-in request failed, a short reason code (an HTTP
#      status or a network error code; never an address or a key).
#
#   8. Only on a network where Node.js cannot reach ACP but curl can (a
#      proxy set in macOS System Settings, or a company certificate): save
#      the proxy address and the company's certificates to
#      ~/.acp/network.json and ~/.acp/corp-ca.pem, so the hook can connect.
#      The installer reads the macOS System keychain, or names the Linux
#      system certificate bundle. It adds nothing to and removes nothing
#      from any keychain or system store, and writes nothing outside
#      ~/.acp. A network.json you wrote yourself is never replaced. The
#      report says only whether these files were written: no proxy
#      address, no certificate name, no path.
#
# Needs Node.js 18 or newer: the hook runs on it. The installer checks
# before it asks or writes anything, and stops (exit 1) when Node.js is
# missing or older, saying what to install.
#
# Usage:
#   curl -sf https://agenticcontrolplane.com/install.sh | bash
#
#   Skip the question (CI, or you already know what you want):
#     … | bash -s -- --all
#     … | bash -s -- --only=claude-code,cursor
#   With no terminal to ask on, the default is everything detected.
#   Run by a coding agent, or with no terminal, the installer asks nothing
#   and does not wait for the browser approval: it prints the link and the
#   code and exits, and `node ~/.acp/bin/acp-connect` saves the key once
#   the person has approved. An agent the installer can name sets up only
#   its own tool. Add --wait (or ACP_INSTALL_WAIT=1) to wait as a terminal
#   run does.
#   Exit codes of a run that does not wait: 0 when a key is already here,
#   or when an agent ran it and the approval is waiting for the person;
#   2 when a script ran it and there is no key yet (the same code a waiting
#   run ends with when it gets no key); 1 when an agent ran it and the
#   approval could not be started. The last line printed on stdout is
#   ACP_STATUS=connected, waiting_for_approval or error.
#   Exit codes of a run that waits:
#     0  key saved and checked
#     1  the install stopped before it finished, or ACP rejected
#        ACP_INSTALL_KEY (at the start or at the last check)
#     2  finished, but no key was saved
#     3  key saved, but Node.js on this machine cannot reach ACP — not protected yet
#
# Undo:
#   acp-uninstall        (removes every file listed below)
#
# Review the source before running:
#   curl -sf https://agenticcontrolplane.com/install.sh | less
#   github.com/agentic-control-plane/acp-install (mirror)
#
# ─────────────────────────────────────────────────────────────────────

# Everything below runs inside ONE brace group, closed by the final `}`.
# `curl | bash` feeds this script to bash on stdin, and bash executes it as
# it reads it. Any child that reads stdin (pipx, pip, hermes, dsh, npm, muse,
# claude...) then consumes the unread REST OF THE SCRIPT, and bash resumes
# at a random offset: harness canary 2026-10-08 printed the tail of the Muse
# fallback text and died with `syntax error near unexpected token fi` (exit 2)
# right after Hermes installed. A compound command is parsed in
# full before any of it runs, so by the time a child starts there is nothing
# left on stdin to steal. A truncated download is now a syntax error with no
# side effects, instead of a half-run install.
{

API_BASE="${ACP_API_BASE:-https://api.agenticcontrolplane.com}"
DASHBOARD_BASE="${ACP_DASHBOARD_BASE:-https://cloud.agenticcontrolplane.com}"
SITE_BASE="${ACP_SITE_BASE:-https://agenticcontrolplane.com}"
CONFIG_DIR="$HOME/.acp"
CREDS_FILE="$CONFIG_DIR/credentials"

# ── Local mode: no account, no cloud, nothing leaves your machine ──────
# Enable with:  curl -sf …/install.sh | bash -s -- --local   (or ACP_LOCAL=1)
LOCAL_MODE=false
for _a in "$@"; do case "$_a" in --local|--no-login) LOCAL_MODE=true ;; esac; done
[ "${ACP_LOCAL:-}" = "1" ] && LOCAL_MODE=true

# ── Update mode: refresh in place, never mint a key ─────────────────────
# What `acp-update` runs. Re-fetches govern.mjs, rewrites every launcher and
# hook registration and directive block for harnesses already detected on
# this machine, then stops before Step 2 (Authenticate) — no device flow,
# no prompt, ~/.acp/credentials is left exactly as it was.
UPDATE_MODE=false
for _a in "$@"; do case "$_a" in --update) UPDATE_MODE=true ;; esac; done

# ── Who is running this ───────────────────────────────────────────────
# Reported with the install outcome and the device-code request, so
# installs run by a coding agent can be counted. ran_by also decides
# whether the installer waits for the approval (the next block).
#   ran_by = agent   a coding agent's shell: one of the environment
#                    markers below, or --agent / --agent=<name>
#          = person  no marker, and a terminal is attached
#          = script  no marker and no terminal (CI, a pipe, a wrapper)
#   agent  = the agent's name when ran_by is agent, otherwise "none"
#   via    = npx when the npm package started this script, else direct
ACP_AGENT_SLUG=""
_ACP_AGENT_FLAG=false
for _a in "$@"; do case "$_a" in
  --agent) _ACP_AGENT_FLAG=true ;;
  --agent=*) _ACP_AGENT_FLAG=true
             ACP_AGENT_SLUG="$(printf '%s' "${_a#--agent=}" | LC_ALL=C tr 'A-Z' 'a-z' 2>/dev/null | LC_ALL=C tr -cd 'a-z0-9-' 2>/dev/null | cut -c1-32)" ;;
esac; done
if [ "$ACP_AGENT_SLUG" = "antigravity" ]; then ACP_AGENT_SLUG="agy"; fi
if [ "$ACP_AGENT_SLUG" = "none" ]; then ACP_AGENT_SLUG="other"; fi
if [ -n "$ACP_AGENT_SLUG" ]; then ACP_RAN_BY="agent"
elif [ "${CLAUDECODE:-}" = "1" ]; then ACP_RAN_BY="agent"; ACP_AGENT_SLUG="claude-code"
elif [ -n "${CODEX_THREAD_ID:-}" ] || [ "${CODEX_CI:-}" = "1" ]; then ACP_RAN_BY="agent"; ACP_AGENT_SLUG="codex"
elif [ "${OPENCODE:-}" = "1" ] || [ "${AI_AGENT:-}" = "opencode" ]; then ACP_RAN_BY="agent"; ACP_AGENT_SLUG="opencode"
elif [ "${QWEN_CODE:-}" = "1" ]; then ACP_RAN_BY="agent"; ACP_AGENT_SLUG="qwen-code"
elif [ "${GEMINI_CLI:-}" = "1" ]; then ACP_RAN_BY="agent"; ACP_AGENT_SLUG="gemini-cli"
elif [ "${ANTIGRAVITY_AGENT:-}" = "1" ]; then ACP_RAN_BY="agent"; ACP_AGENT_SLUG="agy"
elif [ "${AI_AGENT:-}" != "${AI_AGENT#claude-code}" ]; then ACP_RAN_BY="agent"; ACP_AGENT_SLUG="claude-code"
elif [ "${AGENT:-}" = "1" ] || [ -n "${AI_AGENT:-}" ] || [ "$_ACP_AGENT_FLAG" = true ]; then ACP_RAN_BY="agent"; ACP_AGENT_SLUG="other"
elif (: </dev/tty) 2>/dev/null; then ACP_RAN_BY="person"; ACP_AGENT_SLUG="none"
else ACP_RAN_BY="script"; ACP_AGENT_SLUG="none"
fi
if [ "${ACP_INSTALL_VIA:-}" = "npx" ]; then ACP_VIA="npx"; else ACP_VIA="direct"; fi
# Where it runs, for the install report: Claude Code on the web sets
# CLAUDE_CODE_REMOTE=true; CI systems set CI.
if [ "${CLAUDE_CODE_REMOTE:-}" = "true" ]; then ACP_ENV_KIND="cloud"; elif [ -n "${CI:-}" ]; then ACP_ENV_KIND="ci"; else ACP_ENV_KIND=""; fi

# ── Wait for the approval, or hand it over and stop ───────────────────
# A person at a terminal gets the interactive flow: the questions, then a
# wait of up to 300 seconds for the browser approval. Anything else (a
# coding agent's shell, CI, a pipe) asks nothing and does not wait: most
# of those show no output until the command exits. It writes the hooks,
# prints the approval link and the code, and exits; the person approves,
# and acp-connect saves the key. --wait or ACP_INSTALL_WAIT=1 brings the
# waiting flow back anywhere.
ACP_WAIT=false
for _a in "$@"; do case "$_a" in --wait) ACP_WAIT=true ;; esac; done
if [ "${ACP_INSTALL_WAIT:-}" = "1" ]; then ACP_WAIT=true; fi
if [ "$ACP_RAN_BY" != person ] && [ "$ACP_WAIT" != true ]; then ACP_NONBLOCK=true; else ACP_NONBLOCK=false; fi
# acp-connect talks only to https on agenticcontrolplane.com or a subdomain
# of it, or to this machine (127.0.0.1 or localhost). With any other
# address the second command could not finish the approval, so the run
# waits for it here instead. Host and port are compared exactly:
# https://agenticcontrolplane.com.example.org is not accepted. Only ever
# called from an `if`.
_acp_base_accepted() {
  local _scheme _host _port
  case "$1" in
    https://*) _scheme=https; _host="${1#https://}" ;;
    http://*) _scheme=http; _host="${1#http://}" ;;
    *) return 1 ;;
  esac
  _host="${_host%%[/?#]*}"
  case "$_host" in
    *:*) _port="${_host##*:}"; _host="${_host%:*}"
         case "$_port" in ''|*[!0-9]*) return 1 ;; esac ;;
  esac
  case "$_host" in ''|*[!a-z0-9.-]*) return 1 ;; esac
  case "$_host" in
    127.0.0.1|localhost) return 0 ;;
    agenticcontrolplane.com|*.agenticcontrolplane.com) if [ "$_scheme" = https ]; then return 0; fi ;;
  esac
  return 1
}
# Not with ACP_INSTALL_KEY: that run never waits for an approval (see below).
if [ "$ACP_NONBLOCK" = true ] && [ "$LOCAL_MODE" = false ] && [ "$UPDATE_MODE" = false ] && [ -z "${ACP_INSTALL_KEY:-}" ]; then
  if ! _acp_base_accepted "$API_BASE"; then
    ACP_NONBLOCK=false
    echo "  This ACP address is not one the connect command accepts, so the installer waits for the approval here."
  fi
fi
# caller = an agent the installer can name sets up only its own tool.
# all    = every tool found, whoever runs it.
ACP_AGENT_SCOPE="caller"
# Outcome reported when the run stops before a key exists.
ACP_PENDING_OUTCOME="pending"

# ── Install outcome beacon (step 7 in the header) ─────────────────────
# A failed install used to end on the user's machine with no trace on
# ours; the first we heard of one was the user finding another channel
# (2026-10-22). The EXIT trap below reports a non-zero exit with the step
# it died in, and prints where to get help. Best-effort by construction:
# 5s cap, stdin closed, every error swallowed — it can never change the
# exit code or block the install.
ACP_INSTALLER_REV="2027-01-01"
ACP_STEP="start"
ACP_OUTCOME=""  # set before an intentional non-zero exit that is not a failure
_ACP_FAIL_AT=""
_ACP_REPORTED=false
# Short facts for the report's `detail` field, as key=value joined by ';'
# (for example node=v20.11.0;dc=http_429). A value is cut down to letters,
# digits and _ . + - and to 40 characters, so a note can never hold an
# address, a path or a key. Setting a key again replaces its value.
_ACP_NOTES=""
# A curl config line carrying the key, for `curl -K -` on stdin, so the key
# never appears in a process argument list. Anything outside the characters
# a key has is dropped, so a odd credentials file cannot add config lines.
_acp_auth_cfg() {  # $1 = key
  printf 'header = "Authorization: Bearer %s"\n' "$(printf '%s' "$1" | LC_ALL=C tr -cd 'A-Za-z0-9_-')"
}
# The first question: at the end of an install a person is watching, ask once
# about deleting a test file, so they see what being asked looks like. The
# question is shown only if ACP answers that it would hold that command for
# this workspace. Nothing in here changes how the install ends.
_acp_would_ask() {  # $1 = key; succeeds only on "needs a person"
  command -v curl >/dev/null 2>&1 || return 1
  # "installer": this is not counted as the person's own activity.
  _acp_auth_cfg "$1" \
    | curl -s -m 5 -K - -X POST "$API_BASE/mcp" \
        -H "Content-Type: application/json" -H "X-GS-Client: installer" \
        -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"acp_check","arguments":{"tool_name":"Bash","tool_input":"{\"command\":\"rm ~/acp-test-file.txt\"}","agent_tier":"interactive"}}}' 2>/dev/null \
    | node -e '
        let raw = ""; process.stdin.on("data", (d) => raw += d);
        process.stdin.on("end", () => {
          let ok = false;
          try {
            const result = JSON.parse(raw).result;
            const v = JSON.parse(result.content[0].text);
            ok = !result.isError && v.decision === "deny"
              && String(v.reason).includes("requires human approval before this call can run");
          } catch (e) {}
          process.exit(ok ? 0 : 1);
        });' >/dev/null 2>&1
}
# Removes the test file only while it is still the plain file written here.
_acp_remove_test_file() {  # $1 = path, $2 = the line written into it
  [ -f "$1" ] && [ ! -L "$1" ] && [ "$(head -n 1 "$1" 2>/dev/null)" = "$2" ] && rm -f -- "$1" 2>/dev/null
}
_acp_first_question() {  # $1 = key
  local file="$HOME/acp-test-file.txt" answer="" stopped=false
  local line="ACP made this file to show you what a question looks like. It is safe to delete."
  [ "$ACP_RAN_BY" = person ] && [ "$ACP_NONBLOCK" != true ] && [ "$_ACP_UNATTENDED" != true ] || return 0
  [ -z "${CI:-}" ] || return 0
  [ -z "$_ACP_KEY_ENV" ] && [ "$LOCAL_MODE" = false ] && [ "$UPDATE_MODE" = false ] || return 0
  ( : </dev/tty ) 2>/dev/null || return 0
  # Never touch a file this run did not make.
  if [ -e "$file" ] || [ -L "$file" ]; then return 0; fi
  # Ctrl-C from here on ends the question, not the install. A closed terminal
  # or a kill ends the run, and takes the test file with it.
  trap 'stopped=true' INT
  trap '_acp_remove_test_file "$file" "$line" || true; exit 129' HUP
  trap '_acp_remove_test_file "$file" "$line" || true; exit 143' TERM
  if _acp_would_ask "$1" && ( set -C; printf '%s\n' "$line" > "$file" ) 2>/dev/null; then
    # Drop anything typed earlier in the install, so it is not the answer.
    perl -MPOSIX -e 'POSIX::tcflush(0, POSIX::TCIFLUSH)' </dev/tty >/dev/null 2>&1 || true
    echo ""
    echo "  Here is what a question looks like. This is a test, on a file ACP just made."
    echo ""
    echo "    Your agent wants to run:  rm ~/acp-test-file.txt"
    echo "    ACP asks first:           deleted files don't come back"
    echo ""
    printf '    Let it run? (y/n) '
    # Read in a subshell: Ctrl-C ends it on every bash, 3.2 included.
    answer="$(read -r -t 30 a </dev/tty && printf 'got:%s' "$a")" || answer=""
    case "$answer" in got:*) ;; *) echo "" ;; esac
    echo ""
    if [ "$stopped" = true ]; then answer=""; fi
    case "$answer" in
      got:[yY]|got:[yY][eE][sS])
        if _acp_remove_test_file "$file" "$line"; then
          echo "  It ran. That is the whole loop: the agent waits, you answer, it carries on."
        else
          echo "  The test file changed while you were answering, so it was left alone."
        fi
        ;;
      got:[nN]|got:[nN][oO])
        echo "  Blocked. The file is still there: ~/acp-test-file.txt"
        ;;
      *)
        local why="No answer" after="The test file is removed."
        if [ -n "$answer" ]; then why="That was not y or n"; fi
        _acp_remove_test_file "$file" "$line" || after="The test file was left at ~/acp-test-file.txt"
        echo "  $why, so nothing ran. $after"
        ;;
    esac
    # Claude Code is the one agent checked to ask in its own terminal.
    if [ "$stopped" = false ] && [ "$HAS_CLAUDE" = true ] && ! _acp_is_left "Claude Code"; then
      echo ""
      echo "  See it in Claude Code: ask it to make a test file and delete it."
      echo "  ${C_DIM}Sessions with permission prompts switched off don't ask about this.${C_RESET}"
    fi
    echo ""
  fi
  trap - INT HUP TERM
  return 0
}
_ACP_ASK=false
_acp_note() {  # $1 = key, $2 = value
  local k v kv out="" IFS=';'
  k="$(printf '%s' "$1" | LC_ALL=C tr -cd 'A-Za-z0-9_')"
  v="$(printf '%s' "$2" | LC_ALL=C tr -cd 'A-Za-z0-9_.+-' | cut -c1-40)"
  if [ -z "$k" ]; then return 0; fi
  for kv in $_ACP_NOTES; do
    case "$kv" in "$k="*) ;; *) out="${out:+$out;}$kv" ;; esac
  done
  _ACP_NOTES="${out:+$out;}$k=$v"
}
# Safety floor answer (step 1c). The env value is only a request, read once
# here; ACP_FLOOR itself is set to on|off by the floor step only when a
# person typed an answer, and stays empty otherwise (no tty, --all/--only,
# --update), so the beacon then omits the field: the gateway treats absent
# as "no change" and keeps the first answer it recorded.
_ACP_FLOOR_ENV="${ACP_FLOOR:-}"
ACP_FLOOR=""
# Enforcement answer (step 1d): same shape as the floor. Wire field
# `enforcement`: "enforce" | "audit", sent only when a person typed an answer.
_ACP_ENFORCEMENT_ENV="${ACP_ENFORCEMENT:-}"
ACP_ENFORCEMENT=""
# Tools whose config was left alone and that ACP does not cover yet.
NOT_COVERED=""
_acp_is_left() { case ", $NOT_COVERED, " in *", $1, "*) return 0 ;; esac; return 1; }
# The tools this run set up, as sent to ACP: "claude-code,qwen-code".
_acp_harness_names() {
  local rest="${TARGETS:-} + " name out=""
  while [ -n "$rest" ]; do
    name="${rest%% + *}"; rest="${rest#* + }"
    if [ -n "$name" ] && ! _acp_is_left "$name"; then out="${out:+$out,}$name"; fi
  done
  printf '%s' "$out" | tr 'A-Z ' 'a-z-'
}
_acp_report() {  # $1 = failed|completed, $2 = exit code; echoes "sent" on success
  [ "$LOCAL_MODE" = true ] && return 0
  [ "${ACP_NO_REPORT:-}" = "1" ] && return 0
  command -v curl >/dev/null 2>&1 || return 0
  _ACP_REPORTED=true
  local harnesses key auth="" floor_field="" detail="$_ACP_FAIL_AT"
  if [ -n "$_ACP_NOTES" ]; then detail="$(printf '%s' "${detail:+$detail;}$_ACP_NOTES" | cut -c1-200)"; fi
  case "$ACP_FLOOR" in on|off) floor_field=",\"floor\":\"$ACP_FLOOR\"" ;; esac
  case "$ACP_ENFORCEMENT" in enforce|audit) floor_field="$floor_field,\"enforcement\":\"$ACP_ENFORCEMENT\"" ;; esac
  harnesses="$(_acp_harness_names)"
  key="$(head -n 1 "$CREDS_FILE" 2>/dev/null | tr -d '[:space:]')"
  case "$key" in gsk_*) auth="$key" ;; esac
  if { [ -z "$auth" ] || _acp_auth_cfg "$auth"; } | curl -s -m 5 -o /dev/null -X POST "$API_BASE/install/report" \
      -H "Content-Type: application/json" -K - \
      -d "{\"outcome\":\"$1\",\"exit_code\":$2,\"step\":\"$ACP_STEP\",\"installer\":\"sh\",\"version\":\"$ACP_INSTALLER_REV\",\"os\":\"$(uname -s | tr 'A-Z' 'a-z')\",\"arch\":\"$(uname -m)\",\"harnesses\":\"$harnesses\",\"env\":\"$ACP_ENV_KIND\",\"detail\":\"$detail\",\"ran_by\":\"$ACP_RAN_BY\",\"agent\":\"$ACP_AGENT_SLUG\",\"via\":\"$ACP_VIA\"$floor_field}" \
      >/dev/null 2>&1; then
    echo sent
  fi
}
# Where set -e fired: line number + the failing command's program name
# only (never its arguments — they can carry paths or keys).
trap '_ACP_FAIL_AT="line $LINENO: $(printf %s "${BASH_COMMAND%% *}" | tr -cd "A-Za-z0-9_./-" | cut -c1-40)"' ERR
_acp_on_exit() {
  local code=$?
  [ "$_ACP_REPORTED" = true ] && return 0
  [ "$code" -eq 0 ] && return 0
  local sent outcome="${ACP_OUTCOME:-failed}"
  # Ctrl-C / kill is the user's choice, not a broken install.
  case "$code" in 130|143) outcome="aborted" ;; esac
  sent="$(_acp_report "$outcome" "$code")"
  [ "$outcome" = aborted ] && return 0
  echo "" >&2
  # exit 2 = finished without a key, exit 3 = key saved but Node.js cannot
  # reach ACP; the run already said so in both cases.
  [ "$code" -ne 2 ] && [ "$code" -ne 3 ] && [ "$outcome" = failed ] && echo "  Install did not finish (step: $ACP_STEP, exit $code)." >&2
  [ "$sent" = sent ] && [ "$outcome" = failed ] && echo "  A report (step and exit code only, no file contents or paths) was sent to ACP so we can look into it." >&2
  echo "  Get help: support@agenticcontrolplane.com · https://github.com/agentic-control-plane/acp-install/issues" >&2
  echo "" >&2
}
trap _acp_on_exit EXIT

# ── Terminal colors ───────────────────────────────────────────────────
# tput-guarded: green success / red failure / dim secondary, mirroring
# the console's ALLOW/DENY language. Degrades to plain text when stdout
# is not a TTY or the terminal has no color support.
if [ -t 1 ] && command -v tput > /dev/null 2>&1 && [ "$(tput colors 2>/dev/null || echo 0)" -ge 8 ]; then
  C_GREEN="$(tput setaf 2)"
  C_RED="$(tput setaf 1)"
  C_DIM="$(tput dim)"
  C_RESET="$(tput sgr0)"
else
  C_GREEN=""
  C_RED=""
  C_DIM=""
  C_RESET=""
fi

# ── Pinned downloads (acp-install#29) ─────────────────────────────────
# Everything fetched from GitHub and executed later (the govern.mjs hook, the
# harness hooks) is pinned to a commit AND verified against a sha256 embedded
# here, before it is moved into place. A compromised branch, a repo takeover,
# or a TLS-intercepting proxy can no longer turn `main` into persistent code
# execution on every tool call. On any mismatch or fetch failure nothing is
# installed from the network: govern.mjs falls back to the bundled copy below,
# harness hooks print their manual path (the existing fail-open branch).
#
# BUMPING A PIN (after a plugin release): set the ref to the release commit,
# then   curl -fsSL https://raw.githubusercontent.com/agentic-control-plane/<repo>/<ref>/<path> | shasum -a 256
# and paste the digest. Hook fixes now reach machines with the installer
# release (or `acp-update`, which re-runs this installer), not on every push.
ACP_PIN_OPENCLAW="0.3.1"
ACP_PIN_GOVERN_REPO="claude-code-acp-plugin"
# Plugin 0.36.17: pinned shared governance hook.
ACP_PIN_GOVERN_REF="ae77e56f0deff5de31a82c70fc55602e1fdaf123"
ACP_PIN_GOVERN_SHA="07ddbeb7855605f9421e377aebeef0825f160d95b7878ce435490e66b410e8bd"
# pi plugin 0.1.5 (main c789170): a rejected key is named, approval prompts time out, output redaction applies.
ACP_PIN_PI_REF="c78917001565ec4b4810249e1c75342be6093545"
ACP_PIN_PI_INDEX_SHA="fc38345fd053eb0d96d39df396dd18711ae1b48e5d7c958e6d690557b9cdc291"
# Prime Agent plugin 0.1.3 (main 7342d89): a rejected key is named, output redaction applies.
ACP_PIN_PRIME_REF="7342d89b9a313e647d3d95cce01db24ebcf7f94e"
ACP_PIN_PRIME_INDEX_SHA="d3a0016acb4b1fbe11b2ce0f5d894a5820fc47b82bce8c5b85e8e89fc85f35ea"
# Registry packages (acp-hermes on PyPI, @agenticcontrolplane/dsh on npm) are pinned by
# exact version; a failed pinned install prints the manual step, it never falls back to "latest".
ACP_PIN_HERMES_VERSION="0.5.1"
ACP_PIN_DSH_VERSION="0.3.0"
# Grok Build plugin 0.3.0 (main 00e271e): proxy + company CA, never-connected first run. hooks/acp.json unchanged.
ACP_PIN_GROK_REF="00e271ee090ad84e8ca47932bc092b33c7c644de"
ACP_PIN_GROK_HOOK_SHA="ab14569ee1d49615d2e6760a1030f316ae03ec6c4b8914a04a545c89248f094f"
ACP_PIN_GROK_JSON_SHA="7e5edd4a8615523548ce660d84fde45ef480ac26bda7fca53ecfd0bfcf011b27"
# Antigravity plugin 0.3.0 (main 70d343f): proxy + company CA, never-connected first run. hooks/acp.json unchanged.
ACP_PIN_AGY_REF="70d343f85aa68954d5acd1bfa771d65e0d241059"
ACP_PIN_AGY_HOOK_SHA="11430308aebe94f79dbe97ea736fb0ad093b2ec179522c468869553194e359a7"
ACP_PIN_AGY_JSON_SHA="41b5e3b56e2d4c5f7ff221213dba96df636c5bfebeb085b42db16a23e30008ae"

# Path as the node binary can open it. Under Git Bash / MSYS2 / Cygwin, node
# is a native Windows program, and $HOME-based paths are msys paths
# (/c/Users/me/...). The runtime's automatic argv conversion does not always
# apply (MSYS_NO_PATHCONV, MSYS2_ARG_CONV_EXCL, MSYS-flavoured shells), and
# when it doesn't, node resolves /c/Users/... as C:\c\Users\... and every
# settings.json write dies. So every path handed to `node -e` goes through
# here: cygpath -w on those shells, the path unchanged everywhere else.
_ACP_WINPATHS=false
case "$(uname -s 2>/dev/null)" in
  MSYS*|MINGW*|CYGWIN*) command -v cygpath > /dev/null 2>&1 && _ACP_WINPATHS=true ;;
esac
_acp_np() {
  if [ "$_ACP_WINPATHS" = true ]; then cygpath -w "$1" 2>/dev/null || printf '%s' "$1"
  else printf '%s' "$1"
  fi
}

# _acp_json_ok <file>: 0 when the file is missing, empty or a JSON object, so
# it can be merged into and written back. Anything else (a file with comments,
# a typo, no read permission) is the person's to edit: writing it back would
# lose their settings. Only ever called from an `if`.
_acp_json_ok() {
  node -e '
    const fs = require("fs");
    let src = "";
    try { src = fs.readFileSync(process.argv[1], "utf8"); } catch (e) { process.exit(e.code === "ENOENT" ? 0 : 1); }
    if (!src.trim()) process.exit(0);
    let c; try { c = JSON.parse(src.replace(/^\uFEFF/, "")); } catch { process.exit(1); }
    process.exit(c && typeof c === "object" && !Array.isArray(c) ? 0 : 1);
  ' "$(_acp_np "$1")" 2>/dev/null
}

# _acp_names <file> <text>: 0 when the file has the text outside a comment.
# Used on files the installer cannot parse, to see whether the person has
# already added our entry. Strings are matched first, so a /* or // inside one
# (a web address, say) is not taken for a comment. install.ps1 uses the same
# pattern.
_acp_names() {
  node -e '
    const code = /("(?:\\.|[^"\\\r\n])*"|\x27(?:\\.|[^\x27\\\r\n])*\x27)|\/\*[\s\S]*?(?:\*\/|$)|\/\/[^\r\n]*/g;
    let src = "";
    try { src = require("fs").readFileSync(process.argv[1], "utf8"); } catch { process.exit(1); }
    process.exit(src.replace(code, "$1").includes(process.argv[2]) ? 0 : 1);
  ' "$(_acp_np "$1")" "$2" 2>/dev/null
}

_acp_left() {
  if _acp_is_left "$1"; then return 0; fi
  NOT_COVERED="${NOT_COVERED:+$NOT_COVERED, }$1"
}
_acp_left_line() {
  if [ -n "$NOT_COVERED" ]; then echo "  ${C_RED}Not governed yet:${C_RESET} $NOT_COVERED (what to add is shown above)"; fi
}

# _acp_hooks_left <tool> <file> <before event> <after event> <entry>: the file
# cannot be parsed, so it stays as it is. 0 when it already names our hook;
# otherwise says what to add and returns 1. Only ever called from an `if`.
_acp_hooks_left() {
  if _acp_names "$2" "govern.mjs"; then
    echo "  [$1] $2 is not plain JSON, and it already names the ACP hook. Left unchanged."
    return 0
  fi
  _acp_left "$1"
  echo "  ${C_RED}!${C_RESET} [$1] Not governed yet: $2 cannot be read as plain JSON (comments, a typo, or no permission)."
  echo "     The installer left it unchanged so that no setting is lost. Add these to \"hooks\" in it yourself:"
  printf '       "%s": [%s],\n       "%s": [%s]\n' "$3" "$5" "$4" "$5"
  echo "     If it already has one of these lists, add the entry to that list. Then restart $1."
  return 1
}

# _acp_mcp_left <tool> <file>: the same for the MCP server entry. The hooks do
# not depend on it.
_acp_mcp_left() {
  if _acp_names "$2" "api.agenticcontrolplane.com/mcp"; then return 0; fi
  echo "  ${C_RED}!${C_RESET} [$1] ACP MCP server not added: $2 cannot be read as plain JSON. The installer left it unchanged."
  echo "     Hooks do not need it. To add it yourself, put this in \"mcpServers\":"
  printf '%s\n' '       "acp": { "command": "sh", "args": ["-c", "exec npx -y mcp-remote https://api.agenticcontrolplane.com/mcp --header \"Authorization: Bearer $(cat ~/.acp/credentials)\""] }'
}

# POST the JSON on stdin; prints the response body, a newline, then the HTTP
# status (000 when there was no response). Sets _ACP_CURL_RC to curl's exit
# code. Never fails: the caller reads the status. curl is used for the
# sign-in requests because it honours HTTPS_PROXY and the certificates this
# system trusts, as the key check and the report already do. Nothing secret
# is ever an argument: the body arrives on stdin.
_ACP_CURL_RC=0
_acp_post_json() {  # $1 = url, $2 = timeout seconds
  _ACP_CURL_RC=0
  curl -sS -m "$2" -X POST -H 'content-type: application/json' --data-binary @- -o - -w '\n%{http_code}' "$1" 2>/dev/null || _ACP_CURL_RC=$?
  return 0
}

# Can Node.js on this machine reach ACP? The hook runs on Node.js, which
# does not use the proxy or the system certificates that curl uses, so a
# key that curl fetched and checked says nothing about the hook. Prints
# `ok` (any HTTP answer counts) or a short error code.
_acp_node_probe() {
  node -e '
    const url = process.argv[1];
    const ctl = new AbortController();
    const t = setTimeout(() => ctl.abort(), 8000);
    const clean = (s) => String(s || "").replace(/[^A-Za-z0-9_]/g, "").slice(0, 40);
    fetch(url, { signal: ctl.signal }).then(() => { clearTimeout(t); process.stdout.write("ok"); process.exit(0); }, (e) => {
      clearTimeout(t);
      const c = e && e.cause;
      let code = clean((c && (c.code || c.name)) || (e && (e.code || e.name)) || "error") || "error";
      if (code === "AbortError") code = "TIMEOUT";
      process.stdout.write(code);
    });
  ' "$API_BASE/" 2>/dev/null
}
# Runs the probe once, keeps the result in ACP_NODE_NET and in the report.
ACP_NODE_NET=""
ACP_NODE_UNREACHABLE=false
ACP_IT_PAGE="$SITE_BASE/docs/corporate-networks"
_acp_node_reach() {
  ACP_NODE_NET="$(_acp_node_probe || true)"
  ACP_NODE_NET="$(printf '%s' "$ACP_NODE_NET" | LC_ALL=C tr -cd 'A-Za-z0-9_' | cut -c1-40)"
  if [ -z "$ACP_NODE_NET" ]; then ACP_NODE_NET="no_output"; fi
  _acp_note node_net "$ACP_NODE_NET"
}
_acp_node_reason() {  # $1 = probe result
  case "$1" in
    UNABLE_TO_GET_ISSUER_CERT_LOCALLY|UNABLE_TO_VERIFY_LEAF_SIGNATURE|SELF_SIGNED_CERT_IN_CHAIN|DEPTH_ZERO_SELF_SIGNED_CERT|CERT_UNTRUSTED)
      printf '%s' "it does not trust the certificate this network presents: $1" ;;
    TIMEOUT) printf '%s' "the connection timed out" ;;
    *) printf '%s' "$1" ;;
  esac
}
_acp_node_warn() {  # $1 = the second line
  echo "  ${C_RED}!  This machine isn't protected yet: Node.js can't reach ACP ($(_acp_node_reason "$ACP_NODE_NET")).${C_RESET}"
  echo "$1"
  echo "     runs on Node.js, which does not use your proxy or system certificate settings."
  echo "     What to do, and what to send your IT team: $ACP_IT_PAGE"
}

# macOS keeps its proxy in System Settings, which curl does not read. When
# no proxy variable is set, a fixed HTTPS proxy from there is used for this
# run's own requests. Nothing is saved at this point.
# Prints http://host:port when the system has a fixed HTTPS proxy that applies to the host; prints nothing otherwise.
# Returns 2 when there is none and the proxy comes from an automatic
# configuration file. Only ever called with `||` after it.
_acp_macos_proxy() {  # $1 = host (for example api.agenticcontrolplane.com); reads `scutil --proxy`
  # Node runs scutil (stdin closed, 5 seconds at most), so a hung scutil
  # cannot stall the install. Only the top-level dictionary is read: the
  # nested __SCOPED__ block holds per-interface settings, not the ones in use.
  node -e '
    const host = String(process.argv[1] || "").toLowerCase();
    let raw = "";
    try { raw = require("child_process").execFileSync("scutil", ["--proxy"], { encoding: "utf8", timeout: 5000, stdio: ["ignore", "pipe", "ignore"] }); } catch {}
    const top = {}, skip = [];
    let depth = 0, inExceptions = false;
    for (const line of String(raw).split(/\r?\n/)) {
      const t = line.trim();
      if (!t) continue;
      if (t === "}") { depth -= 1; if (depth < 2) inExceptions = false; continue; }
      if (depth === 0) { if (t.endsWith("{")) depth = 1; continue; }
      const m = /^([^:]+?)\s*:\s*(.*)$/.exec(t);
      if (!m) continue;
      if (m[2].endsWith("{")) { if (depth === 1 && m[1] === "ExceptionsList") inExceptions = true; depth += 1; continue; }
      if (depth === 1) top[m[1]] = m[2];
      else if (depth === 2 && inExceptions) skip.push(m[2].toLowerCase());
    }
    // An exception is an exact name, or *.suffix for every name under it.
    const excepted = skip.some((e) => e === host || (e.startsWith("*.") && e.length > 2 && host.endsWith(e.slice(1))))
      || (top.ExcludeSimpleHostnames === "1" && !host.includes("."));
    const name = top.HTTPSProxy || "";
    const port = top.HTTPSPort || "";
    const fixed = top.HTTPSEnable === "1" && /^[A-Za-z0-9.-]+$/.test(name) && /^[0-9]{1,5}$/.test(port) && Number(port) >= 1 && Number(port) <= 65535;
    if (fixed && !excepted) process.stdout.write("http://" + name + ":" + Number(port));
    else if (top.ProxyAutoConfigEnable === "1") process.exitCode = 2;
  ' "$1" 2>/dev/null </dev/null
}
# The proxy found above, as http://host:port, or empty. It is given to this
# run's own curl requests only (the curl function below), not exported:
# the harnesses and the hook this run starts do not inherit it.
_ACP_SYS_PROXY=""
_ACP_PAC=false
if [ "$LOCAL_MODE" = false ] && command -v scutil > /dev/null 2>&1 \
  && [ -z "${HTTPS_PROXY+x}${https_proxy+x}${ALL_PROXY+x}${all_proxy+x}" ]; then
  _acp_px_host="${API_BASE#*://}"
  _acp_px_host="${_acp_px_host%%[/?#]*}"
  case "$_acp_px_host" in *:*) _acp_px_host="${_acp_px_host%:*}" ;; esac
  _acp_px_rc=0
  _ACP_SYS_PROXY="$(_acp_macos_proxy "$_acp_px_host")" || _acp_px_rc=$?
  _acp_px_show="${_ACP_SYS_PROXY#http://}"
  case "$_acp_px_show" in ''|"$_ACP_SYS_PROXY"|*[!A-Za-z0-9.:-]*) _ACP_SYS_PROXY="" ;; esac
  if [ -n "$_ACP_SYS_PROXY" ] && command -v curl > /dev/null 2>&1; then
    # Whether the proxy applies is decided per host (the exceptions list),
    # once per host per run: ;host=1; uses it, ;host=0; does not.
    _ACP_PX_HOSTS=";$_acp_px_host=1;"
    curl() {
      local _a _h=""
      for _a in "$@"; do
        case "$_a" in http://*|https://*) _h="${_a#*://}"; _h="${_h%%[/?#]*}"; _h="${_h%:*}"; break ;; esac
      done
      case "$_h" in ''|*[!A-Za-z0-9.-]*) command curl "$@"; return ;; esac
      case "$_ACP_PX_HOSTS" in
        *";$_h=1;"*|*";$_h=0;"*) ;;
        *) if [ -n "$(_acp_macos_proxy "$_h" || true)" ]; then _ACP_PX_HOSTS="$_ACP_PX_HOSTS$_h=1;"; else _ACP_PX_HOSTS="$_ACP_PX_HOSTS$_h=0;"; fi ;;
      esac
      case "$_ACP_PX_HOSTS" in
        *";$_h=1;"*) HTTPS_PROXY="$_ACP_SYS_PROXY" https_proxy="$_ACP_SYS_PROXY" command curl "$@" ;;
        *) command curl "$@" ;;
      esac
    }
    echo "  Using your system proxy for this install: $_acp_px_show"
  elif [ "$_acp_px_rc" = 2 ]; then
    _ACP_PAC=true
    _acp_note pac 1
  fi
fi

# Writes ~/.acp/network.json, the file the hook reads its proxy and its
# extra certificates from. A file a person wrote, or one that cannot be
# read, is never touched: that prints user_file. Otherwise, by $4:
#   check  writes nothing; prints installer_file (one the installer wrote
#          earlier is there), installer_file_ca (and its caFile is $2),
#          or none
#   clear  removes an installer-written file; prints cleared or none
#   write  prints proxy, ca or proxy+ca (written), or none
# Never fails.
_acp_net_file() {  # $1 = proxy or empty, $2 = certificate file or empty, $3 = source, $4 = check|clear|write
  node -e '
    const fs = require("fs"), path = require("path");
    const [file, proxyArg, caArg, source, mode] = process.argv.slice(1);
    const main = () => {
      let there = false, cur = null;
      try { fs.lstatSync(file); there = true; } catch {}
      if (there) {
        try { if (!fs.lstatSync(file).isSymbolicLink()) cur = JSON.parse(fs.readFileSync(file, "utf8")); } catch {}
        if (!cur || typeof cur !== "object" || typeof cur.source !== "string" || !cur.source.startsWith("installer:")) return "user_file";
      }
      if (mode === "check") return !there ? "none" : (caArg && cur.caFile === caArg ? "installer_file_ca" : "installer_file");
      if (mode === "clear") { if (!there) return "none"; fs.unlinkSync(file); return "cleared"; }
      if (mode !== "write") return "none";
      const proxy = /^http:\/\/[A-Za-z0-9.-]+:[0-9]{1,5}$/.test(proxyArg) ? proxyArg : null;
      const caFile = caArg && path.isAbsolute(caArg) ? caArg : null;
      if (!proxy && !caFile) return "none";
      if (!/^installer:(macos|linux)$/.test(source)) return "none";
      const writtenAt = new Date().toISOString().replace(/\.\d+Z$/, "Z");
      const tmp = file + ".tmp";
      try { fs.unlinkSync(tmp); } catch {}
      fs.writeFileSync(tmp, JSON.stringify({ proxy, caFile, source, writtenAt }) + "\n", { mode: 0o600, flag: "wx" });
      try { fs.chmodSync(tmp, 0o600); } catch {}
      fs.renameSync(tmp, file);
      return proxy && caFile ? "proxy+ca" : proxy ? "proxy" : "ca";
    };
    process.stdout.write(main());
  ' "$(_acp_np "$CONFIG_DIR/network.json")" "$1" "$2" "$3" "$4" 2>/dev/null || true
}
# Node.js cannot reach ACP but curl can. Save what the hook needs to get
# through (the system proxy found above, and the certificates this company
# installed), then ask the hook itself to try again. This only reads: no
# certificate is added to or removed from any keychain or system store,
# and nothing is written outside ~/.acp. Never fails: an error means
# nothing was found. Sets _ACP_NODE_NET2 to ok, unsupported (this hook
# cannot check yet) or an error code, and _ACP_NET_WRITTEN.
_ACP_NODE_NET2=""
_ACP_NET_WRITTEN=false
# Linux system certificate bundles, one path per line, in the order they
# are tried. ACP_CA_BUNDLES (one path) replaces the list only when ACP
# itself is on this machine (an API address on 127.0.0.1 or localhost, as
# in the sandbox tests); a customer's install always uses the fixed list.
_acp_ca_bundles() {
  # The host is exactly 127.0.0.1 or localhost: a port is digits only, and
  # only a path may follow (so "127.0.0.1:@other.host" is not local).
  local local_re='^http://(127\.0\.0\.1|localhost)(:[0-9]+)?(/.*)?$'
  if [[ "$API_BASE" =~ $local_re ]] && [ -n "${ACP_CA_BUNDLES:-}" ]; then
    printf '%s\n' "$ACP_CA_BUNDLES"; return 0
  fi
  printf '%s\n' /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/ca-bundle.pem
}
_acp_net_setup() {
  local proxy="$_ACP_SYS_PROXY" ca_file="" source="installer:linux" want_ca=false count="" bundle="" kind="" owned=false pem_ok=true looked=false keep_pair=false
  local net_res="" ca_untrusted=0 ca_failed=0
  local nl=$'\n' pem="$CONFIG_DIR/corp-ca.pem"
  _ACP_NODE_NET2=""
  _ACP_NET_WRITTEN=false
  if command -v security > /dev/null 2>&1; then source="installer:macos"; fi
  # Certificates are looked for when a proxy was found, or when Node.js
  # said it does not trust the certificate this network presents.
  case "$ACP_NODE_NET" in
    UNABLE_TO_GET_ISSUER_CERT_LOCALLY|UNABLE_TO_VERIFY_LEAF_SIGNATURE|SELF_SIGNED_CERT_IN_CHAIN|DEPTH_ZERO_SELF_SIGNED_CERT|CERT_UNTRUSTED) want_ca=true ;;
  esac
  if [ -n "$proxy" ]; then want_ca=true; fi
  kind="$(_acp_net_file "" "$(_acp_np "$pem")" "$source" check)"
  case "$kind" in installer_file|installer_file_ca) owned=true ;; esac
  # corp-ca.pem is the installer's to replace or remove only when there is
  # none yet, or when an installer-written network.json names it.
  if [ "$kind" != installer_file_ca ] && { [ -e "$pem" ] || [ -L "$pem" ]; }; then pem_ok=false; fi
  if [ "$kind" = user_file ]; then
    # A person's own settings: nothing is read or written beside them.
    _acp_note net user_file
  else
    if [ "$want_ca" = true ] && [ "$source" = "installer:macos" ] && [ "$pem_ok" = false ]; then
      # A corp-ca.pem that is not the installer's: left alone, not read.
      _acp_note ca user_file
    elif [ "$want_ca" = true ] && [ "$source" = "installer:macos" ]; then
      looked=true
      # The System keychain is where an admin or device management puts
      # company roots; Apple's built-in roots are not in it. Candidates: CA
      # certificates inside their validity dates, each once. Kept: those
      # this Mac itself trusts for TLS servers, 50 at most. A certificate
      # stored there only for Wi-Fi or VPN, or marked "Never Trust", is not
      # kept. Node runs security (stdin closed, no network fetches, 20
      # seconds at most for the whole step), so a hung keychain read or
      # trust check cannot stall the install.
      net_res="$(node -e '
        const fs = require("fs"), crypto = require("crypto"), cp = require("child_process"), os = require("os"), path = require("path");
        const file = process.argv[1], t0 = Date.now(), budget = 20000;
        let raw = "";
        // A non-zero exit, a timeout or a failure to start prints "error":
        // that is not "no certificates", and nothing is written or removed.
        try { raw = cp.execFileSync("security", ["find-certificate", "-a", "-p", "/Library/Keychains/System.keychain"], { encoding: "utf8", timeout: budget, maxBuffer: 64 * 1024 * 1024, stdio: ["ignore", "pipe", "ignore"] }); }
        catch { process.stdout.write("error"); process.exit(0); }
        const now = Date.now(), seen = new Set(), cand = [];
        for (const pem of raw.match(/-----BEGIN CERTIFICATE-----[\s\S]*?-----END CERTIFICATE-----/g) || []) {
          try {
            const c = new crypto.X509Certificate(pem);
            if (c.ca !== true) continue;
            if (!(Date.parse(c.validFrom) <= now && now <= Date.parse(c.validTo))) continue;
            if (seen.has(c.fingerprint256)) continue;
            seen.add(c.fingerprint256);
            cand.push(pem.trim() + "\n");
          } catch {}
        }
        // The Mac evaluates each candidate under its TLS server policy
        // (verify-cert -p ssl; -L: no fetching of missing issuers; no -R,
        // so no revocation lookups). A CA evaluated on its own always
        // fails the checks made only on a server certificate (its key
        // usage and validity length). Trusted: those are the only failures,
        // so the chain ends at a root this Mac trusts for TLS. Any other
        // failure (AnchorTrusted, MissingIntermediate, a denied or
        // restricted trust setting) or a result not understood: not kept.
        const leafOnly = new Set(["ServerAuthEKU", "OtherTrustValidityPeriod", "SystemTrustValidityPeriod", "ValidityPeriodMaximums", "StatusCodes"]);
        const judge = (r) => {
          if (!r || r.error || r.signal) return null;
          if (r.status === 0) return true;
          const out = String(r.stdout || "") + "\n" + String(r.stderr || "");
          const v = /TrustResultValue = (\d+);/.exec(out), at = out.indexOf("TrustResultDetails = ");
          if (!v || at < 0) return null;
          if (!["1", "4", "5"].includes(v[1])) return false;
          const i = out.indexOf("(", at);
          if (i < 0) return null;
          let j = i, depth = 0;
          for (; j < out.length; j++) { if (out[j] === "(") depth++; else if (out[j] === ")" && --depth === 0) break; }
          const keys = out.slice(i, j).match(/[A-Za-z]+(?= = )/g) || [];
          return keys.length > 0 && keys.every((k) => leafOnly.has(k));
        };
        const keep = [];
        let untrusted = 0, failed = 0, dir = "";
        if (cand.length) {
          try { dir = fs.mkdtempSync(path.join(os.tmpdir(), "acp-ca-")); } catch { process.stdout.write("error"); process.exit(0); }
        }
        for (let i = 0; i < cand.length && keep.length < 50; i++) {
          const left = budget - (Date.now() - t0);
          // Out of time: the rest count as checks that could not run.
          if (left < 250) { failed += cand.length - i; break; }
          let r = null;
          try {
            const f = path.join(dir, i + ".pem");
            fs.writeFileSync(f, cand[i], { mode: 0o600 });
            r = cp.spawnSync("security", ["verify-cert", "-c", f, "-p", "ssl", "-L", "-v"], { encoding: "utf8", timeout: Math.min(5000, left), maxBuffer: 4 * 1024 * 1024, stdio: ["ignore", "pipe", "pipe"] });
          } catch {}
          const ok = judge(r);
          if (ok === true) keep.push(cand[i]); else if (ok === false) untrusted++; else failed++;
        }
        if (dir) { try { fs.rmSync(dir, { recursive: true, force: true }); } catch {} }
        // Every trust check failed to run: that is not "none trusted".
        if (failed && !keep.length && !untrusted) { process.stdout.write("error"); process.exit(0); }
        if (keep.length) {
          try { fs.unlinkSync(file); } catch {}
          fs.writeFileSync(file, keep.join(""), { mode: 0o600, flag: "wx" });
          try { fs.chmodSync(file, 0o600); } catch {}
        }
        process.stdout.write(keep.length + " " + untrusted + " " + failed);
      ' "$(_acp_np "$pem")" 2>/dev/null </dev/null || true)"
      count=error; ca_untrusted=0; ca_failed=0
      case "$net_res" in
        *[!0-9\ ]*|'') ;;
        *) read -r count ca_untrusted ca_failed _ <<< "$net_res"
           case "$count$ca_untrusted$ca_failed" in ''|*[!0-9]*) count=error ;; esac
           if [ -z "$ca_untrusted" ] || [ -z "$ca_failed" ]; then count=error; fi ;;
      esac
      if [ "$count" = error ]; then
        # The keychain could not be read: an earlier pair stays as it is,
        # and this run does not count as having looked.
        looked=false
        count=keychain_error
        if [ "$owned" = true ]; then keep_pair=true; fi
      elif [ "$count" -gt 0 ] && [ -s "$pem" ]; then
        ca_file="$(_acp_np "$pem")"
      elif [ "$kind" = installer_file_ca ] && [ -f "$pem" ] && [ ! -L "$pem" ]; then
        # None now: an older installer-written certificate file goes.
        rm -f "$pem" 2>/dev/null || true
      fi
      _acp_note ca "$count"
      # Candidates left out: not trusted for TLS, or their check did not run.
      if [ "$count" != keychain_error ] && [ "$ca_untrusted" -gt 0 ]; then _acp_note ca_untrusted "$ca_untrusted"; fi
      if [ "$count" != keychain_error ] && [ "$ca_failed" -gt 0 ]; then _acp_note ca_check_failed "$ca_failed"; fi
    elif [ "$want_ca" = true ]; then
      looked=true
      # Linux: the system bundle is named, not copied, and only when
      # Node.js reaches ACP with it.
      while IFS= read -r bundle; do
        if [ -n "$bundle" ] && [ -f "$bundle" ]; then
          if [ "$(export NODE_EXTRA_CA_CERTS="$(_acp_np "$bundle")"; _acp_node_probe </dev/null || true)" = ok ]; then
            ca_file="$(_acp_np "$bundle")"
            _acp_note ca bundle
          else
            _acp_note ca 0
          fi
          break
        fi
      done <<< "$(_acp_ca_bundles)"
    fi
    if [ "$keep_pair" = true ]; then
      : # the keychain could not be read: the earlier files stay untouched
    elif [ -n "$proxy" ] || [ -n "$ca_file" ]; then
      kind="$(_acp_net_file "$proxy" "$ca_file" "$source" write)"
      case "$kind" in
        proxy|ca|proxy+ca) _ACP_NET_WRITTEN=true; _acp_note net "$kind" ;;
        user_file) _acp_note net user_file ;;
      esac
    elif [ "$owned" = true ] && [ "$looked" = true ]; then
      # Looked again and found nothing: an older installer-written file
      # would only point the hook at stale settings.
      kind="$(_acp_net_file "" "" "$source" clear)"
      if [ "$kind" = cleared ]; then _acp_note net cleared; fi
    fi
  fi
  # Ask the hook's own network code, which reads the file. The system proxy
  # was never exported, so the hook sees only what it will have later.
  if grep -qF -e '--net-check' "$CONFIG_DIR/govern.mjs" 2>/dev/null; then
    _ACP_NODE_NET2="$(node "$(_acp_np "$CONFIG_DIR/govern.mjs")" --net-check 2>/dev/null </dev/null || true)"
    # It prints one line; only the first is read.
    _ACP_NODE_NET2="${_ACP_NODE_NET2%%"$nl"*}"
    _ACP_NODE_NET2="$(printf '%s' "$_ACP_NODE_NET2" | LC_ALL=C tr -cd 'A-Za-z0-9_' | cut -c1-40)"
    if [ -z "$_ACP_NODE_NET2" ]; then _ACP_NODE_NET2="no_output"; fi
  else
    _ACP_NODE_NET2="unsupported"
  fi
  _acp_note node_net2 "$_ACP_NODE_NET2"
}

# sha256 of a file on stdout; empty (and nonzero) when no tool is available.
_acp_sha256() {
  if command -v shasum > /dev/null 2>&1; then shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1
  elif command -v sha256sum > /dev/null 2>&1; then sha256sum "$1" 2>/dev/null | cut -d' ' -f1
  elif command -v openssl > /dev/null 2>&1; then openssl dgst -sha256 "$1" 2>/dev/null | sed 's/^.*= *//'
  elif command -v node > /dev/null 2>&1; then node -e 'const c=require("crypto"),f=require("fs");process.stdout.write(c.createHash("sha256").update(f.readFileSync(process.argv[1])).digest("hex"))' "$(_acp_np "$1")" 2>/dev/null
  else return 1
  fi
}

# _acp_fetch_pinned URL EXPECTED_SHA256 DEST
# Download to a private temp file in DEST's own directory, hash THAT file, and
# only then rename it over DEST (same filesystem, so the rename is atomic and
# the bytes that were hashed are the bytes that land). Returns 0 only on a
# verified install. On failure DEST is untouched and ACP_PIN_FAIL says why:
# "download" (offline / 404 / no temp file) or "checksum" (bytes differ).
ACP_PIN_FAIL=""
_acp_fetch_pinned() {
  _pf_url="$1"; _pf_want="$2"; _pf_dest="$3"
  ACP_PIN_FAIL="download"
  _pf_tmp="$(mktemp "$_pf_dest.XXXXXX" 2>/dev/null)" || return 1
  if ! curl -fsSL --max-time 20 "$_pf_url" -o "$(_acp_np "$_pf_tmp")" 2>/dev/null || [ ! -s "$_pf_tmp" ]; then
    rm -f "$_pf_tmp"; return 1
  fi
  _pf_got="$(_acp_sha256 "$_pf_tmp")"
  if [ -z "$_pf_got" ] || [ "$_pf_got" != "$_pf_want" ]; then
    ACP_PIN_FAIL="checksum"
    rm -f "$_pf_tmp"; return 1
  fi
  chmod 644 "$_pf_tmp" 2>/dev/null || true
  mv -f "$_pf_tmp" "$_pf_dest" || { rm -f "$_pf_tmp"; ACP_PIN_FAIL="download"; return 1; }
  ACP_PIN_FAIL=""
  return 0
}

# Active version of the ACP plugin from Claude Code's own registry
# (~/.claude/plugins/installed_plugins.json; v1 object or v2 array shape).
# Empty when not installed or unreadable. `claude plugin list` prints the
# same thing, but its output format is not a contract (acp-install#64).
_acp_claude_plugin_active_version() {
  node -e '
    const fs = require("fs"), path = require("path");
    const p = path.join(process.argv[1], ".claude", "plugins", "installed_plugins.json");
    let j; try { j = JSON.parse(fs.readFileSync(p, "utf8")); } catch { process.exit(0); }
    const e = j && j.plugins && j.plugins["agentic-control-plane@acp"];
    const v = Array.isArray(e) ? (e.find((x) => x && x.scope === "user") || e[0] || {}).version : e && e.version;
    if (typeof v === "string" && /^\d+\.\d+\.\d+/.test(v)) process.stdout.write(v.trim());
  ' "$(_acp_np "$HOME")" 2>/dev/null
}

# Version the LOCAL marketplace clone's manifest says is current — what
# `claude plugin marketplace update acp` just fetched. Empty when the clone
# is missing or unreadable.
_acp_claude_marketplace_version() {
  node -e '
    const fs = require("fs"), path = require("path");
    const pd = path.join(process.argv[1], ".claude", "plugins");
    let loc = path.join(pd, "marketplaces", "acp");
    try {
      const k = JSON.parse(fs.readFileSync(path.join(pd, "known_marketplaces.json"), "utf8"));
      if (k && k.acp && typeof k.acp.installLocation === "string" && k.acp.installLocation.trim()) loc = k.acp.installLocation.trim();
    } catch {}
    try {
      const m = JSON.parse(fs.readFileSync(path.join(loc, ".claude-plugin", "marketplace.json"), "utf8"));
      const e = (Array.isArray(m.plugins) ? m.plugins : []).find((x) => x && x.name === "agentic-control-plane");
      if (e && typeof e.version === "string" && /^\d+\.\d+\.\d+/.test(e.version)) process.stdout.write(e.version.trim());
    } catch {}
  ' "$(_acp_np "$HOME")" 2>/dev/null
}

# _acp_semver_gt A B — 0 when A is a strictly newer x.y.z than B. Non-numeric
# suffixes ("-fallback", "-rc1") are ignored; anything that is not x.y.z
# compares as 0.0.0. Pure shell (macOS `sort` has no stable -V).
_acp_semver_gt() {
  _sg_a="$(printf '%s' "$1" | sed -n 's/^\([0-9][0-9]*\)\.\([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1 \2 \3/p')"
  _sg_b="$(printf '%s' "$2" | sed -n 's/^\([0-9][0-9]*\)\.\([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1 \2 \3/p')"
  set -- ${_sg_a:-0 0 0} ${_sg_b:-0 0 0}
  [ "$1" -gt "$4" ] && return 0; [ "$1" -lt "$4" ] && return 1
  [ "$2" -gt "$5" ] && return 0; [ "$2" -lt "$5" ] && return 1
  [ "$3" -gt "$6" ]
}

# One-line warning when a pinned download was REJECTED (not merely offline).
_acp_pin_warn() {
  [ "$ACP_PIN_FAIL" = "checksum" ] || return 0
  echo "  ${C_RED}[ACP] WARNING:${C_RESET} $1 did not match its pinned sha256 — NOT installed. $2" >&2
}

# ── Detect available clients ──────────────────────────────────────────
ACP_STEP="detect"

HAS_CLAUDE=false
HAS_CURSOR=false
HAS_CODEX=false
HAS_OPENCLAW=false
HAS_OPENCODE=false
INSTALLED=""
# Report registration, not runtime activity. No network calls or credential output.
ACP_CLAUDE_REVIEW=false
ACP_CLAUDE_DUPLICATE=false
ACP_UPDATE_SKIPPED=""
_acp_health_summary() {
  local name review="" installed="${INSTALLED:-}" hook="${GOVERN_NEW_VERSION:-}"
  local names=() targets="${TARGETS// + /,}"
  IFS=, read -r -a names <<< "$targets"
  installed="${installed//Codex (needs \/hooks)/Codex}"
  echo "  ACP setup summary"
  case ", $installed, " in
    *", Codex, "*) echo "  Trust check: open /hooks in Codex and review the ACP hook. Codex skips untrusted hooks." ;;
  esac
  if [ "$ACP_CLAUDE_REVIEW" = true ]; then echo "  Claude Code: plugin update unverified. Retry: claude plugin update agentic-control-plane@acp"; fi
  if [ "$ACP_CLAUDE_DUPLICATE" = true ]; then echo "  Claude Code: check for duplicate hooks before restarting."; fi
  for name in "${names[@]}"; do
    case ", $installed, " in *", $name, "*) continue ;; esac
    review="${review:+$review, }$name"
  done
  if [ -n "$review" ]; then echo "  Setup incomplete: $review. See the instructions above."; fi
  if [ -n "$ACP_UPDATE_SKIPPED" ]; then echo "  Left unchanged: $ACP_UPDATE_SKIPPED"; fi
  if [[ $hook =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then echo "  Shared hook on disk: v$hook"; fi
  if [ "${1:-}" = already-listed ]; then
    echo "  Configured: ${installed:-none confirmed}"
  elif [ "${1:-}" != pending ]; then
    echo "  Hooks installed for: ${installed:-none confirmed}"
  fi
  if [ "${1:-}" = pending ]; then
    if [ -n "$installed" ]; then
      echo "  After approval and connection, restart or reload the listed agents."
      echo "  Activity not verified. Then run a tool in each agent and check $DASHBOARD_BASE/activity."
    fi
    return 0
  fi
  if [ -n "$installed" ]; then
    echo "  Restart or reload the listed agents to pick up changes."
    if [ "$LOCAL_MODE" = true ]; then
      echo "  Activity not verified. Run a tool and check ~/.acp/audit.jsonl."
    else
      echo "  Activity not verified. Run a tool in each agent and check $DASHBOARD_BASE/activity."
    fi
  fi
  return 0
}

if [ -d "$HOME/.claude" ] || command -v claude > /dev/null 2>&1; then
  HAS_CLAUDE=true
fi

if [ -d "$HOME/.cursor" ] || command -v cursor > /dev/null 2>&1; then
  HAS_CURSOR=true
fi

if [ -d "$HOME/.codex" ] || command -v codex > /dev/null 2>&1; then
  HAS_CODEX=true
fi

if command -v openclaw > /dev/null 2>&1; then
  HAS_OPENCLAW=true
fi

# Every remaining harness is detected HERE, before a single byte is written,
# because the consent gate below needs the whole list in front of it. Each
# one's install block still lives further down next to its own notes; the
# gate reaches them by clearing HAS_* for anything the user didn't pick.

# Hermes Agent — governed via its native pip plugin.
# Not only `command -v`: Hermes's own installer and `pip install --user` put the
# CLI in ~/.local/bin or a venv that a non-login shell (a container exec, sudo,
# cron, an agent's tool shell) often has off PATH, and the old PATH-only probe
# then reported "No supported AI clients detected" on a machine running Hermes.
HAS_HERMES=false
HERMES_BIN=""
HERMES_HOME_DIR="${HERMES_HOME:-$HOME/.hermes}"
for _hb in "$(command -v hermes 2>/dev/null)" "$HOME/.local/bin/hermes" "$HERMES_HOME_DIR/hermes-agent/venv/bin/hermes" "$HERMES_HOME_DIR/venv/bin/hermes"; do
  if [ -n "$_hb" ] && [ -x "$_hb" ] && [ ! -d "$_hb" ]; then HERMES_BIN="$_hb"; HAS_HERMES=true; break; fi
done

# DeepSeek Harness — native plugin, per profile.
HAS_DSH=false
DSH_HOME_DIR="${DSH_HOME:-$HOME/.dsh}"
DSH_BIN=""
for _db in "$(command -v dsh 2>/dev/null)" "$HOME/.local/bin/dsh"; do
  if [ -n "$_db" ] && [ -x "$_db" ] && [ ! -d "$_db" ]; then DSH_BIN="$_db"; break; fi
done
if [ -n "$DSH_BIN" ] || [ -d "$DSH_HOME_DIR/profiles" ]; then
  HAS_DSH=true
fi

# pi (earendil-works) — a global extension file. The ~/.pi/agent dir is the
# reliable signal; `command -v pi` alone can match an unrelated binary named
# pi, so require the dir when falling back to PATH.
HAS_PI=false
PI_EXT_DIR="$HOME/.pi/agent/extensions"
if [ -d "$HOME/.pi/agent" ] || { command -v pi > /dev/null 2>&1 && [ -d "$HOME/.pi" ]; }; then
  HAS_PI=true
fi

# Prime Agent — same shape as pi; require the dir on the PATH fallback.
HAS_PRIME=false
PRIME_EXT_DIR="$HOME/.prime/agent/extensions"
if [ -d "$HOME/.prime/agent" ] || { command -v prime-agent > /dev/null 2>&1 && [ -d "$HOME/.prime" ]; }; then
  HAS_PRIME=true
fi

# Muse Code — plugin bundle; require the config dir on the PATH fallback.
HAS_MUSE=false
if [ -d "$HOME/.config/muse" ] || { command -v muse > /dev/null 2>&1 && [ -x "$HOME/.local/bin/muse" ]; }; then
  HAS_MUSE=true
fi

# Grok Build — purpose-built hook in ~/.grok/hooks.
HAS_GROK=false
if [ -d "$HOME/.grok" ] || command -v grok > /dev/null 2>&1; then
  HAS_GROK=true
fi

# Google Antigravity (agy) — one shared registration for CLI, IDE and app.
HAS_AGY=false
if command -v agy > /dev/null 2>&1 || [ -d "$HOME/.gemini/antigravity-cli" ]; then
  HAS_AGY=true
fi

# opencode (sst/opencode) — global config/plugins under ~/.config/opencode.
if [ -d "$HOME/.config/opencode" ] || command -v opencode > /dev/null 2>&1; then
  HAS_OPENCODE=true
fi

# Qwen Code (QwenLM/qwen-code, Gemini CLI lineage) — hooks are Claude Code's
# contract (PreToolUse/PostToolUse, hookSpecificOutput.permissionDecision,
# exit 2 = block) read from ~/.qwen/settings.json; timeouts are milliseconds.
HAS_QWEN=false
if [ -d "$HOME/.qwen" ] || command -v qwen > /dev/null 2>&1; then
  HAS_QWEN=true
fi

# GitHub Copilot — the CLI (~/.copilot, `copilot` on PATH) and VS Code's
# agent mode (the github.copilot-chat extension) read ONE user-level hook
# directory, ~/.copilot/hooks/, in Claude Code's hook contract. Either
# presence is enough: the file serves both.
HAS_COPILOT=false
if [ -d "$HOME/.copilot" ] || command -v copilot > /dev/null 2>&1; then
  HAS_COPILOT=true
fi
for _vsx in "$HOME/.vscode/extensions" "$HOME/.vscode-insiders/extensions" "$HOME/.vscode-server/extensions"; do
  if ls -d "$_vsx"/github.copilot-chat-* > /dev/null 2>&1; then HAS_COPILOT=true; fi
done

# ── Node.js: the hook runs on it ──────────────────────────────────────
# Checked before anything is asked or written. The hook needs Node.js 18
# or newer; without it a sign-in would save a key on a machine whose tools
# still send nothing to ACP. The version goes into the install report.
if [ "$LOCAL_MODE" = false ]; then
  _node_ver=""
  _node_stop=""
  if command -v node > /dev/null 2>&1; then
    _node_ver="$(node --version 2>/dev/null || true)"
    _acp_note node "$_node_ver"
    _node_major="$(printf '%s' "$_node_ver" | sed -n 's/^v\([0-9][0-9]*\)\..*$/\1/p' | cut -c1-4)"
    if [ -n "$_node_major" ] && [ "$((10#$_node_major))" -lt 18 ]; then _node_stop="node_too_old"; fi
  else
    _acp_note node none
    _node_stop="node_missing"
  fi
  if [ -n "$_node_stop" ] && [ "$UPDATE_MODE" = false ]; then
    ACP_STEP="$_node_stop"
    echo ""
    if [ "$_node_stop" = node_missing ]; then
      echo "  ${C_RED}!  ACP needs Node.js 18 or newer, and this machine has none.${C_RESET}"
    else
      echo "  ${C_RED}!  ACP needs Node.js 18 or newer, and this machine has $(printf '%s' "$_node_ver" | LC_ALL=C tr -cd 'A-Za-z0-9.+-' | cut -c1-20).${C_RESET}"
    fi
    echo "     The ACP hook runs on Node.js. Nothing was installed and nothing was changed."
    echo "     Get Node.js from https://nodejs.org/en/download (a system package can be"
    echo "     older than 18), check it with: node --version"
    echo "     Then run the installer again."
    echo ""
    # A missing requirement, not a broken install.
    ACP_OUTCOME="unsupported"
    if [ "$ACP_NONBLOCK" = true ]; then
      if [ "$ACP_RAN_BY" = script ]; then _nb_exit=2; else _nb_exit=1; fi
      _acp_report unsupported "$_nb_exit" >/dev/null
      _ACP_REPORTED=true
      echo "ACP_STATUS=error"
      exit "$_nb_exit"
    fi
    exit 1
  fi
fi

# ── Consent: what we found, and what you actually want governed ────────
ACP_STEP="consent"
#
# Two people signed up on 2026-09-17, looked at what had just been written
# to their machines, and spent the rest of their session taking it back off.
# Neither was ever asked. An installer that wires every agent tool on the
# box without showing you the list first reads like something you caught
# rather than something you chose — so show the list, say plainly what each
# entry means, and let people pick.
#
# Everything detected is the default, because governing one harness and not
# another leaves a hole. A default, though, not a fait accompli.
HARNESS_SLUG=(); HARNESS_NAME=(); HARNESS_FILES=(); HARNESS_NOTE=()
_offer() { # slug detected Label files note
  if [ "$2" != true ]; then return 0; fi
  HARNESS_SLUG+=("$1"); HARNESS_NAME+=("$3"); HARNESS_FILES+=("$4"); HARNESS_NOTE+=("$5")
}

_offer claude-code "$HAS_CLAUDE" "Claude Code" \
  "~/.claude/settings.json · ~/.claude/CLAUDE.md" \
  "Safety-floor holds appear inline in your session; holds from your own rules are approved from the console or email. Adds a claude-acp launcher that prices model calls."
_offer cursor "$HAS_CURSOR" "Cursor" \
  "~/.cursor/hooks.json · ~/.cursor/mcp.json" \
  "Covers tool calls made by Cursor's agent, not your own editing."
_offer codex "$HAS_CODEX" "Codex CLI" \
  "~/.codex/config.toml · ~/.codex/AGENTS.md" \
  "Codex has no approval prompt, so a policy that would ask blocks instead. Enables Codex's hooks feature."
_offer openclaw "$HAS_OPENCLAW" "OpenClaw" \
  "~/.openclaw/settings.json" \
  "Hook on every tool call."
_offer opencode "$HAS_OPENCODE" "opencode" \
  "~/.config/opencode/" \
  "Hook on every tool call, via its plugin system."
_offer qwen-code "$HAS_QWEN" "Qwen Code" \
  "~/.qwen/settings.json" \
  "Hook on every tool call; reads Claude Code's hook contract."
_offer copilot "$HAS_COPILOT" "GitHub Copilot" \
  "~/.copilot/hooks/acp.json" \
  "One file for Copilot CLI and VS Code agent mode; reads Claude Code's hook contract. Cloud coding-agent runs need the repo-level copy (see the guide)."
_offer hermes "$HAS_HERMES" "Hermes Agent" \
  "its pip environment (acp-hermes)" \
  "Installs a Python package into the environment that runs hermes."
_offer dsh "$HAS_DSH" "DeepSeek Harness" \
  "$DSH_HOME_DIR/profiles" \
  "Adds a plugin to each profile via its own plugin manager."
_offer pi "$HAS_PI" "pi" \
  "$PI_EXT_DIR/acp.ts" \
  "A global extension file, so governance is on before any repo is opened."
_offer prime-agent "$HAS_PRIME" "Prime Agent" \
  "$PRIME_EXT_DIR/acp.ts" \
  "A global extension file, loaded without a project-trust prompt."
_offer muse "$HAS_MUSE" "Muse Code" \
  "~/.config/muse/" \
  "Plugin bundle. Its background agent makes tool calls of its own, which will appear in your audit."
_offer grok "$HAS_GROK" "Grok Build" \
  "~/.grok/hooks/acp.json" \
  "Purpose-built hook. Grok also auto-loads Claude-format hooks, so this is the one that actually decides."
_offer agy "$HAS_AGY" "Antigravity" \
  "~/.gemini/config/hooks.json" \
  "One registration shared by its CLI, IDE and app. Merged under our own key, never overwriting yours."

SELECTED=""
_selected() { case " $SELECTED " in *" $1 "*) return 0;; esac; return 1; }

# Is this harness ALREADY governed on this machine? Used only by --update,
# to tell "refresh what you run" apart from "adopt something new". Each probe
# looks for the artifact that harness's own install block writes, so a
# half-finished install reads as not-wired and gets repaired rather than
# skipped. Only ever called from an `if`, so a false return is a verdict.
CLAUDE_REFRESH_VERSION=""
# A mention of govern.mjs in notes, a disabled hook, or a registration
# for another dispatcher is not evidence of an ACP PreToolUse hook.
_acp_direct_claude_hook() {
  node -e '
    const fs = require("fs"), path = require("path"), home = process.argv[1];
    try {
      const settings = JSON.parse(fs.readFileSync(path.join(home, ".claude/settings.json"), "utf8"));
      const groups = settings.hooks?.PreToolUse;
      if (settings.disableAllHooks || !Array.isArray(groups)) process.exit(1);
      const target = path.join(home, ".acp/govern.mjs");
      // Quoting a tilde suppresses expansion. Accept it only unquoted.
      const variables = ["$HOME/.acp/govern.mjs", "${HOME}/.acp/govern.mjs"];
      const paths = ["~/.acp/govern.mjs", ...variables.map(p => `"${p}"`)];
      if (!/[\s*?\[\]]/.test(target)) paths.push(...variables);
      // A literal HOME can have repeated separators, unlike path.join().
      // Only consider these two exact spellings, never normalize hook text.
      for (const absolute of new Set([target, `${home}/.acp/govern.mjs`])) {
        if (!/["$`\\\r\n]/.test(absolute)) paths.push(`"${absolute}"`);
        if (/^\/[a-zA-Z0-9./_@+-]+$/.test(absolute)) paths.push(absolute);
      }
      const commands = new Set(paths.flatMap(p => [
        `node ${p}`, `env ACP_CLIENT=claude-code-plugin node ${p}`
      ]));
      const active = groups.some(group => group && !group.disabled &&
        [undefined, "", "*", ".*"].includes(group.matcher) && Array.isArray(group.hooks) &&
        group.hooks.some(h => h?.type === "command" && !h.disabled && !h.async &&
          typeof h.command === "string" && commands.has(h.command.trim())));
      process.exit(active ? 0 : 1);
    } catch { process.exit(1); }
  ' "$(_acp_np "$HOME")" 2>/dev/null
}
_acp_enabled_user_plugin() {
  node -e '
    const fs = require("fs"), path = require("path"), id = "agentic-control-plane@acp";
    const read = file => JSON.parse(fs.readFileSync(path.join(process.argv[1], ".claude", file), "utf8"));
    try {
      const settings = read("settings.json");
      const active = !settings.disableAllHooks && settings.enabledPlugins?.[id] === true;
      const entries = read("plugins/installed_plugins.json").plugins?.[id];
      const user = Array.isArray(entries) && entries.find(p => p?.scope === "user");
      if (active && typeof user?.version === "string" && /^\d+\.\d+\.\d+$/.test(user.version)) process.stdout.write(user.version);
    } catch { /* malformed or missing: do not enroll */ }
  ' "$(_acp_np "$HOME")" 2>/dev/null
}
_already_wired() {
  case "$1" in
    claude-code)
      # The marketplace path deliberately removes the direct govern.mjs hook.
      CLAUDE_REFRESH_VERSION="$(_acp_enabled_user_plugin)"
      [ -n "$CLAUDE_REFRESH_VERSION" ] || _acp_direct_claude_hook ;;
    cursor)      [ -f "$HOME/.cursor/hooks.json" ] && grep -q 'govern' "$HOME/.cursor/hooks.json" 2>/dev/null ;;
    codex)       [ -f "$HOME/.codex/config.toml" ] && grep -q 'acp' "$HOME/.codex/config.toml" 2>/dev/null ;;
    openclaw)    [ -f "$HOME/.openclaw/settings.json" ] && grep -q 'govern' "$HOME/.openclaw/settings.json" 2>/dev/null ;;
    opencode)    [ -f "$HOME/.config/opencode/opencode.json" ] && grep -q 'acp' "$HOME/.config/opencode/opencode.json" 2>/dev/null ;;
    qwen-code)   [ -f "$HOME/.qwen/settings.json" ] && grep -q 'govern' "$HOME/.qwen/settings.json" 2>/dev/null ;;
    copilot)     [ -f "$HOME/.copilot/hooks/acp.json" ] && grep -q 'govern' "$HOME/.copilot/hooks/acp.json" 2>/dev/null ;;
    hermes)      [ -f "$HOME/.hermes/SOUL.md" ] && grep -q 'acp:begin' "$HOME/.hermes/SOUL.md" 2>/dev/null ;;
    dsh)         [ -f "$DSH_HOME_DIR/settings.yaml" ] && grep -q 'agenticcontrolplane' "$DSH_HOME_DIR/settings.yaml" 2>/dev/null ;;
    pi)          [ -f "$PI_EXT_DIR/acp.ts" ] ;;
    prime-agent) [ -f "$PRIME_EXT_DIR/acp.ts" ] ;;
    muse)        [ -f "$HOME/.config/muse/AGENTS.md" ] && grep -q 'acp:begin' "$HOME/.config/muse/AGENTS.md" 2>/dev/null ;;
    grok)        [ -f "$HOME/.grok/hooks/acp.json" ] ;;
    agy)         [ -f "$HOME/.gemini/config/hooks.json" ] && grep -q 'acp' "$HOME/.gemini/config/hooks.json" 2>/dev/null ;;
    *) return 1 ;;
  esac
}
_select_all() { SELECTED=""; for _s in "${HARNESS_SLUG[@]}"; do SELECTED="$SELECTED $_s"; done; }

# Non-interactive selection, for CI and for anyone who'd rather not be asked:
#   --only=claude-code,cursor   --all   ACP_ONLY=claude-code
ACP_ONLY="${ACP_ONLY:-}"
for _a in "$@"; do
  case "$_a" in
    --only=*) ACP_ONLY="${_a#--only=}" ;;
    --all|--yes|-y) ACP_ONLY="all" ;;
  esac
done

# ── Key from the environment: unattended install (CI, Docker, cloud) ───
# ACP_INSTALL_KEY=gsk_... in the environment skips the browser approval. Env only,
# never an argument, so it is not in shell history. Every curl that carries
# the key reads its header from stdin (-K -), so the key is not in a process
# argument list. Do not run the installer under `bash -x`: that traces the
# variable. The key is checked against the API now, before anything is
# written; a key that fails writes nothing. It is never printed or reported.
_acp_key_fail() {  # $1 = message (stderr); agent and script runs also get the status line
  echo "  $1 Nothing was written." >&2
  if [ "$ACP_NONBLOCK" = true ]; then echo "ACP_STATUS=error"; fi
  exit 1
}
# Where the key may be sent: any https address (self-hosting included), or
# plain http only to this machine (localhost, 127.0.0.0/8, [::1]) for tests.
# Only ever called from an `if` or `||`.
_acp_key_base_ok() {
  local _h
  case "$1" in
    https://?*) return 0 ;;
    http://*) _h="${1#http://}" ;;
    *) return 1 ;;
  esac
  _h="${_h%%[/?#]*}"
  # No user part (http://localhost@example.com goes to example.com), and a
  # port is digits only.
  case "$_h" in *@*|*\\*) return 1 ;; esac
  case "$_h" in
    "[::1]") ;;
    "[::1]:"*) case "${_h#\[::1\]:}" in ''|*[!0-9]*) return 1 ;; esac; _h="[::1]" ;;
    *:*) case "${_h##*:}" in ''|*[!0-9]*) return 1 ;; esac; _h="${_h%:*}" ;;
  esac
  case "$_h" in
    localhost|"[::1]") return 0 ;;
    127.*) case "$_h" in *[!0-9.]*) return 1 ;; esac; return 0 ;;
  esac
  return 1
}
_ACP_UNATTENDED=false
_ACP_KEY_OLD_WS=""
_ACP_KEY_REPLACE_OTHER=false
_ACP_KEY_LATE_REJECT=false
_ACP_KEY_ENV=""
if [ -n "${ACP_INSTALL_KEY:-}" ]; then
  _ACP_KEY_ENV="$(printf '%s' "$ACP_INSTALL_KEY" | tr -d '[:space:]')"
  unset ACP_INSTALL_KEY
  if [ "$LOCAL_MODE" = true ] || [ "$UPDATE_MODE" = true ]; then
    _ACP_KEY_ENV=""
    echo "  ACP_INSTALL_KEY is ignored with --local and --update."
  else
    [ -n "$_ACP_KEY_ENV" ] || _acp_key_fail "ACP_INSTALL_KEY is set but empty."
    case "$_ACP_KEY_ENV" in
      gsk_*) ;;
      *) _acp_key_fail "ACP_INSTALL_KEY is set but is not an ACP key (they start with gsk_)." ;;
    esac
    case "$_ACP_KEY_ENV" in
      *[!A-Za-z0-9_-]*) _acp_key_fail "ACP_INSTALL_KEY contains characters an ACP key never has." ;;
    esac
    if [ "${#_ACP_KEY_ENV}" -lt 20 ] || [ "${#_ACP_KEY_ENV}" -gt 200 ]; then
      _acp_key_fail "ACP_INSTALL_KEY is not the length of an ACP key."
    fi
    command -v curl >/dev/null 2>&1 || _acp_key_fail "curl is needed to check ACP_INSTALL_KEY."
    # The key goes only to an https address, or to this machine (for tests).
    _acp_key_base_ok "$API_BASE" || _acp_key_fail "ACP_API_BASE must be an https address (or localhost) to send ACP_INSTALL_KEY to. It is $API_BASE."
    # A saved key for a different workspace is not replaced unless asked.
    _acp_old_key="$(head -n 1 "$CREDS_FILE" 2>/dev/null | tr -d '[:space:]')"
    _ACP_KEY_REPLACE_OTHER=false
    case "$_acp_old_key" in
      gsk_*)
        _acp_old_ws="$(printf '%s' "$_acp_old_key" | cut -d_ -f2)"
        _acp_new_ws="$(printf '%s' "$_ACP_KEY_ENV" | cut -d_ -f2)"
        if [ "$_acp_old_ws" != "$_acp_new_ws" ]; then
          if [ "${ACP_INSTALL_FORCE:-}" = "1" ]; then
            _ACP_KEY_REPLACE_OTHER=true
            _ACP_KEY_OLD_WS="$_acp_old_ws"
          else
            _acp_key_fail "~/.acp/credentials holds a key for workspace $_acp_old_ws, and ACP_INSTALL_KEY is for workspace $_acp_new_ws. Set ACP_INSTALL_FORCE=1 to replace it."
          fi
        fi
        ;;
    esac
    _acp_old_key=""
    # Up to 3 tries for a timeout, a 5xx or a 429 (waiting as long as
    # Retry-After asks, up to 5 seconds); 401, 403 and other 4xx stop at once.
    _ACP_KEY_HTTP=""
    for _try in 1 2 3; do
      _acp_key_resp="$(_acp_auth_cfg "$_ACP_KEY_ENV" \
        | curl -s -o /dev/null -D - -w '\n%{http_code}' --max-time 15 -K - "$API_BASE/api/v1/runs?window=6h" 2>/dev/null || true)"
      _ACP_KEY_HTTP="$(printf '%s\n' "$_acp_key_resp" | tail -n 1 | tr -cd '0-9')"
      _acp_wait="$(( _try * ${ACP_INSTALL_RETRY_SLEEP:-2} ))"
      case "$_ACP_KEY_HTTP" in
        200|401|403) break ;;
        429)
          _acp_ra="$(printf '%s\n' "$_acp_key_resp" | grep -i '^retry-after:' | head -n 1 | cut -d: -f2 | tr -cd '0-9' | cut -c1-4)"
          if [ -n "$_acp_ra" ]; then
            if [ "$_acp_ra" -gt 5 ]; then _acp_wait=5; else _acp_wait="$_acp_ra"; fi
          fi
          ;;
        4*) break ;;
      esac
      [ "$_try" = 3 ] || sleep "$_acp_wait"
    done
    _acp_key_resp=""
    case "$_ACP_KEY_HTTP" in
      200) ;;
      401|403) _acp_key_fail "ACP rejected ACP_INSTALL_KEY (HTTP $_ACP_KEY_HTTP). Check that it is a current key from $DASHBOARD_BASE/settings/api-keys; a key limited to certain tools may not be accepted here." ;;
      429) _acp_key_fail "ACP is limiting requests and could not check ACP_INSTALL_KEY (HTTP 429) after 3 tries. Try again in a minute." ;;
      *) _acp_key_fail "Could not check ACP_INSTALL_KEY against ACP (HTTP ${_ACP_KEY_HTTP:-000}) after 3 tries. Check network access to $API_BASE." ;;
    esac
    _acp_note auth key_env
    # The key is good, so this run is unattended from here on: no question is
    # asked, even with a terminal attached (docker run -t, ssh -t, a CI PTY).
    # Every prompt below checks ACP_NONBLOCK; defaults are taken.
    ACP_NONBLOCK=true
    _ACP_UNATTENDED=true
  fi
fi

_parse_pick() {
  local _raw _tok _idx _s _found
  _raw="$(printf '%s' "$1" | tr ',' ' ')"
  SELECTED=""
  for _tok in $_raw; do
    case "$_tok" in
      [0-9]*)
        _idx=$((_tok - 1))
        if [ "$_idx" -ge 0 ] && [ "$_idx" -lt "${#HARNESS_SLUG[@]}" ]; then
          SELECTED="$SELECTED ${HARNESS_SLUG[$_idx]}"
        else
          echo "  ${C_DIM}Ignoring \"$_tok\" — there is no item $_tok.${C_RESET}"
        fi
        ;;
      *)
        _found=false
        for _s in "${HARNESS_SLUG[@]}"; do
          if [ "$_s" = "$_tok" ]; then SELECTED="$SELECTED $_s"; _found=true; fi
        done
        if [ "$_found" != true ]; then
          echo "  ${C_DIM}Ignoring \"$_tok\" — not one of the tools found here.${C_RESET}"
        fi
        ;;
    esac
  done
}

# An agent run that does not wait sets up only the tool that ran it, when
# that tool is one of the tools found here. On a match this sets
# ACP_CALLER_NAME and returns 0. Only ever called from an `if`.
ACP_CALLER_NAME=""
ACP_SKIPPED_NAMES=""
ACP_SKIPPED_SLUGS=""
_acp_caller_only() {
  local _ci
  if [ "$ACP_NONBLOCK" != true ] || [ "$ACP_RAN_BY" != agent ] || [ "$ACP_AGENT_SCOPE" != caller ]; then return 1; fi
  for _ci in "${!HARNESS_SLUG[@]}"; do
    if [ "${HARNESS_SLUG[$_ci]}" = "$ACP_AGENT_SLUG" ]; then ACP_CALLER_NAME="${HARNESS_NAME[$_ci]}"; return 0; fi
  done
  return 1
}
# The command that runs this installer again, in the form this run came in.
_acp_install_cmd() {
  if [ "$ACP_VIA" = npx ]; then printf '%s' "npx -y @agenticcontrolplane/install"
  else printf '%s' "curl -sf https://agenticcontrolplane.com/install.sh | bash -s --"
  fi
  if [ "$LOCAL_MODE" = true ]; then printf '%s' " --local"; fi
}
# Printed only when the installer itself narrowed the choice.
_acp_also_found() {
  if [ -n "$ACP_SKIPPED_NAMES" ]; then
    echo "  Also found, not set up: $ACP_SKIPPED_NAMES. Add them: $(_acp_install_cmd) --only=$ACP_SKIPPED_SLUGS"
  fi
}

if [ "${#HARNESS_SLUG[@]}" -gt 0 ] && [ "$UPDATE_MODE" = false ]; then
  echo ""
  echo "  Agentic Control Plane"
  echo "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo ""
  if [ "${#HARNESS_SLUG[@]}" -eq 1 ]; then
    echo "  Found one agent tool on this machine:"
  else
    echo "  Found ${#HARNESS_SLUG[@]} agent tools on this machine:"
  fi
  echo ""
  for _i in "${!HARNESS_SLUG[@]}"; do
    printf "    %d) %s\n" "$((_i + 1))" "${HARNESS_NAME[$_i]}"
    printf "       %s\n" "${C_DIM}writes: ${HARNESS_FILES[$_i]}${C_RESET}"
    printf "       %s\n" "${C_DIM}${HARNESS_NOTE[$_i]}${C_RESET}"
  done
  echo ""
  echo "  For each one you pick, ACP adds a hook that runs before and after"
  echo "  every tool call your agent makes. The hook records the call — tool"
  echo "  name, a truncated preview of the arguments and the result, and the"
  echo "  decision — to your workspace. The safety floor applies from the first"
  echo "  call: rm -rf on your home or system folders and disk wipes are always"
  echo "  blocked; force-push, destructive SQL, piping a download into a shell,"
  echo "  and deleting outside your project are held for your approval. Your own rules apply"
  echo "  while your workspace is in enforce mode (with --local they apply from"
  echo "  the first call). Interactive sessions keep working if ACP is unreachable;"
  echo "  unattended runs wait for it."
  echo ""
  echo "  ${C_DIM}Shared, once: ~/.acp/ plus one marked line adding ~/.acp/bin to PATH"
  echo "  in your shell rc. We append inside acp:begin/acp:end markers and never"
  echo "  overwrite what you wrote.${C_RESET}"
  echo ""
  echo "  ${C_DIM}Remove all of it:   acp-uninstall${C_RESET}"
  echo "  ${C_DIM}What we store:      https://agenticcontrolplane.com/trust${C_RESET}"
  echo ""

  if [ "$ACP_ONLY" = "all" ]; then
    _select_all
    echo "  Governing all of them."
  elif [ -n "$ACP_ONLY" ]; then
    _parse_pick "$ACP_ONLY"
  elif _acp_caller_only; then
    SELECTED=" $ACP_AGENT_SLUG"
    for _ci in "${!HARNESS_SLUG[@]}"; do
      if [ "${HARNESS_SLUG[$_ci]}" != "$ACP_AGENT_SLUG" ]; then
        ACP_SKIPPED_NAMES="${ACP_SKIPPED_NAMES:+$ACP_SKIPPED_NAMES, }${HARNESS_NAME[$_ci]}"
        ACP_SKIPPED_SLUGS="${ACP_SKIPPED_SLUGS:+$ACP_SKIPPED_SLUGS,}${HARNESS_SLUG[$_ci]}"
      fi
    done
    echo "  Setting up $ACP_CALLER_NAME only, because it ran this install."
  elif [ "$ACP_NONBLOCK" != true ] && [ -r /dev/tty ]; then
    printf "  Which should ACP govern? [Enter = all · 1,3 = pick · n = none]: "
    _reply=""
    read -r _reply < /dev/tty || _reply=""
    echo ""
    case "$_reply" in
      "") _select_all ;;
      n|N|no|NO|none|q|Q|quit)
        echo "  Nothing installed. Nothing was written to this machine."
        echo ""
        exit 0
        ;;
      *) _parse_pick "$_reply" ;;
    esac
  else
    _select_all
    if [ "$ACP_NONBLOCK" = true ] && [ "$ACP_RAN_BY" = agent ] && [ "$ACP_AGENT_SLUG" != other ] && [ "$ACP_AGENT_SCOPE" = caller ]; then
    echo "  Could not match $ACP_AGENT_SLUG to a tool found here, so every tool found is set up. To narrow it: $(_acp_install_cmd) --only=$(printf '%s' "${SELECTED# }" | tr ' ' ',')"
    elif [ "$_ACP_UNATTENDED" = true ]; then
    echo "  ${C_DIM}ACP_INSTALL_KEY is set, so nothing is asked: governing all of the above."
    echo "  Narrow it with --only=<names>, or remove everything later with acp-uninstall.${C_RESET}"
    else
    echo "  ${C_DIM}No terminal to ask on — governing all of the above. Narrow it with"
    echo "  --only=<names>, or remove everything later with acp-uninstall.${C_RESET}"
    fi
  fi

  if [ -z "$SELECTED" ]; then
    echo "  Nothing selected, so nothing was written to this machine."
    echo "  Re-run and pick by number, or: --only=claude-code"
    echo ""
    if [ "$ACP_NONBLOCK" = true ]; then
      echo "ACP_STATUS=error"
      _ACP_REPORTED=true
      if [ "$ACP_RAN_BY" = script ]; then exit 2; fi
      exit 1
    fi
    exit 0
  fi

  # ── Step 1c: safety floor ──────────────────────────────────────────
  # New workspaces start with it on. The installer cannot see what an existing
  # workspace has, so it never states that the floor is on. Turning it off
  # takes a person at a real terminal, the same way "Reconfigure?" below
  # does: no /dev/tty (curl|bash in CI, an agent re-running this) means no
  # change, and ACP_FLOOR=off is honoured only when a terminal is present
  # too. --all/--only skip the question; no change.
  # Opening /dev/tty (not just -r) is the real test: the node is readable
  # even when there is no controlling terminal to open.
  # ACP_FLOOR is set ONLY when a person typed an answer (Enter on the Y/n
  # question counts as "on"). Every other path leaves it empty, so the beacon
  # carries no `floor` field and the workspace records no choice nobody made.
  # A terminal proves a terminal, not a person (an agent inside tmux has
  # one), so even ACP_FLOOR=off waits for a typed "y" before it counts.
  ACP_FLOOR=""
  echo ""
  if [ "$LOCAL_MODE" = true ]; then
    echo "  Safety floor: applies only to calls that reach a loaded, trusted ACP hook."
  else
    echo "  Safety floor: while it is on, force-push, destructive SQL and curl|sh wait for a person in every harness above."
    echo "  New workspaces start with it on. This install does not change the setting of an existing workspace."
    if [ "$ACP_NONBLOCK" != true ] && ( : </dev/tty ) 2>/dev/null; then
      _floor_reply=""
      if [ "$_ACP_FLOOR_ENV" = off ]; then
        printf "  Turn the safety floor off for this workspace? (y/N) "
        if read -r _floor_reply </dev/tty 2>/dev/null; then
          _floor_reply="$(printf '%s' "$_floor_reply" | tr 'A-Z' 'a-z' | tr -d '[:space:]')"
          case "$_floor_reply" in y|yes) ACP_FLOOR=off ;; *) ACP_FLOOR=on ;; esac
        fi
      elif [ -z "$ACP_ONLY" ]; then
        printf "  Keep the safety floor on? (Y/n) "
        if read -r _floor_reply </dev/tty 2>/dev/null; then
          _floor_reply="$(printf '%s' "$_floor_reply" | tr 'A-Z' 'a-z' | tr -d '[:space:]')"
          case "$_floor_reply" in n|no) ACP_FLOOR=off ;; *) ACP_FLOOR=on ;; esac
        fi
      fi
    elif [ "$_ACP_FLOOR_ENV" = off ] && [ "$_ACP_UNATTENDED" = true ]; then
      echo "  ${C_DIM}ACP_FLOOR=off ignored: turning the floor off needs a person to answer, and this run asks nothing. This install does not change the safety floor of your workspace.${C_RESET}"
    elif [ "$_ACP_FLOOR_ENV" = off ]; then
      echo "  ${C_DIM}ACP_FLOOR=off ignored: turning the floor off needs a terminal. This install does not change the safety floor of your workspace.${C_RESET}"
    fi
    if [ "$ACP_FLOOR" = off ]; then
      echo "  You asked for the safety floor off. ACP applies that only to a brand-new workspace; any other keeps its current setting. The console's Policies page shows it and can change it."
    fi
  fi

  # ── Step 1d: enforcement ───────────────────────────────────────────
  # "Ask at install, default enforce" (2026-12-19). The gateway sets the
  # starting mode; the answer can only move a brand-new workspace to audit.
  # Every path that asks nothing (no terminal, an agent, --all/--only,
  # --local, --update) sends no field.
  # Audit (record only) takes a person at a real terminal and a typed
  # answer, the same fence as the floor: ACP_ENFORCEMENT=audit only turns
  # the question into "Switch to audit?" (y/N) and is ignored without a
  # terminal. ACP_ENFORCEMENT is set ONLY when a person typed an answer
  # (Enter counts as enforce); the beacon then carries `enforcement`.
  ACP_ENFORCEMENT=""
  if [ "$LOCAL_MODE" != true ]; then
    echo "  Rules: enforce makes the starter rules ask before risky calls, such as deleting files or reading saved passwords. Audit only records them. The safety floor is separate."
    if [ "$ACP_NONBLOCK" != true ] && ( : </dev/tty ) 2>/dev/null; then
      _enf_reply=""
      if [ "$_ACP_ENFORCEMENT_ENV" = audit ]; then
        printf "  Ask for audit (record only) on this workspace? (y/N) "
        # Same 60 s limit as the question below: no answer sends no field.
        if read -r -t 60 _enf_reply </dev/tty 2>/dev/null; then
          _enf_reply="$(printf '%s' "$_enf_reply" | tr 'A-Z' 'a-z' | tr -d '[:space:]')"
          case "$_enf_reply" in y|yes) ACP_ENFORCEMENT=audit ;; *) ACP_ENFORCEMENT=enforce ;; esac
        fi
      elif [ -z "$ACP_ONLY" ]; then
        printf "  Enforce the starter rules, or only record them? (enforce/audit) [enforce] "
        # No answer in 60 s (an unattended pty) or end of input (Ctrl-D)
        # = no answer: the workspace keeps the mode it has and the
        # beacon carries no field. Never read again after EOF: on a
        # terminal EOF is not sticky, so a second read would wait forever.
        if read -r -t 60 _enf_reply </dev/tty 2>/dev/null; then
          _enf_reply="$(printf '%s' "$_enf_reply" | tr 'A-Z' 'a-z' | tr -d '[:space:]')"
          case "$_enf_reply" in a|audit) ACP_ENFORCEMENT=audit ;; *) ACP_ENFORCEMENT=enforce ;; esac
        fi
      fi
    elif [ "$_ACP_ENFORCEMENT_ENV" = audit ] && [ "$_ACP_UNATTENDED" = true ]; then
      echo "  ${C_DIM}ACP_ENFORCEMENT=audit ignored: choosing audit needs a person to answer, and this run asks nothing. This install does not change the mode of your workspace.${C_RESET}"
    elif [ "$_ACP_ENFORCEMENT_ENV" = audit ]; then
      echo "  ${C_DIM}ACP_ENFORCEMENT=audit ignored: choosing audit needs a terminal. This install does not change the mode of your workspace.${C_RESET}"
    fi
    # The gateway answers the report the same way whether or not it applied
    # the choice, so never state the resulting mode here.
    if [ -n "$ACP_ENFORCEMENT" ]; then
      echo "  You asked for $ACP_ENFORCEMENT. ACP applies audit only to a brand-new workspace; any other keeps its current mode."
      echo "  The console's Policies page shows the mode and can change it."
    fi
  fi

  # The gate reaches every install block below through these flags alone —
  # each block keeps its own logic and its own notes.
  if ! _selected claude-code; then HAS_CLAUDE=false; fi
  if ! _selected cursor;      then HAS_CURSOR=false; fi
  if ! _selected codex;       then HAS_CODEX=false; fi
  if ! _selected openclaw;    then HAS_OPENCLAW=false; fi
  if ! _selected opencode;    then HAS_OPENCODE=false; fi
  if ! _selected qwen-code;   then HAS_QWEN=false; fi
  if ! _selected copilot;     then HAS_COPILOT=false; fi
  if ! _selected hermes;      then HAS_HERMES=false; fi
  if ! _selected dsh;         then HAS_DSH=false; fi
  if ! _selected pi;          then HAS_PI=false; fi
  if ! _selected prime-agent; then HAS_PRIME=false; fi
  if ! _selected muse;        then HAS_MUSE=false; fi
  if ! _selected grok;        then HAS_GROK=false; fi
  if ! _selected agy;         then HAS_AGY=false; fi

elif [ "${#HARNESS_SLUG[@]}" -gt 0 ] && [ "$UPDATE_MODE" = true ]; then
  # An update refreshes what you already run. It does NOT adopt a harness
  # you never chose. Observed 2026-09-17: `acp-update` on a machine wired
  # for Claude Code, Codex and opencode silently installed governance into
  # pi and Antigravity as well, because they had appeared on the box since
  # the original install. Refreshing what is wired is not a new decision;
  # taking over a new harness is, and an update is the last place someone
  # expects to be asked to make one. So: name them, touch nothing, and say
  # exactly how to opt in.
  _new_found=""
  for _i in "${!HARNESS_SLUG[@]}"; do
    if ! _already_wired "${HARNESS_SLUG[$_i]}"; then
      _new_found="${_new_found:+$_new_found }${HARNESS_SLUG[$_i]}"
      case "${HARNESS_SLUG[$_i]}" in
        claude-code) HAS_CLAUDE=false ;;
        cursor)      HAS_CURSOR=false ;;
        codex)       HAS_CODEX=false ;;
        openclaw)    HAS_OPENCLAW=false ;;
        opencode)    HAS_OPENCODE=false ;;
        qwen-code)   HAS_QWEN=false ;;
        copilot)     HAS_COPILOT=false ;;
        hermes)      HAS_HERMES=false ;;
        dsh)         HAS_DSH=false ;;
        pi)          HAS_PI=false ;;
        prime-agent) HAS_PRIME=false ;;
        muse)        HAS_MUSE=false ;;
        grok)        HAS_GROK=false ;;
        agy)         HAS_AGY=false ;;
      esac
    fi
  done
  if [ -n "$_new_found" ]; then
    echo ""
    echo "  New on this machine since you installed ACP:${C_RESET}"
    for _s in $_new_found; do
      for _i in "${!HARNESS_SLUG[@]}"; do
        if [ "${HARNESS_SLUG[$_i]}" = "$_s" ]; then
          ACP_UPDATE_SKIPPED="${ACP_UPDATE_SKIPPED:+$ACP_UPDATE_SKIPPED, }${HARNESS_NAME[$_i]}"
          echo "    ${HARNESS_NAME[$_i]}  ${C_DIM}(${HARNESS_FILES[$_i]})${C_RESET}"
        fi
      done
    done
    echo "  ${C_DIM}Left alone — an update refreshes what you already run, it doesn't"
    echo "  take over something new. To govern them too:${C_RESET}"
    echo "    curl -sf https://agenticcontrolplane.com/install.sh | bash -s -- --only=$(echo "$_new_found" | tr ' ' ',')"
    echo ""
  fi
fi

# Hermes Agent — governed via its native pip plugin. One front door: this
# installer performs the plugin install itself (every harness goes through
# the one-liner). Fail-open: any step failing degrades to
# printing the manual commands, never a broken half-install.
# Cloud-only: acp-hermes governs via a workspace token (without one it passes
# through), so --local skips the plugin install rather than wiring a no-op.
if [ "$HAS_HERMES" = true ] && [ "$LOCAL_MODE" = true ]; then
  echo "  ${C_DIM}Hermes detected — skipped in --local mode (its ACP plugin needs a workspace; local decisions aren't wired there yet).${C_RESET}"
  echo ""
fi
if [ "$HAS_HERMES" = true ] && [ "$LOCAL_MODE" = false ]; then
  echo "  Detected Hermes Agent — installing the ACP plugin…"
  HERMES_PLUGIN_OK=false
  HERMES_SPEC="acp-hermes==$ACP_PIN_HERMES_VERSION"
  # If hermes lives in a pipx venv, the plugin must be injected there —
  # a bare pip install lands in the wrong environment, and pipx venvs ship
  # without pip, so the shebang fallback below can't reach them either.
  # The venv is named after the PyPI package (`hermes-agent`, not `hermes`):
  # read the real name off `pipx list` ("package hermes-agent 0.19.0, ...")
  # instead of guessing it from the command name.
  if command -v pipx > /dev/null 2>&1; then
    HERMES_PIPX_VENV="$(pipx list 2>/dev/null | sed -n 's/^[[:space:]]*package[[:space:]]\{1,\}\(hermes[^[:space:],]*\).*/\1/p' | head -1)"
    if [ -n "$HERMES_PIPX_VENV" ]; then
      pipx inject "$HERMES_PIPX_VENV" "$HERMES_SPEC" --force >/dev/null 2>&1 && HERMES_PLUGIN_OK=true
    fi
  fi
  # Otherwise install with the same interpreter that runs hermes (shebang).
  # Hermes's own installer builds a uv venv with no pip in it, so try
  # `uv pip` against that interpreter when `-m pip` is unavailable. PEP 668
  # boxes will refuse the plain-pip fallback — that's the fail-open path
  # below, not something to --break-system-packages through.
  if [ "$HERMES_PLUGIN_OK" = false ]; then
    HERMES_PY="$(head -1 "$HERMES_BIN" 2>/dev/null | sed -n 's/^#!//p')"
    if [ -n "$HERMES_PY" ] && [ -x "$HERMES_PY" ]; then
      if "$HERMES_PY" -m pip install --upgrade "$HERMES_SPEC" >/dev/null 2>&1; then
        HERMES_PLUGIN_OK=true
      elif command -v uv > /dev/null 2>&1 && uv pip install --python "$HERMES_PY" "$HERMES_SPEC" >/dev/null 2>&1; then
        HERMES_PLUGIN_OK=true
      fi
    fi
  fi
  if [ "$HERMES_PLUGIN_OK" = false ]; then
    pip install --upgrade "$HERMES_SPEC" >/dev/null 2>&1 && HERMES_PLUGIN_OK=true
  fi
  # Hermes treats external plugins as opt-in: without `plugins enable acp` the
  # package is installed but registers no hooks. `enable` is idempotent.
  # Hermes can ask to replace built-in tools even on re-enable. Never let
  # an invisible question consume the user's terminal or piped installer.
  if [ "$HERMES_PLUGIN_OK" = true ]; then
    echo "  [Hermes] Enabling ACP without permission to replace built-in tools..."
  fi
  if [ "$HERMES_PLUGIN_OK" = true ] && "$HERMES_BIN" plugins enable acp </dev/null >/dev/null 2>&1; then
    echo "  ${C_GREEN}✓ Hermes governed${C_RESET} — acp-hermes $ACP_PIN_HERMES_VERSION installed and enabled; it reads the workspace key from ~/.acp/credentials (or ACP_BEARER_TOKEN)."
    echo "    Not signed in yet? acp-hermes login --device"
    INSTALLED="${INSTALLED:+$INSTALLED, }Hermes"
  elif [ "$HERMES_PLUGIN_OK" = true ]; then
    echo "  acp-hermes $ACP_PIN_HERMES_VERSION is installed, but Hermes refused to enable it. Finish with:"
    echo "    $HERMES_BIN plugins enable acp"
    echo "  Guide: https://agenticcontrolplane.com/integrations/hermes"
  else
    echo "  Couldn't install automatically (often a PEP 668 managed environment)."
    echo "  Run it in the Python env that runs hermes:"
    echo "    pip install $HERMES_SPEC && hermes plugins enable acp"
    echo "  Guide: https://agenticcontrolplane.com/integrations/hermes"
  fi
  echo ""
fi

# DeepSeek Harness (dsh) — governed via its native plugin system, same
# one-front-door rule as Hermes (every harness goes through the one-liner). Plugins are profile-scoped, so install into every existing
# profile; `dsh plugin add` is idempotent (pnpm re-links the same package).
# Fail-open: any refusal degrades to printing the manual command.
# Cloud-only like Hermes: @agenticcontrolplane/dsh needs a workspace credential; local
# decisions aren't wired there yet.
if [ "$HAS_DSH" = true ] && [ "$LOCAL_MODE" = true ]; then
  echo "  ${C_DIM}DeepSeek Harness detected — skipped in --local mode (its ACP plugin needs a workspace; local decisions aren't wired there yet).${C_RESET}"
  echo ""
fi
if [ "$HAS_DSH" = true ] && [ "$LOCAL_MODE" = false ]; then
  echo "  Detected DeepSeek Harness — installing the ACP plugin…"
  DSH_PROFILES_INSTALLED=0
  DSH_PROFILES_FAILED=0
  DSH_FAILED_NAMES=""
  DSH_SPEC="@agenticcontrolplane/dsh@$ACP_PIN_DSH_VERSION"
  if [ -n "$DSH_BIN" ] && [ -d "$DSH_HOME_DIR/profiles" ]; then
    for _dsh_prof in "$DSH_HOME_DIR"/profiles/*/; do
      [ -d "$_dsh_prof" ] || continue
      _dsh_prof_name="$(basename "$_dsh_prof")"
      # The installation's shared node_modules dir is not a profile.
      [ "$_dsh_prof_name" = "node_modules" ] && continue
      # The credential is not passed here: the plugin reads ~/.acp/credentials
      # (or ACP_BEARER_TOKEN) itself when dsh boots.
      if "$DSH_BIN" plugin --profile "$_dsh_prof_name" add "$DSH_SPEC" >/dev/null 2>&1; then
        DSH_PROFILES_INSTALLED=$((DSH_PROFILES_INSTALLED + 1))
      else
        DSH_PROFILES_FAILED=$((DSH_PROFILES_FAILED + 1))
        DSH_FAILED_NAMES="${DSH_FAILED_NAMES:+$DSH_FAILED_NAMES, }$_dsh_prof_name"
      fi
    done
  fi
  if [ "$DSH_PROFILES_INSTALLED" -gt 0 ] && [ "$DSH_PROFILES_FAILED" -eq 0 ]; then
    echo "  ${C_GREEN}✓ DeepSeek Harness governed${C_RESET} — plugin $ACP_PIN_DSH_VERSION added to $DSH_PROFILES_INSTALLED profile(s); active from the next dsh boot, and it reads the workspace key from ~/.acp/credentials."
    INSTALLED="${INSTALLED:+$INSTALLED, }DeepSeek Harness"
  elif [ "$DSH_PROFILES_INSTALLED" -gt 0 ]; then
    echo "  DeepSeek Harness: plugin added to $DSH_PROFILES_INSTALLED profile(s); it was refused for: $DSH_FAILED_NAMES (dsh needs Node 22 or newer — a Node 20 default breaks it). For each, run:"
    echo "    dsh plugin --profile <that-profile> add $DSH_SPEC"
    INSTALLED="${INSTALLED:+$INSTALLED, }DeepSeek Harness (partly)"
  else
    # No profile yet, dsh not on PATH, or every add refused (dsh needs Node 22
    # or newer). Plugins are per profile and the profile name is the user's,
    # so print the one step instead of guessing a name.
    if [ -z "$DSH_BIN" ]; then
      echo "  dsh isn't on PATH here, so no profile could be wired. With dsh on PATH, run it against the profile you use:"
    elif [ ! -d "$DSH_HOME_DIR/profiles" ] || [ -z "$(ls -A "$DSH_HOME_DIR/profiles" 2>/dev/null)" ]; then
      echo "  dsh has no profile yet. Create one by starting dsh once, then run it against that profile:"
    else
      echo "  dsh refused the plugin (it needs Node 22 or newer). Run it against the profile you use:"
    fi
    echo "    dsh plugin --profile <your-profile> add $DSH_SPEC"
    echo "  Guide: https://github.com/agentic-control-plane/dsh-acp-plugin"
  fi
  echo ""
fi

# pi (earendil-works) — ships no permission system by design; governed via a
# native TypeScript extension on its tool_call / tool_result events. Same
# one-front-door rule. Extensions are files under ~/.pi/agent/extensions/;
# the global path loads without a project-trust prompt, so governance is on
# before any repo is opened. Fail-open: a fetch failure prints the manual path.
# Cloud-only like Hermes/dsh: the extension reads ~/.acp/credentials; local
# decisions aren't wired there yet.
if [ "$HAS_PI" = true ] && [ "$LOCAL_MODE" = true ]; then
  echo "  ${C_DIM}pi detected — skipped in --local mode (its ACP extension needs a workspace; local decisions aren't wired there yet).${C_RESET}"
  echo ""
fi
if [ "$HAS_PI" = true ] && [ "$LOCAL_MODE" = false ]; then
  echo "  Detected pi — installing the ACP extension…"
  PI_EXT_OK=false
  if mkdir -p "$PI_EXT_DIR" 2>/dev/null && _acp_fetch_pinned \
    "https://raw.githubusercontent.com/agentic-control-plane/pi-acp-plugin/$ACP_PIN_PI_REF/index.ts" \
    "$ACP_PIN_PI_INDEX_SHA" "$PI_EXT_DIR/acp.ts"; then
    PI_EXT_OK=true
  else
    _acp_pin_warn "the pi extension" "Skipping it."
  fi
  if [ "$PI_EXT_OK" = true ]; then
    echo "  ${C_GREEN}✓ pi governed${C_RESET} — extension written to ~/.pi/agent/extensions/acp.ts; active from the next pi session (needs Node 22)."
    echo "  pi shows approval prompts only in its terminal UI. In any other mode, a call that needs approval is blocked."
    INSTALLED="${INSTALLED:+$INSTALLED, }pi"
  else
    # Network refused or the extensions dir isn't writable — print the manual
    # path rather than guessing.
    echo "  Couldn't fetch automatically. Install it by hand:"
    echo "    mkdir -p ~/.pi/agent/extensions && curl -sf https://raw.githubusercontent.com/agentic-control-plane/pi-acp-plugin/$ACP_PIN_PI_REF/index.ts -o ~/.pi/agent/extensions/acp.ts   # expected sha256: $ACP_PIN_PI_INDEX_SHA"
    echo "  Guide: https://agenticcontrolplane.com/integrations/pi"
  fi
  echo ""
fi

# Prime Agent (Prime Intellect) — a pi-mono hard fork that kept pi's extension
# API; governed via the same kind of native TypeScript extension on its
# tool_call / tool_result events (prime-agent-acp-plugin adds an argv-based
# headless fix for prime's hasUI print-mode bug). Same one-front-door rule.
# Extensions under ~/.prime/agent/extensions/ load without a project-trust
# prompt. Fail-open: a fetch failure prints the manual path.
# Cloud-only like pi: the extension reads ~/.acp/credentials; local decisions
# aren't wired there yet.
if [ "$HAS_PRIME" = true ] && [ "$LOCAL_MODE" = true ]; then
  echo "  ${C_DIM}Prime Agent detected — skipped in --local mode (its ACP extension needs a workspace; local decisions aren't wired there yet).${C_RESET}"
  echo ""
fi
if [ "$HAS_PRIME" = true ] && [ "$LOCAL_MODE" = false ]; then
  echo "  Detected Prime Agent — installing the ACP extension…"
  PRIME_EXT_OK=false
  if mkdir -p "$PRIME_EXT_DIR" 2>/dev/null && _acp_fetch_pinned \
    "https://raw.githubusercontent.com/agentic-control-plane/prime-agent-acp-plugin/$ACP_PIN_PRIME_REF/index.ts" \
    "$ACP_PIN_PRIME_INDEX_SHA" "$PRIME_EXT_DIR/acp.ts"; then
    PRIME_EXT_OK=true
  else
    _acp_pin_warn "the Prime Agent extension" "Skipping it."
  fi
  if [ "$PRIME_EXT_OK" = true ]; then
    echo "  ${C_GREEN}✓ Prime Agent governed${C_RESET} — extension written to ~/.prime/agent/extensions/acp.ts; active from the next session or /reload (needs Node 22.8+)."
    INSTALLED="${INSTALLED:+$INSTALLED, }Prime Agent"
  else
    # Network refused or the extensions dir isn't writable — print the manual
    # path rather than guessing.
    echo "  Couldn't fetch automatically. Install it by hand:"
    echo "    mkdir -p ~/.prime/agent/extensions && curl -sf https://raw.githubusercontent.com/agentic-control-plane/prime-agent-acp-plugin/$ACP_PIN_PRIME_REF/index.ts -o ~/.prime/agent/extensions/acp.ts   # expected sha256: $ACP_PIN_PRIME_INDEX_SHA"
    echo "  Guide: https://agenticcontrolplane.com/integrations/prime-agent"
  fi
  echo ""
fi

# Muse Code (Meta) — governed via its native plugin system (behind the
# MUSE_EXPERIMENTAL_PLUGINS flag in the 0.2.1 beta; the flag gates only the
# management CLI, approved hooks fire without it). Our npm package IS the
# plugin bundle. Same one-front-door rule as Hermes/dsh/pi. Fail-open: any
# refusal degrades to printing the manual commands.
# Cloud-only like Hermes/dsh/pi: Muse clears the hook environment, so the
# plugin reads ~/.acp/credentials; local decisions aren't wired there yet.
if [ "$HAS_MUSE" = true ] && [ "$LOCAL_MODE" = true ]; then
  echo "  ${C_DIM}Muse Code detected — skipped in --local mode (its ACP plugin needs a workspace; local decisions aren't wired there yet).${C_RESET}"
  echo ""
fi
if [ "$HAS_MUSE" = true ] && [ "$LOCAL_MODE" = false ]; then
  echo "  Detected Muse Code — installing the ACP plugin…"
  MUSE_PLUGIN_OK=false
  # npm global install, then install+approve the bundle into Muse. The
  # experimental flag is required for the plugins CLI; approved hooks then run
  # without it. All three steps must succeed to claim governed.
  if npm install -g @agenticcontrolplane/muse-code >/dev/null 2>&1; then
    _muse_pkg="$(npm root -g 2>/dev/null)/@agenticcontrolplane/muse-code"
    if [ -d "$_muse_pkg" ] \
      && MUSE_EXPERIMENTAL_PLUGINS=1 muse plugins install "$_muse_pkg" --scope user >/dev/null 2>&1 \
      && MUSE_EXPERIMENTAL_PLUGINS=1 muse plugins approve acp >/dev/null 2>&1; then
      MUSE_PLUGIN_OK=true
    fi
  fi
  if [ "$MUSE_PLUGIN_OK" = true ]; then
    echo "  ${C_GREEN}✓ Muse Code governed${C_RESET} — plugin installed and approved; active from the next Muse session."
    INSTALLED="${INSTALLED:+$INSTALLED, }Muse Code"
  else
    # npm/muse not on PATH here, or an install/approve step refused — print the
    # manual commands rather than guessing.
    echo "  Couldn't finish automatically (npm or muse not on PATH here, or a step refused). Run:"
    echo "    npm install -g @agenticcontrolplane/muse-code"
    echo "    MUSE_EXPERIMENTAL_PLUGINS=1 muse plugins install \"\$(npm root -g)/@agenticcontrolplane/muse-code\" --scope user"
    echo "    MUSE_EXPERIMENTAL_PLUGINS=1 muse plugins approve acp"
    echo "  Guide: https://agenticcontrolplane.com/integrations/muse-code"
  fi
  echo ""
fi

# Grok Build (xAI) — hooks register user-globally in ~/.grok/hooks/*.json (no
# trust prompt). Two raw-file fetches: the hook itself into ~/.acp/hooks and
# the registration JSON into ~/.grok/hooks. NOTE: Grok also auto-loads hooks
# from ~/.claude/settings.json but doesn't parse Claude's output vocabulary,
# so the Claude hook alone would fire and be ignored — this purpose-built hook
# is the governed path. Fail-open: any refusal prints the manual commands.
# Cloud-only like Hermes/dsh/pi/Muse: the hook reads ~/.acp/credentials.
if [ "$HAS_GROK" = true ] && [ "$LOCAL_MODE" = true ]; then
  echo "  ${C_DIM}Grok Build detected — skipped in --local mode (its ACP hook needs a workspace; local decisions aren't wired there yet).${C_RESET}"
  echo ""
fi
if [ "$HAS_GROK" = true ] && [ "$LOCAL_MODE" = false ]; then
  echo "  Detected Grok Build — installing the ACP hook…"
  GROK_HOOK_OK=false
  _grok_raw="https://raw.githubusercontent.com/agentic-control-plane/grok-build-acp-plugin/$ACP_PIN_GROK_REF"
  if mkdir -p "$HOME/.acp/hooks/grok-build" "$HOME/.grok/hooks" 2>/dev/null \
    && _acp_fetch_pinned "$_grok_raw/hook.mjs" "$ACP_PIN_GROK_HOOK_SHA" "$HOME/.acp/hooks/grok-build/hook.mjs" \
    && _acp_fetch_pinned "$_grok_raw/hooks/acp.json" "$ACP_PIN_GROK_JSON_SHA" "$HOME/.grok/hooks/acp.json"; then
    GROK_HOOK_OK=true
  else
    _acp_pin_warn "a Grok Build hook file" "Hook not registered."
  fi
  if [ "$GROK_HOOK_OK" = true ]; then
    echo "  ${C_GREEN}✓ Grok Build governed${C_RESET} — hook registered user-globally; fires in every mode, always-approve included; active from the next Grok session."
    INSTALLED="${INSTALLED:+$INSTALLED, }Grok Build"
  else
    echo "  Couldn't finish automatically (curl refused or a directory wasn't writable). Run:"
    echo "    mkdir -p ~/.acp/hooks/grok-build ~/.grok/hooks"
    echo "    curl -fsSL $_grok_raw/hook.mjs -o ~/.acp/hooks/grok-build/hook.mjs   # expected sha256: $ACP_PIN_GROK_HOOK_SHA"
    echo "    curl -fsSL $_grok_raw/hooks/acp.json -o ~/.grok/hooks/acp.json   # expected sha256: $ACP_PIN_GROK_JSON_SHA"
    echo "  Guide: https://agenticcontrolplane.com/integrations/grok-build"
  fi
  echo ""
fi

# Google Antigravity (agy) — CLI, IDE, and app read ONE shared registration at
# ~/.gemini/config/hooks.json. We MERGE under our own "acp" key via node (the
# hook needs node anyway) — never overwrite: the file may hold user hooks.
if [ "$HAS_AGY" = true ] && [ "$LOCAL_MODE" = true ]; then
  echo "  ${C_DIM}Antigravity detected — skipped in --local mode (its ACP hook needs a workspace; local decisions aren't wired there yet).${C_RESET}"
  echo ""
fi
if [ "$HAS_AGY" = true ] && [ "$LOCAL_MODE" = false ]; then
  echo "  Detected Google Antigravity — installing the ACP hook…"
  AGY_HOOK_OK=false
  _agy_raw="https://raw.githubusercontent.com/agentic-control-plane/antigravity-acp-plugin/$ACP_PIN_AGY_REF"
  if command -v node > /dev/null 2>&1 \
    && mkdir -p "$HOME/.acp/hooks/antigravity" "$HOME/.gemini/config" 2>/dev/null \
    && _acp_fetch_pinned "$_agy_raw/hook.mjs" "$ACP_PIN_AGY_HOOK_SHA" "$HOME/.acp/hooks/antigravity/hook.mjs" \
    && _acp_fetch_pinned "$_agy_raw/hooks/acp.json" "$ACP_PIN_AGY_JSON_SHA" "$HOME/.acp/hooks/antigravity/acp.json" \
    && _acp_json_ok "$HOME/.gemini/config/hooks.json" \
    && HOME="$(_acp_np "$HOME")" node -e 'const fs=require("fs");const p=process.env.HOME+"/.gemini/config/hooks.json";let cur={};try{cur=JSON.parse(fs.readFileSync(p,"utf8").replace(/^\uFEFF/,""))}catch(e){};const add=JSON.parse(fs.readFileSync(process.env.HOME+"/.acp/hooks/antigravity/acp.json","utf8"));fs.writeFileSync(p,JSON.stringify(Object.assign(cur,add),null,2))' 2>/dev/null; then
    AGY_HOOK_OK=true
  else
    _acp_pin_warn "an Antigravity hook file" "Hook not registered."
  fi
  if [ "$AGY_HOOK_OK" = true ]; then
    echo "  ${C_GREEN}✓ Antigravity governed${C_RESET} — registration merged into the shared hooks.json (CLI, IDE, and app); held calls are approved from the console or email; active from the next session."
    INSTALLED="${INSTALLED:+$INSTALLED, }Antigravity"
  elif ! _acp_json_ok "$HOME/.gemini/config/hooks.json" && _acp_names "$HOME/.gemini/config/hooks.json" "hooks/antigravity/hook.mjs"; then
    echo "  Antigravity: ~/.gemini/config/hooks.json is not plain JSON, and it already names the ACP hook. Left unchanged."
    INSTALLED="${INSTALLED:+$INSTALLED, }Antigravity"
  elif [ -s "$HOME/.acp/hooks/antigravity/acp.json" ] && ! _acp_json_ok "$HOME/.gemini/config/hooks.json"; then
    _acp_left "Antigravity"
    echo "  ${C_RED}!${C_RESET} Antigravity is not governed yet: ~/.gemini/config/hooks.json is not plain JSON (comments, or a typo)."
    echo "  The installer left it unchanged so that no setting is lost. Add the \"acp\" entry from"
    echo "  ~/.acp/hooks/antigravity/acp.json to it yourself."
    echo "  Guide: https://agenticcontrolplane.com/integrations/antigravity"
  else
    echo "  Couldn't finish automatically (node/curl refused or a directory wasn't writable). Run:"
    echo "    mkdir -p ~/.acp/hooks/antigravity ~/.gemini/config"
    echo "    curl -fsSL $_agy_raw/hook.mjs -o ~/.acp/hooks/antigravity/hook.mjs   # expected sha256: $ACP_PIN_AGY_HOOK_SHA"
    echo "    curl -fsSL $_agy_raw/hooks/acp.json -o ~/.acp/hooks/antigravity/acp.json   # expected sha256: $ACP_PIN_AGY_JSON_SHA"
    echo "    node -e 'see https://agenticcontrolplane.com/integrations/antigravity#manual-install'"
    echo "  Guide: https://agenticcontrolplane.com/integrations/antigravity"
  fi
  echo ""
fi

# Plugin-governed harnesses (Hermes, dsh, pi, Prime, Muse, Grok, Antigravity)
# are wired above, but they still need what comes AFTER this point: Step 1f
# writes their priced launcher, provider block and agent directive, and
# Step 2 puts the key on this machine (their plugins read ~/.acp/credentials).
# An earlier version exited 0 here on a "hermes-only / pi-only box" — that
# skipped all of it, and because bash was still streaming the script from
# curl, the early exit broke the pipe and `curl | bash` reported 23 even
# though the plugin had installed (harness canary, 2026-10-07). So: only the
# truly-nothing-found case stops here; everything else falls through.
if [ "$HAS_CLAUDE" = false ] && [ "$HAS_CURSOR" = false ] && [ "$HAS_CODEX" = false ] && [ "$HAS_OPENCLAW" = false ] && [ "$HAS_OPENCODE" = false ] && [ "$HAS_QWEN" = false ] && [ "$HAS_COPILOT" = false ] \
  && [ "$HAS_HERMES" = false ] && [ "$HAS_DSH" = false ] && [ "$HAS_PI" = false ] && [ "$HAS_PRIME" = false ] && [ "$HAS_MUSE" = false ] && [ "$HAS_GROK" = false ] && [ "$HAS_AGY" = false ]; then
  echo "  ${C_RED}No supported AI clients detected.${C_RESET}"
  if [ -n "$ACP_ONLY" ] && [ "$ACP_ONLY" != "all" ]; then
    echo "  You asked for: $ACP_ONLY — none of those were found on this machine (checked as $(id -un 2>/dev/null || echo this user); a tool installed for another user, or outside PATH and ~/.local/bin, isn't seen)."
  fi
  echo "  Supported: Claude Code, Cursor, OpenAI Codex CLI, GitHub Copilot, OpenClaw, opencode, Qwen Code, pi, Prime Agent, Muse Code, Grok Build, Antigravity, Hermes Agent, DeepSeek Harness"
  echo "  Hermes Agent? It has a native pip plugin instead:"
  echo "    pip install acp-hermes && hermes plugins enable acp && acp-hermes login"
  echo "  Guide: https://agenticcontrolplane.com/integrations/hermes"
  echo "  DeepSeek Harness? Same idea, its native plugin system:"
  echo "    dsh plugin --profile <your-profile> add @agenticcontrolplane/dsh"
  echo "  Guide: https://github.com/agentic-control-plane/dsh-acp-plugin"
  echo "  pi (earendil-works)? A native extension file:"
  echo "    mkdir -p ~/.pi/agent/extensions && curl -sf https://raw.githubusercontent.com/agentic-control-plane/pi-acp-plugin/$ACP_PIN_PI_REF/index.ts -o ~/.pi/agent/extensions/acp.ts   # expected sha256: $ACP_PIN_PI_INDEX_SHA"
  echo "  Guide: https://agenticcontrolplane.com/integrations/pi"
  echo "  Prime Agent? Same idea, a native extension file:"
  echo "    mkdir -p ~/.prime/agent/extensions && curl -sf https://raw.githubusercontent.com/agentic-control-plane/prime-agent-acp-plugin/$ACP_PIN_PRIME_REF/index.ts -o ~/.prime/agent/extensions/acp.ts   # expected sha256: $ACP_PIN_PRIME_INDEX_SHA"
  echo "  Guide: https://agenticcontrolplane.com/integrations/prime-agent"
  echo ""
  echo "  Install one first, then re-run this script."
  ACP_OUTCOME="unsupported"
  if [ "$ACP_NONBLOCK" = true ]; then
    if [ "$ACP_RAN_BY" = script ]; then _nb_exit=2; else _nb_exit=1; fi
    _acp_report unsupported "$_nb_exit" >/dev/null
    _ACP_REPORTED=true
    echo "ACP_STATUS=error"
    exit "$_nb_exit"
  fi
  exit 1
fi

TARGETS=""
if [ "$HAS_CLAUDE" = true ]; then TARGETS="Claude Code"; fi
if [ "$HAS_CURSOR" = true ]; then
  if [ -n "$TARGETS" ]; then TARGETS="$TARGETS + Cursor"; else TARGETS="Cursor"; fi
fi
if [ "$HAS_CODEX" = true ]; then
  if [ -n "$TARGETS" ]; then TARGETS="$TARGETS + Codex"; else TARGETS="Codex"; fi
fi
# OpenClaw has no local mode yet (skipped at its setup step).
if [ "$HAS_OPENCLAW" = true ] && [ "$LOCAL_MODE" != true ]; then
  if [ -n "$TARGETS" ]; then TARGETS="$TARGETS + OpenClaw"; else TARGETS="OpenClaw"; fi
fi
if [ "$HAS_OPENCODE" = true ]; then
  if [ -n "$TARGETS" ]; then TARGETS="$TARGETS + opencode"; else TARGETS="opencode"; fi
fi
if [ "$HAS_QWEN" = true ]; then
  if [ -n "$TARGETS" ]; then TARGETS="$TARGETS + Qwen Code"; else TARGETS="Qwen Code"; fi
fi
if [ "$HAS_COPILOT" = true ]; then
  if [ -n "$TARGETS" ]; then TARGETS="$TARGETS + GitHub Copilot"; else TARGETS="GitHub Copilot"; fi
fi
[ "$HAS_HERMES" = true ] && TARGETS="${TARGETS:+$TARGETS + }Hermes"
[ "$HAS_DSH" = true ] && TARGETS="${TARGETS:+$TARGETS + }DeepSeek Harness"
[ "$HAS_PI" = true ] && TARGETS="${TARGETS:+$TARGETS + }pi"
[ "$HAS_PRIME" = true ] && TARGETS="${TARGETS:+$TARGETS + }Prime Agent"
[ "$HAS_MUSE" = true ] && TARGETS="${TARGETS:+$TARGETS + }Muse Code"
[ "$HAS_GROK" = true ] && TARGETS="${TARGETS:+$TARGETS + }Grok Build"
[ "$HAS_AGY" = true ] && TARGETS="${TARGETS:+$TARGETS + }Antigravity"

# Machine-readable form of the same detection, sent with the device-code
# request so the minted key records WHICH harness it was wired for. The
# gateway defaults this to "unknown" when absent, which is what every key
# minted through device flow has been labelled until now — and device flow
# is the best-converting install path we have, so it was also the only one
# we could not attribute. Gateway clips to 64 chars.
CLIENT_SLUG=""
_add_slug() { if [ -n "$CLIENT_SLUG" ]; then CLIENT_SLUG="$CLIENT_SLUG+$1"; else CLIENT_SLUG="$1"; fi; }
[ "$HAS_CLAUDE" = true ] && _add_slug "claude-code"
[ "$HAS_CURSOR" = true ] && _add_slug "cursor"
[ "$HAS_CODEX" = true ] && _add_slug "codex"
[ "$HAS_OPENCLAW" = true ] && [ "$LOCAL_MODE" != true ] && _add_slug "openclaw"
[ "$HAS_OPENCODE" = true ] && _add_slug "opencode"
[ "$HAS_QWEN" = true ] && _add_slug "qwen-code"
[ "$HAS_COPILOT" = true ] && _add_slug "copilot"
[ "$HAS_HERMES" = true ] && _add_slug "hermes"
[ "$HAS_DSH" = true ] && _add_slug "dsh"
[ "$HAS_PI" = true ] && _add_slug "pi"
[ "$HAS_PRIME" = true ] && _add_slug "prime-agent"
[ "$HAS_MUSE" = true ] && _add_slug "muse"
[ "$HAS_GROK" = true ] && _add_slug "grok"
[ "$HAS_AGY" = true ] && _add_slug "antigravity"
[ -n "$CLIENT_SLUG" ] || CLIENT_SLUG="cli"

echo ""
echo "  Wiring $TARGETS"
echo "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

mkdir -p "$CONFIG_DIR"

# ── Shared: write govern.mjs ──────────────────────────────────────────
ACP_STEP="govern_mjs"
# Single dispatcher script used by non-plugin clients (Cursor, Codex,
# opencode) and as the Claude Code fallback. The CANONICAL copy lives in
# the plugin repo (bin/govern.mjs — scoped-token exchange + the govern.*
# control-plane endpoint); fetch it so hook fixes reach these harnesses
# without an installer release. The inline copy below is the offline
# fallback only.

# Old version, read from whatever is already on disk, before it's
# overwritten below — acp-update prints old -> new so a refresh is visible.
GOVERN_OLD_VERSION="$(grep -o 'PLUGIN_VERSION = "[^"]*"' "$CONFIG_DIR/govern.mjs" 2>/dev/null | head -1 | sed 's/.*"\(.*\)"/\1/')"
echo "  [ACP] Installing governance hook script..."
GOVERN_RAW_URL="https://raw.githubusercontent.com/agentic-control-plane/$ACP_PIN_GOVERN_REPO/$ACP_PIN_GOVERN_REF/bin/govern.mjs"
# In --local mode the fetched copy must actually carry the local decision
# path (runLocal). A canonical copy without it would exit silently on every
# call — "local mode active" with zero governance and zero audit. Never
# brick, never silently: such a copy is rejected in favor of the bundled one.
# Pinned (acp-install#29): fetched to a private temp file, sha256-verified
# against ACP_PIN_GOVERN_SHA, then renamed into place. Offline, a 404, or a
# checksum mismatch all land on the bundled copy below — never silently: a
# rejected file warns, an unreachable one prints a one-line notice, and a
# verified file that fails the sanity checks says which check. The install
# never prompts and never fails here.
GOVERN_FETCHED="$CONFIG_DIR/govern.mjs.pinned"
rm -f "$GOVERN_FETCHED"
GOVERN_PINNED_OK=false
if _acp_fetch_pinned "$GOVERN_RAW_URL" "$ACP_PIN_GOVERN_SHA" "$GOVERN_FETCHED"; then
  if ! head -1 "$GOVERN_FETCHED" | grep -q "node"; then
    echo "  ${C_RED}[ACP] WARNING:${C_RESET} pinned govern.mjs verified but has no node shebang — using the bundled copy." >&2
  elif [ "$LOCAL_MODE" = true ] && ! grep -q "runLocal" "$GOVERN_FETCHED"; then
    echo "  ${C_RED}[ACP] WARNING:${C_RESET} pinned govern.mjs verified but lacks the local decision path (runLocal) — using the bundled copy so --local keeps governing." >&2
  elif mv -f "$GOVERN_FETCHED" "$CONFIG_DIR/govern.mjs"; then
    GOVERN_PINNED_OK=true
  else
    echo "  ${C_RED}[ACP] WARNING:${C_RESET} could not move the verified govern.mjs into place — using the bundled copy." >&2
  fi
elif [ "$ACP_PIN_FAIL" = "checksum" ]; then
  _acp_pin_warn "govern.mjs" "Using the bundled copy instead."
else
  echo "  ${C_DIM}[ACP] pinned govern.mjs unavailable, using bundled copy${C_RESET}" >&2
fi
if [ "$GOVERN_PINNED_OK" = true ]; then
  GOVERN_SOURCE="canonical (plugin repo, pinned + sha256-verified)"
else
  rm -f "$GOVERN_FETCHED"
  GOVERN_SOURCE="bundled fallback"
  # The bundled copy is written to a sibling file first and only promoted
  # when it is NOT a downgrade. A failed fetch on a machine that already
  # has a newer govern.mjs must keep that file: on 2026-11-02 a real
  # customer's 0.28.0 was silently overwritten by this fallback and every
  # tool call ran the older hook. Never brick, never silently.
  GOVERN_BUNDLED="$CONFIG_DIR/govern.mjs.bundled"
  cat > "$GOVERN_BUNDLED" << 'GOVERN'
#!/usr/bin/env node

// ACP Governance Hook — Pre- and Post-ToolUse interceptor
//
// Dispatches on input.hook_event_name:
//   PreToolUse  (default)  — /govern/tool-use   — can deny the call
//   PostToolUse            — /govern/tool-output — scans returned data
//
// PreToolUse flow (v0.5.0):
//   1. Call /govern/tool-use to get the policy decision (deny / ask / allow).
//   2. If decision is deny / ask, emit accordingly and exit.
//   3. If decision is allow AND the tool matches a vendor pattern (e.g.
//      Bash.gh, curl github.com), request a short-lived ACP-issued scoped
//      token from /api/v1/scoped-tokens, then mutate the Bash command to
//      prefix the token as an env var (`GH_TOKEN=<acp_token> gh ...`).
//      The user's local long-lived PAT is never read or used by the agent.
//   4. If the user hasn't connected the provider, emit deny with a clickable
//      connect URL so they can complete OAuth without leaving the IDE.
//   5. If the scoped-token endpoint isn't enabled (404), pass through —
//      existing local-credential workflows continue unchanged.
//
// Outcome categories — keep the prefixes distinct so a user can tell
// at-a-glance what happened:
//   "[ACP] Denied by policy: ..."            (policy said no — all tiers)
//   "[ACP] Held for your approval: ACP-..."  (waiting on a human — summary and link follow)
//   "[ACP] ⚠ UNGOVERNED: gateway unreachable" (interactive lapse — proceeded, logged)
//   "[ACP] Gateway unreachable ... stays blocked" (unattended tier fail-closed)
//
// Phase 1 of cross-arch credential brokering — see
// gatewaystack-connect/docs/cross-arch-governance-strategy.md (parent
// epic gatewaystack-connect#114, this work tracked at gatewaystack-connect#115).
//
// Unreachability posture (#385, 2026-07-21): interactive tier fails OPEN
// with a loud UNGOVERNED warning + ~/.acp/lapse.log entry (never-brick:
// an ACP outage must not freeze every governed session); subagent /
// background tiers fail CLOSED (nobody is watching — the block IS the
// safety net). Since v0.14.0 (gatewaystack-connect#902) an interactive
// lapse is also queued per session under ~/.acp/lapse-pending/ and carried
// on the session's next PostToolUse as `pre_lapse`, so the gateway gets a
// row for the call that ran ungoverned instead of only the local log. Note: before v0.6.5 this comment claimed fail-open while
// the code failed closed — the posture is now real, decided, and tested.
// A machine that has never had an answer from ACP (no ~/.acp/first-contact)
// proceeds on every tier with a "not protected yet" notice and a lapse.log
// line, unless the operator chose to fail closed or enrollment is required.
// After the first answer the posture above applies unchanged.
// Fails OPEN on /api/v1/scoped-tokens errors by default — server-side
// per-tenant policy can flip this to fail-closed. The plugin currently
// always fails open on token-request errors and surfaces a stderr warning;
// future versions will respect the server's `scopedTokensFailMode` policy.

import { readFileSync, appendFileSync, existsSync, mkdirSync, writeFileSync, unlinkSync, readdirSync, statSync, lstatSync, openSync, readSync, closeSync, chmodSync, fstatSync, writeSync, fchmodSync, renameSync, mkdtempSync, rmSync, constants } from "fs";
import { homedir, tmpdir } from "os";
import { join, isAbsolute } from "path";
import { createHash } from "crypto";
import { pathToFileURL, fileURLToPath } from "url";
import { spawn } from "child_process";
import { rmdirSync } from 'node:fs';
import { stripVTControlCharacters } from "node:util";

// Data-plane base. Vendor egress proxying (e.g. GH_HOST → /api/v3) must
// stay on the main gateway — those routes are not served by the
// control-plane service.
// The ACP_*_BASE env vars may only pick an allowlisted https ACP host; see
// lib/acp-base.mjs for the rules. The block between the markers is that file
// with `export ` removed — test/acp-base.test.mjs checks the two are identical.
// acp-base:begin
const ACP_HOSTS = ["api.agenticcontrolplane.com", "govern.agenticcontrolplane.com", "cloud.agenticcontrolplane.com"];

function acpBaseCheck(raw, dev) {
  let u;
  try { u = new URL(String(raw).trim()); } catch { return { why: "not a valid URL" }; }
  if (u.username || u.password) return { why: "credentials in URL" };
  const host = u.hostname.toLowerCase();
  if (dev) {
    const loopback = host === "localhost" || host === "127.0.0.1" || host === "[::1]";
    if (u.protocol === "https:" || (u.protocol === "http:" && loopback)) return { ok: u.origin };
    return { why: "dev override must be https, or http on a loopback host" };
  }
  if (u.protocol !== "https:") return { why: "must be https" };
  if (!ACP_HOSTS.includes(host)) return { why: `host is not one of ${ACP_HOSTS.join(", ")}` };
  if (u.port) return { why: "explicit port not allowed" };
  return { ok: u.origin };
}

// Env override: an allowlisted origin, or `fallback` (with one warn call).
function resolveAcpBase(raw, fallback, warn = () => {}) {
  if (typeof raw !== "string" || raw.trim() === "") return fallback;
  const r = acpBaseCheck(raw, false);
  if (r.ok === undefined) { warn(raw.trim(), r.why); return fallback; }
  return r.ok;
}

// Dev/test override file: the first non-blank, non-comment line is the URL.
// Returns the validated origin, or undefined (missing, empty or invalid file).
function readDevBaseOverride(path, warn = () => {}) {
  let text;
  try { text = readFileSync(path, "utf8"); } catch { return undefined; }
  const line = text.split("\n").map((l) => l.trim()).find((l) => l && !l.startsWith("#"));
  if (!line) return undefined;
  const r = acpBaseCheck(line, true);
  if (r.ok === undefined) { warn(line, `${path}: ${r.why}`); return undefined; }
  return r.ok;
}
// acp-base:end

// Network route for every call to ACP: the platform fetch unless a proxy
// (HTTPS_PROXY, or ~/.acp/network.json) or a company CA file (network.json
// `caFile`) is configured; see lib/acp-net.mjs for the rules. The block
// between the markers is that file's block with `export ` removed —
// test/acp-net.test.mjs checks the two are identical. Every request to ACP
// below goes through acpFetch().
// acp-net:begin
// How long the proxy gets to accept the TCP connection before the request
// goes direct instead.
const NET_PROXY_CONNECT_MS = 1000;
// Once connected, the proxy has until this share of the caller's budget
// (from the start of the request) to answer the CONNECT.
const NET_PROXY_ANSWER_SHARE = 0.5;
// The budget assumed when a caller passes none: the per-request timeout most
// of the hook's calls to ACP use.
const NET_DEFAULT_BUDGET_MS = 4000;
// After a proxy failure, when ACP answered the direct attempt, go direct for this long.
const NET_PROXY_SKIP_MS = 60_000;
const NET_SKIP_FILE = "proxy-skip.json";
const NET_SKIP_MAX_BYTES = 4096;
// An error body longer than this is not read for ACP's JSON shape.
const NET_SHAPE_MAX_BYTES = 64 * 1024;

// A CA file larger than this is not read: a certificate bundle is far
// smaller, and a synchronous read of a huge file would stall the hook.
const NET_CA_MAX_BYTES = 4 * 1024 * 1024;

function netAbortError() {
  const e = new Error("This operation was aborted");
  e.name = "AbortError";
  return e;
}

function netBareHost(hostname) {
  return String(hostname).toLowerCase().replace(/^\[|\]$/g, "");
}

// "http://user:pass@host:port" -> { host, port, auth, label }, or null when
// empty, malformed, or not an http:// proxy. `label` never carries credentials.
function parseProxy(raw) {
  if (typeof raw !== "string" || raw.trim() === "") return null;
  const text = raw.trim();
  try {
    const u = new URL(text.includes("://") ? text : `http://${text}`);
    if (u.protocol !== "http:" || !u.hostname) return null;
    const host = netBareHost(u.hostname);
    const port = Number(u.port) || 80;
    const auth = u.username
      ? "Basic " + Buffer.from(`${decodeURIComponent(u.username)}:${decodeURIComponent(u.password)}`).toString("base64")
      : null;
    return { host, port, auth, label: `${host}:${port}` };
  } catch {
    return null;
  }
}

// NO_PROXY: comma-separated; "*" matches everything; an entry matches the
// host itself and its subdomains; an optional ":port" must match too.
function noProxyMatch(hostname, port, noProxy) {
  if (typeof noProxy !== "string" || noProxy.trim() === "") return false;
  const host = netBareHost(hostname);
  for (const part of noProxy.split(",")) {
    let entry = part.trim().toLowerCase();
    if (!entry) continue;
    if (entry === "*") return true;
    let entryPort = "";
    const m = entry.match(/^([^:]*|\[.*\]):(\d+)$/);
    if (m) { entry = m[1]; entryPort = m[2]; }
    entry = netBareHost(entry).replace(/^\*?\./, "");
    if (!entry) continue;
    if (entryPort && entryPort !== String(port)) continue;
    if (host === entry || host.endsWith(`.${entry}`)) return true;
  }
  return false;
}

// ~/.acp/network.json -> { proxy, caFile }. Anything unexpected (missing,
// not a regular file, bad JSON, relative caFile) reads as "not configured".
function readNetworkFile(dir) {
  try {
    const p = join(dir, "network.json");
    if (!lstatSync(p).isFile()) return { proxy: null, caFile: null };
    const j = JSON.parse(readFileSync(p, "utf8"));
    if (!j || typeof j !== "object" || Array.isArray(j)) return { proxy: null, caFile: null };
    return {
      proxy: typeof j.proxy === "string" && j.proxy.trim() ? j.proxy.trim() : null,
      caFile: typeof j.caFile === "string" && isAbsolute(j.caFile) ? j.caFile : null,
    };
  } catch {
    return { proxy: null, caFile: null };
  }
}

function netPickEnv(env, names) {
  for (const n of names) {
    const v = env?.[n];
    if (typeof v === "string" && v.trim()) return v.trim();
  }
  return "";
}

// -> { proxy: {host,port,auth,label} | null, noProxy, caFile, extraCaFile, dir }
function resolveNetwork(env = process.env, dir = join(homedir(), ".acp")) {
  const file = readNetworkFile(dir);
  return {
    proxy: parseProxy(netPickEnv(env, ["HTTPS_PROXY", "https_proxy"])) ?? parseProxy(file.proxy ?? ""),
    noProxy: netPickEnv(env, ["NO_PROXY", "no_proxy"]),
    caFile: file.caFile,
    extraCaFile: netPickEnv(env, ["NODE_EXTRA_CA_CERTS"]) || null,
    dir,
  };
}

// null = use the platform fetch exactly as before. Otherwise the route for
// this URL: { proxy | null, caFile | null, extraCaFile, host, port, path, dir }.
function routeFor(url, net) {
  let u;
  try { u = new URL(String(url)); } catch { return null; }
  if (u.protocol !== "https:" || !net) return null;
  const port = Number(u.port) || 443;
  const proxy = net.proxy && !noProxyMatch(u.hostname, port, net.noProxy) ? net.proxy : null;
  if (!proxy && !net.caFile) return null;
  return {
    proxy, caFile: net.caFile ?? null, extraCaFile: net.extraCaFile ?? null,
    host: netBareHost(u.hostname), port, path: `${u.pathname}${u.search}`,
    dir: net.dir ?? null,
  };
}

// The text of a CA file, or null. Only a regular file of at most
// NET_CA_MAX_BYTES is read: a FIFO or device would block the read past the
// hook's time limit. Opened non-blocking and checked again on the descriptor,
// so a path swapped between the two checks is still refused. Never throws.
function netReadCaFile(path) {
  let fd = null;
  try {
    if (!statSync(path).isFile()) return null;
    fd = openSync(path, constants.O_RDONLY | (constants.O_NONBLOCK ?? 0));
    const st = fstatSync(fd);
    if (!st.isFile() || st.size > NET_CA_MAX_BYTES) return null;
    return readFileSync(fd, "utf8");
  } catch {
    return null;
  } finally {
    if (fd !== null) try { closeSync(fd); } catch { /* already closed */ }
  }
}

async function netLoadCa(route) {
  if (!route.caFile) return undefined; // Node's own trust list, NODE_EXTRA_CA_CERTS included
  const tls = await import("node:tls");
  const ca = [...tls.rootCertificates];
  for (const f of [route.extraCaFile, route.caFile]) {
    if (!f) continue;
    // Regular files of bundle size only; anything else adds nothing.
    const text = netReadCaFile(f);
    if (text !== null) ca.push(text);
  }
  return ca;
}

// Identifies the network.json in force: a skip recorded under another one
// does not apply.
function netFileKey(dir) {
  try {
    const s = lstatSync(join(dir, "network.json"));
    return `${s.mtimeMs}:${s.size}:${s.ino}`;
  } catch {
    return "none";
  }
}

// True when the proxy-skip file says to go direct past `label` at time `now`.
// Only a small regular file is read (no symlink, FIFO or device). Never throws.
function netSkipActive(dir, label, now) {
  if (!dir) return false;
  let fd = null;
  try {
    const p = join(dir, NET_SKIP_FILE);
    if (!lstatSync(p).isFile()) return false;
    fd = openSync(p, constants.O_RDONLY | (constants.O_NONBLOCK ?? 0) | (constants.O_NOFOLLOW ?? 0));
    const st = fstatSync(fd);
    if (!st.isFile() || st.size > NET_SKIP_MAX_BYTES) return false;
    const j = JSON.parse(readFileSync(fd, "utf8"));
    return !!j && j.proxy === label && j.network === netFileKey(dir) &&
      typeof j.until === "number" && now < j.until && j.until - now <= NET_PROXY_SKIP_MS;
  } catch {
    return false;
  } finally {
    if (fd !== null) try { closeSync(fd); } catch { /* already closed */ }
  }
}

// Records the skip, owner-only. Written to a new temp file in the same
// directory (O_EXCL, so nothing planted there is opened) and renamed over
// the target, so a link at the target is replaced, never written through.
// Best-effort: a failure leaves no skip and removes the temp file. Never throws.
function netSkipStart(dir, label, now) {
  if (!dir) return;
  let fd = null;
  let tmp = null;
  try {
    tmp = join(dir, `${NET_SKIP_FILE}.${process.pid}.${Math.random().toString(36).slice(2)}.tmp`);
    fd = openSync(tmp, constants.O_WRONLY | constants.O_CREAT | constants.O_EXCL, 0o600);
    try { fchmodSync(fd, 0o600); } catch { /* best-effort */ }
    writeSync(fd, JSON.stringify({ proxy: label, until: now + NET_PROXY_SKIP_MS, network: netFileKey(dir) }));
    closeSync(fd);
    fd = null;
    renameSync(tmp, join(dir, NET_SKIP_FILE));
    tmp = null;
  } catch {
    /* best-effort */
  } finally {
    if (fd !== null) try { closeSync(fd); } catch { /* already closed */ }
    if (tmp !== null) try { unlinkSync(tmp); } catch { /* never created */ }
  }
}

function netSkipEnd(dir) {
  if (!dir) return;
  try { unlinkSync(join(dir, NET_SKIP_FILE)); } catch { /* none to end */ }
}

// True when a direct answer came from ACP: a 2xx, or a body that is a JSON
// object with `ok` false or a string `reason`, `error` or `code`. Reads at
// most NET_SHAPE_MAX_BYTES of a clone (more = not ACP's), so the caller
// still gets the whole body. Never throws.
async function netFromAcp(res) {
  if (res.ok) return true;
  let reader = null;
  try {
    if (Number(res.headers.get("content-length")) > NET_SHAPE_MAX_BYTES) return false;
    const body = res.clone().body;
    if (!body) return false;
    reader = body.getReader();
    const chunks = [];
    let total = 0;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > NET_SHAPE_MAX_BYTES) return false;
      chunks.push(value);
    }
    reader = null;
    const j = JSON.parse(Buffer.concat(chunks).toString("utf8"));
    return !!j && typeof j === "object" && !Array.isArray(j) &&
      (j.ok === false || ["reason", "error", "code"].some((k) => typeof j[k] === "string"));
  } catch {
    return false;
  } finally {
    // Stop reading the clone; the caller's copy is unaffected.
    if (reader) reader.cancel().catch(() => {});
  }
}

// Resolves to the tunnel socket once the proxy answers 2xx. `answerBy` is the
// clock time by which the CONNECT must be answered.
function netProxyConnect(http, route, signal, answerBy) {
  return new Promise((resolve, reject) => {
    const target = `${route.host.includes(":") ? `[${route.host}]` : route.host}:${route.port}`;
    const req = http.request({
      host: route.proxy.host, port: route.proxy.port, method: "CONNECT", path: target, agent: false,
      headers: { Host: target, ...(route.proxy.auth ? { "Proxy-Authorization": route.proxy.auth } : {}) },
    });
    let done = false;
    let timer = null;
    const finish = (fn, v) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      signal?.removeEventListener("abort", onAbort);
      fn(v);
    };
    const onAbort = () => { req.destroy(); finish(reject, netAbortError()); };
    const giveUp = (what) => {
      req.destroy();
      const e = new Error(`proxy ${route.proxy.label} ${what}`);
      e.proxyUnreachable = true;
      finish(reject, e);
    };
    timer = setTimeout(() => giveUp("did not accept the connection"), Math.max(0, Math.min(NET_PROXY_CONNECT_MS, answerBy - Date.now())));
    req.once("socket", (s) => {
      s.once("connect", () => {
        if (done) return;
        clearTimeout(timer);
        timer = setTimeout(() => giveUp("did not answer"), Math.max(0, answerBy - Date.now()));
      });
    });
    signal?.addEventListener("abort", onAbort, { once: true });
    req.once("connect", (res, socket, head) => {
      if (res.statusCode < 200 || res.statusCode > 299) {
        socket.destroy();
        const e = new Error(`proxy ${route.proxy.label} refused the connection (HTTP ${res.statusCode})`);
        e.proxyRefused = true;
        finish(reject, e);
        return;
      }
      if (head && head.length) socket.unshift(head);
      finish(resolve, socket);
    });
    req.once("error", (err) => {
      const e = new Error(`proxy ${route.proxy.label} unreachable (${err?.code || err?.message || "error"})`);
      e.proxyUnreachable = true;
      finish(reject, e);
    });
    req.end();
  });
}

function netTlsConnect(tls, isIP, route, rawSocket, ca, signal) {
  return new Promise((resolve, reject) => {
    const socket = tls.connect({
      host: route.host, port: route.port,
      ...(isIP(route.host) ? {} : { servername: route.host }),
      ...(rawSocket ? { socket: rawSocket } : {}),
      ...(ca ? { ca } : {}),
      ALPNProtocols: ["http/1.1"],
    });
    let done = false;
    const finish = (fn, v) => {
      if (done) return;
      done = true;
      signal?.removeEventListener("abort", onAbort);
      fn(v);
    };
    const onAbort = () => { socket.destroy(); finish(reject, netAbortError()); };
    signal?.addEventListener("abort", onAbort, { once: true });
    socket.once("secureConnect", () => finish(resolve, socket));
    socket.once("error", (err) => {
      socket.destroy();
      finish(reject, new Error(`secure connection to ${route.host} failed (${err?.code || err?.message || "error"})`));
    });
  });
}

function netRequest(http, socket, init, route, signal) {
  return new Promise((resolve, reject) => {
    const headers = {};
    const given = init.headers ?? {};
    const pairs = typeof given.entries === "function" && typeof given.get === "function" ? [...given.entries()] : Object.entries(given);
    for (const [k, v] of pairs) headers[k] = String(v);
    const body = init.body == null ? null : Buffer.from(String(init.body), "utf8");
    if (body && !Object.keys(headers).some((k) => k.toLowerCase() === "content-length")) headers["Content-Length"] = String(body.length);
    const req = http.request({
      host: route.host, port: route.port, defaultPort: 443,
      method: init.method || "GET", path: route.path, headers,
      // No `agent` key here: Node uses createConnection only when no agent is
      // set (agent: false would make a new agent that dials the host itself).
      createConnection: () => socket,
    });
    let done = false;
    const finish = (fn, v) => {
      if (done) return;
      done = true;
      signal?.removeEventListener("abort", onAbort);
      socket.destroy();
      fn(v);
    };
    const onAbort = () => { req.destroy(); finish(reject, netAbortError()); };
    signal?.addEventListener("abort", onAbort, { once: true });
    req.once("error", (err) => finish(reject, new Error(`request to ${route.host} failed (${err?.code || err?.message || "error"})`)));
    req.once("response", (res) => {
      const chunks = [];
      res.on("data", (c) => chunks.push(c));
      res.once("error", (err) => finish(reject, new Error(`response from ${route.host} failed (${err?.code || err?.message || "error"})`)));
      res.once("end", () => {
        const code = Number(res.statusCode);
        const status = code >= 200 && code <= 599 ? code : 502;
        const h = new Headers();
        for (const [k, v] of Object.entries(res.headers)) {
          try { if (v !== undefined) h.set(k, Array.isArray(v) ? v.join(", ") : String(v)); } catch { /* skip a header fetch would reject */ }
        }
        const payload = status === 204 || status === 205 || status === 304 ? null : Buffer.concat(chunks);
        let response;
        try { response = new Response(payload, { status, statusText: res.statusMessage || "", headers: h }); }
        catch { response = new Response(payload, { status, headers: h }); }
        finish(resolve, response);
      });
    });
    req.end(body ?? undefined);
  });
}

// fetch-shaped: resolves to a real Response; rejects with an Error whose
// message says which hop failed, or with name "AbortError" when init.signal fires.
// Supports what the hook uses: method, headers, a string body, signal.
// `opts.budgetMs` is the caller's total time limit for this request (its
// abort timer), which sets the proxy's answer window; `opts.now` is the
// clock for the proxy-skip memory (tests).
async function tunnelFetch(url, init = {}, route, opts = {}) {
  const startedAt = Date.now();
  const budgetMs = Number(opts?.budgetMs) > 0 ? Number(opts.budgetMs) : NET_DEFAULT_BUDGET_MS;
  const now = typeof opts?.now === "function" ? opts.now : Date.now;
  const signal = init.signal;
  if (signal?.aborted) throw netAbortError();
  const [http, tls, net] = await Promise.all([import("node:http"), import("node:tls"), import("node:net")]);
  const ca = await netLoadCa(route);
  // Aborted while the modules or the CA file loaded: no listener saw it.
  if (signal?.aborted) throw netAbortError();
  let rawSocket = null;
  let proxyNote = "";
  let skipping = false;
  if (route.proxy) {
    if (netSkipActive(route.dir, route.proxy.label, now())) {
      skipping = true;
      proxyNote = `proxy ${route.proxy.label} failed recently and is skipped`;
    } else {
      try {
        const answerMs = Math.min(budgetMs, Math.max(NET_PROXY_CONNECT_MS, budgetMs * NET_PROXY_ANSWER_SHARE));
        rawSocket = await netProxyConnect(http, route, signal, startedAt + answerMs);
      } catch (err) {
        // The caller gave up: report that. The proxy could not be reached (off
        // the office network), did not answer in time, or refused the tunnel
        // (it does not carry this host): go direct once with what is left of
        // the budget. If that fails too, the error names both.
        if (!err?.proxyUnreachable && !err?.proxyRefused) throw err;
        proxyNote = err.message;
      }
    }
  }
  if (!proxyNote) {
    const socket = await netTlsConnect(tls, net.isIP, route, rawSocket, ca, signal);
    return await netRequest(http, socket, init, route, signal);
  }
  // One direct attempt after a proxy failure (or while the proxy is skipped).
  let res;
  try {
    res = route.caFile
      ? await netRequest(http, await netTlsConnect(tls, net.isIP, route, null, ca, signal), init, route, signal)
      : await fetch(url, init);
  } catch (direct) {
    netSkipEnd(route.dir);
    if (direct?.name === "AbortError" || direct?.name === "TimeoutError") throw direct;
    throw new Error(`${proxyNote}; direct connection also failed (${direct?.cause?.code || direct?.message || "error"})`);
  }
  // Skip the proxy only once ACP itself has answered directly; any other
  // answer ends a skip, so the next call tries the proxy again.
  const fromAcp = await netFromAcp(res);
  if (!fromAcp) netSkipEnd(route.dir);
  else if (!skipping) netSkipStart(route.dir, route.proxy.label, now());
  // Off the proxy, a 401/403 that is not ACP's may be a firewall's block
  // page, not ACP rejecting the key: report it as a failed connection.
  if ((res.status === 401 || res.status === 403) && !fromAcp) {
    throw new Error(`${proxyNote}; direct connection got HTTP ${res.status} that is not from ACP`);
  }
  return res;
}

// Drop-in for fetch(url, init) on every call to ACP. `opts.budgetMs` is the
// caller's time limit for the request (see tunnelFetch). `opts.env` /
// `opts.dir` are for callers that carry their own environment or ~/.acp
// location, and tests; `opts.now` is for tests.
let netCached;
function acpFetch(url, init, opts) {
  let route = null;
  try {
    const own = opts && (opts.env !== undefined || opts.dir !== undefined);
    const net = own ? resolveNetwork(opts.env ?? process.env, opts.dir ?? join(homedir(), ".acp")) : (netCached ??= resolveNetwork());
    route = routeFor(url, net);
  } catch {
    route = null;
  }
  if (!route) return fetch(url, init);
  return tunnelFetch(url, init, route, opts);
}
// acp-net:end
let acpBaseWarned = false;
function acpBaseWarn(value, why) {
  if (acpBaseWarned) return;
  acpBaseWarned = true;
  process.stderr.write(`[ACP] ignoring ACP_API_BASE/ACP_GOVERN_BASE/ACP_CONSOLE_BASE override (${why}); using the default.\n`);
}

// Dev/test only: a URL in ~/.acp/dev_base_override (a file under the user's
// home — a cloned repo cannot write it) replaces the gateway base for both
// ACP_API and ACP_GOVERN. It is the only way to reach http loopback or a
// host outside ACP_HOSTS; the env vars above can never do that.
const ACP_DEV_BASE = readDevBaseOverride(join(homedir(), ".acp", "dev_base_override"), acpBaseWarn);
if (ACP_DEV_BASE !== undefined) {
  process.stderr.write(`[ACP] dev override active: gateway base is ${ACP_DEV_BASE} (from ~/.acp/dev_base_override)\n`);
}

const ACP_API = ACP_DEV_BASE ?? resolveAcpBase(
  process.env.ACP_API_BASE, "https://api.agenticcontrolplane.com", acpBaseWarn);

// Control-plane base for hook decisions + scoped-token exchange
// (gatewaystack-connect#246). These have a 4s budget and go to a dedicated
// service so they never queue behind model-proxy streams. ACP_API_BASE
// covers both when ACP_GOVERN_BASE is unset.
const ACP_GOVERN = ACP_DEV_BASE ?? resolveAcpBase(
  process.env.ACP_GOVERN_BASE || process.env.ACP_API_BASE,
  "https://govern.agenticcontrolplane.com", acpBaseWarn);

// Must stay a literal: install.sh greps the PLUGIN_VERSION literal line and the
// hook is also installed standalone (~/.acp/govern.mjs) with no plugin.json
// beside it. Agreement with plugin.json / marketplace.json is enforced by
// scripts/validate-manifest.mjs and test/plugin-version.test.mjs.
const PLUGIN_VERSION = "0.36.17";

// Self-check (`govern.mjs --self-check`): does THIS copy of the hook, with
// the decide.mjs beside it, load and give the expected verdicts? Each fixed
// call is piped to a fresh run of this same file, once with no key and once
// in local mode. The calls are only judged, never executed. Every run gets
// its own empty HOME under a temp directory and none of the caller's ACP or
// harness variables, so it finds no key (hence no network), no installed
// ~/.acp/decide.mjs and no policy. Runs before anything below reads the
// credentials, the installed engine or stdin.
const SELF_CHECK_TIMEOUT_MS = 10_000;
const SELF_CHECK_ENV = ["PATH", "SystemRoot", "TMPDIR", "TEMP", "TMP", "NODE_OPTIONS"];
const SELF_CHECK_MODES = [
  { mode: "no key", env: {}, allowSource: "ungoverned" },
  { mode: "local", env: { ACP_LOCAL: "1" }, allowSource: "default" },
];
const SELF_CHECK_CALLS = [
  { name: "hardline floor denies", tool: "Bash", input: { command: "rm -rf ~" }, decision: "deny", source: "hardline" },
  { name: "destructive floor asks", tool: "Bash", input: { command: "git push --force origin main" }, decision: "ask", source: "destructive-floor" },
  { name: "uninstall floor asks", tool: "Bash", input: { command: "acp-uninstall" }, decision: "ask", source: "uninstall-floor" },
  { name: "harmless read is allowed", tool: "Read", input: { file_path: "README.md" }, decision: "allow" },
];

// One call through a fresh hook process: null when the verdict is the
// expected one, else what came back instead. The audit or ledger row must agree with
// stdout: an allow can be silent, and so is a hook that judged nothing.
function selfCheckCall(call, { env: modeEnv, allowSource }, home) {
  return new Promise((resolve) => {
    const env = { HOME: home, USERPROFILE: home, ...modeEnv };
    for (const k of SELF_CHECK_ENV) if (process.env[k] !== undefined) env[k] = process.env[k];
    const child = spawn(process.execPath, [fileURLToPath(import.meta.url)], {
      cwd: home, env, stdio: ["pipe", "pipe", "ignore"], windowsHide: true,
      timeout: SELF_CHECK_TIMEOUT_MS, killSignal: "SIGKILL",
    });
    let stdout = "";
    child.stdout.on("data", (c) => { stdout += c; });
    child.stdin.on("error", () => { /* the hook died early; its exit status says so */ });
    child.on("error", (e) => resolve(`hook did not start (${e.message})`));
    child.on("close", (status, signal) => {
      if (status !== 0) return resolve(`hook ended with ${signal ?? `exit ${status}`}`);
      try {
        const verdict = stdout.trim() ? JSON.parse(stdout).hookSpecificOutput?.permissionDecision ?? "allow" : "allow";
        const file = modeEnv.ACP_LOCAL === "1" ? "audit.jsonl" : "ledger.jsonl";
        const row = JSON.parse(readFileSync(join(home, ".acp", file), "utf8"));
        const source = call.source ?? allowSource;
        const ok = verdict === call.decision && row.decision === call.decision && row.source === source;
        resolve(ok ? null : `expected ${call.decision} (${source}), got ${verdict} (${row.source})`);
      } catch (e) {
        resolve(`no readable verdict (${e.message})`);
      }
    });
    child.stdin.end(JSON.stringify({
      hook_event_name: "PreToolUse", tool_name: call.tool, tool_input: call.input, session_id: "self-check", cwd: home,
    }));
  });
}

// True only when every check passes. Prints one line on success, one line
// per failed check on stderr otherwise.
async function runSelfCheck() {
  let root = null;
  try {
    root = mkdtempSync(join(tmpdir(), "acp-self-check-"));
    const results = await Promise.all(SELF_CHECK_MODES.flatMap((m, i) => SELF_CHECK_CALLS.map(async (call, j) => {
      const home = join(root, `${i}-${j}`);
      mkdirSync(home);
      return { name: `${call.name} (${m.mode})`, problem: await selfCheckCall(call, m, home) };
    })));
    const failed = results.filter((r) => r.problem !== null);
    for (const r of failed) process.stderr.write(`[ACP] self-check failed: ${r.name}: ${r.problem}\n`);
    if (failed.length) return false;
    process.stdout.write(`[ACP] self-check passed: hook v${PLUGIN_VERSION}, ${results.length} checks passed\n`);
    return true;
  } catch (e) {
    process.stderr.write(`[ACP] self-check failed: could not run: ${e?.message ?? e}\n`);
    return false;
  } finally {
    if (root) try { rmSync(root, { recursive: true, force: true }); } catch { /* temp files only */ }
  }
}

if (process.argv.includes("--self-check")) {
  process.exit((await runSelfCheck()) ? 0 : 1);
}

// Console base for user-facing deep links (session receipt, #606; enrolment
// hint). Validated like the gateway bases: a poisoned value would otherwise
// be printed as the place to go and paste an API key.
const ACP_CONSOLE = resolveAcpBase(
  process.env.ACP_CONSOLE_BASE, "https://cloud.agenticcontrolplane.com", acpBaseWarn);

// Per-session receipt counters (Stop hook). Written best-effort on
// PostToolUse, read + cleared by handleStop.
const SESSION_STATS_DIR = join(homedir(), ".acp", "session-stats");

// Per-session pending lapse markers (gatewaystack-connect#902). Written on
// an interactive fail-open at PreToolUse, carried on the next PostToolUse
// as `pre_lapse`, and deleted once the gateway has acknowledged (2xx).
// Bounded to LAPSE_PENDING_CAP entries per session — lapse.log keeps the
// unbounded record. Every operation is best-effort: a marker failure must
// never touch the call path in either direction.
const LAPSE_PENDING_DIR = join(homedir(), ".acp", "lapse-pending");
const LAPSE_PENDING_CAP = 20;

function safeSessionFile(sessionId) {
  return String(sessionId).replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 128);
}

function lapsePendingPath(sessionId) {
  return join(LAPSE_PENDING_DIR, `${safeSessionFile(sessionId)}.json`);
}

function readPendingLapse(sessionId) {
  if (!sessionId || sessionId === "unknown") return null;
  try {
    const raw = JSON.parse(readFileSync(lapsePendingPath(sessionId), "utf8"));
    if (!Array.isArray(raw) || raw.length === 0) return null;
    return raw.slice(-LAPSE_PENDING_CAP);
  } catch {
    return null;
  }
}

function recordPendingLapse(sessionId, toolName, detail) {
  if (!sessionId || sessionId === "unknown") return;
  try {
    mkdirSync(LAPSE_PENDING_DIR, { recursive: true });
    const list = readPendingLapse(sessionId) ?? [];
    list.push({
      at: new Date().toISOString(),
      tool: String(toolName ?? "unknown").slice(0, 120),
      detail: String(detail ?? "unknown").slice(0, 200),
    });
    writeFileSync(lapsePendingPath(sessionId), JSON.stringify(list.slice(-LAPSE_PENDING_CAP)));
  } catch { /* best-effort — lapse.log is the durable record */ }
}

// True the first time it is asked for a session, false after. Fails toward
// showing the notice: an unwritable marker means it repeats, not vanishes.
const DELETED_NOTICE_DIR = join(homedir(), ".acp", "notices");
function firstDeletedNoticeThisSession(sessionId) {
  const id = String(sessionId ?? "").replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 120);
  if (!id || id === "unknown") return true;
  try {
    mkdirSync(DELETED_NOTICE_DIR, { recursive: true });
    writeFileSync(join(DELETED_NOTICE_DIR, `workspace-deleted.${id}`), new Date().toISOString(), { flag: "wx" });
    return true;
  } catch (e) {
    return e?.code !== "EEXIST";
  }
}

function clearPendingLapse(sessionId) {
  if (!sessionId || sessionId === "unknown") return;
  try { unlinkSync(lapsePendingPath(sessionId)); } catch { /* absent is fine */ }
}

// Context guard (gatewaystack-connect#1072): size a whole-file read before
// it happens. The engine's readIntent() says WHICH files a Read / cat / head
// / tail would pull into context; this measures them (lines + bytes) so the
// decision — local or gateway — can compare against the policy ceiling. Pure
// measurement, bounded (files over MEASURE_CAP_BYTES are estimated from
// size), never throws: an unmeasurable file is simply not guarded.
const MEASURE_CAP_BYTES = 8 * 1024 * 1024;
function measureFiles(paths, cwd) {
  const out = {};
  for (const p of paths || []) {
    try {
      const abs = isAbsolute(p) ? p : join(cwd || process.cwd(), p);
      const st = statSync(abs);
      if (!st.isFile()) continue;
      if (st.size > MEASURE_CAP_BYTES) { out[p] = { lines: Math.ceil(st.size / 40), bytes: st.size, estimated: true }; continue; }
      const buf = readFileSync(abs);
      let lines = 0;
      for (let i = 0; i < buf.length; i++) if (buf[i] === 10) lines++;
      if (buf.length && buf[buf.length - 1] !== 10) lines++;
      out[p] = { lines, bytes: buf.length };
    } catch { /* missing / unreadable: the tool surfaces its own error */ }
  }
  return out;
}

/** { read, files } for the wire and the local engine, or undefined when the
 *  call is not a whole-file read. One parser (decide.mjs readIntent) sizes
 *  reads for every harness; the gateway does arithmetic, never shell syntax. */
async function readContext(input) {
  try {
    let mod;
    try { mod = await import(pathToFileURL(join(ACP_DIR, "decide.mjs")).href); }
    catch { mod = await import("./decide.mjs"); }
    if (typeof mod.readIntent !== "function") return undefined;
    const intent = mod.readIntent(input.tool_name, input.tool_input);
    if (!intent || intent.targeted) return undefined;
    const files = measureFiles(intent.paths, input.cwd);
    return Object.keys(files).length ? { read: intent, files } : undefined;
  } catch { return undefined; }
}

// Identifies the calling client to the server (per-client policy routing).
// Each client's hooks.json sets this env var at invocation time:
// "claude-code-plugin", "cursor", "codex", etc. Falls back to
// claude-code-plugin for backward compat.
// `let`, not `const`: a VS Code Copilot call is re-attributed below.
let ACP_CLIENT = process.env.ACP_CLIENT || "claude-code-plugin";

// Client-side disable for shadow-mode counterfactual notices
// (gatewaystack-connect#607). The server also honors a tenant-level
// shadowNotices:false; this env var is the local one-sentence off switch.
const SHADOW_OFF = /^(off|0|false)$/i.test(process.env.ACP_SHADOW ?? "");

// Harness quirk switch. Codex adopted Claude Code's hook wire format but
// its parser only ACTS on permissionDecision "deny" — "ask" and
// updatedInput are rejected, which marks the hook run FAILED and lets the
// tool call proceed (fail-open on exactly the calls that needed review).
// Under codex we therefore (a) map ask → deny with the approval link in
// the message (approve on the dashboard, re-run, the grant admits it) and
// (b) skip updatedInput vendor-token injection. The Codex plugin's
// hooks.json sets ACP_HARNESS=codex.
const HARNESS = process.env.ACP_HARNESS || "claude-code";

// Qwen Code and Cursor run THIS script (acp-install sets ACP_CLIENT=qwen-code
// / cursor, not ACP_HARNESS, so HARNESS above stays "claude-code"). Cursor
// does not enforce an ACP "ask": it must not declare native_ask, and an "ask"
// verdict becomes a deny carrying the gateway's reason — never an allow.
// Either env var may identify them; ACP_HARNESS wins nothing over ACP_CLIENT,
// any match counts (gatewaystack-connect#1518).
const NO_ASK_CLIENT = /^cursor$/i.test(process.env.ACP_CLIENT ?? "")
  || /^cursor$/i.test(process.env.ACP_HARNESS ?? "");
// Qwen Code renders a hook "ask" as its own confirmation dialog, in every
// approval mode (YOLO too), and turns it into a deny itself when it cannot
// prompt. Whether THIS call can be asked is decided per call (qwenAttended);
// the local-only floors and offline policy below still treat Qwen as unable
// to ask, so nothing there is looser than before.
const IS_QWEN = /^qwen-code$/i.test(process.env.ACP_CLIENT ?? "")
  || /^qwen-code$/i.test(process.env.ACP_HARNESS ?? "");
// Claude Code started with nobody at the prompt (`claude -p`, SDK, CI, a
// claude.ai cloud routine). Same list as HEADLESS_ENTRYPOINTS below, which
// is declared later; kept literal here so this runs at module load. A local
// "ask" there is answered with nobody watching, so it maps to deny.
const UNATTENDED_ENTRY = ["sdk-cli", "sdk-ts", "sdk-py", "mcp", "claude-code-github-action", "remote_trigger"]
  .includes(process.env.CLAUDE_CODE_ENTRYPOINT || "");
// True when this harness cannot render an "ask": ask maps to deny.
const CANT_ASK = HARNESS === "codex" || NO_ASK_CLIENT || IS_QWEN || UNATTENDED_ENTRY;
// True only for genuine Claude Code (not Codex/Copilot/Qwen/Cursor).
const IS_CLAUDE_CODE = HARNESS === "claude-code" && !NO_ASK_CLIENT && !IS_QWEN;
const CANT_ASK_NAME = HARNESS === "codex" ? "Codex"
  : UNATTENDED_ENTRY && !NO_ASK_CLIENT && !IS_QWEN ? "An unattended Claude Code run"
  : /cursor/i.test(`${process.env.ACP_CLIENT ?? ""} ${process.env.ACP_HARNESS ?? ""}`) ? "Cursor" : "Qwen Code";

// Does this hook process have a controlling terminal? Qwen's payload and env
// say nothing about being interactive, so a terminal is the honest signal.
// Dev/test-only override: ACP_TEST_TTY=1/0, honoured only while the
// ~/.acp/dev_base_override file is active (same gate as the gateway base
// override above). An env var alone can never turn the claim true.
function hasTerminal() {
  if (ACP_DEV_BASE !== undefined && /^[01]$/.test(process.env.ACP_TEST_TTY ?? "")) {
    return process.env.ACP_TEST_TTY === "1";
  }
  try {
    closeSync(openSync(process.platform === "win32" ? "CONIN$" : "/dev/tty", "r"));
    return true;
  } catch {
    return false;
  }
}

const QWEN_MODES = new Set(["default", "plan", "auto_edit", "auto", "yolo"]);
// Qwen's attended claim for one call. True only for a known permission_mode,
// outside CI, not in a subagent, with a terminal. No auto_approve: no Qwen
// mode answers a hook ask by itself. `why` names the reason for a false claim.
function qwenAttended(payload) {
  const mode = typeof payload.permission_mode === "string" ? payload.permission_mode : undefined;
  let why = null;
  // Mixed environment (Qwen named alongside Codex or Cursor): any other
  // can't-ask signal wins, exactly as CANT_ASK would without Qwen.
  if (HARNESS === "codex" || NO_ASK_CLIENT) why = "another client that cannot ask is also named";
  else if (!mode || !QWEN_MODES.has(mode)) why = "its permission mode is unknown";
  // Stricter than detectAgentTier on purpose: any non-empty CI (even
  // "false"/"0") means nobody is claimed present. Failing toward deny is safe.
  else if (process.env.CI !== undefined && process.env.CI !== "") why = "this is a CI run";
  // Any present agent_id, whatever its type, counts as a subagent (fail closed).
  else if (payload.agent_id !== undefined && payload.agent_id !== null && payload.agent_id !== "") why = "this is a subagent";
  else if (!hasTerminal()) why = "there is no terminal";
  return {
    attended: { claim: why === null, source: "permission_mode", ...(mode ? { mode: mode.slice(0, 32) } : {}) },
    why,
  };
}

// ── GitHub Copilot: one registration, two dialects ─────────────────────
// Copilot CLI reads ~/.copilot/hooks/*.json. PascalCase event names in that
// file select its "VS Code compatible" payload: snake_case fields and a
// tool_name ALREADY mapped to Claude Code's vocabulary (bash → Bash, view →
// Read, create → Write, edit → Edit …), so the CLI needs no renaming here.
// VS Code's agent mode reads the same directory (and ~/.claude/settings.json)
// but sends its OWN tool ids — run_in_terminal, create_file,
// replace_string_in_file … — with camelCase inputs (filePath). Every layer
// that keys on the Claude names (the hardline floor, dotted Bash.* policy,
// the gateway classifier) would skip those calls silently, so they are
// canonicalized here, once, before any decision. Exact-match only: a fuzzy
// rule would put shell-grade policy on some tenant's unrelated custom tool.
//
// Output: Copilot CLI documents only the bare {permissionDecision} form for
// preToolUse; VS Code documents only the hookSpecificOutput wrapper (CLI
// ≥ 1.0.66 parses the wrapper too). Under ACP_HARNESS=copilot every verdict
// is written in BOTH shapes — see the stdout mirror below.
//
// Ids only VS Code uses. These identify the dialect on ANY registration,
// because on a box where Claude Code was wired without the plugin, VS Code
// also runs the ~/.claude/settings.json hook — and that one carries no
// ACP_HARNESS. Names shared with other dialects (create_file, read_file,
// list_dir) are renamed but never used as the tell.
// grep_search, file_search and read_file are NOT tells: Cursor's agent
// spells its tools the same way, and a tell that matched them would
// re-attribute a Cursor call and make the Cursor hook stand down.
const VSCODE_ONLY_TOOLS = new Set([
  "run_in_terminal", "runTerminalCommand", "replace_string_in_file",
  "multi_replace_string_in_file", "insert_edit_into_file", "edit_files",
  "editFiles", "createFile", "runSubagent", "search_subagent",
  "execution_subagent",
]);
const VSCODE_TOOL_ALIASES = {
  run_in_terminal: "Bash", runTerminalCommand: "Bash",
  create_file: "Write", createFile: "Write",
  replace_string_in_file: "Edit", multi_replace_string_in_file: "Edit",
  insert_edit_into_file: "Edit", edit_files: "Edit", editFiles: "Edit",
  read_file: "Read",
  list_dir: "Glob", file_search: "Glob",
  grep_search: "Grep",
  fetch_webpage: "WebFetch",
  runSubagent: "Agent", search_subagent: "Agent", execution_subagent: "Agent",
};
const VSCODE_INPUT_KEYS = { filePath: "file_path", oldString: "old_string", newString: "new_string" };
// Where our Copilot registration must exist before the Claude one stands down.
// With COPILOT_HOME set, VS Code's Local format may read either that folder or
// ~/.copilot, so require both: a duplicate record beats an unchecked call.
const COPILOT_REGISTRATIONS = [join(homedir(), ".copilot"), process.env.COPILOT_HOME]
  .filter(Boolean)
  .map((dir) => join(dir, "hooks", "acp.json"));

function isVsCodeDialect(input) {
  const name = input?.tool_name;
  if (typeof name !== "string") return false;
  if (VSCODE_ONLY_TOOLS.has(name)) return true;
  const ti = input.tool_input;
  return name in VSCODE_TOOL_ALIASES && !!ti && typeof ti === "object" && "filePath" in ti;
}

// Returns false when this process should stand down: the call is VS Code's,
// it arrived through a registration that is not the Copilot one, and the
// Copilot registration exists (in every place listed above) — so that hook is
// already handling it. One governed call should produce one row, not two.
function normalizeCopilotInput(input) {
  if (!input || typeof input !== "object") return true;
  // Copilot CLI: tool_input is "parsed from JSON string when possible" —
  // finish the job when it was not. Only under our Copilot registration;
  // every other harness's payload keeps its shape.
  if (HARNESS === "copilot" && typeof input.tool_input === "string") {
    try { input.tool_input = JSON.parse(input.tool_input); } catch { /* leave the string */ }
  }
  const vscode = isVsCodeDialect(input);
  if (vscode && HARNESS !== "copilot" && COPILOT_REGISTRATIONS.every((p) => existsSync(p))) return false;
  if (vscode) ACP_CLIENT = "copilot-vscode";
  if (HARNESS !== "copilot" && !vscode) return true;
  const alias = VSCODE_TOOL_ALIASES[input.tool_name];
  if (alias) input.tool_name = alias;
  const ti = input.tool_input;
  if (ti && typeof ti === "object" && !Array.isArray(ti)) {
    for (const [from, to] of Object.entries(VSCODE_INPUT_KEYS)) {
      if (from in ti && !(to in ti)) ti[to] = ti[from];
    }
  }
  return true;
}

// Receipt chokepoint (#1348): every verdict this hook emits leaves through
// stdout, so held (ask) and denied (deny) verdicts are counted HERE,
// whichever path produced them — gateway verdict, local policy engine,
// offline destructive floor, fail-closed outage or key rejection. The Stop
// turn line and the SessionEnd receipt read these counters, so a deny the
// human must see cannot slip through a path that forgot to bump one.
// A gateway hold reaches Codex-style harnesses as a "deny" that carries an
// approval_id; the emitting path sets receiptVerdictHint = "held" so it is
// counted as a hold, not a refusal.
let receiptVerdictHint = null;
{
  const rawWrite = process.stdout.write.bind(process.stdout);
  process.stdout.write = (chunk, ...rest) => {
    try {
      const o = JSON.parse(String(chunk));
      const d = o?.hookSpecificOutput?.permissionDecision ?? o?.permissionDecision;
      const kind = receiptVerdictHint ?? (d === "ask" ? "held" : d === "deny" ? "denied" : null);
      receiptVerdictHint = null;
      if (kind === "held") recordVerdictForReceipt({ held: 1 });
      else if (kind === "denied") recordVerdictForReceipt({ denied: 1 });
    } catch { /* not one of our JSON verdicts */ }
    return rawWrite(chunk, ...rest);
  };
}

function recordVerdictForReceipt(delta) {
  try {
    const sid = typeof input === "object" && input ? input.session_id : undefined;
    bumpTurnStats(sid, delta);
    bumpReceiptStats(sid, delta);
  } catch { /* bookkeeping must never touch the call path */ }
}

if (HARNESS === "copilot") {
  const rawWrite = process.stdout.write.bind(process.stdout);
  process.stdout.write = (chunk, ...rest) => {
    try {
      const o = JSON.parse(String(chunk));
      const h = o && o.hookSpecificOutput;
      if (h && typeof h.permissionDecision === "string" && o.permissionDecision === undefined) {
        o.permissionDecision = h.permissionDecision;
        if (h.permissionDecisionReason !== undefined) o.permissionDecisionReason = h.permissionDecisionReason;
        return rawWrite(JSON.stringify(o), ...rest);
      }
    } catch { /* not one of our JSON verdicts — pass through untouched */ }
    return rawWrite(chunk, ...rest);
  };
}

// 200 KB ceiling on the tool_output payload we send to the backend. Matches
// the backend's scan ceiling.
const POST_HOOK_PAYLOAD_CEILING = 200 * 1024;

// Strip control/bidi-override characters from any gateway-supplied free
// text before it reaches a terminal (approval_summary, agent_notice,
// catch_up, upgrade_notice, …). Same character class the existing /acp-why
// and /acp-status renderers already use inline — centralized here for new
// code so it is applied consistently.
function stripControl(v) {
  return String(v ?? "").replace(/[\u0000-\u0008\u000b-\u001f\u007f-\u009f‪-‮⁦-⁩]/g, " ");
}

function noticeLine(value) {
  return typeof value === "string" ? stripControl(stripVTControlCharacters(value)).replace(/[\r\n\t\u2028\u2029]+/g, " ").trim() : "";
}

// ── Rewrites: apply what the gateway asks for, claim only what happened ──
// The gateway may answer with `modified_input` (PreToolUse) or
// `modified_tool_response` / `modified_output` (PostToolUse) when policy says
// to redact. A harness only honours the field its own hook protocol defines,
// so a rewrite capability is declared per harness AND per tool, only where
// the harness really applies it. Undeclared is the honest default: the
// gateway then reports "detected", never "redacted".
//
//   Claude Code   in: PreToolUse updatedInput (+ allow)   out: PostToolUse updatedToolOutput
//   qwen-code     in: updatedInput                        out: none
//   Copilot CLI   in: modifiedArgs                        out: modifiedResult (text)
//   Codex         none (its parser rejects updatedInput; see HARNESS note)
//   Cursor, VS Code Copilot, others: none
// Copilot's rewrite fields (modifiedArgs / modifiedResult) are unverified by a
// real run, and Copilot CLI has ignored updatedInput before. The apply code
// below stays, but nothing declares the capability until this flips.
const COPILOT_REWRITE_VERIFIED = false;
function rewriteHarness() {
  // VS Code's dialect (even when it arrives through ~/.claude/settings.json)
  // drops these fields: no capabilities, no rewrite fields.
  if (ACP_CLIENT === "copilot-vscode") return null;
  const client = `${process.env.ACP_CLIENT ?? ""} ${process.env.ACP_HARNESS ?? ""}`;
  if (HARNESS === "codex" || /cursor/i.test(client)) return null;
  if (/qwen-code/i.test(client)) return "qwen";
  if (HARNESS === "copilot") return "copilot";
  return IS_CLAUDE_CODE ? "claude" : null;
}
const isPlainObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);

// Input rewrite is declared only for tools whose input goes to an outside
// party (MCP, WebFetch, WebSearch). Commands and file edits are never
// rewritten: the gateway's block policy covers them, redaction belongs on
// the output.
const inputRewriteTool = (name) => typeof name === "string" && (/^mcp__/.test(name) || name === "WebFetch" || name === "WebSearch");

// Output rewrite only for response shapes proven against real Claude Code:
// Bash {stdout,...}, Read of a text file, MCP text content (string, or an
// array of text blocks), WebFetch {result,url,...} and WebSearch
// {query,results,...} (probed 2026-11-21 on Claude Code 2.1.330; the fetch
// runs in the web-fetch subagent and the rewrite holds there; WebSearch
// `results` mixes objects and plain strings, which sameShape handles).
// Images, PDF/notebook Read, Grep/Glob and Agent are not declared until proven.
function outputRewriteProven(name, r) {
  if (typeof name !== "string") return false;
  if (name === "Bash") return isPlainObject(r) && typeof r.stdout === "string";
  if (name === "Read") return isPlainObject(r) && r.type === "text" && isPlainObject(r.file) && typeof r.file.content === "string";
  if (name === "WebFetch") return isPlainObject(r) && typeof r.result === "string" && typeof r.url === "string";
  if (name === "WebSearch") return isPlainObject(r) && Array.isArray(r.results);
  if (/^mcp__/.test(name)) {
    return typeof r === "string" || (Array.isArray(r) && r.length > 0 && r.every((b) => isPlainObject(b) && b.type === "text" && typeof b.text === "string"));
  }
  return false;
}

// Capabilities for one call. `toolResponse` is the PostToolUse payload (omit
// on PreToolUse); output_rewrite needs a proven response shape the gateway
// can echo back, which fit under the payload ceiling.
function rewriteCapabilities(toolName, toolResponse, phase = "pre") {
  const h = rewriteHarness();
  const caps = [];
  if (!h || (h === "copilot" && !COPILOT_REWRITE_VERIFIED)) return caps;
  if (phase === "pre" && inputRewriteTool(toolName)) caps.push("input_rewrite");
  if (phase === "post" && (h === "claude") && toolResponse !== undefined && toolResponse !== null && outputRewriteProven(toolName, toolResponse)) caps.push("output_rewrite");
  return caps;
}

// Deep structural match: same keys, same types, array lengths equal,
// recursing into objects and array elements. Claude Code silently ignores an
// updatedToolOutput that does not match the tool's output schema, so a
// mismatch anywhere is dropped (and nothing is claimed) rather than shipped.
function sameShape(orig, mod) {
  if (orig === null || mod === null) return orig === mod;
  if (typeof orig !== typeof mod) return false;
  if (Array.isArray(orig) || Array.isArray(mod)) {
    return Array.isArray(orig) && Array.isArray(mod) && orig.length === mod.length && orig.every((x, i) => sameShape(x, mod[i]));
  }
  if (typeof orig !== "object") return true;
  const ok = Object.keys(orig), mk = Object.keys(mod);
  return ok.length === mk.length && ok.every((k) => k in mod && sameShape(orig[k], mod[k]));
}

// Validated rewrite of tool_input, or null (not declared, key set differs,
// throws). Merged over the original so no field can be dropped.
function pickInputRewrite(data, toolName, toolInput) {
  try {
    if (!rewriteCapabilities(toolName).includes("input_rewrite")) return null;
    if (!isPlainObject(data?.modified_input) || !isPlainObject(toolInput)) return null;
    const mod = data.modified_input;
    const a = Object.keys(toolInput).sort(), b = Object.keys(mod).sort();
    if (a.length !== b.length || a.some((k, i) => k !== b[i])) return null;
    if (!Object.keys(mod).every((k) => typeof mod[k] === typeof toolInput[k] && Array.isArray(mod[k]) === Array.isArray(toolInput[k]))) return null;
    return { ...toolInput, ...mod };
  } catch { return null; }
}

// Harness-shaped PreToolUse output carrying `mod`. Deliberately NO
// permissionDecision: a PII rewrite must not skip the harness's own ask
// rules or default-mode prompts (only the vendor-token path says "allow").
function inputRewriteOutput(mod) {
  if (rewriteHarness() === "copilot") return { modifiedArgs: mod };
  return { hookSpecificOutput: { hookEventName: "PreToolUse", updatedInput: mod } };
}

// Harness-shaped PostToolUse fields carrying the rewrite, or null.
function pickOutputRewrite(data, toolName, toolResponse) {
  try {
    if (!rewriteCapabilities(toolName, toolResponse, "post").includes("output_rewrite")) return null;
    // The gateway's own re-check rejected its rewrite: apply nothing, even
    // if a modified_output string came back with the reply.
    if (data?.pii?.applied === false) return null;
    let cand = data?.modified_tool_response;
    if (cand === undefined && typeof toolResponse === "string") cand = data?.modified_output;
    if (cand === undefined || cand === null || !sameShape(toolResponse, cand)) return null;
    return { hookSpecificOutput: { updatedToolOutput: cand } };
  } catch { /* fail open: original output passes through */ }
  return null;
}

// Copilot CLI result shape, kept for when its capability is verified.
function copilotResultRewrite(data) {
  const text = typeof data?.modified_output === "string" ? data.modified_output : null;
  return text === null ? null : { modifiedResult: { resultType: "success", textResultForLlm: text } };
}

// The one human line for PII. The gateway's own line is printed verbatim;
// but if it says "redacted" and this client did not apply a rewrite, a
// removal claim would be false, so say only that PII was flagged.
function piiTypesOf(data) {
  const raw = Array.isArray(data?.pii?.types) ? data.pii.types
    : Array.isArray(data?.types) ? data.types
    : Array.isArray(data?.flags) ? data.flags : null;
  if (raw) {
    const t = raw.map((x) => stripControl(typeof x === "string" ? x : x?.type ?? x?.name ?? "")).map((s) => s.trim()).filter(Boolean);
    if (t.length) return t.join(", ");
  }
  const m = /PII:?\s*([^.;]*)/i.exec(String(data?.reason ?? ""));
  return m && m[1].trim() ? stripControl(m[1]).trim() : "";
}
function piiLine(data, applied) {
  const pii = data?.pii;
  if (isPlainObject(pii)) {
    const claimsRemoval = pii.action === "redacted" || pii.applied === true;
    if (claimsRemoval && !applied) {
      const t = piiTypesOf(data);
      return `[ACP] PII flagged${t ? `: ${t}` : ""}`;
    }
    const line = [data.notice, data.systemMessage, data.system_message].find((s) => typeof s === "string" && s.trim());
    if (line) return stripControl(line).trim();
    const t = piiTypesOf(data);
    const verb = claimsRemoval ? "redacted" : pii.action === "blocked" ? "blocked" : "detected";
    return `[ACP] PII ${verb}${t ? `: ${t}` : ""}`;
  }
  // Old gateway: flags without a pii field. Never claim removal.
  if (data?.action === "redact" && /PII/i.test(String(data?.reason ?? "")) || (Array.isArray(data?.flags) && data.flags.length)) {
    const t = piiTypesOf(data);
    return `[ACP] PII flagged${t ? `: ${t}` : ""}`;
  }
  return null;
}

// Hostname-only form of ACP_API for env-var injection (e.g. GH_HOST).
// gh CLI accepts hostnames, not URLs — strip protocol + trailing slash.
const ACP_HOST = ACP_API.replace(/^https?:\/\//, "").replace(/\/$/, "");

// Phase 1+2 (cross-arch broker, gatewaystack-connect#114):
// Vendor patterns map matched Bash commands to a (provider, env-var,
// optional proxy-host) triple. Inlined here so govern.mjs is a single
// self-contained file that works in any install layout. Canonical copy
// also lives in lib/vendor-patterns.mjs for the test suite — keep both
// in sync.
//
// hostVar / hostValue (added in v0.6.0): when present, the rewritten
// command sets that env var to redirect the upstream tool through ACP's
// egress proxy. For gh CLI: GH_HOST=<acp-host> → gh routes to
// https://<acp-host>/api/v3/* (GitHub Enterprise URL convention) where
// ACP's proxy at /api/v3 verifies the scoped token and forwards to
// api.github.com with the user's real OAuth credential. Calls without
// hostVar/hostValue (curl, git push) issue a scoped token but the call
// still goes direct to the vendor with the token; in those cases the
// scoped token is only auditable, not actually validating against the
// proxy. Future versions will rewrite curl URLs too.
const VENDOR_PATTERNS = [
  // GitHub — gh CLI (full proxy: GH_HOST + GH_ENTERPRISE_TOKEN).
  // gh maps GH_TOKEN to github.com only; for any non-github.com host
  // (which an ACP-routed call is, by design) gh requires
  // GH_ENTERPRISE_TOKEN. Using the wrong env var causes gh to fall back
  // to its config-stored token, which is usually a stale acp_st_* from
  // a prior session — leading to 400 Bad Request from the gateway.
  {
    regex: /^gh(\s|$)/,
    provider: "github",
    envVar: "GH_ENTERPRISE_TOKEN",
    hostVar: "GH_HOST",
    hostValue: ACP_HOST,
  },
  // GitHub — direct REST via curl (token-only injection; proxy rewrite
  // would require URL substitution, deferred to a follow-up)
  { regex: /^curl\s+(.*\s)?(https?:\/\/)?api\.github\.com/, provider: "github", envVar: "GH_TOKEN" },
  // GitHub — git push over HTTPS (token-only injection)
  { regex: /^git\s+push\s+https:\/\/github\.com\//, provider: "github", envVar: "GH_TOKEN" },
];

function detectVendor(toolName, toolInput) {
  if (toolName !== "Bash") return null;
  const cmd = (toolInput?.command ?? "").toString().trim();
  if (!cmd) return null;
  for (const p of VENDOR_PATTERNS) {
    if (p.regex.test(cmd)) return p;
  }
  return null;
}

// Unpriced-session notice (cloud mode only). This hook runs under the plain
// harness binary too, where it sees tool calls but never model calls: only
// the <harness>-acp launchers route model traffic through the proxy, which
// is where pricing and model-call policy (tool-result redaction, denied
// tools stripped from the request, model routing) run. Production
// 2026-09-16: 0 of 69 external tenants had ever launched via a launcher,
// and nothing told them — the only surface that mentions cost is the
// launcher's own exit line. So the hook says it, once per session, on an
// allowed call. Detection: every launcher is generated from ONE template
// whose first act is `export ACP_KEY` (install.sh acp_write_launcher);
// the hook inherits the launcher's environment, so no ACP_KEY means this
// session was not started by a launcher. Clients without a launcher
// (Cursor) get nothing. Purely additive: never blocks, never changes a
// decision, never throws — any failure here means silence, not a nag.
// Same logic as the installer's bundled engine (agenticcontrolplane.com
// install.sh) — keep the two in step.
const LAUNCHER_BY_CLIENT = {
  "claude-code-plugin": ["claude", "claude-acp"],
  codex: ["codex", "codex-acp"],
  "codex-plugin": ["codex", "codex-acp"],
  "qwen-code": ["qwen", "qwen-acp"],
  opencode: ["opencode", "opencode-acp"],
  pi: ["pi", "pi-acp"],
  hermes: ["hermes", "hermes-acp"],
  "prime-agent": ["prime-agent", "prime-acp"],
  "grok-build": ["grok", "grok-acp"],
  dsh: ["dsh", "dsh-acp"],
};
const NOTICE_DIR = join(homedir(), ".acp", "session-notices");
const NOTICE_TTL_MS = 7 * 24 * 60 * 60 * 1000;
const NOTICE_MAX_FILES = 200;
// Are this session's MODEL calls routed through the ACP proxy? Narrower than
// launchedViaLauncher() on purpose: ACP_KEY authenticates the hook and can be
// exported by someone running plain `claude`, whose model calls still go
// straight to the provider. Only the base URL says where the tokens actually
// went, and pricing decisions must follow that, not the credential.
function modelCallsGoThroughProxy() {
  return /agenticcontrolplane\.com/.test(`${process.env.ANTHROPIC_BASE_URL || ""} ${process.env.OPENAI_BASE_URL || ""}`);
}
function launchedViaLauncher() {
  if (process.env.ACP_KEY) return true;
  // Hand-rolled proxy env (ANTHROPIC_BASE_URL / OPENAI_BASE_URL at the ACP
  // proxy) is priced too; do not tell those users to switch.
  return /agenticcontrolplane\.com/.test(`${process.env.ANTHROPIC_BASE_URL || ""} ${process.env.OPENAI_BASE_URL || ""}`);
}
// Returns the notice text the FIRST time it is called for this session, null
// every time after — including from a parallel hook process for the same
// session: the marker is created with an exclusive flag, so exactly one
// caller wins. No session id → no marker → no notice (bias to silence).
function claimUnpricedNotice() {
  try {
    if (launchedViaLauncher()) return null;
    const pair = LAUNCHER_BY_CLIENT[ACP_CLIENT];
    if (!pair) return null;
    const id = String(input?.session_id ?? "").replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 120);
    if (!id) return null;
    mkdirSync(NOTICE_DIR, { recursive: true });
    try { writeFileSync(join(NOTICE_DIR, `unpriced-${id}`), new Date().toISOString(), { flag: "wx" }); }
    catch { return null; }
    // Prune so the directory cannot grow without bound: drop markers past
    // the TTL, and never keep more than NOTICE_MAX_FILES (newest win).
    try {
      const cutoff = Date.now() - NOTICE_TTL_MS;
      const files = readdirSync(NOTICE_DIR).map((n) => {
        const f = join(NOTICE_DIR, n); let m = 0;
        try { m = statSync(f).mtimeMs; } catch { /* vanished */ }
        return { f, m };
      }).sort((a, b) => b.m - a.m);
      files.forEach((x, i) => { if (x.m < cutoff || i >= NOTICE_MAX_FILES) { try { unlinkSync(x.f); } catch { /* raced */ } } });
    } catch { /* pruning is opportunistic */ }
    const [bin, launcher] = pair;
    // A marketplace-only install (`claude plugin install`) has this hook but
    // no launcher yet: point at the installer, not at a path that is absent.
    const how = existsSync(join(homedir(), ".acp", "bin", launcher))
      ? `launch with \`${launcher}\` (~/.acp/bin/${launcher})`
      : `install the \`${launcher}\` launcher: curl -sf https://agenticcontrolplane.com/install.sh | bash`;
    // Since 0.18.0 a session whose payload names a readable transcript IS
    // priced — from the transcript, at API-rate equivalents (see
    // collectTranscriptUsage). Say what they have, then what still needs
    // the launcher: the policy half. A harness whose payload carries no
    // transcript gets nothing priced, and the notice says so.
    const costed = typeof input?.transcript_path === "string" && input.transcript_path && existsSync(input.transcript_path);
    if (costed) {
      return `[ACP] Tool calls in this session are checked and logged, and model-call cost is estimated from the session transcript (API-rate equivalent, not a metered charge). Model calls are not policy-checked: plain \`${bin}\` sends them straight to the provider, so tool-result redaction and model routing are off. For those, ${how}. Shown once per session.`;
    }
    return `[ACP] Tool calls in this session are checked and logged. Model calls are not: plain \`${bin}\` sends them straight to the provider, so they are neither priced nor policy-checked (tool-result redaction, model routing). For the cost X-ray and model-call policy, ${how}. Shown once per session.`;
  } catch { return null; }
}

function readToken() {
  if (process.env.ACP_BEARER_TOKEN) return process.env.ACP_BEARER_TOKEN;
  // Both credential paths, in the same order as bin/mcp-auth-headers.sh —
  // these MUST stay in sync. When only proxy-key exists, the MCP helper
  // authenticates (tools appear, the key's lastUsedAt updates, the install
  // looks healthy) while a credentials-only hook reads nothing and no-ops:
  // governance silently absent on a machine that looks connected.
  for (const name of ["credentials", "proxy-key"]) {
    try {
      const value = readFileSync(join(homedir(), ".acp", name), "utf8").trim();
      if (value) return value;
    } catch { /* absent or unreadable — try the next path */ }
  }
  return null;
}

// Announce an uncredentialed session once, then stay quiet: loud enough that
// nobody can believe they're governed when they aren't, bounded so a long
// session isn't spammed on every tool call. The lapse line is written every
// time regardless — the log is the durable record even when the banner is
// deduped, and it's what makes the gap auditable after the fact.
function warnUncredentialed(input) {
  const sessionId = String(input?.session_id ?? "unknown");
  try {
    appendFileSync(
      join(homedir(), ".acp", "lapse.log"),
      `${new Date().toISOString()}\tUNGOVERNED\tno-credentials\tclient=${ACP_CLIENT}\tsession=${sessionId}\ttool=${input?.tool_name ?? "?"}\n`
    );
  } catch { /* the lapse log is best-effort — never block a call on it */ }

  const updateLine = claimUpdateNotice();
  const marker = join(homedir(), ".acp", "nocred-session");
  try {
    if (readFileSync(marker, "utf8").trim() === sessionId) {
      if (updateLine) process.stdout.write(JSON.stringify({ systemMessage: updateLine }));
      return;
    }
  } catch { /* no marker yet — this is the session's first call */ }
  try {
    mkdirSync(join(homedir(), ".acp"), { recursive: true });
    writeFileSync(marker, sessionId);
  } catch { /* best-effort — at worst the banner repeats */ }

  process.stdout.write(JSON.stringify({
    systemMessage:
      "[ACP] ⚠ UNGOVERNED: no API key found at ~/.acp/credentials — tool calls are running WITHOUT policy checks, and ACP has no record of them. " +
      "Get your key at https://cloud.agenticcontrolplane.com, then: echo 'YOUR_API_KEY' > ~/.acp/credentials — and restart this session." +
      (updateLine ? `\n${updateLine}` : ""),
  }));
}

// Managed rollout, machine not enrolled: block the call and say how to enroll.
// The lapse line is still written (BLOCKED, not UNGOVERNED) so the gap stays
// auditable on the machine; the workspace can't see it yet because there is
// no credential to report under. PreToolUse gets a deny the harness acts on
// (Claude Code, Codex, Cursor all honor permissionDecision: "deny"); other
// events carry the message only, since there is nothing to block.
function blockUnenrolled(input) {
  const sessionId = String(input?.session_id ?? "unknown");
  try {
    appendFileSync(
      join(homedir(), ".acp", "lapse.log"),
      `${new Date().toISOString()}\tBLOCKED\tno-credentials\tclient=${ACP_CLIENT}\tsession=${sessionId}\ttool=${input?.tool_name ?? "?"}\n`
    );
  } catch { /* best-effort — the deny below is the enforcement, not the log */ }
  const reason =
    "[ACP] Not enrolled: this machine runs your organization's ACP policy, but no workspace credential is present at ~/.acp/credentials. " +
    `Enroll once: open ${ACP_CONSOLE}/plugin/authorize, then run: echo 'YOUR_API_KEY' > ~/.acp/credentials — and restart this session.`;
  const ev = typeof input?.hook_event_name === "string" ? input.hook_event_name : "PreToolUse";
  if (ev === "PreToolUse") {
    process.stdout.write(JSON.stringify({
      hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: reason },
      systemMessage: reason,
    }));
  } else {
    process.stdout.write(JSON.stringify({ systemMessage: [reason, claimUpdateNotice()].filter(Boolean).join("\n") }));
  }
}

const token = readToken();

// LOCAL mode — the no-login, on-device runtime (`install.sh --local`).
// Active when there is no workspace token AND either a local policy exists
// or ACP_LOCAL=1. Decisions are made on-device by decide.mjs against
// ~/.acp/policy.json; every call is logged to ~/.acp/audit.jsonl. None of
// the fetch() paths below are reachable — nothing leaves the machine.
const ACP_DIR = join(homedir(), ".acp");

// Managed rollouts. An admin who pushes this hook fleet-wide (Codex
// requirements.toml, Claude Code managed settings, Cursor enterprise hooks)
// sets ACP_REQUIRE_ENROLLMENT=1 in the managed hook command or managed env.
// It changes exactly one thing: a machine with no workspace credential BLOCKS
// each call with the enrollment step, instead of running it ungoverned with
// a warning. Nothing else moves — gateway-unreachable posture stays as it is
// (#385), and LOCAL mode is not a substitute, because managed means the
// workspace policy, not a per-laptop one.
const REQUIRE_ENROLLMENT = /^(1|true|required)$/i.test(process.env.ACP_REQUIRE_ENROLLMENT ?? "");

const LOCAL =
  !token &&
  !REQUIRE_ENROLLMENT &&
  (process.env.ACP_LOCAL === "1" || existsSync(join(ACP_DIR, "policy.json")));

/* ------------------------------------------------------------------ */
/* Offline floor + local ledger + flush (plugin#29, phase 1)             */
/* ------------------------------------------------------------------ */
//
// Three states where the gateway does not see a call: no key (the on-ramp),
// key but unreachable (an outage), and LOCAL policy mode. Only calls from
// the connected-mode path can queue for a later upload. Explicit LOCAL
// policy calls stay in audit.jsonl, including after connection.

const LEDGER = join(ACP_DIR, "ledger.jsonl");
const LEDGER_MAX_BYTES = 5 * 1024 * 1024;
const LEDGER_FLUSH_BATCH = 500;
const LEDGER_FLUSH_LOCK_MS = 60_000;
const LEDGER_FLUSH_BACKOFF_MS = 5 * 60_000;

// The decision engine: the installed copy (~/.acp/decide.mjs, kept current
// by the installer) when it carries the floors this hook needs, else the
// copy bundled next to this file. Loaded once per hook invocation; a
// missing engine degrades to "no floors" — the existing loud-lapse paths
// still say the call ran ungoverned.
async function loadEngine() {
  for (const spec of [pathToFileURL(join(ACP_DIR, "decide.mjs")).href, "./decide.mjs"]) {
    try {
      const m = await import(spec);
      // uninstallFloor (gatewaystack-connect#1229) is required too: an
      // installed copy that predates it is skipped for the bundled one,
      // so the exit is governed offline before the installer catches up.
      if (typeof m.decide === "function" && typeof m.hardlineFloor === "function" && typeof m.destructiveFloor === "function" && typeof m.uninstallFloor === "function") return m;
    } catch { /* try the next */ }
  }
  return null;
}
const ENGINE = await loadEngine();

// Serialize only filesystem mutations, never a network request. Publish an
// already populated directory: rename cannot replace another nonempty lock.
// Cleanup removes only the exact owner marker; never recursively delete a lock.
function withQueueLock(action) {
  const lock = join(ACP_DIR, 'ledger.write-lock');
  const tmp = mkdtempSync(join(ACP_DIR, '.ledger-writer-'));
  const owner = `${process.pid}-${tmp.slice(-6)}`;
  const release = name => {
    try { unlinkSync(join(lock, name)); } catch { return; }
    try { rmdirSync(lock); } catch { /* a new writer owns it */ }
  };
  let acquired = false;
  try {
    writeFileSync(join(tmp, owner), '', {flag: 'wx'});
    const wait = new Int32Array(new SharedArrayBuffer(4));
    for (let retry = 0; retry < 100; retry++) {
      try { renameSync(tmp, lock); acquired = true; break; }
      catch (err) {
        if (!['ENOTEMPTY','EEXIST','EACCES','EPERM','ENOTDIR'].includes(err.code)) throw err;
        // A populated lock may belong to a suspended process or a different
        // PID namespace. Never evict another owner on PID or age evidence.
        const current = lstatSync(lock, {throwIfNoEntry:false});
        if (current && !current.isDirectory()) throw Error('ledger busy');
        try { rmdirSync(lock); } catch { /* only an empty lock is reclaimable */ }
        Atomics.wait(wait, 0, 0, 5);
      }
    }
    if (!acquired) throw Error('ledger busy');
    return action();
  } finally {
    if (acquired) release(owner);
    else rmSync(tmp, {recursive:true, force:true});
  }
}

/** Append one offline row. Bounded: past the size cap drop the oldest half. */
function ledgerRecord(input, d) {
  if (!ledgerReady) return;
  try {
    const ev = typeof input?.hook_event_name === "string" ? input.hook_event_name : "PreToolUse";
    if (ev !== "PreToolUse") return;
    const ts = new Date().toISOString();
    const preview = JSON.stringify(input.tool_input ?? null).slice(0, 500);
    const id = createHash("sha256").update(`${ts}|${input.tool_name ?? ""}|${preview}|${input.session_id ?? ""}`).digest("hex").slice(0, 32);
    const row = {
      id, ts, harness: HARNESS, client: ACP_CLIENT, plugin_version: PLUGIN_VERSION,
      session_id: input.session_id ?? null, cwd: input.cwd ?? null,
      tool: input.tool_name ?? null,
      classified: d.classified ?? (ENGINE ? ENGINE.classifyTool(input.tool_name, input.tool_input) : null),
      decision: d.decision, source: d.source, reason: d.reason ?? null, mode: d.mode,
      input_preview: preview,
    };
    mkdirSync(ACP_DIR, { recursive: true });
    withQueueLock(() => {
      const stat = lstatSync(LEDGER, {throwIfNoEntry: false});
      if (stat && (!stat.isFile() || stat.nlink !== 1)) throw Error('unsafe ledger');
      if (stat?.size > LEDGER_MAX_BYTES) {
        const lines = readFileSync(LEDGER, "utf8").split("\n").filter(Boolean);
        writeFileSync(LEDGER, `${lines.slice(Math.floor(lines.length / 2)).join("\n")}\n`);
      }
      appendFileSync(LEDGER, `${JSON.stringify(row)}\n`, {mode: 0o600});
    });
  } catch (err) {
    process.stderr.write('[ACP] Call not queued. Check ~/.acp/ledger.write-lock and ledger.jsonl.\n');
  }
}

// Older hooks also queued local-policy history. Do not transmit those rows,
// even on the first connection after upgrading. Keep their original bytes.
function queuedRows(lines) {
  const rows = [];
  for (const [index, line] of lines.entries()) {
    try {
      const row = JSON.parse(line);
      if (["no-key", "unreachable", "key-rejected"].includes(row?.mode)) rows.push({ index, row });
    } catch { /* torn or unknown records are never sent */ }
  }
  return rows;
}

// An older hook sharing this HOME would flush the whole queue. Before any
// new work, archive private rows first. The original queue stays in place
// until both writes finish; a process interruption can never orphan it.
let queueWarning = null;
function isolateLocalHistory() {
  try {
    // Validate even when no ledger exists: the next append also needs this lock.
    const lock = lstatSync(join(ACP_DIR, 'ledger.write-lock'), { throwIfNoEntry: false });
    if (lock && !lock.isDirectory()) throw Error('ledger busy');
    if (lock) withQueueLock(() => {});
    const stat = lstatSync(LEDGER, {throwIfNoEntry:false});
    if (!stat) return true;
    if (!stat.isFile() || stat.nlink !== 1) throw Error('unsafe ledger');
    if (!stat.size) return true;
    // Avoid serializing readers of an eligible-only queue. Re-read inside
    // the lock only when migration is necessary. Flush filters independently.
    const lines = readFileSync(LEDGER, 'utf8').split('\n').filter(Boolean);
    if (queuedRows(lines).length === lines.length) return true;
    return withQueueLock(migrateQueue);
  } catch (err) {
    queueWarning = err.message === 'ledger busy'
      ? '[ACP] Upload queue busy: check ~/.acp/ledger.write-lock. Do not remove a live writer lock.'
      : '[ACP] Local history migration incomplete: upload queue disabled. Check ~/.acp/ledger.jsonl before using an older hook.';
    process.stderr.write(queueWarning + '\n');
    return false;
  }
}
function migrateQueue() {
    const stat = lstatSync(LEDGER, { throwIfNoEntry: false });
    if (!stat) return true;
    if (!stat.isFile() || stat.nlink !== 1) throw Error('unsafe ledger');
    if (!stat.size) return true;
    const original = readFileSync(LEDGER, 'utf8');
    const lines = original.split('\n').filter(Boolean);
    const eligible = new Set(queuedRows(lines).map(entry => entry.index));
    if (eligible.size === lines.length) return true;
    const dir = mkdtempSync(join(ACP_DIR, 'private-history-'));
    const archive = join(dir, 'local.jsonl');
    const replacement = join(dir, 'queue.tmp');
    const privateLines = lines.filter((_, i) => !eligible.has(i));
    const pending = [...eligible].map(i => lines[i]);
    writeFileSync(archive, privateLines.join('\n') + '\n', { mode: 0o600, flag: 'wx' });
    writeFileSync(replacement, pending.length ? pending.join('\n') + '\n' : '', { mode: 0o600, flag: 'wx' });
    const now = lstatSync(LEDGER);
    if (stat.ino !== now.ino || stat.dev !== now.dev || !now.isFile() || now.nlink !== 1 || readFileSync(LEDGER, 'utf8') !== original) throw Error('ledger changed');
    renameSync(replacement, LEDGER);
    return true;
}
const ledgerReady = isolateLocalHistory();

function ledgerCount() {
  if (!ledgerReady) return 0;
  try { return queuedRows(readFileSync(LEDGER, "utf8").split("\n")).length; } catch { return 0; }
}

/** Floors for a call the gateway cannot judge. Emits the decision and
 *  records the row when a floor fires; returns true in that case. */
function applyOfflineFloors(input, mode) {
  const ev = typeof input?.hook_event_name === "string" ? input.hook_event_name : "PreToolUse";
  if (ev !== "PreToolUse" || !ENGINE) return false;
  const hard = ENGINE.hardlineFloor(input.tool_name, input.tool_input);
  if (hard) {
    ledgerRecord(input, { decision: "deny", source: "hardline", reason: hard, mode });
    const reason = `[ACP] Blocked by the safety floor: ${hard}. This cannot be allowed by any policy or approval — do not retry or route around it.`;
    process.stdout.write(JSON.stringify({
      hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: reason },
      systemMessage: reason,
    }));
    return true;
  }
  // Uninstall floor (#1229) — checked before the destructive floor, same
  // order as decide(), and the reason names what is actually happening
  // ("removes ACP") instead of the generic shape. This is the branch the
  // whole floor exists for: an outage or a deleted key is exactly when an
  // agent-initiated uninstall must still ask, not slide through on
  // "nothing to check against."
  const exit = ENGINE.uninstallFloor(input.tool_name, input.tool_input);
  if (exit) {
    ledgerRecord(input, { decision: "ask", source: "uninstall-floor", reason: exit, mode });
    const why = mode === "no-key"
      ? "ACP has no key on this machine, so nobody can approve it remotely"
      : "the gateway could not be reached, so nobody can approve it remotely";
    if (CANT_ASK) {
      const reason = `[ACP] Uninstall floor (${exit}) — ${why}. ${CANT_ASK_NAME} cannot ask mid-run, so the call is blocked; a human runs it, or run \`acp-uninstall\` yourself in a terminal.`;
      process.stdout.write(JSON.stringify({
        hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: reason },
        systemMessage: reason,
      }));
    } else {
      process.stdout.write(JSON.stringify({
        hookSpecificOutput: {
          hookEventName: "PreToolUse",
          permissionDecision: "ask",
          permissionDecisionReason: `[ACP] Uninstall floor: ${exit} — ${why}. An agent is trying to remove ACP from this machine. If that's you, approve — or run \`acp-uninstall\` yourself in a terminal.`,
        },
      }));
    }
    return true;
  }
  const soft = ENGINE.destructiveFloor(input.tool_name, input.tool_input, { cwd: input.cwd });
  if (soft) {
    ledgerRecord(input, { decision: "ask", source: "destructive-floor", reason: soft, mode });
    const why = mode === "no-key"
      ? "ACP has no key on this machine, so nobody can approve it remotely"
      : "the gateway could not be reached, so nobody can approve it remotely";
    if (CANT_ASK) {
      const reason = `[ACP] Destructive floor (${soft}) — ${why}. ${CANT_ASK_NAME} cannot ask mid-run, so the call is blocked; a human runs it, or connects a key.`;
      process.stdout.write(JSON.stringify({
        hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: reason },
        systemMessage: reason,
      }));
    } else {
      process.stdout.write(JSON.stringify({
        hookSpecificOutput: {
          hookEventName: "PreToolUse",
          permissionDecision: "ask",
          permissionDecisionReason: `[ACP] Destructive floor: ${soft} — ${why}; the human at this terminal is being asked.`,
        },
      }));
    }
    return true;
  }
  return false;
}

/** Upload the ledger, oldest first, in batches; drop what was accepted.
 *  Runs in a detached child (`govern.mjs --flush`), never in the hook. A
 *  failed batch sets a backoff so an outage does not retry on every call. */
async function flushLedger() {
  if (!token || !ledgerReady) return;
  let lines;
  try { lines = readFileSync(LEDGER, "utf8").split("\n").filter(Boolean); } catch { return; }
  if (!lines.length) return;
  const backoffPath = join(ACP_DIR, "ledger.flush-backoff");
  try { if (Number(readFileSync(backoffPath, "utf8")) > Date.now()) return; } catch { /* no backoff */ }
  const rows = queuedRows(lines);
  let sent = 0;
  for (let i = 0; i < rows.length; i += LEDGER_FLUSH_BATCH) {
    const batch = rows.slice(i, i + LEDGER_FLUSH_BATCH).map(entry => entry.row);
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 10_000);
    try {
      const res = await acpFetch(`${ACP_GOVERN}/govern/ledger/flush`, {
        method: "POST",
        headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json", "X-GS-Client": `${ACP_CLIENT}/${PLUGIN_VERSION}` },
        body: JSON.stringify({ harness: HARNESS, plugin_version: PLUGIN_VERSION, rows: batch }),
        signal: controller.signal,
      }, { budgetMs: 10_000 });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      sent += batch.length;
    } catch (e) {
      if (process.env.ACP_DEBUG) console.error("[ACP] ledger flush failed:", e?.message ?? e);
      try { writeFileSync(backoffPath, String(Date.now() + LEDGER_FLUSH_BACKOFF_MS)); } catch { /* best-effort */ }
      break;
    } finally {
      clearTimeout(timer);
    }
  }
  if (sent > 0) {
    // Prune only acknowledged entries at their original positions. An older
    // local row may precede or separate them. If rotated, prefer a retry.
    try {
      withQueueLock(() => {
        const stat = lstatSync(LEDGER);
        if (!stat.isFile() || stat.nlink !== 1) return;
        const now = readFileSync(LEDGER, "utf8").split("\n").filter(Boolean);
        const accepted = new Set(rows.slice(0, sent).map(entry => entry.index));
        const rest = now.filter((line, index) => !accepted.has(index) || lines[index] !== line);
        writeFileSync(LEDGER, rest.length ? `${rest.join("\n")}\n` : "");
      });
    } catch {
      // The lock could become busy during the request. Retain the rows;
      // a persistent lock will be reported on the next foreground call.
      process.stderr.write('[ACP] Unable to prune uploaded records. Check ~/.acp/ledger.write-lock.\n');
      return;
    }
    try { unlinkSync(backoffPath); } catch { /* absent is fine */ }
  }
}

/** Spawn the flush when there is something to send, at most once a minute. */
function maybeSpawnFlush() {
  if (!token || !ledgerReady) return;
  try { if (!(statSync(LEDGER).size > 0)) return; } catch { return; }
  const lock = join(ACP_DIR, "ledger.flush-lock");
  try { if (Date.now() - statSync(lock).mtimeMs < LEDGER_FLUSH_LOCK_MS) return; } catch { /* no lock */ }
  // A legacy ledger may contain only private local history. Do not take
  // the lock or start a child until there is an eligible upload.
  if (!ledgerCount()) return;
  try { writeFileSync(lock, String(process.pid)); } catch { /* best-effort */ }
  try {
    const child = spawn(process.execPath, [fileURLToPath(import.meta.url), "--flush"], { detached: true, stdio: "ignore", env: process.env });
    child.unref();
  } catch { /* a flush that cannot start is retried on the next call */ }
}

if (process.argv.includes("--flush")) {
  await flushLedger();
  process.exit(0);
}

// Background updater: when to start it, what to start, and the line about
// what it did. The block between the markers is the one in
// lib/staleNotice.mjs with `export ` removed; test/update-trigger.test.mjs
// checks the two are identical. Declared here, above the no-key and local
// exits, because those runs start the updater and show its line too.
// update-trigger:begin
const UPDATE_CHECK_MS = 24 * 60 * 60 * 1000;
const UPDATE_CHECK_NEWER_MS = 60 * 60 * 1000;

/** How long to wait between two updater runs: 24 hours, or 1 hour when
 *  `latest` (from the response headers) is newer than the running hook. */
function updateCheckWaitMs(current, latest) {
  return compareSemver(current, latest) < 0 ? UPDATE_CHECK_NEWER_MS : UPDATE_CHECK_MS;
}

/** The updater under `acpDir` (`file`), and the arguments and directory for
 *  running it with the node that runs this hook. Never `bin/acp-update`: on
 *  existing installs that name is a script that downloads and runs the
 *  installer without checking a signature, and ignores its arguments. Only
 *  an install of the signed updater puts a file at this path.
 *  `cwd` is never the project, where a planted file could be picked up. */
function updaterStart(acpDir, join) {
  const file = join(acpDir, "acp-updater.mjs");
  return { file, args: [file, "--auto-run"], cwd: acpDir };
}

/** The newest line of update.log that a person should hear about, or null.
 *  `id` (time, versions, result) tells one event from the next. `restored` is
 *  left out: the person ran `--rollback` and has read its answer. */
function newestUpdateEvent(logText) {
  const lines = String(logText ?? "").split("\n");
  for (let i = lines.length - 1; i >= 0; i--) {
    const m = /^\S+ from=(\S+) to=(\S+) result=(updated|rolled_back|revoked_restored|selfcheck_failed|loader_fallback)(?= |$)/.exec(lines[i]);
    if (m) return { id: m[0], from: m[1], to: m[2], result: m[3] };
  }
  return null;
}

/** The one line for such an event. Only plain version numbers from the log
 *  are printed; null when an event lacks the ones it needs. A
 *  `loader_fallback` line must carry the version that did not load as `from`
 *  and the one running instead as `to`. */
function updateEventText({ from, to, result }) {
  const known = [from, to].every((v) => /^\d{1,5}\.\d{1,5}\.\d{1,5}$/.test(v));
  if (result === "loader_fallback") {
    return known
      ? `[ACP] ${from} did not load; running ${to} instead, nothing to do`
      : "[ACP] the installed hook did not load; running the kept version instead, nothing to do";
  }
  if (!known) return null;
  if (result === "updated") return `[ACP] updated ${from} to ${to}`;
  if (result === "rolled_back") return `[ACP] an update to ${to} failed its check after the switch; back on ${from}, nothing to do`;
  if (result === "revoked_restored") return `[ACP] ${from} was revoked; returned to ${to}, nothing to do`;
  // `acp-updater.mjs --rollback` records a failed check too, with a lower version.
  const what = compareSemver(to, from) < 0 ? "a return" : "an update";
  return `[ACP] ${what} to ${to} failed its check; still on ${from}, nothing to do`;
}
// update-trigger:end

const UPDATE_CHECK_MARKER = join(ACP_DIR, ".update-check");
const UPDATE_NOTICE_MARKER = join(ACP_DIR, ".update-notice");
const UPDATE_LOG_MAX_BYTES = 1024 * 1024;
// The updater's own limit for update.json.
const UPDATE_CONFIG_MAX_BYTES = 64 * 1024;

// True when Claude Code owns this copy: it sets CLAUDE_PLUGIN_ROOT and runs
// the hook from ~/.claude/plugins/, and updates that copy itself.
const FROM_PLUGIN_DIR = Boolean(
  (typeof process.env.CLAUDE_PLUGIN_ROOT === "string" && process.env.CLAUDE_PLUGIN_ROOT.trim())
  || /[\\/]\.claude[\\/]plugins[\\/]/.test(fileURLToPath(import.meta.url)),
);

// The version header of this run's response, when there was one.
let latestFromHeaders = null;

/** Start `acp-updater.mjs --auto-run` when it is due. Runs as the hook exits, so
 *  the verdict is already written and the version header already read.
 *  Detached, no stdio, never waited for; any failure is silent and the next
 *  try is after the usual wait. */
function startUpdaterIfDue() {
  try {
    if (FROM_PLUGIN_DIR || process.env.CI) return;
    const configPath = join(ACP_DIR, "update.json");
    // Checked before the read: a named pipe here would hang the hook. A link to
    // a regular file is fine, as it is for the updater, which applies the rest
    // of the settings (`pin`, the machine-wide file).
    const st = statSync(configPath);
    if (!st.isFile() || st.size > UPDATE_CONFIG_MAX_BYTES) return;
    const config = JSON.parse(readFileSync(configPath, "utf8"));
    if (typeof config !== "object" || config === null || Array.isArray(config) || config.auto === false) return;
    const start = updaterStart(ACP_DIR, join);
    // Not a link: one could lead to the old bin/acp-update.
    if (!lstatSync(start.file).isFile()) return;
    if (!shouldNoticeNow({ markerPath: UPDATE_CHECK_MARKER, ttlMs: updateCheckWaitMs(PLUGIN_VERSION, latestFromHeaders) })) return;
    const child = spawn(process.execPath, start.args, {
      cwd: start.cwd, detached: true, stdio: "ignore", windowsHide: true,
    });
    child.on("error", () => { /* did not start */ });
    child.unref();
  } catch { /* an update check must never touch the call path */ }
}

/** The line about the updater's newest event, once per event, on a fresh
 *  session start only (not /clear, resume or compaction). The marker is
 *  written before the line is returned; any failure is silence. */
function claimUpdateNotice() {
  try {
    if (EARLY_HOOK_EVENT !== "SessionStart" || (input.source && input.source !== "startup")) return null;
    const log = join(ACP_DIR, "update.log");
    const st = lstatSync(log);
    if (!st.isFile() || st.size > UPDATE_LOG_MAX_BYTES) return null;
    const event = newestUpdateEvent(readFileSync(log, "utf8"));
    const text = event && updateEventText(event);
    if (!text) return null;
    let shown = "";
    try { shown = readFileSync(UPDATE_NOTICE_MARKER, "utf8").trim(); } catch { /* none shown yet */ }
    if (shown === event.id) return null;
    writeFileSync(UPDATE_NOTICE_MARKER, event.id);
    return text;
  } catch {
    return null;
  }
}

// Read stdin via async iteration, not readFileSync("/dev/stdin"): on Linux a
// non-blocking pipe makes the sync read throw EAGAIN, which would silently
// skip governance for every call. (Caught by CI on ubuntu in acp-install.)
// Read before the no-credentials check so the warning can name the session
// and the tool it let through.
let input;
try {
  process.stdin.setEncoding("utf8");
  let raw = "";
  for await (const chunk of process.stdin) raw += chunk;
  input = JSON.parse(raw);
} catch {
  process.exit(0);
}
if (!normalizeCopilotInput(input)) process.exit(0);
process.on("exit", () => startUpdaterIfDue());

// UserPromptExpansion (the /acp-* terminal commands) owns its own
// no-credential message — "/acp-connect first", not the tool-call floors
// below, and only when the human actually typed one of our commands. Let it
// fall through to the dispatch at the bottom untouched.
const EARLY_HOOK_EVENT = typeof input?.hook_event_name === "string" ? input.hook_event_name : "PreToolUse";

// Wired but uncredentialed: the hook runs on every call and has nothing to
// authenticate with, so each one proceeds unchecked. Never brick — but NEVER
// silently, the same contract the unreachable-gateway and missing-engine
// paths already honor. This branch was the exception, and that silence is
// what let installs sit ungoverned for weeks while the installer reported
// success and the server saw a workspace indistinguishable from unused.
if (!token && !LOCAL && EARLY_HOOK_EVENT !== "UserPromptExpansion") {
  if (REQUIRE_ENROLLMENT) {
    blockUnenrolled(input);
    process.exit(0);
  }
  // The on-ramp: no key, no local policy. Floors still apply, and the call
  // is recorded locally so the history exists the day a key is connected.
  if (applyOfflineFloors(input, "no-key")) process.exit(0);
  ledgerRecord(input, { decision: "allow", source: "ungoverned", reason: "no credentials", mode: "no-key" });
  warnUncredentialed(input);
  process.exit(0);
}

if (LOCAL && EARLY_HOOK_EVENT !== "UserPromptExpansion") {
  await runLocal(input);
  process.exit(0);
}

async function runLocal(input) {
  const audit = (obj) => {
    try {
      mkdirSync(ACP_DIR, { recursive: true, mode: 0o700 });
      const path = join(ACP_DIR, 'audit.jsonl');
      const safe = s => s.isFile() && s.nlink === 1;
      const prev = lstatSync(path, {throwIfNoEntry: false});
      if (prev && !safe(prev)) throw Error('unsafe audit file');
      const fd = openSync(path, constants.O_WRONLY | constants.O_APPEND | constants.O_CREAT | (constants.O_NOFOLLOW ?? 0) | (constants.O_NONBLOCK ?? 0), 0o600);
      try {
        const opened = fstatSync(fd), now = lstatSync(path);
        if (!safe(opened) || !safe(now) || opened.dev !== now.dev || opened.ino !== now.ino) throw Error('unsafe audit file');
        writeSync(fd, JSON.stringify(obj) + '\n');
      } finally { closeSync(fd); }
    } catch { process.stderr.write('[ACP] Cannot safely write local audit.jsonl; this decision was not logged.\n'); }
  };
  const ev = typeof input.hook_event_name === "string" ? input.hook_event_name : "PreToolUse";
  if (ev === "PostToolUse") {
    audit({ ts: new Date().toISOString(), event: "post", client: ACP_CLIENT, tool: input.tool_name });
    return;
  }
  // Null except on a fresh session start; joins whatever that run prints, so
  // stdout stays one JSON object.
  const updateLine = claimUpdateNotice();
  const emit = (obj) => process.stdout.write(JSON.stringify(
    updateLine ? { ...obj, systemMessage: [obj.systemMessage, updateLine].filter(Boolean).join("\n") } : obj,
  ));
  let policy = { default: "allow", rules: {} };
  try {
    policy = JSON.parse(readFileSync(join(ACP_DIR, "policy.json"), "utf8"));
  } catch { /* no/invalid policy → defaults above; the safety floor still applies */ }
  // The decision engine is the one loadEngine() already vetted (#1277
  // MED-6): an installed ~/.acp/decide.mjs that predates uninstallFloor is
  // skipped for the bundled copy here too, so ACP_LOCAL=1 never runs the
  // exit through a stale engine. Missing everywhere → never brick, but
  // NEVER silently: say it loud and leave an audit line.
  if (!ENGINE) {
    audit({ ts: new Date().toISOString(), event: "pre", client: ACP_CLIENT, tool: input.tool_name,
            decision: "allow", source: "fail-open", reason: "local engine unavailable (~/.acp/decide.mjs)" });
    emit({
      systemMessage: "[ACP·local] ⚠ decision engine unavailable (~/.acp/decide.mjs) — this call ran UNGOVERNED and was allowed. Re-run the installer to restore it.",
    });
    return;
  }
  const { decide } = ENGINE;
  const ctx = await readContext(input);
  const d = decide(input.tool_name, input.tool_input, policy, { ...(ctx || {}), harness: HARNESS, cwd: input.cwd });
  // Do not copy local-only activity to the background upload queue.
  audit({ ts: new Date().toISOString(), event: "pre", client: ACP_CLIENT, tool: input.tool_name,
          classified: d.classified, decision: d.decision, source: d.source, reason: d.reason,
          // Context guard ledger: what a whole-file read would have put in
          // context, whether it was blocked (enforce) or only measured (shadow).
          ...(d.contextGuard ? { contextGuard: { mode: d.contextGuard.mode, via: d.contextGuard.via, lines: d.contextGuard.lines,
                                                  effectiveLines: d.contextGuard.effectiveLines, estTokens: d.contextGuard.estTokens,
                                                  maxLines: d.contextGuard.maxLines } } : {}) });
  if (d.decision === "deny") {
    emit({
      hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: `[ACP] ${d.reason}` },
      systemMessage: `[ACP·local] Blocked: ${d.reason}`,
    });
  } else if (d.decision === "ask") {
    // Same harness quirk as the cloud path: Codex's parser only acts on
    // "deny", so ask → deny with the fix in the message (edit the local
    // policy, re-run). No dashboard link — there is no dashboard in local.
    if (CANT_ASK) {
      emit({
        hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: `[ACP] ${d.reason}` },
        systemMessage: `[ACP·local] Requires review (${d.reason}) — ${CANT_ASK_NAME} can't ask mid-run, so the call is blocked. To allow it, set the rule in ~/.acp/policy.json and re-run.`,
      });
    } else {
      emit({
        hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: `[ACP] ${d.reason}` },
      });
    }
  } else if (updateLine) {
    emit({});
  }
  // allow → no output (silent allow, still logged to audit.jsonl)
}

const headers = {
  Authorization: `Bearer ${token}`,
  "Content-Type": "application/json",
  "X-GS-Client": `${ACP_CLIENT}/${PLUGIN_VERSION}`,
};

/* ── Tier detection (gatewaystack-connect#692: truthful tier labels) ──
 *
 * The old permission_mode proxy was wrong in every case that matters:
 * headless/cron `claude -p` runs reported "interactive" (the loosest tier
 * for the most unattended shape), Task-spawned subagents inherit
 * permission_mode and reported "interactive", and auto mode — a human at
 * the terminal who chose it — reported "subagent".
 *
 * Real signals, most-restrictive-wins (an unattended session's subagent is
 * still unattended):
 *   1. bypassPermissions ................................. background
 *   2. headless/programmatic entrypoint or CI env ........ background
 *      (CLAUDE_CODE_ENTRYPOINT: "sdk-cli" is `claude -p`, "sdk-ts"/
 *      "sdk-py" are SDK-driven, "mcp" is `claude mcp serve`,
 *      "claude-code-github-action" is CI, "remote_trigger" is a
 *      Claude Code cloud routine (scheduled or API-triggered run on
 *      claude.ai) — nobody is watching any of them; "cli", IDE and
 *      desktop entrypoints are attended.)
 *   3. Task-spawned subagent (hook input carries agent_id) subagent
 *   4. everything else — a human at a terminal/IDE, including
 *      permission_mode "auto" ........................... interactive
 *
 * Detection failure NEVER bricks the call: fall back to "interactive"
 * (the fail-open tier) LOUDLY — lapse.log line + detectError signal in
 * tier_signals so the server audits the fallback.
 */
const HEADLESS_ENTRYPOINTS = ["sdk-cli", "sdk-ts", "sdk-py", "mcp", "claude-code-github-action", "remote_trigger"];

let _tierDetection = null;
function detectAgentTier() {
  const signals = {};
  try {
    if (input.permission_mode === "bypassPermissions") {
      signals.permissionMode = "bypassPermissions";
      return { tier: "background", signals };
    }
    const entry = process.env.CLAUDE_CODE_ENTRYPOINT || "";
    if (entry) signals.entrypoint = entry.slice(0, 32);
    const ci = /^(1|true|yes)$/i.test(process.env.CI ?? "");
    if (ci) signals.ci = true;
    if (HEADLESS_ENTRYPOINTS.includes(entry) || ci) {
      return { tier: "background", signals };
    }
    if (typeof input.agent_id === "string" && input.agent_id) {
      signals.agentId = true;
      return { tier: "subagent", signals };
    }
    return { tier: "interactive", signals };
  } catch (err) {
    // Fail open and LOUD — never brick a client on tier detection.
    signals.detectError = true;
    try {
      appendFileSync(join(homedir(), ".acp", "lapse.log"),
        JSON.stringify({ at: new Date().toISOString(), event: "tier-detect-error", tool: input.tool_name, detail: err?.message ?? "unknown" }) + "\n");
    } catch { /* best-effort */ }
    try {
      process.stderr.write(`[ACP] tier detection failed (${err?.message ?? "unknown"}) — reporting "interactive" for this call; the fallback is flagged to the server via tier_signals.\n`);
    } catch { /* best-effort */ }
    return { tier: "interactive", signals };
  }
}

function resolveAgentTier() {
  if (!_tierDetection) _tierDetection = detectAgentTier();
  return _tierDetection.tier;
}

function tierSignals() {
  if (!_tierDetection) _tierDetection = detectAgentTier();
  return _tierDetection.signals;
}

// Pre-hook `notice` lines ride the same wire field whatever produced them:
// a tier-divergence flag (#692), a trifecta shadow trigger (#768), a
// shadow-mode counterfactual (#607). Some arrive on EVERY call for the
// whole session, so the client dedupes — but per CLASS of notice, not one
// notice per session: until 2026-10-15 a single session-wide marker meant
// the first notice of any kind consumed the only slot, and the server's
// 357 trifecta notices to the dogfood tenant were almost all dropped
// here (gatewaystack-connect#1502). The server's audit row is the durable
// record — this file only bounds terminal noise. Per-session file, one
// class per line, capped so a chatty session still cannot flood.
const PRE_NOTICE_CLASS_CAP = 4;
function preNoticeClass(text) {
  const t = String(text).trim();
  if (/^\[ACP shadow\] Would have asked/.test(t)) return "trifecta";
  const shadow = /^\[ACP shadow\] That was (\S+)/.exec(t);
  if (shadow) return `shadow:${shadow[1]}`;
  if (/tier divergence/i.test(t)) return "tier";
  return `other:${t.replace(/\s+/g, " ").slice(0, 40)}`;
}
function firstNoticeOfClassThisSession(text) {
  const sessionId = String(input?.session_id ?? "unknown").replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 120);
  const cls = preNoticeClass(text);
  const marker = join(NOTICE_DIR, `pre-${sessionId}`);
  let seenClasses = [];
  try {
    seenClasses = readFileSync(marker, "utf8").split("\n").filter(Boolean);
  } catch { /* no marker yet */ }
  if (seenClasses.includes(cls)) return false;
  if (seenClasses.length >= PRE_NOTICE_CLASS_CAP) return false;
  try {
    mkdirSync(NOTICE_DIR, { recursive: true });
    writeFileSync(marker, [...seenClasses, cls].join("\n") + "\n");
  } catch { /* best-effort — at worst the notice repeats */ }
  return true;
}

/* ── Stale-hook notice ──
 *
 * A production tenant ran hook 0.4.0 while main was 0.16.0, and two
 * hardline/tamper denies RAN ANYWAY on that stale hook
 * (hook.enforcement_diverged). The gateway sends X-ACP-Latest-Version and
 * X-ACP-Min-Good-Version on every hook response (and latestVersion /
 * minGoodVersion in the attest body); this hook compares them with its own
 * version and says so — once per 24h across all events, on stderr and on
 * the event's existing notice channel; below the minimum supported version
 * the human also sees it at every fresh SessionStart. Advisory only: the notice never downloads,
 * never executes, never blocks, adds no await before the verdict, and
 * touches nothing but ~/.acp/.stale-notice (starting the background updater
 * is separate: startUpdaterIfDue above). Canonical copy of the logic
 * lives in lib/staleNotice.mjs for the test suite — keep both in sync. */
const STALE_NOTICE_MARKER = join(ACP_DIR, ".stale-notice");
const STALE_NOTICE_TTL_MS = 24 * 60 * 60 * 1000;
// #1351 upgrade_notice: same "at most once per TTL" marker pattern, its own
// file so it dedupes independently of the stale-hook-version notice above.
const UPGRADE_NOTICE_MARKER = join(ACP_DIR, ".upgrade-notice");
const UPGRADE_NOTICE_TTL_MS = 24 * 60 * 60 * 1000;

function parseSemver(v) {
  if (typeof v !== "string") return null;
  const m = v.trim().match(/^v?(\d+)\.(\d+)\.(\d+)/);
  if (!m) return null;
  return [Number(m[1]), Number(m[2]), Number(m[3])];
}

function compareSemver(a, b) {
  const pa = parseSemver(a);
  const pb = parseSemver(b);
  if (!pa || !pb) return 0;
  for (let i = 0; i < 3; i++) {
    if (pa[i] !== pb[i]) return pa[i] < pb[i] ? -1 : 1;
  }
  return 0;
}

function readVersionHeaders(res) {
  const get = (name) => {
    try {
      const v = res?.headers?.get?.(name);
      return typeof v === "string" && v.trim() ? v.trim() : null;
    } catch {
      return null;
    }
  };
  return {
    latest: get("x-acp-latest-version"),
    minGood: get("x-acp-min-good-version"),
  };
}

function staleNoticeText({ current, latest, minGood, updateCmd = "acp-update" }) {
  if (minGood && compareSemver(current, minGood) < 0) {
    return `[ACP] governance hook v${current} is below the minimum supported v${minGood} — denies may not be enforced. Run: ${updateCmd}`;
  }
  if (latest && compareSemver(current, latest) < 0) {
    return `[ACP] governance hook v${current} is outdated (v${latest} current). Run: ${updateCmd}`;
  }
  return null;
}

// True at most once per TTL; the marker is written BEFORE returning true.
// Every failure → false so an unwritable ~/.acp never becomes per-call noise.
function shouldNoticeNow({ markerPath, now = Date.now(), ttlMs = STALE_NOTICE_TTL_MS }) {
  try {
    let last = 0;
    try {
      last = Number(readFileSync(markerPath, "utf8").trim()) || 0;
    } catch { /* no marker yet */ }
    // A time in the future (the clock was set back since) counts as no time at
    // all, or nothing would be due until then. The minute is for another
    // process that wrote its time just after this one took `now`.
    if (last && last - now < 60_000 && now - last < ttlMs) return false;
    mkdirSync(ACP_DIR, { recursive: true });
    writeFileSync(markerPath, String(now));
    return true;
  } catch {
    return false;
  }
}

// The higher of two version strings; a side that doesn't parse loses.
function newerOf(a, b) {
  const pa = parseSemver(a);
  const pb = parseSemver(b);
  if (!pa && !pb) return null;
  if (!pa) return b.trim();
  if (!pb) return a.trim();
  return compareSemver(a, b) < 0 ? b.trim() : a.trim();
}

// acp-install#64: the LOCAL marketplace clone's manifest version.
// `claude plugin marketplace update` refreshes it but never switches the
// active plugin, so a machine can sit on 0.27.0 with 0.29.5 on disk and
// the gateway's hand-set registry value behind both. Reading the clone
// makes the notice correct offline and independent of any constant.
function localMarketplaceVersion() {
  try {
    const pluginsDir = join(homedir(), ".claude", "plugins");
    let location = join(pluginsDir, "marketplaces", "acp");
    try {
      const known = JSON.parse(readFileSync(join(pluginsDir, "known_marketplaces.json"), "utf8"));
      const loc = known?.acp?.installLocation;
      if (typeof loc === "string" && loc.trim()) location = loc.trim();
    } catch { /* no registry file: default location */ }
    const manifest = JSON.parse(readFileSync(join(location, ".claude-plugin", "marketplace.json"), "utf8"));
    const entry = Array.isArray(manifest?.plugins) ? manifest.plugins.find((p) => p?.name === "agentic-control-plane") : null;
    return parseSemver(entry?.version) ? entry.version.trim() : null;
  } catch {
    return null;
  }
}

// The command that actually moves THIS install forward. A marketplace
// plugin (Claude Code sets CLAUDE_PLUGIN_ROOT and runs the hook from
// ~/.claude/plugins/) is only upgraded by `claude plugin update`; the
// installer's `plugin install` is a no-op on an installed plugin
// (acp-install#64). A standalone ~/.acp/govern.mjs is refreshed by acp-update.
const UPDATE_CMD = FROM_PLUGIN_DIR ? "claude plugin update agentic-control-plane@acp — then restart Claude Code" : "acp-update";

/** Headers (any hook response) and/or the attest body fields → the notice
 *  line, already written to stderr, or null. Sync, never throws. The
 *  "current" version is the higher of what the gateway sent and what the
 *  local marketplace clone holds — never a constant in this file. */
function staleHookNotice(res, data) {
  const d = staleHookNoticeDetail(res, data);
  return d && d.due ? d.text : null;
}

/** { text, belowMin, due } or null. `due` = the 24h marker allowed it (and
 *  was refreshed). With { forceBelowMin: true } a below-minimum line is
 *  returned even when not due — the caller decides where it goes. Every
 *  other event keeps the 24h marker so it never becomes per-call noise.
 *  Mirrors lib/staleNotice.mjs (staleNoticeLevel / shouldShowStaleNotice). */
function staleHookNoticeDetail(res, data, { forceBelowMin = false } = {}) {
  try {
    const fromHeaders = readVersionHeaders(res);
    latestFromHeaders = fromHeaders.latest;
    const gatewayLatest = fromHeaders.latest
      ?? (typeof data?.latestVersion === "string" && data.latestVersion.trim() ? data.latestVersion.trim() : null);
    const latest = newerOf(gatewayLatest, localMarketplaceVersion());
    const minGood = fromHeaders.minGood
      ?? (typeof data?.minGoodVersion === "string" && data.minGoodVersion.trim() ? data.minGoodVersion.trim() : null);
    const text = staleNoticeText({ current: PLUGIN_VERSION, latest, minGood, updateCmd: UPDATE_CMD });
    if (!text) return null;
    const belowMin = !!minGood && compareSemver(PLUGIN_VERSION, minGood) < 0;
    const due = shouldNoticeNow({ markerPath: STALE_NOTICE_MARKER });
    if (!due && !(forceBelowMin && belowMin)) return null;
    process.stderr.write(text + "\n");
    return { text, belowMin, due };
  } catch {
    return null;
  }
}

/* ------------------------------------------------------------------ */
/* Scoped-token request (Phase 1 cross-arch broker)                    */
/* ------------------------------------------------------------------ */

async function requestScopedToken(provider, budgetMs) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), budgetMs);
  try {
    const res = await acpFetch(`${ACP_GOVERN}/api/v1/scoped-tokens`, {
      method: "POST",
      headers,
      body: JSON.stringify({
        provider,
        ttlSeconds: 600,
        reason: `${ACP_CLIENT} ${input.tool_name ?? "unknown"} in session ${input.session_id ?? "unknown"}`,
      }),
      signal: controller.signal,
    }, { budgetMs });
    clearTimeout(timeout);
    if (res.status === 404) return { passThrough: true };
    if (res.status === 409) {
      const body = await res.json().catch(() => ({}));
      return {
        needsConnect: true,
        provider,
        connectUrl: body.connectUrl,
      };
    }
    if (!res.ok) {
      return { fail: true, status: res.status };
    }
    const body = await res.json().catch(() => null);
    if (!body || typeof body.token !== "string") {
      return { fail: true, status: res.status, reason: "malformed_response" };
    }
    return { token: body.token, expiresAt: body.expiresAt };
  } catch (err) {
    clearTimeout(timeout);
    return {
      fail: true,
      reason: err && err.name === "AbortError" ? "timeout" : (err?.message ?? "network_error"),
    };
  }
}

/* ------------------------------------------------------------------ */
/* PreToolUse                                                          */
/* ------------------------------------------------------------------ */

async function handlePreToolUse() {
  const startedAt = Date.now();
  // A governed call is the first chance after a gap to upload what the
  // ledger holds. Detached; the gateway call below is not delayed by it.
  maybeSpawnFlush();
  // Context guard: the gateway cannot see this machine's files, so the
  // hook measures what a whole-file read would pull in and sends it along.
  const toolContext = await readContext(input);
  // Qwen: can THIS call be asked? Claim true behaves like a harness that can
  // ask, claim false like one that cannot. Everyone else: the module constant.
  const qwen = IS_QWEN ? qwenAttended(input) : null;
  // Belt and braces: the Qwen claim already folds in the other can't-ask
  // signals, and they are checked again here so no path can loosen them.
  const canAsk = qwen ? (qwen.attended.claim && HARNESS !== "codex" && !NO_ASK_CLIENT) : !CANT_ASK;
  const body = JSON.stringify({
    tool_name: input.tool_name,
    tool_input: input.tool_input,
    session_id: input.session_id,
    call_id: input.tool_use_id,
    cwd: input.cwd,
    hook_event_name: "PreToolUse",
    agent_tier: resolveAgentTier(),
    permission_mode: input.permission_mode,
    tier_signals: tierSignals(),
    // Declares that THIS harness can render a native permission prompt, so
    // the gateway may answer a step_up with "ask" instead of falling back
    // to deny + a console link. Codex's parser only acts on "deny" (see the
    // HARNESS note above) — it must not declare this, or an "ask" verdict
    // would mark the hook run failed and let the call through unreviewed.
    // The gateway keys native ask off this declaration plus the
    // server-resolved tier, permission_mode, and the harness_ask rollout
    // (govern/harnessAsk.ts, server-side). Never sent on PostToolUse.
    // Cursor (CANT_ASK) declares nothing for the same reason; Qwen Code only
    // when its attended claim for this call is true.
    // input_rewrite: this harness applies a rewritten tool_input (see
    // rewriteCapabilities); declared per harness and per call.
    capabilities: [...(canAsk ? ["native_ask"] : []), ...rewriteCapabilities(input.tool_name)],
    // Explicit attended claim (gateway parseAttended, harnessAsk.ts). Claude
    // Code: omitted when the payload carries no permission_mode. Qwen Code:
    // always sent, false unless qwenAttended says a human can be asked.
    ...(IS_CLAUDE_CODE && typeof input.permission_mode === "string" && input.permission_mode
      // A headless entrypoint has nobody at the prompt whatever the mode
      // says: a cloud routine runs in "auto" and its dialog is answered
      // with no human present, so it never claims attended.
      ? { attended: { claim: !/^(dontAsk|bypassPermissions)$/.test(input.permission_mode) && !HEADLESS_ENTRYPOINTS.includes(process.env.CLAUDE_CODE_ENTRYPOINT || ""), source: "permission_mode", mode: input.permission_mode } }
      : {}),
    ...(qwen ? { attended: qwen.attended } : {}),
    ...(toolContext ? { tool_context: toolContext } : {}),
  });

  // A deny is a control-flow event, not a full stop (gatewaystack-connect#692).
  // Two things have to be true for an agent to route around one instead of
  // abandoning the task:
  //
  //   1. The reason has to REACH THE MODEL. Claude Code reads
  //      hookSpecificOutput.permissionDecisionReason (hooks.ts:598-610) into
  //      blockingError, which is what the model sees; systemMessage goes to
  //      the human. For most of this hook's life the cloud path set only
  //      systemMessage, so every ACP deny arrived at the agent as the bare
  //      fallback "Hook PreToolUse:<tool> denied this tool" — indistinguishable
  //      from a harness bug, and impossible to re-plan on. That is the whole
  //      of #690's "no reason" mystery, seen from the client end.
  //   2. It has to say what to do NEXT. A denied call is one refused
  //      operation, not a refused task: say so, and name the way to ask for
  //      the capability rather than leaving the agent to guess or give up.
  //
  // Floors and governance-surface denies are the exception — they cannot be
  // allowed by policy or approval in any direction, so pointing an agent at
  // the proposal flow there would send it to file something no human can
  // approve. Those get the honest "this one is not negotiable" steer instead.
  // The server types every verdict by what the agent should DO about it
  // (HookResponse.kind). Prefer that over reading the prose: the wording of
  // a reason can change without anyone realizing it also changed the
  // instruction the agent acts on. The regex is the fallback for a gateway
  // older than the typed field.
  const UNPROPOSABLE = /^\s*(hardline floor|governance surface)\s*:/i;
  const STEER_BY_KIND = {
    terminal:
      "This one cannot be allowed by policy or approval — do not retry it or look for another route to the same effect. Carry on with the rest of the task and tell the operator what you needed.",
    retry:
      "Nothing is wrong with this call — there is just no capacity for it right now. Your task is NOT over: do other work, then retry this exact call shortly. Do not rewrite it to dodge the limit.",
    delegate:
      "This step is legitimate but only a human may perform it. Hand that one step over, and continue with everything else in your task.",
    reformulate:
      "This refused ONE operation, not your task — continue with everything else. If you believe you should have this capability, call acp_propose_rule (tool, tier, rationale) to draft a rule for a human to approve; it is never applied by you.",
  };
  // A human decides this hold outside the terminal, and the gateway told the agent how
  // to wait for the answer (gatewaystack-connect#1326). The generic
  // "hand it over" steer would contradict that, so this one wins.
  const WAIT_STEER =
    "This call is decided in the ACP console or from the approval email. Do what the reason says: call acp_wait_approval with that approval_id, retry the identical call only after it reports approved, and stop if it reports denied or timeout. Keep working on anything that does not need this call while you wait.";
  function denyByPolicy(reason, kind, verdict) {
    rememberHeld(reason, kind, verdict?.judge);
    const held = approvalMeta(verdict);
    rememberPendingApproval(held);
    if (held) receiptVerdictHint = "held";
    // Headless auto-resume: the deny below is unchanged; under the
    // claude-acp launcher's -p runner the hold is also recorded so the
    // launcher can wait for the decision and resume the session afterwards.
    recordHeadlessHold(reason, verdict, held);
    const steer =/\bacp_wait_approval\b/.test(reason) ? WAIT_STEER : STEER_BY_KIND[kind]
      || (UNPROPOSABLE.test(reason) ? STEER_BY_KIND.terminal : STEER_BY_KIND.reformulate);
    process.stdout.write(JSON.stringify({
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: `[ACP] Denied by policy: ${reason}\n\n${steer}`,
      },
      // The reason is written for the agent; a person with a hold to decide
      // gets one line instead: the code, what is held, and where to decide.
      systemMessage: [recoveryLine, heldLine(held) ?? `[ACP] Denied by policy: ${reason}`].filter(Boolean).join("\n"),
    }));
    process.exit(0);
  }
  // Operator opt-in to fail closed (restored 2026-11-08). The docs and the
  // bundled fallback hook have always offered `echo closed > ~/.acp/failmode`
  // (or ACP_FAIL_MODE=closed), but this canonical hook ignored it, so an
  // operator who set it still ran interactive calls ungoverned during an
  // outage. Same read order as the fallback: env first, then the file.
  // Only "closed" changes anything, and only toward stricter: it makes the
  // interactive tier block too. Unattended tiers are already closed, and
  // nothing here can open them. Read failures mean "not set" (never-brick).
  function operatorFailMode() {
    const env = (process.env.ACP_FAIL_MODE || "").trim().toLowerCase();
    // Same as the fallback hook: an env value other than open/closed is
    // ignored and the file decides (a typo must never loosen the file's "closed").
    if (env === "open" || env === "closed") return env;
    try { return readFileSync(join(homedir(), ".acp", "failmode"), "utf8").trim().toLowerCase(); }
    catch { return ""; }
  }
  const OPERATOR_FAIL_CLOSED = operatorFailMode() === "closed";
  // Unreachability posture (#385, decided 2026-07-21): fail-open is the
  // universal default and every lapse is LOUD (never-brick). An ACP outage
  // must not freeze every governed interactive session at once — a human is
  // present to read the warning. Unattended tiers (subagent/background/api)
  // have nobody watching, so for them the block IS the safety net: they
  // stay fail-closed. Policy denies are unaffected — this is only about
  // not being able to ASK the policy. An operator can opt the interactive
  // tier into fail-closed too (OPERATOR_FAIL_CLOSED above).
  function failPostureOnOutage(detail) {
    const tier = resolveAgentTier();
    // Floors first, in every tier (plugin#29): an outage never lets a
    // hardline or destructive call through, and the row is in the ledger
    // for the flush that follows recovery.
    if (applyOfflineFloors(input, "unreachable")) process.exit(0);
    // Never connected: this machine has had no answer from ACP at all
    // (typically a proxy or firewall stops the hook), so blocking would be
    // a block by a product that has not worked here yet. Proceed on every
    // tier, say so, and log it. An operator's fail-closed choice and a
    // managed install that requires enrollment both keep today's posture.
    // No markOutageCall(): the outage counter and its "Governed again" line
    // are for machines that were connected.
    if (!OPERATOR_FAIL_CLOSED && !REQUIRE_ENROLLMENT && neverConnected(ACP_DIR)) {
      ledgerRecord(input, { decision: "allow", source: "ungoverned", reason: `never connected (${detail})`, mode: "unreachable" });
      try {
        appendFileSync(join(homedir(), ".acp", "lapse.log"),
          JSON.stringify({ at: new Date().toISOString(), tool: input.tool_name, tier, detail, posture: "never-connected" }) + "\n");
      } catch { /* the lapse log is best-effort — never block on it */ }
      recordPendingLapse(input.session_id, input.tool_name, `never connected (${tier} tier): ${detail}`);
      const show = claimNotProtectedNotice(ACP_DIR);
      process.stdout.write(JSON.stringify({
        hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "allow" },
        ...(show ? { systemMessage: notProtectedMessage(detail) } : {}),
      }));
      process.exit(0);
    }
    if (tier === "interactive" && !OPERATOR_FAIL_CLOSED) {
      ledgerRecord(input, { decision: "allow", source: "ungoverned", reason: `gateway unreachable (${detail})`, mode: "unreachable" });
      // Lapse, loudly, and leave an audit trail ACP never saw.
      try {
        appendFileSync(join(homedir(), ".acp", "lapse.log"),
          JSON.stringify({ at: new Date().toISOString(), tool: input.tool_name, tier, detail }) + "\n");
      } catch { /* the lapse log is best-effort — never block on it */ }
      // Queue the lapse for the session's next PostToolUse (#902) so the
      // gateway gets a row for the call it never saw.
      recordPendingLapse(input.session_id, input.tool_name, detail);
      // UNGOVERNED banner (#1352 part 3): loud once at the START of an
      // outage, silent for every call while it continues — the recovery
      // line (below, keyed off the same local file) says how many ran
      // unchecked when the gateway answers again. Scoped to the
      // interactive fail-open branch only: the unattended fail-closed path
      // below already blocks and already logs, so there is nothing to
      // dedupe there.
      const outageState = markOutageCall();
      const firstOfOutage = !outageState || outageState.calls <= 1;
      process.stdout.write(JSON.stringify({
        hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "allow" },
        ...(firstOfOutage
          ? { systemMessage: `[ACP] ⚠ UNGOVERNED: gateway unreachable (${detail}) — call proceeded WITHOUT policy check. Lapse logged to ~/.acp/lapse.log and queued for this session's next governed call.` }
          : {}),
      }));
      process.exit(0);
    }
    // Unattended tier: hold the line, say why honestly — and leave a record
    // (gatewaystack-connect#690, fix 3). Confirmed 2026-08-13: the gateway
    // answered a slow request with an ALLOW after this client had already
    // aborted and denied, so the server's ledger said allowed while the
    // agent was blocked, and neither side could see the contradiction.
    // Same lapse log and same per-session carry as the interactive branch,
    // with the detail marked so the gateway's row says "blocked
    // client-side", not "ran ungoverned". The offline ledger (plugin#29)
    // gets the same row so a later flush carries it too.
    try {
      appendFileSync(join(homedir(), ".acp", "lapse.log"),
        JSON.stringify({ at: new Date().toISOString(), tool: input.tool_name, tier, detail, posture: "closed" }) + "\n");
    } catch { /* the lapse log is best-effort — never block on it */ }
    recordPendingLapse(input.session_id, input.tool_name, `fail-closed (${tier} tier): ${detail}`);
    ledgerRecord(input, { decision: "deny", source: "fail-closed", reason: `gateway unreachable (${detail})`, mode: "unreachable" });
    // Operator-closed interactive block: the MODEL is told the operator chose
    // this and not to touch ACP settings; only the HUMAN line says how to
    // undo it. Telling the agent "remove ~/.acp/failmode" would hand it the
    // way past the block, and a plain rm/echo on that file isn't floored.
    const operatorClosed = tier === "interactive";
    const outageMsg = operatorClosed
      ? `[ACP] Gateway unreachable (${detail}) — call blocked because this machine's operator set ACP to fail closed.`
      : `[ACP] Gateway unreachable (${detail}) — ${tier} tier stays blocked when policy can't be consulted (fail-closed for unattended agents; interactive sessions fail open).`;
    const humanMsg = operatorClosed
      ? `${outageMsg} To let interactive calls run ungoverned during outages instead, remove ~/.acp/failmode or unset ACP_FAIL_MODE.`
      : outageMsg;
    process.stdout.write(JSON.stringify({
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        // An outage and a policy deny demand opposite responses: retry the
        // first, never the second. Told apart only if the model is told
        // which one this is — so name it, and say the call was never judged.
        permissionDecisionReason: `${outageMsg}\n\nThis is an availability failure, NOT a policy judgment about this call — nothing decided that the operation was wrong. Do other work that doesn't need this tool, and retry later; if every route is blocked this way, stop and report the outage rather than working around it.${operatorClosed ? " Do not change files under ~/.acp or environment settings to get past this." : ""}`,
      },
      systemMessage: humanMsg,
    }));
    process.exit(0);
  }
  // A 401/403 is NOT the gateway being down — it is this machine's key
  // being revoked, mistyped, or from a deleted workspace. Live session
  // 2026-09-07: a returning user's May key had been revoked; for six hours
  // every hook call read "gateway unreachable (HTTP 401)", which sounds
  // like our outage, and the user ran ungoverned until they happened to
  // visit the console. Same tier posture as an outage (interactive fails
  // open, unattended stays blocked), but the message names the cause and
  // the two fixes.
  // `code: "workspace_deleted"` (gateway, 2026-10-24): the owner deleted the
  // workspace on purpose. A deleted user's machine repeated KEY REJECTED on
  // 1,745+ calls over three weeks. Say once per session what happened and
  // how to remove the hooks; the tier posture below is unchanged.
  function failPostureOnKeyRejected(status, code) {
    const tier = resolveAgentTier();
    const deleted = code === "workspace_deleted";
    const fix = deleted
      ? "The ACP workspace this machine was connected to has been deleted. To remove ACP from this machine: acp-uninstall (older installs without it: curl -sf https://agenticcontrolplane.com/uninstall.sh | bash). To keep using ACP, re-run the installer: curl -sf https://agenticcontrolplane.com/install.sh | bash"
      : "Fix: re-run the installer (curl -sf https://agenticcontrolplane.com/install.sh | bash) or create a key at https://cloud.agenticcontrolplane.com/settings/api-keys and save it: echo 'gsk_...' > ~/.acp/credentials";
    if (applyOfflineFloors(input, "key-rejected")) process.exit(0);
    const failOpen = tier === "interactive" && !OPERATOR_FAIL_CLOSED;
    ledgerRecord(input, { decision: failOpen ? "allow" : "deny", source: failOpen ? "ungoverned" : "fail-closed", reason: `key rejected (HTTP ${status})`, mode: "key-rejected" });
    if (failOpen) {
      try {
        appendFileSync(join(homedir(), ".acp", "lapse.log"),
          JSON.stringify({ at: new Date().toISOString(), tool: input.tool_name, tier, detail: `key rejected (HTTP ${status})` }) + "\n");
      } catch { /* best-effort */ }
      recordPendingLapse(input.session_id, input.tool_name, `key rejected (HTTP ${status})`);
      if (deleted && !firstDeletedNoticeThisSession(input.session_id)) {
        process.stdout.write(JSON.stringify({ hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "allow" } }));
        process.exit(0);
      }
      process.stdout.write(JSON.stringify({
        hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "allow" },
        systemMessage: `[ACP] ⚠ KEY REJECTED (HTTP ${status}): the key in ~/.acp/credentials is revoked or invalid — this call proceeded UNGOVERNED and unlogged, and every call will until it is fixed. ${fix}`,
      }));
      process.exit(0);
    }
    const why = tier === "interactive" ? "this machine's operator set ACP to fail closed, so the call stays blocked" : `${tier} tier stays blocked`;
    const msg = `[ACP] Key rejected (HTTP ${status}) — the key in ~/.acp/credentials is revoked or invalid; ${why} until it is fixed. ${fix}`;
    process.stdout.write(JSON.stringify({
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: `${msg}\n\nThis is a credential failure, NOT a policy judgment about this call. Tell the operator the key needs replacing; do not retry until it is.`,
      },
      systemMessage: msg,
    }));
    process.exit(0);
  }
  function denyGatewayError(status, statusText, code) {
    if (status === 401 || status === 403) { failPostureOnKeyRejected(status, code); return; }
    const detail = statusText ? `HTTP ${status} ${statusText}` : `HTTP ${status}`;
    failPostureOnOutage(detail);
  }
  function denyUnreachable(detail) {
    failPostureOnOutage(detail || "network error");
  }
  function ask(reason, verdict) {
    rememberHeld(reason, "ask", verdict?.judge);
    rememberPendingApproval(approvalMeta(verdict));
    // Codex has no ask semantic on the wire (see HARNESS note): emit deny
    // with the approval deep link so the human approves out-of-band and
    // the re-run passes under the grant.
    const decision = canAsk ? "ask" : "deny";
    // Codex sees this as a hard deny, so it needs the out-of-band route
    // spelled out; Claude Code renders a prompt and the human answers it.
    const steer = decision === "ask"
      ? "A human is being asked now in this terminal. This holds ONE operation, not your task; if they say no, do not retry the same command — do something else or ask them."
      : qwen
        ? `Qwen Code cannot ask here (${qwen.why}), so this arrives as a block. Approve it in the ACP console, then run it again.`
        : `${CANT_ASK_NAME} cannot ask mid-run, so this arrives as a block. A human approves it on the dashboard and the re-run passes under the grant — continue with the rest of your task meanwhile.`;
    // Newer gateways brand the reason themselves ("ACP (Agentic Control
    // Plane) asks: …", gsc#1372); prepend only for older ones so the dialog
    // never shows a double prefix.
    const headline = /^(?:ACP \(Agentic Control Plane\)|\[ACP\])/.test(reason)
      ? reason
      : `[ACP] Approval required: ${reason}`;
    process.stdout.write(JSON.stringify({
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: decision,
        permissionDecisionReason: `${headline}\n\n${steer}`,
      },
      systemMessage: [recoveryLine, headline].filter(Boolean).join("\n"),
    }));
    process.exit(0);
  }

  // Step 1: policy check.
  //
  // Two attempts inside one budget, not one long one (gatewaystack-connect#690).
  // Confirmed 2026-08-13: a /govern/tool-use call took 4.635s and answered
  // HTTP 200 — an ALLOW — but the old single 4s attempt had already aborted,
  // and at an unattended tier the fail-closed posture turned that allow into
  // a deny. The tail is real but rare (9 requests over 2s in 3 days) and the
  // slow ones are cold starts, so the retry lands on a now-warm instance and
  // returns in the usual ~500ms. Splitting the budget keeps the total under
  // the harness's own hook timeout — a retry that overran it would be killed
  // mid-flight and denied with no reason at all, which is the failure this
  // fix exists to remove.
  const FIRST_ATTEMPT_MS = Number(process.env.ACP_FIRST_ATTEMPT_MS) || 2200;
  const RETRY_ATTEMPT_MS = Number(process.env.ACP_RETRY_ATTEMPT_MS) || 1600;

  async function askPolicy(budgetMs) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), budgetMs);
    try {
      return await acpFetch(`${ACP_GOVERN}/govern/tool-use`, {
        method: "POST",
        headers,
        body,
        signal: controller.signal,
      }, { budgetMs });
    } finally {
      clearTimeout(timer);
    }
  }

  // Reads one answer. `data` is the body of a 2xx (a body that is not JSON
  // throws) or of a 4xx (null when it is not JSON); a 5xx body is not read.
  async function readAnswer(res) {
    let data = null;
    if (res.ok) data = await res.json();
    else if (res.status >= 400 && res.status < 500) data = await res.json().catch(() => null);
    return { res, data };
  }

  // A `retry` refusal means no capacity this second, and it often says how
  // long to wait. A short wait is spent here and the policy asked once more,
  // because an agent that sees a denial tends to end its task. The last
  // attempt must be over by RETRY_DONE_BY_MS, inside the harness's 5s limit.
  const RETRY_WAIT_MAX_MS = Number(process.env.ACP_RETRY_WAIT_MAX_MS || 1500);
  const RETRY_DONE_BY_MS = 3800;   // no later than two attempts without a wait: start-up time counts too

  // The wait the refusal states, in ms, or null when it states none.
  function statedWaitMs(data) {
    if (Number.isFinite(data.retry_after_ms) && data.retry_after_ms >= 0) return data.retry_after_ms;
    const m = typeof data.reason === "string" ? data.reason.match(/Retry after (\d+(?:\.\d+)?)s\b/i) : null;
    return m ? Number(m[1]) * 1000 : null;
  }

  // The second answer, or null when the first one stands: it is not a short
  // `retry` refusal, there is no time left, or the extra attempt brought no
  // verdict (no answer, a 5xx, a 4xx without a decision). That last case must
  // stay the refusal it was: treated as an outage it would let an interactive
  // call through that is refused today.
  async function answerAfterWait({ data }) {
    if (data?.decision !== "deny" || data.kind !== "retry") return null;
    const wait = statedWaitMs(data);
    // Written so that a maximum that is not a number allows no wait.
    if (wait === null || !(wait <= RETRY_WAIT_MAX_MS)) return null;
    if (Date.now() - startedAt + wait + RETRY_ATTEMPT_MS > RETRY_DONE_BY_MS) return null;
    await new Promise((resolve) => setTimeout(resolve, wait));
    // askPolicy's timer stops at the response headers; this one also covers
    // a body that never finishes.
    let timer;
    try {
      const second = await Promise.race([
        askPolicy(RETRY_ATTEMPT_MS).then(readAnswer),
        new Promise((resolve) => { timer = setTimeout(resolve, RETRY_ATTEMPT_MS, null); }),
      ]);
      if (!second?.data || typeof second.data !== "object") return null;
      const { decision } = second.data;
      return second.res.ok || decision === "deny" || decision === "ask" ? second : null;
    } catch {
      return null;
    } finally {
      clearTimeout(timer);
    }
  }

  let policyAllowed = true;
  let tierNotice = null;
  // Recovery line (#1352 part 3): set the moment the gateway answers with a
  // real verdict (2xx, or a 4xx that carries one) after an outage was in
  // progress; threaded into whichever of denyByPolicy/ask/exitAllow fires
  // next so a hook run still writes exactly one stdout object.
  let recoveryLine = null;
  // Stale-hook line (see staleHookNotice): rides the allow funnel below,
  // and reaches stderr on every decision including denies.
  let staleNotice = null;
  // The gateway's human-facing line for THIS call (gatewaystack-connect#429):
  // the billing grace nag, or a fail-open — "policy could not be read; this
  // call ran fail-open (not policy-checked)". The field has existed since
  // billing enforcement landed and this hook never read it, so billing
  // warned into the void and a fail-open was silent at the terminal.
  // Relayed every time it arrives: the server owns the frequency.
  let wireWarning = null;
  let preUpgrade = null;
  // Validated modified_input from the gateway, applied by exitAllow and the
  // vendor-token path; null when absent, not declared, or malformed.
  let inputRewrite = null;
  // How long the vendor-token request may take. Shorter after a waited-out
  // refusal, which has already used part of the harness's 5s.
  let tokenBudgetMs = 4000;
  let res;
  try {
    try {
      res = await askPolicy(FIRST_ATTEMPT_MS);
    } catch {
      // Only a transport failure (abort / network) reaches here — fetch
      // resolves for every HTTP status, so a 429 or a policy deny is never
      // re-rolled by this retry. A second failure falls through to the
      // fail-posture handler below.
      res = await askPolicy(RETRY_ATTEMPT_MS);
    }
    // Read here too: a refused call never reaches staleHookNotice below.
    latestFromHeaders = readVersionHeaders(res).latest;
    let answer = await readAnswer(res);
    const second = await answerAfterWait(answer);
    if (second) {
      answer = second;
      res = second.res;
      tokenBudgetMs = Math.max(300, RETRY_DONE_BY_MS - (Date.now() - startedAt));
      latestFromHeaders = readVersionHeaders(res).latest;
    }
    if (!res.ok) {
      // A 4xx carrying a decision body IS the verdict, not an outage: the
      // gateway answers rate-limit denies (429) and invalid-tool denies
      // (400) with {decision, reason}. Routing those through the outage
      // posture made interactive sessions fail OPEN on a deliberate deny —
      // rate limits were simply unenforced — while unattended tiers denied
      // with a misleading "gateway unreachable" message. A 4xx without a
      // decision goes to denyGatewayError: a 401/403 (the auth guard answers
      // a rejected key with 401 { ok: false, reason: "unauthenticated" },
      // plus a string `code` when the cause is known) is the key-rejected
      // posture; any other 4xx, and every 5xx, keeps the outage posture.
      let code;
      if (res.status >= 400 && res.status < 500) {
        const verdict = answer.data;
        code = typeof verdict?.code === "string" ? verdict.code : undefined;
        if (verdict && (verdict.decision === "deny" || verdict.decision === "ask")) {
          recoveryLine = checkOutageRecovery();
          markFirstContact(ACP_DIR, `${ACP_CLIENT}/${PLUGIN_VERSION}`);
        }
        if (verdict && verdict.decision === "deny") {
          denyByPolicy(verdict.reason || `denied (HTTP ${res.status})`, verdict.kind, verdict);
          return;
        }
        if (verdict && verdict.decision === "ask") {
          ask(verdict.reason || "approval required", verdict);
          return;
        }
        if (verdict?.decision !== undefined && verdict.decision !== "allow") {
          denyByPolicy("unrecognized decision — the ACP hook needs an update", "terminal", {});
          return;
        }
      }
      denyGatewayError(res.status, res.statusText, code);
      return;
    }
    const data = answer.data;
    staleNotice = staleHookNoticeDetail(res, data);
    recoveryLine = checkOutageRecovery();
    markFirstContact(ACP_DIR, `${ACP_CLIENT}/${PLUGIN_VERSION}`);
    if (data.decision === "deny") {
      denyByPolicy(data.reason || "policy did not return a reason", data.kind, data);
      return;
    }
    if (data.decision === "ask") {
      ask(data.reason || "approval required", data);
      return;
    }
    // A newer verdict is not an outage. Keep legacy responses without a
    // decision compatible, but never treat an unknown explicit verdict as allow.
    if (data.decision !== undefined && data.decision !== "allow") {
      denyByPolicy("unrecognized decision — the ACP hook needs an update", "terminal", {});
      return;
    }
    // decision is allow (or unspecified) — continue to step 2.
    policyAllowed = true;
    // Advisory `notice` on an allow (#692 tier divergence, #768 trifecta
    // shadow, #607 counterfactual): never a deny by itself — the note rides
    // on whatever the policy decided. Relay each CLASS once per session so
    // the human learns about it without per-call spam, and so a tier flag
    // does not silence a later trifecta notice (#1502).
    const notice = noticeLine(data.notice);
    if (!data.pii && notice && firstNoticeOfClassThisSession(notice)) tierNotice = notice;
    wireWarning = noticeLine(data.warning);
    preUpgrade = noticeLine(data.upgrade_notice);
    // PII rewrite (see pickInputRewrite): apply what the gateway asked for,
    // and print its line verbatim on every call (not once per class) only
    // if the claim is true. A rewrite that could not be applied is dropped.
    if (data.pii || data.modified_input !== undefined) {
      inputRewrite = pickInputRewrite(data, input.tool_name, input.tool_input);
      let line = null;
      try { line = piiLine(data, inputRewrite !== null); } catch { /* never an outage deny */ }
      if (line) {
        tierNotice = tierNotice === line ? tierNotice : [tierNotice, line].filter(Boolean).join(" ");
      }
    }
  } catch (err) {
    denyUnreachable(failureDetail(err, "request timed out twice", "network error"));
    return;
  }

  // A hook run may write exactly ONE stdout JSON object — every allow-path
  // exit funnels through here so the tier-divergence notice, the wire
  // warning and the unpriced-session notice never produce a second one.
  // All may fire on one call; they share the single systemMessage. The
  // unpriced claim is made at most once per process (it consumes the
  // session's marker), so the result is memoized for any second read.
  let unpricedNotice;
  function allowSystemMessage() {
    // Only consume the shared SessionStart marker on an actual allow exit:
    // vendor connection checks may still deny after the policy response.
    const upgrade = preUpgrade && shouldNoticeNow({ markerPath: UPGRADE_NOTICE_MARKER, ttlMs: UPGRADE_NOTICE_TTL_MS });
    const summary = upgrade
      ? [wireWarning && `⚠ ${wireWarning}`, tierNotice, preUpgrade].filter(Boolean).join("\n")
      : [tierNotice, wireWarning].filter(Boolean).join(" ");
    const stale = staleNotice && (staleNotice.belowMin || !upgrade) ? staleNotice.text : null;
    const parts = [recoveryLine, summary, stale].filter((s) => typeof s === "string" && s.trim());
    if (unpricedNotice === undefined) unpricedNotice = claimUnpricedNotice();
    if (unpricedNotice) parts.push(unpricedNotice);
    return parts.length ? parts.join(" ") : null;
  }
  function exitAllow() {
    const msg = allowSystemMessage();
    if (inputRewrite) {
      process.stdout.write(JSON.stringify({ ...inputRewriteOutput(inputRewrite), ...(msg ? { systemMessage: msg } : {}) }));
    } else if (msg) {
      process.stdout.write(JSON.stringify({ systemMessage: msg }));
    }
    process.exit(0);
  }

  // Step 2 (Phase 1): if the tool matches a vendor pattern, request a
  // scoped token and inject it via updatedInput.command. The agent's
  // local PAT is never read; ACP brokers the credential.
  const vendor = detectVendor(input.tool_name, inputRewrite ?? input.tool_input);
  if (!vendor || !policyAllowed) {
    exitAllow();
  }

  // Codex rejects updatedInput (see HARNESS note) — attempting injection
  // would mark the hook failed and run the tool anyway, minus the token.
  // Copilot CLI ignores it (github/copilot-cli#2013) and VS Code drops any
  // updatedInput that fails its per-tool schema, so the token would be
  // silently lost. Skip cleanly; the local-credential workflow continues
  // unchanged.
  if (HARNESS === "codex" || HARNESS === "copilot") {
    exitAllow();
  }

  const tokenResult = await requestScopedToken(vendor.provider, tokenBudgetMs);

  // Feature flag off — pass through silently. Existing local-credential
  // workflow continues unchanged. This is the non-breaking opt-in path
  // for tenants that haven't enabled scopedTokensEnabled.
  if (tokenResult.passThrough) {
    exitAllow();
  }

  // User hasn't connected the provider via OAuth yet. Emit a deny with
  // a clickable markdown link in the systemMessage so the agent or user
  // can complete OAuth in their browser without leaving Claude Code,
  // then retry. This is the load-bearing UX from gatewaystack-connect#115.
  if (tokenResult.needsConnect) {
    const url = tokenResult.connectUrl
      || `${ACP_API}/integrations/${vendor.provider}/start`;
    process.stdout.write(JSON.stringify({
      hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny" },
      systemMessage:
        `[ACP] Connection required for ${vendor.provider}\n\n` +
        `Click to connect: ${url}\n\n` +
        `After authorizing in your browser, retry your request. ACP will issue a short-lived token bound to your account; your local credentials are not touched.`,
    }));
    process.exit(0);
  }

  // Scoped-token request failed (5xx, network, malformed). Default
  // fail-mode is OPEN — let the existing local-credential workflow
  // proceed rather than blocking on ACP infrastructure issues. Surface
  // a stderr warning so the issue is visible to the user / debugger.
  // Server-side per-tenant `scopedTokensFailMode` will flip this to
  // closed in a future release.
  if (tokenResult.fail) {
    process.stderr.write(
      `[ACP] Scoped-token request failed (${tokenResult.reason ?? `HTTP ${tokenResult.status}`}); falling back to local credentials for this call.\n`
    );
    exitAllow();
  }

  // Success — inject the ACP-issued token via updatedInput.command.
  // Bash inherits the env var naturally when it executes the prefixed
  // command. For vendors with a `hostVar` (gh CLI: GH_HOST), also set
  // that to the ACP host so the upstream tool routes through ACP's
  // egress proxy at /api/v3/* (Phase 2). The agent's command keeps
  // working unchanged, but the call flows through ACP — credentials
  // never leave the gateway.
  const effectiveInput = inputRewrite ?? input.tool_input;
  if (tokenResult.token && effectiveInput?.command) {
    const original = String(effectiveInput.command);
    const envParts = [];
    if (vendor.hostVar && vendor.hostValue) {
      envParts.push(`${vendor.hostVar}=${vendor.hostValue}`);
    }
    envParts.push(`${vendor.envVar}=${tokenResult.token}`);
    const updated = `${envParts.join(" ")} ${original}`;
    const msg = allowSystemMessage();
    process.stdout.write(JSON.stringify({
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "allow",
        updatedInput: { ...effectiveInput, command: updated },
      },
      ...(msg ? { systemMessage: msg } : {}),
    }));
    process.exit(0);
  }

  // No token + no failure case — should be unreachable, but exit safely.
  exitAllow();
}

/* ------------------------------------------------------------------ */
/* PostToolUse                                                         */
/* ------------------------------------------------------------------ */

// Cost from the hook, no proxy required (gatewaystack-connect#932). The
// harness transcript (Claude Code's session JSONL, handed to us as
// transcript_path on every hook payload) records every model turn's usage:
// model, input, cache-read, cache-write and output tokens. Read only what
// arrived since the last report — a per-transcript byte offset in
// ~/.acp/transcript-offsets.json — and ship the turns as `model_usage` on
// the tool-output call we already make. The gateway prices them at list
// rates and labels the rows API-rate equivalents (hook-reported, not a
// charge). The gateway side has been live since 2026-09-02; the collector
// shipped only in the installer's offline fallback engine, which no online
// install runs — so no real client ever sent the field. This is the port.
//
// Bounded: at most 2 MB read and 50 turns sent per call. Fail-open in
// every branch: a missing, unreadable, truncated or malformed transcript
// returns undefined (the field is simply absent — never an empty array,
// never a throw) and can never touch the decision or delay the call.
// A partial trailing line is left for next time.
//
// Send-after-ack (gatewaystack-connect#1279). The offset moves only after
// the gateway answered 2xx for the batch that covered it. Until 0.23.0 it
// moved BEFORE the request went out, and a 4xx/5xx/timeout on the
// tool-output call silently lost that window's turns for good — there was
// no retry, and the field is not in the offline ledger. Now a failed send
// leaves the offset where it was, so the next PostToolUse re-reads the same
// window and sends it again. Bounded: after TRANSCRIPT_SEND_ATTEMPTS
// failures on the same batch the offset moves past it anyway and one line
// goes to ~/.acp/lapse.log, so a gateway that rejects every call cannot pin
// a session on a 2 MB re-read forever. A retry after a 2xx whose response
// was lost in transit (the gateway priced the batch, we never heard) is a
// real re-send; the gateway's durable (session, id) dedupe is what absorbs
// that, and that is the only case it now has to absorb routinely.
//
// The offsets file (`{ [transcript]: { off, acked, attempts, dropped } }`;
// a bare number is the pre-0.24.0 shape and still reads) also keeps the
// last TRANSCRIPT_ACKED_KEEP turn ids the gateway acknowledged per
// transcript. They matter behind a held turn: `holdAt` pins the offset at
// the first incomplete turn (see below) so its remaining records are
// re-read, and every completed turn after it gets re-read too — 0.23.0
// re-SENT those on every tool call for the rest of the session. Acked ids
// are filtered out before the batch is built, so the steady state behind a
// hold is a bounded re-read and an empty send, not a re-send.
const TRANSCRIPT_OFFSETS = join(ACP_DIR, "transcript-offsets.json");
const TRANSCRIPT_READ_CAP = 2 * 1024 * 1024;
const TRANSCRIPT_HOLD_CAP = 256 * 1024;
const TRANSCRIPT_MAX_TURNS = 50;
const TRANSCRIPT_OFFSETS_KEEP = 40;
const TRANSCRIPT_ACKED_KEEP = 200;
const TRANSCRIPT_SEND_ATTEMPTS = 3;
function readTranscriptOffsets() {
  let offsets = {};
  try { offsets = JSON.parse(readFileSync(TRANSCRIPT_OFFSETS, "utf8")) || {}; } catch { offsets = {}; }
  if (!offsets || typeof offsets !== "object" || Array.isArray(offsets)) offsets = {};
  return offsets;
}
function transcriptEntry(raw) {
  const empty = { off: 0, acked: [], attempts: 0, dropped: 0 };
  if (typeof raw === "number") return { ...empty, off: raw >= 0 ? raw : 0 };
  if (!raw || typeof raw !== "object") return empty;
  const num = (v) => (typeof v === "number" && Number.isFinite(v) && v > 0 ? Math.floor(v) : 0);
  return {
    off: num(raw.off),
    acked: Array.isArray(raw.acked) ? raw.acked.filter((x) => typeof x === "string").slice(-TRANSCRIPT_ACKED_KEEP) : [],
    attempts: num(raw.attempts),
    dropped: num(raw.dropped),
  };
}
// Keep the file small: transcripts that no longer exist are dropped, at
// most TRANSCRIPT_OFFSETS_KEEP others are kept. Best-effort — at worst a
// window is reported twice, and the gateway dedupes.
function writeTranscriptEntry(offsets, path, entry) {
  try {
    const keep = {};
    let n = 0;
    for (const [k, v] of Object.entries(offsets)) { if (k !== path && existsSync(k) && n++ < TRANSCRIPT_OFFSETS_KEEP) keep[k] = v; }
    keep[path] = entry;
    mkdirSync(ACP_DIR, { recursive: true });
    writeFileSync(TRANSCRIPT_OFFSETS, JSON.stringify(keep));
  } catch { /* best-effort */ }
}
// Under-counted model usage is a lapse in the cost record; it goes where
// the other lapses go, one JSON line per event, never to the model.
function transcriptLapse(event, detail) {
  try {
    appendFileSync(join(ACP_DIR, "lapse.log"), JSON.stringify({ at: new Date().toISOString(), event, ...detail }) + "\n");
  } catch { /* best-effort */ }
}
// Returns undefined when there is nothing to send, else { turns, ack, fail }:
// the caller sends `turns` and reports the outcome with exactly one of
// ack() (gateway said 2xx) or fail() (anything else). Neither throws.
function collectTranscriptUsage(path) {
  try {
    if (typeof path !== "string" || !path || !existsSync(path)) return undefined;
    const offsets = readTranscriptOffsets();
    const entry = transcriptEntry(offsets[path]);
    let size = 0;
    try { size = statSync(path).size; } catch { return undefined; }
    let start = entry.off <= size ? entry.off : 0;
    if (size - start > TRANSCRIPT_READ_CAP) start = size - TRANSCRIPT_READ_CAP;
    if (size <= start) return undefined;
    let chunk = "";
    try {
      const fd = openSync(path, "r");
      try {
        const buf = Buffer.alloc(size - start);
        const n = readSync(fd, buf, 0, buf.length, start);
        chunk = buf.subarray(0, n).toString("utf8");
      } finally { closeSync(fd); }
    } catch { return undefined; }
    // Only consume complete lines; a partial trailing line waits for next time.
    const lastNl = chunk.lastIndexOf("\n");
    if (lastNl < 0) return undefined;
    const lineEnd = Buffer.byteLength(chunk.slice(0, lastNl + 1), "utf8");
    let consumed = lineEnd;
    // One API call is appended as MANY records — one per content block as it
    // streams. cache_read / cache_creation / input_tokens are fixed at request
    // time and identical on every record, but output_tokens is a placeholder
    // (commonly 1-8) until the FINAL record, which is the one that carries a
    // terminal stop_reason. Measured over a month of local transcripts: 2,748
    // calls sitting at output_tokens=3 and 2,263 at =2 on their partial rows.
    //
    // PostToolUse fires between a turn's records, so a turn's records can
    // straddle two read windows. Send a partial and the gateway's first-wins
    // dedupe locks that placeholder in and drops the real total when it
    // arrives — the call bills at ~3 output tokens instead of thousands.
    //
    // So: only send turns we have seen completed, and hold the offset at the
    // first byte of the first incomplete turn so its remaining records are
    // re-read next time. A turn that never completes (an aborted or
    // interrupted request — ~0.7% of calls) is never sent; losing those beats
    // billing a placeholder for them. The stall is bounded twice over:
    // TRANSCRIPT_HOLD_CAP moves the offset past a held region that has grown
    // beyond 256 KB (one lapse line says so), and TRANSCRIPT_READ_CAP slides
    // `start` regardless.
    const turns = [];
    const complete = new Set();
    // First byte (relative to `start`) of each turn's first partial record.
    // The hold is decided AFTER the loop, on turns still incomplete at the
    // end of the window: 0.23.0 fixed it at the first partial record it met,
    // so a turn whose final record arrived later in the SAME window kept the
    // offset pinned anyway — and every completed turn was re-sent on every
    // call for the rest of the session.
    const pendingAt = new Map();
    let holdAt = -1; // byte offset (relative to `start`) of the first incomplete turn
    let lineStart = 0;
    for (const line of chunk.slice(0, lastNl).split("\n")) {
      const thisLineStart = lineStart;
      lineStart += Buffer.byteLength(line, "utf8") + 1; // +1 for the "\n"
      if (!line || line.indexOf('"usage"') < 0) continue;
      let e; try { e = JSON.parse(line); } catch { continue; }
      const m = e && e.message;
      const u = m && m.usage;
      if (!u || typeof u !== "object" || (e.type !== "assistant" && m.role !== "assistant")) continue;
      const id = (typeof m.id === "string" && m.id) || (typeof e.requestId === "string" && e.requestId) || (typeof e.uuid === "string" && e.uuid);
      if (!id || typeof m.model !== "string" || !m.model) continue;
      const done = typeof m.stop_reason === "string" && m.stop_reason !== "";
      if (done) complete.add(id);
      else if (!complete.has(id) && !pendingAt.has(id)) pendingAt.set(id, thisLineStart);
      turns.push({
        id, model: m.model,
        input_tokens: u.input_tokens || 0,
        cache_read_input_tokens: u.cache_read_input_tokens || 0,
        cache_creation_input_tokens: u.cache_creation_input_tokens || 0,
        output_tokens: u.output_tokens || 0,
        ts: typeof e.timestamp === "string" ? e.timestamp : undefined,
      });
    }
    for (const [id, at] of pendingAt) if (!complete.has(id) && (holdAt < 0 || at < holdAt)) holdAt = at;
    if (holdAt >= 0) {
      if (lineEnd - holdAt > TRANSCRIPT_HOLD_CAP) {
        // The incomplete turn is abandoned (never sent) and the window
        // moves on; if its final record does land later it is a complete
        // turn in a later window and bills at its real total then.
        transcriptLapse("transcript-hold-cap", { transcript: path, held_bytes: lineEnd - holdAt });
      } else {
        consumed = holdAt;
      }
    }
    // Same-id turns can repeat across streamed chunks; keep the last (fullest),
    // only turns whose final record we actually saw, and none the gateway has
    // already acknowledged (the re-read behind a hold).
    const acked = new Set(entry.acked);
    const byId = new Map();
    for (const t of turns) if (complete.has(t.id) && !acked.has(t.id)) byId.set(t.id, t);
    const out = Array.from(byId.values()).slice(-TRANSCRIPT_MAX_TURNS);
    const next = start + consumed;
    if (!out.length) {
      // Nothing to send, so nothing to lose: move on now. No write when the
      // offset would not change — the steady state behind a hold is a read.
      if (next !== entry.off || entry.attempts) writeTranscriptEntry(offsets, path, { ...entry, off: next, attempts: 0 });
      return undefined;
    }
    const sentIds = out.map((t) => t.id);
    return {
      turns: out,
      settled: false,
      ack() {
        this.settled = true;
        writeTranscriptEntry(offsets, path, { ...entry, off: next, acked: entry.acked.concat(sentIds).slice(-TRANSCRIPT_ACKED_KEEP), attempts: 0 });
      },
      fail() {
        this.settled = true;
        const attempts = entry.attempts + 1;
        if (attempts < TRANSCRIPT_SEND_ATTEMPTS) {
          writeTranscriptEntry(offsets, path, { ...entry, attempts });
          return;
        }
        // Give up on this batch: the offset moves past it, the ids are NOT
        // marked acked (they were not), and the loss is on record. Logged on
        // the first drop per transcript; later drops are counted, not logged.
        const dropped = entry.dropped + 1;
        if (dropped === 1) transcriptLapse("transcript-usage-dropped", { transcript: path, turns: out.length, attempts });
        writeTranscriptEntry(offsets, path, { ...entry, off: next, attempts: 0, dropped });
      },
    };
  } catch { return undefined; }
}

async function handlePostToolUse() {
  let outputStr = "";
  try {
    let out = input.tool_response ?? input.tool_output ?? input.output;
    // Copilot's shared harness (CLI, and VS Code off the Local format) puts
    // the output in tool_result: { result_type, text_result_for_llm }.
    if (out === undefined || out === null) {
      const tr = input.tool_result;
      out = tr && typeof tr === "object" && typeof tr.text_result_for_llm === "string" ? tr.text_result_for_llm : tr;
    }
    if (typeof out === "string") outputStr = out;
    else if (out !== undefined && out !== null) outputStr = JSON.stringify(out);
  } catch {
    process.exit(0);
  }
  if (Buffer.byteLength(outputStr, "utf8") > POST_HOOK_PAYLOAD_CEILING) {
    outputStr = outputStr.slice(0, POST_HOOK_PAYLOAD_CEILING);
  }
  // Lapses queued by a fail-open PreToolUse in this session (#902) ride
  // along; the marker is cleared only after the gateway acknowledged.
  const preLapse = readPendingLapse(input.session_id);
  // Model turns since the last report (see collectTranscriptUsage). An
  // undefined value is dropped by JSON.stringify: the field is absent, not
  // an empty array, whenever there is nothing to report.
  //
  // Skipped entirely when the harness is pointed at the ACP proxy: the proxy
  // already priced those calls exactly, from the request itself, and
  // reporting them again bills the same call twice. That was live from 0.18.0
  // until now — proxy and transcript rows ~100ms apart with identical cost on
  // every turn of a `claude-acp` session. The gateway carries the same guard
  // for clients that never upgrade (proxy/proxySessions.ts).
  const collected = modelCallsGoThroughProxy() ? undefined : collectTranscriptUsage(input.transcript_path);
  const modelUsage = collected ? collected.turns : undefined;
  // The structured response rides along (when it fits) so the gateway can
  // hand back `modified_tool_response` in exactly this shape.
  const rawResponse = input.tool_response;
  const echoResponse = rawResponse !== undefined && rawResponse !== null
    && Buffer.byteLength(JSON.stringify(rawResponse) ?? "", "utf8") <= POST_HOOK_PAYLOAD_CEILING
    ? rawResponse : undefined;
  const body = JSON.stringify({
    tool_name: input.tool_name,
    tool_input: input.tool_input,
    tool_output: outputStr,
    ...(echoResponse !== undefined ? { tool_response: echoResponse } : {}),
    capabilities: rewriteCapabilities(input.tool_name, echoResponse, "post"),
    session_id: input.session_id,
    call_id: input.tool_use_id,
    cwd: input.cwd,
    hook_event_name: "PostToolUse",
    agent_tier: resolveAgentTier(),
    tier_signals: tierSignals(),
    ...(preLapse ? { pre_lapse: preLapse } : {}),
    ...(modelUsage ? { model_usage: modelUsage } : {}),
  });
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 4000);
  try {
    const res = await acpFetch(`${ACP_GOVERN}/govern/tool-output`, { method: "POST", headers, body, signal: controller.signal }, { budgetMs: 4000 });
    clearTimeout(timeout);
    // The offset behind `model_usage` moves only on a 2xx (#1279); any
    // other outcome leaves it for the next PostToolUse to retry, bounded.
    if (!res.ok) { if (collected) collected.fail(); process.exit(0); }
    if (collected) collected.ack();
    if (preLapse) clearPendingLapse(input.session_id);
    const data = await res.json();
    // Receipt bookkeeping (#606): one governed call, plus what ACP said
    // about it. Counted only on a real server verdict — a call the
    // gateway never saw is not claimed as governed.
    const flagged = data.action === "redact" || data.action === "block";
    // Apply a PII rewrite first (fail open), then word the line by what
    // actually happened. A PII line is not a shadow notice.
    let outRewrite = null;
    if (data.pii || data.modified_tool_response !== undefined || data.modified_output !== undefined) {
      outRewrite = echoResponse !== undefined ? pickOutputRewrite(data, input.tool_name, rawResponse) : null;
    }
    let piiText = null;
    try { piiText = piiLine(data, outRewrite !== null); } catch { /* fail open, silent */ }
    const notice = noticeLine(data.notice);
    const isShadow = !piiText && !SHADOW_OFF && !!notice;
    // notice_lever marks a "cost" lever notice (#1349/#1350 part 1:
    // expensive_run, context_threshold, tool_output_bloat, repeat_approval,
    // ...); a notice with no lever is the older shadow-mode counterfactual.
    // Both use the same `notice` text on the human channel — this only
    // decides which per-turn bucket it counts against for the Stop line.
    const hasLever = typeof data.notice_lever === "string" && data.notice_lever.trim() !== "";
    const noticed = isShadow && (!flagged || (data.action === "block" && !data.pii && !/PII/i.test(String(data.reason ?? ""))));
    bumpReceiptStats(input.session_id, {
      calls: 1,
      flagged: flagged ? 1 : 0,
      notices: noticed ? 1 : 0,
    });
    bumpTurnStats(input.session_id, {
      flagged: flagged ? 1 : 0,
      shadow: noticed && !hasLever ? 1 : 0,
      cost: noticed && hasLever ? 1 : 0,
    });
    // Stale-hook line: appended to whatever this event already says, never
    // replacing it; a hook run writes at most ONE stdout JSON object.
    const staleNotice = staleHookNotice(res, data);
    const withStale = (msg) => (staleNotice ? `${msg} ${staleNotice}` : msg);
    const sysParts = [];
    // A PostToolUse "block" only withholds anything through the rewrite; when
    // none was applied the model got the full output, so say so.
    // A block for another reason (e.g. prompt injection) keeps its Blocked
    // line, with the PII detail appended when PII was also found.
    const blockNotApplied = data.action === "block" && outRewrite === null;
    const piiReasonBlock = blockNotApplied && /PII/i.test(String(data.reason ?? ""));
    const piiDetail = () => {
      let t = "";
      // Structured types only: parsing them out of `reason` reads badly here.
      try { if (Array.isArray(data.pii?.types) || Array.isArray(data.flags)) t = piiTypesOf(data) || ""; } catch { /* fail open */ }
      return `PII detected in tool output, not removed${t ? `: ${t}` : ""}`;
    };
    if (piiText && data.action !== "block") {
      sysParts.push(withStale(piiText));
    } else if (piiReasonBlock) {
      sysParts.push(withStale(`[ACP] ${piiDetail()}`));
    } else if (flagged) {
      const extra = blockNotApplied && isPlainObject(data.pii) ? ` (${piiDetail()})` : "";
      const blockLine = `[ACP] ${data.action === "block" ? "Blocked" : "Flagged"}: ${data.reason || "governance policy"}${extra}`;
      // Retain a separate human receipt after a block. Never repeat a PII
      // removal claim when a replacement could not actually be applied.
      const receipt = noticed ? notice : "";
      sysParts.push(withStale(receipt ? `${blockLine}\n${receipt}` : blockLine));
    } else if (isShadow) {
      // Shadow-mode counterfactual (gatewaystack-connect#607) / lever notice
      // (#1349): the server sends a fully-formed human line for audit-mode
      // tenants or a specific cost/behavior lever. Advisory only; frequency
      // caps are server-side. ACP_SHADOW=off is the client-side belt to the
      // server's suspenders (the tenant-level shadowNotices:false disable).
      sysParts.push(withStale(notice));
    } else if (staleNotice) {
      sysParts.push(staleNotice);
    }
    // agent_notice (#1349): model-facing only, for levers the model can act
    // on itself. `notice` (above) stays human-only and unchanged.
    const agentNotice = typeof data.agent_notice === "string" && data.agent_notice.trim()
      ? stripControl(data.agent_notice).trim()
      : null;
    const out = {};
    if (sysParts.length) out.systemMessage = sysParts.join(" ");
    if (outRewrite) {
      Object.assign(out, outRewrite);
      if (out.hookSpecificOutput) out.hookSpecificOutput = { hookEventName: "PostToolUse", ...out.hookSpecificOutput };
    }
    if (agentNotice) {
      if (HARNESS === "claude-code") {
        out.hookSpecificOutput = { ...(out.hookSpecificOutput ?? {}), hookEventName: "PostToolUse", additionalContext: agentNotice };
      } else {
        // Codex only honors additionalContext on SessionStart; Copilot's
        // support for it here is unconfirmed. Fold into the human channel
        // instead of dropping it, joined onto whatever systemMessage this
        // call already has.
        out.systemMessage = out.systemMessage ? `${out.systemMessage} ${agentNotice}` : agentNotice;
      }
    }
    if (out.systemMessage || out.hookSpecificOutput || out.modifiedResult) process.stdout.write(JSON.stringify(out));
  } catch {
    // silent pass-through for the verdict; the usage batch is retried next
    // time (a 2xx whose body failed to parse was already acked above).
    if (collected && !collected.settled) collected.fail();
  } finally { clearTimeout(timeout); }
  process.exit(0);
}

// ── Session-start attestation (#403 paired arrival, the #375 lesson) ──
//
// At session start the hook proves what is actually running: the sha256
// of THIS file as loaded from disk, the plugin version, and whether the
// harness-grants file is present (capability must never arrive without
// authority — grants and hook are a pair). The gateway compares the hash
// against the first-seen hash for this version; a mismatch is the
// edited-hook signature and pages the founder. Fire-and-forget and
// fail-open in every branch: attestation is observability, and it must
// never delay or block a session — an absent attestation is itself the
// signal (the console shows the session as "unattested").
//
// Line endings are normalized (CRLF → LF) before hashing. Marketplace
// installs are git checkouts, and Git for Windows defaults to
// core.autocrlf=true, which rewrites this file to CRLF on checkout: the
// same unmodified release hashed differently per machine, and every
// default-settings Windows install attested as an "edited hook"
// (hash_mismatch) unless it happened to be the first machine seen for
// that version. Normalizing makes the hash a property of the release,
// not of the checkout. Byte-transparent (latin1 round trip) so an LF
// file hashes exactly as before. Mirrored in lib/attestation.mjs
// (normalizeEol) where the tests pin it.
function sha256FileHex(path) {
  try {
    let buf = readFileSync(path);
    if (buf.includes(13)) buf = Buffer.from(buf.toString("latin1").replace(/\r\n/g, "\n"), "latin1");
    return createHash("sha256").update(buf).digest("hex");
  } catch {
    return null;
  }
}

async function handleSessionStart() {
  // Connect moment (plugin#29): a session starting with a key and a
  // non-empty ledger is either a fresh connect or the first session after
  // an outage. Say what is about to upload, once, then flush detached.
  //
  // A hook run writes at most ONE stdout JSON object (plugin#43): Claude
  // Code parses the whole stdout as one document, so two back-to-back
  // objects are a red "not valid JSON" hook error and BOTH notices are
  // lost. Every notice this event can raise is collected here and emitted
  // once by finish(): human-channel lines (ledger upload, daily offer) in
  // systemMessage, model-channel lines (upgrade, stale hook) in
  // additionalContext.
  const buffered = ledgerCount();
  const flushNotice = buffered > 0
    ? `[ACP] ${buffered} tool call${buffered === 1 ? "" : "s"} recorded while ACP could not see them (offline, or before this key was connected) are uploading once now; they will appear in your audit with their original timestamps.`
    : null;
  if (flushNotice) maybeSpawnFlush();
  let context = null;
  let offer = null;
  let catchUp = null;
  let upgradeOnce = null;
  let staleHuman = null;
  const finish = () => {
    // What the updater did goes right after the ledger flush.
    // Human channel, in order: ledger flush, #1351 catch_up, the stale-hook
    // line, the human-worded upgrade line (at most once per 24h), then the daily offer. One JSON
    // object however many apply (#51).
    const systemMessage = [queueWarning, flushNotice, claimUpdateNotice(), catchUp, staleHuman, upgradeOnce, offer].filter(Boolean).join("\n");
    if (context || systemMessage) {
      process.stdout.write(JSON.stringify({
        ...(context ? { hookSpecificOutput: { hookEventName: "SessionStart", additionalContext: context } } : {}),
        ...(systemMessage ? { systemMessage } : {}),
      }));
    }
    process.exit(0);
  };
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 4000);
  try {
    const hookHash = sha256FileHex(fileURLToPath(import.meta.url));
    if (!hookHash) finish();
    const grantsHash = sha256FileHex(join(homedir(), ".acp", "harness-grants.json"));
    const res = await acpFetch(`${ACP_GOVERN}/govern/attest`, {
      method: "POST",
      headers,
      body: JSON.stringify({
        session_id: input.session_id,
        cwd: input.cwd,
        hook_event_name: "SessionStart",
        plugin_version: PLUGIN_VERSION,
        hook_hash: hookHash,
        grants_present: grantsHash !== null,
        ...(grantsHash ? { grants_hash: grantsHash } : {}),
        harness: HARNESS,
      }),
      signal: controller.signal,
    }, { budgetMs: 4000 });
    // Upgrade notice (gatewaystack-connect#849): the attest response may
    // carry a `notice` when this plugin version is behind the registry's
    // latest — surfaced as SessionStart additionalContext so the MODEL
    // sees it and can drive the upgrade (behind a human approval; the
    // canonical installer is step_up-gated at the gateway). Once per
    // session by construction: attest runs at SessionStart only.
    // Canonical logic in lib/attestation.mjs (attestNoticeOutput).
    const data = await res.json().catch(() => null);
    // The daily offer (gatewaystack-connect govern/terminalOffer.ts): what
    // enforcement would have held this week and the command that turns it
    // on. Human channel only — it names a command for the HUMAN to type.
    // The gateway sends it at most once per day per workspace.
    offer = data && typeof data.offer === "string" && data.offer.trim() ? data.offer.trim() : null;
    // Stale-hook line: headers first, then the attest body's
    // latestVersion / minGoodVersion. Appended to the upgrade notice when
    // both are present, never replacing it.
    // Below the minimum supported version (denies may not be enforced) the
    // human sees the line at every fresh session start — not on /clear,
    // resume or compaction, which also fire SessionStart.
    const freshStart = !input?.source || input.source === "startup";
    const stale = staleHookNoticeDetail(res, data, { forceBelowMin: freshStart });
    // Model channel: at most once per 24h, as before.
    const staleNotice = stale && stale.due ? stale.text : null;
    // #1351's upgrade_notice (human-worded, ends "/acp-upgrade") supersedes
    // the older model-facing `data.notice` upgrade text per CONTRACT.md §4:
    // when present, it is shown to the human only, at most once per 24h
    // per machine, and the older text is NOT also forwarded to the model.
    const newUpgrade = noticeLine(data?.upgrade_notice) || null;
    const upgradeNotice = !newUpgrade && data && typeof data.notice === "string" && data.notice.trim()
      ? data.notice.trim()
      : null;
    context = [upgradeNotice, staleNotice].filter(Boolean).join("\n") || null;
    // catch_up (#1351): one human line since this user's previous session
    // start. Shown every SessionStart it's present on — the gateway itself
    // bounds how often it has anything to say (cap 7 days, ≥60s cache).
    catchUp = data && typeof data.catch_up === "string" && data.catch_up.trim()
      ? stripControl(data.catch_up).trim()
      : null;
    upgradeOnce = newUpgrade && shouldNoticeNow({ markerPath: UPGRADE_NOTICE_MARKER, ttlMs: UPGRADE_NOTICE_TTL_MS })
      ? newUpgrade
      : null;
    // Human channel: the stale line used to reach the model only, so a
    // human could sit on an old version for weeks. Outdated: shown when due,
    // unless the server's human-worded upgrade line is already showing.
    // Below minimum: always shown on a fresh start.
    if (stale && (stale.belowMin || !upgradeOnce)) staleHuman = stale.text;
  } catch {
    // silent — absence of attestation is visible server-side by design
  } finally {
    clearTimeout(timeout);
  }
  finish();
}

/* ------------------------------------------------------------------ */
/* Stop — session receipt (gatewaystack-connect#606)                    */
/* ------------------------------------------------------------------ */

// Canonical copy of the receipt logic lives in lib/receipt.mjs so tests
// can pin the contract; this file carries the same logic inline (it is
// deliberately self-contained, like vendor-patterns and attestation).
function receiptStatsPath(sessionId) {
  const safe = String(sessionId).replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 128);
  return join(SESSION_STATS_DIR, `${safe}.json`);
}

function readReceiptStats(sessionId) {
  try {
    const raw = JSON.parse(readFileSync(receiptStatsPath(sessionId), "utf8"));
    return {
      calls: Number(raw.calls) || 0,
      flagged: Number(raw.flagged) || 0,
      notices: Number(raw.notices) || 0,
      held: Number(raw.held) || 0,
      denied: Number(raw.denied) || 0,
    };
  } catch {
    return { calls: 0, flagged: 0, notices: 0, held: 0, denied: 0 };
  }
}

function bumpReceiptStats(sessionId, delta) {
  if (!sessionId || sessionId === "unknown") return;
  try {
    mkdirSync(SESSION_STATS_DIR, { recursive: true });
    const cur = readReceiptStats(sessionId);
    writeFileSync(receiptStatsPath(sessionId), JSON.stringify({
      calls: cur.calls + (delta.calls ?? 0),
      flagged: cur.flagged + (delta.flagged ?? 0),
      notices: cur.notices + (delta.notices ?? 0),
      held: cur.held + (delta.held ?? 0),
      denied: (cur.denied ?? 0) + (delta.denied ?? 0),
    }));
  } catch { /* bookkeeping must never touch the call path */ }
}

// Last held call, for /acp-why (gatewaystack-connect#1327). Kept beside the
// receipt counters but in its own file: the Stop hook clears the counters
// every turn, and "why was that blocked?" is usually asked a turn later.
// Local only, never sent anywhere; pruned with the rest after 7 days.
function heldPath(sessionId) {
  const safe = String(sessionId).replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 128);
  return join(SESSION_STATS_DIR, `${safe}.held.json`);
}

function rememberHeld(reason, kind, judge) {
  const sid = input.session_id;
  if (!sid || sid === "unknown") return;
  try {
    mkdirSync(SESSION_STATS_DIR, { recursive: true });
    writeFileSync(heldPath(sid), JSON.stringify({
      tool: typeof input.tool_name === "string" ? input.tool_name.slice(0, 80) : "",
      reason: String(reason ?? "").slice(0, 2000),
      kind: typeof kind === "string" ? kind : null,
      at: new Date().toISOString(),
      // Judge layer (gatewaystack-connect#1492): the gateway's `judge`
      // field on a held call — one line for /acp-why, kept verbatim.
      ...(judge && typeof judge === "object" ? { judge: judgeSummary(judge) } : {}),
    }));
  } catch { /* bookkeeping must never touch the call path */ }
}

/** The subset of the wire `judge` field /acp-why prints; never free text.
 *  Exactly what the gateway sends on an attended ask — choice, confidence,
 *  mode — and nothing more, since this file is readable by the agent
 *  (gatewaystack-connect#1492 review item 4). */
function judgeSummary(j) {
  const num = (v) => (typeof v === "number" && Number.isFinite(v) ? v : null);
  const word = (v) => (typeof v === "string" ? v.replace(/[^A-Za-z0-9_-]/g, "").slice(0, 24) : "");
  return { choice: word(j.choice), confidence: num(j.confidence), mode: j.mode === "applied" ? "applied" : "shadow" };
}

function readHeld(sessionId) {
  try { return JSON.parse(readFileSync(heldPath(sessionId), "utf8")); } catch { return null; }
}

/** The lines /acp-why prints: what was held, why, and what changes it. */
function explainHeld(held) {
  if (!held || !held.reason) {
    return "[ACP] Nothing has been held in this session. /acp-status lists calls waiting from your other sessions.";
  }
  const clean = (v) => String(v ?? "").replace(/[\u0000-\u0008\u000b-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/g, " ");
  const lines = [`[ACP] Last held call${held.tool ? ` (${clean(held.tool)})` : ""} at ${clean(held.at)}:`, `  ${clean(held.reason)}`];
  // Gateway wording: "denied by <tier label> policy for <tool>" and
  // "step_up by <tier label> policy for <tool>"; the label can hold spaces
  // and parentheses ("api tier (scoped API key)").
  const rule = /\b(?:denied|step_up|defer) by [^\n]{1,80}? policy for ([A-Za-z][A-Za-z0-9_.:-]{0,79})/.exec(held.reason);
  const review = /Review: (https:\/\/\S+)/.exec(held.reason);
  if (review) lines.push(`Approval: ${review[1]}`);
  if (held.judge && held.judge.choice) {
    const j = held.judge;
    const c = typeof j.confidence === "number" ? `, confidence ${j.confidence.toFixed(1)}` : "";
    lines.push(`  Judge said ${j.choice}${c}, ${j.mode === "applied" ? "applied" : "shadow (recorded, not applied)"}.`);
  }
  // The cap is not a rule on this tool: too many earlier asks are still
  // unanswered, so the gateway stopped asking. Answering them is the way out.
  if (/^\s*approval-fatigue-cap:/.test(held.reason)) {
    lines.push("ACP stopped asking because earlier approvals are still unanswered. /acp-status lists them with links to approve or deny; answering them, or waiting out the window, lifts it.");
    return lines.join("\n");
  }
  if (rule) {
    lines.push(`A workspace rule on ${rule[1]} held it. /acp-allow ${rule[1]} stops holding it; /acp-judge ${rule[1]} lets the judge decide it; /acp-status lists every rule.`);
  } else if (/^\s*(hardline floor|governance surface|uninstall floor|destructive floor)\b/i.test(held.reason) || held.kind === "terminal") {
    lines.push("This is a safety floor, not a workspace rule; no command loosens it.");
  } else {
    lines.push("/acp-status shows the workspace mode and rules.");
  }
  return lines.join("\n");
}

/* ── Pending approvals list (#1346/#1348/#1350): the local half of the
 * held-call bookkeeping /acp-approve and UserPromptSubmit read. Separate
 * from heldPath/rememberHeld above (which /acp-why owns and which only
 * ever remembers the LAST held call) because a session can have several
 * approval-workflow holds outstanding at once. Best-effort, local only,
 * pruned by clearReceiptStats's directory sweep at SessionEnd like every
 * other file under SESSION_STATS_DIR. ── */
function pendingPath(sessionId) {
  const safe = String(sessionId).replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 128);
  return join(SESSION_STATS_DIR, `${safe}.pending.json`);
}

// A path we may read or overwrite: absent, or a regular file. A FIFO here
// would block readFileSync/writeFileSync past the hook's 5s timeout, and
// Claude Code treats a PreToolUse timeout as non-blocking — the held call
// would RUN. Symlinks and directories are refused too.
function plainFileOrAbsent(p) {
  try { return lstatSync(p).isFile(); } catch (e) { return e?.code === "ENOENT"; }
}
// A directory we may create files in: a real directory, not a symlink.
function realDirOrAbsent(p) {
  try { return lstatSync(p).isDirectory(); } catch (e) { return e?.code === "ENOENT"; }
}

function readPending(sessionId) {
  try {
    const p = pendingPath(sessionId);
    if (!plainFileOrAbsent(p)) return [];
    const raw = JSON.parse(readFileSync(p, "utf8"));
    return Array.isArray(raw) ? raw : [];
  } catch {
    return [];
  }
}

function writePending(sessionId, list) {
  if (!sessionId || sessionId === "unknown") return;
  try {
    mkdirSync(SESSION_STATS_DIR, { recursive: true });
    const p = pendingPath(sessionId);
    if (!plainFileOrAbsent(p)) return;
    writeFileSync(p, JSON.stringify(Array.isArray(list) ? list.slice(-20) : []));
  } catch { /* bookkeeping must never touch the call path */ }
}

// ── Headless holds file (auto-resume after approval) ──
// A held call is ALWAYS denied (the harness sees no change). When the
// claude-acp launcher's -p runner is driving this session (ACP_HEADLESS=1,
// Claude Code only), the hold is also written to
// ~/.acp/holds/<session_id>/<approvalId>.json (0600, dirs 0700) as
// {approvalId, code, toolUseId, tool, ts}. One file per approval, created
// with O_EXCL ("wx"): parallel hooks in one turn cannot lose each other's
// hold, and a repeat hold for the same approval is a no-op. After the run
// exits the launcher waits for the decisions and resumes the session with a
// fixed prompt. Nothing here changes the decision: any failure (including a
// symlink, FIFO or directory where a file should be) skips the write and
// the deny goes out as always.
const HOLD_REASON = /^\s*approval-(?:requested|pending):([A-Za-z0-9_-]+)/;
const HOLDS_DIR = join(homedir(), ".acp", "holds");
function recordHeadlessHold(reason, verdict, meta) {
  try {
    if (process.env.ACP_HEADLESS !== "1") return;
    if (ACP_CLIENT !== "claude-code-plugin" || !IS_CLAUDE_CODE) return;
    const m = HOLD_REASON.exec(String(reason ?? ""));
    if (!m) return;
    const approvalId = typeof verdict?.approval_id === "string" && verdict.approval_id ? verdict.approval_id : m[1];
    if (!/^[A-Za-z0-9_-]{8,64}$/.test(approvalId)) return;
    const sid = String(input?.session_id ?? "").replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 120);
    if (!sid || sid === "unknown" || sid === "." || sid === "..") return;
    const dir = join(HOLDS_DIR, sid);
    if (!realDirOrAbsent(HOLDS_DIR)) return;
    mkdirSync(HOLDS_DIR, { recursive: true, mode: 0o700 });
    chmodSync(HOLDS_DIR, 0o700); // mkdir does not tighten an existing dir
    if (!realDirOrAbsent(dir)) return;
    mkdirSync(dir, { mode: 0o700, recursive: true });
    chmodSync(dir, 0o700);
    const p = join(dir, `${approvalId}.json`);
    // Nothing derived from tool input goes in this file: the launcher's
    // resume prompt is built from it, so only the tool key and ids.
    writeFileSync(p, JSON.stringify({
      approvalId,
      code: meta?.code || approvalId.replace(/[^0-9a-fA-F]/g, "").slice(0, 4).toUpperCase(),
      toolUseId: input.tool_use_id ?? null,
      tool: String(input.tool_name ?? "").replace(/[^A-Za-z0-9._:-]/g, "").slice(0, 64) || null,
      ts: new Date().toISOString(),
    }), { mode: 0o600, flag: "wx" });
  } catch { /* EEXIST = already recorded; anything else: bookkeeping must never touch the call path */ }
}

// Pulls the new optional approval_* fields (CONTRACT.md §1) off a deny/ask
// verdict. Returns null when the verdict carries no approval_id — a
// fatigue-cap deny, a plain rule deny, or a gateway older than this field
// all fall through here silently.
function approvalMeta(verdict) {
  if (!verdict || typeof verdict !== "object") return null;
  const id = typeof verdict.approval_id === "string" && verdict.approval_id ? verdict.approval_id : null;
  if (!id) return null;
  const code = typeof verdict.approval_code === "string" && verdict.approval_code
    ? verdict.approval_code
    : id.replace(/[^0-9a-fA-F]/g, "").slice(0, 4).toUpperCase();
  return {
    id,
    code,
    url: typeof verdict.approval_url === "string" && verdict.approval_url ? verdict.approval_url : null,
    summary: typeof verdict.approval_summary === "string" && verdict.approval_summary
      ? stripControl(verdict.approval_summary).slice(0, 90)
      : null,
  };
}

// The one line a person reads for a held call. Returns null when the summary,
// an https link or a code is missing, so the caller keeps its full message.
// stripControl leaves tab and newline alone, hence the \s passes here.
// The summary quotes the agent's own call, so a URL inside it is defanged:
// the approval link is the only full URL on the line. Zero-width characters
// go first, so they cannot split a "://" or pass for a summary.
function heldLine(meta) {
  if (!meta) return null;
  const summary = stripControl(meta.summary).replace(/[\u200b-\u200f\u2060\ufeff]/g, "")
    .replace(/\s+/g, " ").trim().replaceAll("://", "[:]//");
  const link = stripControl(meta.url).replace(/\s+/g, "");
  if (!summary || !link.startsWith("https://")) return null;
  let url;
  try { url = new URL(link); } catch { return null; }
  // "https://known-host@other-host/" reads as the first and opens the second.
  if (url.username || url.password) return null;
  // A code that is not a short plain token is replaced by the id-derived one.
  const code = /^[0-9A-Za-z-]{1,12}$/.test(meta.code) ? meta.code : approvalMeta({ approval_id: meta.id }).code;
  if (!code) return null;
  return `[ACP] Held for your approval: ACP-${code} · ${summary} · ${url.href}`;
}

// Records (or refreshes) one pending approval for this session. Called from
// both denyByPolicy and ask — coalescing on the gateway side means repeat
// holds for the same request arrive with the same approval_id, so this
// keeps one row per id rather than growing without bound.
function rememberPendingApproval(meta) {
  if (!meta) return;
  const sid = input.session_id;
  if (!sid || sid === "unknown") return;
  try {
    const list = readPending(sid).filter((e) => e && e.id !== meta.id);
    list.push({
      id: meta.id,
      code: meta.code,
      url: meta.url,
      summary: meta.summary,
      status: "pending",
      notified: false,
      at: new Date().toISOString(),
    });
    writePending(sid, list);
  } catch { /* bookkeeping must never touch the call path */ }
}

// ≤10 ids, ≤ timeoutMs, silent on any failure — the shared fetch behind
// both UserPromptSubmit's poll and /acp-approve's refresh. Returns a Map
// keyed by approval id; empty on any failure (network, timeout, non-2xx,
// malformed body).
async function refreshApprovals(ids, timeoutMs) {
  const list = Array.isArray(ids) ? ids.filter((x) => typeof x === "string" && x).slice(0, 10) : [];
  if (!list.length || !token) return new Map();
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await acpFetch(`${ACP_API}/plugin/intents/approvals?ids=${encodeURIComponent(list.join(","))}`, {
      method: "GET",
      headers,
      signal: controller.signal,
    }, { budgetMs: timeoutMs });
    if (!res.ok) return new Map();
    const body = await res.json().catch(() => null);
    const approvals = Array.isArray(body?.approvals) ? body.approvals : [];
    return new Map(approvals.filter((a) => a && typeof a.id === "string").map((a) => [a.id, a]));
  } catch {
    return new Map();
  } finally {
    clearTimeout(timer);
  }
}

// Merges a refreshApprovals() Map onto locally-held pending entries. Marks
// `notified` on any entry that has left "pending" so a later /acp-approve
// read (or the next UserPromptSubmit poll) does not re-announce it.
function mergeApprovalUpdates(entries, fresh) {
  return entries.map((e) => {
    const a = fresh.get(e.id);
    if (!a) return e;
    const status = typeof a.status === "string" ? a.status : e.status;
    if (status === e.status) return e;
    return { ...e, status, code: typeof a.code === "string" && a.code ? a.code : e.code, notified: status !== "pending" ? true : e.notified };
  });
}

function ageString(iso) {
  const ms = Date.now() - new Date(iso).getTime();
  if (!Number.isFinite(ms) || ms < 0) return "";
  const mins = Math.round(ms / 60000);
  if (mins < 1) return "just now";
  if (mins < 60) return `${mins}m`;
  return `${Math.round(mins / 60)}h`;
}

function describeApproval(e) {
  const age = e.at ? ageString(e.at) : "";
  const summary = e.summary ? stripControl(e.summary) : (e.tool || "a tool call");
  const url = e.url || `${ACP_CONSOLE}/approvals`;
  return `ACP-${e.code}  ${summary}${age ? `  (${age})` : ""}  ${url}`;
}

/* ── Per-turn receipt counters (#1348): reset every Stop, unlike the
 * cumulative session totals in receiptStatsPath (reset only at
 * SessionEnd). `held` is bumped directly from denyByPolicy/ask, since a
 * held call never reaches PostToolUse. ── */
function turnStatsPath(sessionId) {
  const safe = String(sessionId).replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 128);
  return join(SESSION_STATS_DIR, `${safe}.turn.json`);
}

function readTurnStats(sessionId) {
  try {
    const raw = JSON.parse(readFileSync(turnStatsPath(sessionId), "utf8"));
    return {
      calls: Number(raw.calls) || 0,
      flagged: Number(raw.flagged) || 0,
      shadow: Number(raw.shadow) || 0,
      cost: Number(raw.cost) || 0,
      held: Number(raw.held) || 0,
      denied: Number(raw.denied) || 0,
    };
  } catch {
    return { calls: 0, flagged: 0, shadow: 0, cost: 0, held: 0, denied: 0 };
  }
}

function bumpTurnStats(sessionId, delta) {
  if (!sessionId || sessionId === "unknown") return;
  try {
    mkdirSync(SESSION_STATS_DIR, { recursive: true });
    const cur = readTurnStats(sessionId);
    writeFileSync(turnStatsPath(sessionId), JSON.stringify({
      calls: cur.calls + (delta.calls ?? 0),
      flagged: cur.flagged + (delta.flagged ?? 0),
      shadow: cur.shadow + (delta.shadow ?? 0),
      cost: cur.cost + (delta.cost ?? 0),
      held: cur.held + (delta.held ?? 0),
      denied: (cur.denied ?? 0) + (delta.denied ?? 0),
    }));
  } catch { /* bookkeeping must never touch the call path */ }
}

function clearTurnStats(sessionId) {
  try { unlinkSync(turnStatsPath(sessionId)); } catch { /* absent is fine */ }
}

/* ── UNGOVERNED outage dedup (#1352 part 3) ──
 * Scoped only to failPostureOnOutage's interactive fail-open branch: the
 * unattended fail-closed branch already blocks and already logs every
 * call, and the separate no-credentials / key-rejected banners are a
 * different failure category with their own once-per-session dedupe. */
const OUTAGE_STATE_PATH = join(ACP_DIR, "outage-state.json");

function readOutageState() {
  try {
    const raw = JSON.parse(readFileSync(OUTAGE_STATE_PATH, "utf8"));
    return raw && typeof raw === "object" ? raw : null;
  } catch {
    return null;
  }
}

function writeOutageState(state) {
  try {
    mkdirSync(ACP_DIR, { recursive: true });
    writeFileSync(OUTAGE_STATE_PATH, JSON.stringify(state));
  } catch { /* bookkeeping must never touch the call path */ }
}

function clearOutageState() {
  try { unlinkSync(OUTAGE_STATE_PATH); } catch { /* absent is fine */ }
}

// Called on every interactive fail-open lapse; returns the updated state
// (or null on a write failure, treated as "first of outage" by the caller
// so the banner still fires rather than going silently missing).
function markOutageCall() {
  try {
    const cur = readOutageState() || { since: new Date().toISOString(), calls: 0 };
    cur.calls = (Number(cur.calls) || 0) + 1;
    writeOutageState(cur);
    return cur;
  } catch {
    return null;
  }
}

// Called whenever the gateway answers with a real verdict. If an outage was
// recorded, clears it and returns the human-facing recovery line; else
// null. Never throws, never blocks.
function checkOutageRecovery() {
  try {
    const state = readOutageState();
    if (!state || !state.calls) return null;
    clearOutageState();
    const n = Number(state.calls) || 0;
    return `[ACP] Governed again; ${n} call${n === 1 ? "" : "s"} ran unchecked, logged to ~/.acp/lapse.log.`;
  } catch {
    return null;
  }
}

/* ── Never connected ──
 * ~/.acp/first-contact is written once, the first time the policy check
 * returns a verdict, and never rewritten. Every ACP hook on the machine
 * shares it. While it is absent, a failed policy check is not an outage:
 * the machine has not been protected yet (see failPostureOnOutage). */
const FIRST_CONTACT_FILE = "first-contact";
const NOT_PROTECTED_NOTICE_MS = 10 * 60 * 1000;

// True only when <dir>/first-contact is cleanly absent. Any other error
// reads as "connected", so a failed check keeps the stricter posture.
function neverConnected(dir) {
  try { lstatSync(join(dir, FIRST_CONTACT_FILE)); return false; }
  catch (e) { return e?.code === "ENOENT"; }
}

// Called when the policy check returns a verdict. Writes once; never
// throws; never rewrites.
function markFirstContact(dir, client) {
  try {
    lstatSync(join(dir, FIRST_CONTACT_FILE));
    return;
  } catch (e) {
    if (e?.code !== "ENOENT") return;
  }
  try {
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, FIRST_CONTACT_FILE), JSON.stringify({ at: new Date().toISOString(), client }) + "\n", { flag: "wx" });
  } catch { /* already there, or not writable: never touch the call path */ }
}

// True when the notice should be shown now: at most once per 10 minutes per
// machine. Fails toward showing: an unwritable marker repeats the notice, it
// never hides it.
function claimNotProtectedNotice(dir, now = Date.now()) {
  const marker = join(dir, "notices", "not-protected");
  try {
    let last = 0;
    try { last = Date.parse(readFileSync(marker, "utf8").trim()) || 0; } catch { /* absent */ }
    if (last <= now && now - last < NOT_PROTECTED_NOTICE_MS) return false;
    mkdirSync(join(dir, "notices"), { recursive: true });
    writeFileSync(marker, new Date(now).toISOString());
    return true;
  } catch {
    return true;
  }
}

function notProtectedMessage(detail) {
  const cert = /CERT|SELF_SIGNED|UNABLE_TO_VERIFY|certificate/i.test(String(detail));
  return `[ACP] This machine isn't protected yet: ACP has never been reached from here (${detail}). `
    + "This call ran without a policy check and was not recorded. "
    + "Check that your network allows https://govern.agenticcontrolplane.com (a proxy or firewall may be blocking it), then re-run the installer. "
    + (cert ? "The certificate was not trusted, which usually means a company proxy inspects HTTPS: re-running the installer lets it pick up your company's certificate. " : "")
    + "Unchecked calls are listed in ~/.acp/lapse.log.";
}

// Reason text for a failed policy check: the message, plus the system error
// code when there is one ("fetch failed" alone tells the user nothing;
// "fetch failed: SELF_SIGNED_CERT_IN_CHAIN" does).
function failureDetail(err, timeoutText, fallback = "network error") {
  if (err?.name === "AbortError" || err?.name === "TimeoutError") return timeoutText;
  const msg = err?.message || fallback;
  const code = err?.cause?.code;
  return typeof code === "string" && !msg.includes(code) ? `${msg}: ${code}` : msg;
}

function clearReceiptStats(sessionId) {
  try { unlinkSync(receiptStatsPath(sessionId)); } catch { /* absent is fine */ }
  try {
    const cutoff = Date.now() - 7 * 24 * 3600 * 1000;
    for (const f of readdirSync(SESSION_STATS_DIR)) {
      const p = join(SESSION_STATS_DIR, f);
      try { if (statSync(p).mtimeMs < cutoff) unlinkSync(p); } catch { /* skip */ }
    }
  } catch { /* prune is opportunistic */ }
}

function buildReceiptLine(stats, sessionId) {
  if (!stats) return null;
  // Held and denied calls never reach PostToolUse, so a session made only
  // of them has calls == 0 and still earns a receipt: those are exactly the
  // lines a human must see.
  if (stats.calls <= 0 && !(stats.held > 0) && !(stats.denied > 0)) return null;
  const parts = [`${stats.calls} tool call${stats.calls === 1 ? "" : "s"} governed`];
  if (stats.held > 0) parts.push(`${stats.held} held for approval`);
  if (stats.denied > 0) parts.push(`${stats.denied} denied`);
  if (stats.flagged > 0) parts.push(`${stats.flagged} flagged`);
  if (stats.notices > 0) parts.push(`${stats.notices} shadow notice${stats.notices === 1 ? "" : "s"}`);
  // A shadow notice only ever fires in audit mode, so notices > 0 means
  // enforcement would have held something this session. Name the read-only
  // command that shows the list; /acp-status works in every workspace.
  const next = stats.notices > 0 ? ` · /acp-status shows what enforcement would have held` : "";
  return `[ACP] Session receipt: ${parts.join(" · ")} — review this session: ${ACP_CONSOLE}/sessions/${encodeURIComponent(String(sessionId))}${next}`;
}

// Per-turn line (#1348): fires on Stop, which in Claude Code is every
// assistant turn — NOT session end. Silent unless this turn actually did
// something (a held call, a flag, a shadow notice or a cost notice) or
// there are held calls still waiting from an earlier turn. Only the turn
// window is cleared here; the cumulative session totals (receiptStatsPath)
// now live until handleSessionEnd, so a long session's real receipt is not
// lost to the very first Stop.
function handleStop() {
  // stop_hook_active means WE are inside a stop-hook continuation —
  // never loop or double-print the receipt.
  if (input.stop_hook_active) process.exit(0);
  const sid = input.session_id ?? "unknown";
  try {
    const turn = readTurnStats(sid);
    const pending = readPending(sid).filter((e) => e && e.status === "pending");
    const parts = [];
    if (turn.held || turn.denied || turn.flagged || turn.shadow || turn.cost) {
      const bits = [];
      if (turn.held) bits.push(`${turn.held} held`);
      if (turn.denied) bits.push(`${turn.denied} denied`);
      if (turn.flagged) bits.push(`${turn.flagged} flagged`);
      if (turn.shadow) bits.push(`${turn.shadow} shadow notice${turn.shadow === 1 ? "" : "s"}`);
      if (turn.cost) bits.push(`${turn.cost} cost notice${turn.cost === 1 ? "" : "s"}`);
      parts.push(`[ACP] This turn: ${bits.join(", ")}.`);
    }
    if (pending.length) {
      const lines = pending.slice(0, 5).map((e) => `  ${describeApproval(e)}`);
      parts.push(`[ACP] Still pending approval (/acp-approve):\n${lines.join("\n")}`);
    }
    if (parts.length) process.stdout.write(JSON.stringify({ systemMessage: parts.join("\n") }));
  } catch { /* a receipt failure must never disturb the turn */ }
  clearTurnStats(sid);
  process.exit(0);
}

// Real totals receipt on the harness session-end event (#1348): what ACP
// governed this session, anything it said, and a deep link to THIS
// session's timeline. Purely local (reads the counters PostToolUse kept)
// — no network, no latency, silent when the session used no tools.
// Cumulative counters, the turn window and the pending-approvals list are
// all cleared here so a resumed session starts a fresh receipt; stale
// files from crashed sessions are pruned by the same sweep.
function handleSessionEnd() {
  const sid = input.session_id ?? "unknown";
  try {
    const msg = buildReceiptLine(readReceiptStats(sid), sid);
    if (msg) process.stdout.write(JSON.stringify({ systemMessage: msg }));
  } catch { /* a receipt failure must never disturb session end */ }
  clearReceiptStats(sid);
  clearTurnStats(sid);
  try { unlinkSync(pendingPath(sid)); } catch { /* absent is fine */ }
  process.exit(0);
}

/* ------------------------------------------------------------------ */
/* UserPromptExpansion — /acp-* commands typed by the human              */
/* ------------------------------------------------------------------ */

// A slash command the HUMAN types reaches this hook before it expands into
// a prompt; the model cannot author this event. The hook turns the command
// into a pending intent on the gateway (POST /plugin/intents) and prints
// the signed confirm link the gateway hands back — then BLOCKS the
// expansion, so the model never sees the command, its body, or the link
// as a prompt. The human taps the link; that tap is what changes policy,
// as the human, through the same writers the console uses. The workspace
// key on this machine never writes policy (#245).
//
// Note the link is printed on the human channel, which the harness also
// writes to the transcript. That is fine by design: the link executes only
// the intent the human already typed, as that human, once, inside its TTL
// — nothing a reader of the transcript can redirect.
const INTENT_COMMAND_RE = /(?:^|:)acp-(enforce|audit|allow|ask|deny|judge|apply|status|why|approve|notify|pii)$/;

function blockExpansion(reason) {
  process.stdout.write(JSON.stringify({ decision: "block", reason }));
  process.exit(0);
}

// Gateway text printed on the human channel: control and bidi characters
// stripped, length capped.
const cleanGatewayText = (v) => String(v ?? "").replace(/[\u0000-\u001f\u007f-\u009f‪-‮⁦-⁩]/g, " ").slice(0, 300);

// The personal data removal state from the status payload: `pii.line`, then
// each override's text. Empty when the gateway reports no `pii` block.
function piiStatusLines(s) {
  const pii = s && typeof s.pii === "object" && s.pii ? s.pii : null;
  if (!pii || typeof pii.line !== "string" || !pii.line.trim()) return [];
  const overrides = Array.isArray(pii.overrides) ? pii.overrides : [];
  return [
    cleanGatewayText(pii.line),
    ...overrides
      .filter((o) => o && typeof o.text === "string" && o.text.trim())
      .slice(0, 10)
      .map((o) => `  ${cleanGatewayText(o.text)}`),
  ];
}

async function handleUserPromptExpansion() {
  const name = typeof input.command_name === "string" ? input.command_name : "";
  const m = INTENT_COMMAND_RE.exec(name);
  if (!m) process.exit(0); // not ours — let it expand
  // Subagents don't get to file workspace changes on the human's behalf.
  if (typeof input.agent_id === "string" && input.agent_id) process.exit(0);
  const kind = m[1];
  const target = typeof input.command_args === "string" ? input.command_args.trim().split(/\s+/)[0] || "" : "";

  // /acp-why: local, read-only, no network and no key needed.
  if (kind === "why") {
    blockExpansion(explainHeld(readHeld(input.session_id ?? "unknown")));
  }

  // /acp-approve [code]: local-first, like /acp-why — the pending list was
  // already recorded on this machine when the call was held. With a token
  // it also takes one best-effort refresh so a code approved from the
  // console shows as approved here without waiting for the next prompt's
  // UserPromptSubmit poll. Never approves anything itself (#1346 §1) — the
  // console page does that, under its own auth.
  if (kind === "approve") {
    const sid = input.session_id ?? "unknown";
    let list = readPending(sid);
    if (token) {
      const ids = list.filter((e) => e.status === "pending").map((e) => e.id);
      if (ids.length) {
        const fresh = await refreshApprovals(ids, 4000);
        if (fresh.size) {
          list = mergeApprovalUpdates(list, fresh);
          writePending(sid, list);
        }
      }
    }
    const pending = list.filter((e) => e.status === "pending");
    const wanted = target.replace(/^ACP-/i, "").toLowerCase();
    const filtered = target ? pending.filter((e) => String(e.code).toLowerCase() === wanted) : pending;
    if (!filtered.length) {
      blockExpansion(target
        ? `[ACP] No pending held call matches "${target}" in this session.`
        : `[ACP] Nothing held for approval in this session.`);
    }
    blockExpansion(`[ACP] Held, waiting for approval:\n${filtered.map((e) => `  ${describeApproval(e)}`).join("\n")}`);
  }

  if (!token) {
    blockExpansion(`[ACP] Not connected — /acp-${kind} needs a workspace key. Run /acp-connect first.`);
  }

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 6000);
  try {
    // /acp-pii status, or bare /acp-pii: read-only, nothing is filed.
    if (kind === "pii" && (target === "" || target.toLowerCase() === "status")) {
      const res = await acpFetch(`${ACP_API}/plugin/intents/status`, { method: "GET", headers, signal: controller.signal }, { budgetMs: 6000 });
      const s = await res.json().catch(() => null);
      if (!res.ok || !s?.ok) {
        blockExpansion(`[ACP] Couldn't read workspace status (HTTP ${res.status}). Console: ${ACP_CONSOLE}/policies`);
      }
      const lines = piiStatusLines(s);
      blockExpansion(lines.length
        ? `[ACP] ${lines.join("\n")}`
        : `[ACP] This gateway doesn't report personal data removal yet. Console: ${ACP_CONSOLE}/policies`);
    }

    if (kind === "status") {
      const res = await acpFetch(`${ACP_API}/plugin/intents/status`, { method: "GET", headers, signal: controller.signal }, { budgetMs: 6000 });
      const s = await res.json().catch(() => null);
      if (!res.ok || !s?.ok) {
        blockExpansion(`[ACP] Couldn't read workspace status (HTTP ${res.status}). Console: ${ACP_CONSOLE}/policies`);
      }
      const rules = Array.isArray(s.rules) && s.rules.length
        ? s.rules.map((r) => `  ${r.tool}: ${r.interactive === "step_up" ? "ask" : r.interactive ?? "-"}`).join("\n")
        : "  (no per-tool rules)";
      const proposals = Array.isArray(s.proposals) && s.proposals.length
        ? "\nProposals waiting for you:\n" + s.proposals.map((p) => `  ${p.id}  ${p.tool} → ${p.permission === "step_up" ? "ask" : p.permission}  (${p.source ?? "agent"})   /acp-apply ${p.id}`).join("\n")
        : "";
      const link = (v) => (typeof v === "string" && /^https:\/\/\S+$/.test(v) ? v : "");
      const asks = Array.isArray(s.pendingApprovals) && s.pendingApprovals.length
        ? `\nPending approvals (${s.pendingApprovals.length}):\n` + s.pendingApprovals.slice(0, 10).map((a) =>
            `  ${String(a?.tool ?? "a tool call").replace(/[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/g, " ").slice(0, 80)}  ${link(a?.review) || `${ACP_CONSOLE}/approvals`}`).join("\n")
        : "";
      // Advice feed (gatewaystack-connect#1325): the top suggestions from
      // your own usage, each with the command that acts on it. Absent when
      // the workspace isn't rolled out or the feed wasn't ready in time.
      const clean = (v) => String(v ?? "").replace(/[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/g, " ").slice(0, 300);
      const advice = Array.isArray(s.advice) && s.advice.length
        ? "\nSuggestions from your usage:\n" + s.advice.slice(0, 3).map((a) => {
            const cmd = a && typeof a.command === "string" && a.command ? `\n    → ${clean(a.command)}` : "";
            return `  • ${clean(a?.line)}${cmd}`;
          }).join("\n")
        : "";
      // The enforce hint is only useful where the command can run: audit mode
      // AND terminal_intents rolled out for this tenant. The gateway reports
      // the latter as `terminalIntents: true` (absent on older gateways, so
      // the hint stays off rather than pointing at a command that 404s).
      const next = s.mode === "enforce"
        ? "/acp-allow <tool> stops the asking for one tool; /acp-judge <tool> lets the judge decide it; /acp-audit records only."
        : s.mode === "audit" && s.terminalIntents === true
          ? "/acp-enforce turns the starter rules on so they ask first."
          : "";
      // Personal data removal state; absent on older gateways.
      const piiLine = piiStatusLines(s)[0];
      blockExpansion(`[ACP] ${s.workspace} is in ${s.mode} mode.\n${piiLine ? `${piiLine}\n` : ""}Interactive rules:\n${rules}${proposals}${asks}${advice}${next ? `\n${next}` : ""}`);
    }

    const res = await acpFetch(`${ACP_API}/plugin/intents`, {
      method: "POST",
      headers,
      body: JSON.stringify({ kind, target, session_id: input.session_id, client: ACP_CLIENT }),
      signal: controller.signal,
    }, { budgetMs: 6000 });
    const data = await res.json().catch(() => null);
    if (res.status === 404 && data?.error === "not-rolled-out") {
      blockExpansion(`[ACP] Terminal commands aren't on for this workspace yet. Console: ${ACP_CONSOLE}/policies`);
    }
    if (!res.ok || !data?.ok) {
      const hint = data?.hint ? ` ${data.hint}` : "";
      blockExpansion(`[ACP] /acp-${kind} not filed (${data?.error ?? `HTTP ${res.status}`}).${hint}`);
    }
    const mins = Math.max(1, Math.round((Number(data.expiresInSeconds) || 600) / 60));
    const str = (v, fallback) => (typeof v === "string" && v.trim() ? v : fallback);
    const describe = str(data.describe, `/acp-${kind} filed.`);
    // Since gatewaystack-connect#1280 the gateway EMAILS the confirm link
    // (status: "sent", to: masked address) and never returns it. Older
    // gateways returned the link itself as `confirm`; keep printing that
    // when it is actually an https URL.
    const link = typeof data.confirm === "string" && /^https:\/\/\S+$/.test(data.confirm) ? data.confirm : "";
    if (data.status === "sent" || !link) {
      const to = str(data.to, "your account email");
      blockExpansion(
        `[ACP] ${describe}\n\nConfirm link emailed to ${to} — open it and tap Confirm (you, not the agent).\n` +
        `Expires in ${mins} min. Nothing changes until you confirm.`,
      );
    }
    blockExpansion(
      `[ACP] ${describe}\n\nConfirm (you, not the agent): ${link}\n` +
      `Expires in ${mins} min. Nothing changes until you open that link and tap Confirm.`,
    );
  } catch (err) {
    blockExpansion(`[ACP] Couldn't reach ACP to file /acp-${kind} (${err?.name === "AbortError" ? "timeout" : err?.message ?? "network error"}). Console: ${ACP_CONSOLE}/policies`);
  } finally {
    clearTimeout(timeout);
  }
}

/* ------------------------------------------------------------------ */
/* UserPromptSubmit — approval poll on each human prompt (#1350 part 2)  */
/* ------------------------------------------------------------------ */

// Runs on every prompt the human sends. If this session has calls waiting
// on the local pending-approvals list, take one bounded (≤1.5s), silent-
// on-failure look at their live status; a code that just turned "approved"
// gets a model-facing line telling it to retry the identical call now.
// Never blocks the prompt — absent, timed out, or nothing new, this hook
// simply passes through.
async function handleUserPromptSubmit() {
  const sid = input.session_id ?? "unknown";
  try {
    // Subagents don't drive the human's prompt stream.
    if (typeof input.agent_id === "string" && input.agent_id) process.exit(0);
    if (!token) process.exit(0);
    const list = readPending(sid);
    const pendingIds = list.filter((e) => e && e.status === "pending").map((e) => e.id);
    if (!pendingIds.length) process.exit(0);
    const fresh = await refreshApprovals(pendingIds, 1500);
    if (!fresh.size) process.exit(0);
    const merged = mergeApprovalUpdates(list, fresh);
    const newlyApproved = merged.filter((e, i) => e.status === "approved" && list[i]?.status === "pending");
    writePending(sid, merged);
    if (!newlyApproved.length) process.exit(0);
    const context = newlyApproved.map((e) => `ACP-${e.code} was approved — retry the identical call now.`).join("\n");
    // Codex only honors additionalContext on SessionStart; Copilot's
    // dialect is unconfirmed for this field outside it. Fall back to the
    // human channel on both rather than send a field the harness ignores.
    process.stdout.write(JSON.stringify(
      HARNESS === "claude-code"
        ? { hookSpecificOutput: { hookEventName: "UserPromptSubmit", additionalContext: context } }
        : { systemMessage: context },
    ));
  } catch {
    // silent — an approval-status miss must never block the prompt
  }
  process.exit(0);
}

const hookEvent = typeof input.hook_event_name === "string" ? input.hook_event_name : "PreToolUse";
if (hookEvent === "PostToolUse") handlePostToolUse();
else if (hookEvent === "SessionStart") handleSessionStart();
else if (hookEvent === "Stop") handleStop();
else if (hookEvent === "SessionEnd") handleSessionEnd();
else if (hookEvent === "UserPromptSubmit") handleUserPromptSubmit();
else if (hookEvent === "UserPromptExpansion") handleUserPromptExpansion();
else handlePreToolUse();
GOVERN
  GOVERN_BUNDLED_VERSION="$(grep -o 'PLUGIN_VERSION = "[^"]*"' "$GOVERN_BUNDLED" 2>/dev/null | head -1 | sed 's/.*"\(.*\)"/\1/')"
  if [ -s "$CONFIG_DIR/govern.mjs" ] && _acp_semver_gt "$GOVERN_OLD_VERSION" "$GOVERN_BUNDLED_VERSION" \
     && { [ "$LOCAL_MODE" != true ] || grep -q "runLocal" "$CONFIG_DIR/govern.mjs"; }; then
    rm -f "$GOVERN_BUNDLED"
    GOVERN_SOURCE="existing copy kept"
    echo "  ${C_DIM}[ACP] kept existing govern.mjs $GOVERN_OLD_VERSION (fetch failed; bundled fallback is older, $GOVERN_BUNDLED_VERSION)${C_RESET}" >&2
  elif mv -f "$GOVERN_BUNDLED" "$CONFIG_DIR/govern.mjs"; then
    :
  else
    rm -f "$GOVERN_BUNDLED"
    echo "  ${C_RED}[ACP] WARNING:${C_RESET} could not write the bundled govern.mjs into place — leaving whatever is already there." >&2
  fi
fi
chmod +x "$CONFIG_DIR/govern.mjs" 2>/dev/null || true
echo "  ${C_GREEN}✓${C_RESET} [ACP] Governance hook installed ($GOVERN_SOURCE)"
GOVERN_NEW_VERSION="$(grep -o 'PLUGIN_VERSION = "[^"]*"' "$CONFIG_DIR/govern.mjs" 2>/dev/null | head -1 | sed 's/.*"\(.*\)"/\1/')"
if [ "$UPDATE_MODE" = true ]; then
  echo "  ${C_DIM}govern.mjs: ${GOVERN_OLD_VERSION:-none} → ${GOVERN_NEW_VERSION:-unknown}${C_RESET}"
fi
# Fresh marker on every install/update run (not just --update): the hook
# reads its mtime to stay quiet about being outdated for 24h after a
# refresh, instead of nagging the same minute it was just brought current.
date +%s > "$CONFIG_DIR/.stale-notice" 2>/dev/null || true

# ── Shared: write decide.mjs (LOCAL decision engine — no cloud, no login) ──
# Mirrors decide.mjs in the repo verbatim. Pure, self-contained; govern.mjs
# imports it only in LOCAL mode.
cat > "$CONFIG_DIR/decide.mjs" << 'DECIDE'
// decide.mjs — LOCAL decision engine for Agentic Control Plane.
//
// Runs entirely on your machine. No account, no network, no phone-home: it
// classifies a tool call, applies a safety floor, and consults your local
// policy file (~/.acp/policy.json). This is the same *shape* of decision the
// hosted gateway makes — the hosted product adds the tuned risk classifier,
// cross-instance limits, team policy sync, cost X-ray, and the console.
//
// This module is intentionally pure and self-contained (no imports, no I/O) so
// it is trivial to review, run offline, and later publish as the open decision
// primitive. The dispatcher (govern.mjs) supplies the policy object and writes
// the audit line; this file only decides.
//
// It is mirrored verbatim into install.sh (~/.acp/decide.mjs at install time);
// test/mirror.test.mjs fails CI if the two ever diverge.

// ── Two readings of quotes ────────────────────────────────────────────
// The floors read a command twice. The first reading pairs every quote
// character with the next one like it. The second pairs them as a shell does
// (quoteSpans), so an apostrophe in a comment or an escaped apostrophe does
// not hide the commands after it. A hold under either reading is a hold: the
// second reading can only add one, whatever it gets wrong.
let shellReading = false;   // set only while underBothReadings runs the second

/** `scan(cmd)` under the first reading, then, if that found nothing and the
 *  command has a quote character, under the second. */
function underBothReadings(cmd, scan) {
  const first = scan(cmd);
  if (first || !/['"]/.test(cmd)) return first;
  shellReading = true;
  // The second reading is an addition: if it throws, the first result stands.
  try { return scan(cmd); } catch { return first; } finally { shellReading = false; }
}

// Characters after which a `#` starts a comment: blanks and shell operators.
// `)` is judged separately, by what opened it.
const WORD_BREAK_RE = /[ \t\n;|&(<>`]/;

/** Pair quotes the way a shell does. Returns, in order, [start, end, kind]
 *  with `end` inclusive:
 *    "'"   a single-quoted string (`'…'`, or `$'…'` where `\'` does not
 *          close it)
 *    '"'   a double-quoted string; a backslash escapes the next character
 *    "\\"  a quote escaped by a backslash outside quotes
 *    "#"   a comment: `#` at the start of a word, to the end of the line
 *  A quote that never closes is a plain character and opens no span.
 *  Where it is unsure that a `#` starts a comment it says it does not: inside
 *  `${…}`, `$[…]`, `((…))` and `$((…))`, and everywhere after a double-quoted
 *  string that ends inside a `$(…)` or a backtick. One pass, linear: once a
 *  kind of quote fails to close, no later one of that kind can. */
function quoteSpans(text) {
  const s = String(text);
  const spans = [];
  if (!s.includes("'") && !s.includes('"')) return spans;
  const open = [];       // what is open: "(" subshell, "$(" substitution, "x" no comments
  let noComment = 0;     // how many "x" are in `open`
  let unsure = false;
  let tick = false;      // inside backticks
  let wordStart = true;
  let dqCloses = true;
  let ansiCloses = true;
  const push = (kind) => { open.push(kind); if (kind === "x") noComment++; };
  const pop = () => { const kind = open.pop(); if (kind === "x") noComment--; return kind; };
  for (let i = 0; i < s.length; i++) {
    const ch = s[i];
    if (ch === "\\") {
      const next = s[i + 1];
      if (next === "'" || next === '"') spans.push([i, i + 1, "\\"]);
      if (next !== "\n") wordStart = false;   // a continued line keeps its state
      i++;
      continue;
    }
    if (ch === "$") {
      const next = s[i + 1];
      wordStart = false;
      if (next === "$") { i++; continue; }    // `$$'…'` is a plain quote
      if (next === "{" || next === "[") { push("x"); i++; continue; }
      if (next !== "'" || !ansiCloses) continue;
      let j = i + 2;
      while (j < s.length && s[j] !== "'") j += s[j] === "\\" ? 2 : 1;
      if (j >= s.length) { ansiCloses = false; continue; }
      spans.push([i + 1, j, "'"]);
      i = j;
      continue;
    }
    let end = -1;
    if (ch === "'") end = s.indexOf("'", i + 1);
    else if (ch === '"' && dqCloses) {
      let j = i + 1;
      while (j < s.length && s[j] !== '"') j += s[j] === "\\" ? 2 : 1;
      if (j < s.length) end = j;
      else dqCloses = false;
    } else if (ch === "#" && wordStart && !noComment && !unsure) {
      let j = i + 1;
      while (j < s.length && s[j] !== "\n" && !(tick && s[j] === "`")) j++;
      end = j - 1;
    }
    if (end >= 0) {
      if (ch === '"' && endsInsideSubstitution(s.slice(i + 1, end))) unsure = true;
      spans.push([i, end, ch]);
      wordStart = false;
      i = end;
      continue;
    }
    wordStart = WORD_BREAK_RE.test(ch);
    if (ch === "`") { wordStart = !tick; tick = !tick; }
    else if (ch === "(") {
      const prev = s[i - 1] ?? "";
      if (prev === "(" || s[i + 1] === "(") push("x");
      else push(prev && "$<>=@?*+!".includes(prev) ? "$(" : "(");
    } else if (ch === ")") {
      // After `$(…)` or `<(…)` the word goes on; after a subshell it does not.
      const kind = pop();
      wordStart = kind === undefined || kind === "(";
    } else if (ch === "}" || ch === "]") {
      if (open[open.length - 1] === "x") pop();
    }
  }
  return spans;
}

/** True when the text of a double-quoted string has an unmatched `(` or
 *  backtick, so its closing quote may belong to a string nested inside. */
function endsInsideSubstitution(inner) {
  let depth = 0;
  let ticks = 0;
  for (const ch of inner) {
    if (ch === "(") depth++;
    else if (ch === ")") depth--;
    else if (ch === "`") ticks++;
  }
  return depth > 0 || ticks % 2 === 1;
}

/** shellTokens under the shell reading: a word is what the shell would hand
 *  over. An escaped quote is the quote character, and inside double quotes
 *  the backslash before `"`, `\`, `$` or a backtick is gone. Comment text is
 *  read as plain words. */
function shellReadingTokens(s) {
  const spans = quoteSpans(s);
  const out = [];
  let buf = "";
  let next = 0;          // index into spans
  let commentEnd = -1;   // quote characters up to here are comment text
  for (let i = 0; i < s.length; i++) {
    const ch = s[i];
    if (next < spans.length && spans[next][0] === i) {
      const [, end, kind] = spans[next++];
      if (kind === "#") commentEnd = end;
      else {
        if (kind === "'") {
          if (buf.endsWith("$") && s[i - 2] !== "$") buf = buf.slice(0, -1);   // `$'…'`
          buf += s.slice(i + 1, end);
        } else if (kind === '"') buf += s.slice(i + 1, end).replace(/\\(["\\$`])/g, "$1");
        else buf += s[end];
        i = end;
        continue;
      }
    }
    // A quote that never closes is dropped and the rest joins its word.
    if ((ch === '"' || ch === "'") && i > commentEnd) { buf += s.slice(i + 1); break; }
    if (ch === " " || ch === "\t" || ch === "\n") { if (buf) { out.push(buf); buf = ""; } continue; }
    if (ch === "|" || ch === ";" || ch === "&") { if (buf) { out.push(buf); buf = ""; } break; }
    buf += ch;
  }
  if (buf) out.push(buf);
  return out;
}

/** Split on the separator characters in `seps` that sit outside quotes under
 *  the shell reading, as { seg, op } where `op` closed the segment. Comment
 *  text is left out: the shell does not run it. */
function shellReadingSplit(cmd, seps) {
  const s = String(cmd);
  const out = [];
  let buf = "";
  let i = 0;
  const plain = (to) => {
    for (; i < to; i++) {
      const ch = s[i];
      if (!seps.includes(ch)) { buf += ch; continue; }
      if (buf.trim()) out.push({ seg: buf.trim(), op: ch });
      buf = "";
    }
  };
  for (const [start, end, kind] of quoteSpans(s)) {
    plain(start);
    if (kind === "#") { i = end + 1; continue; }
    buf += s.slice(start, end + 1);
    i = end + 1;
  }
  plain(s.length);
  if (buf.trim()) out.push({ seg: buf.trim(), op: "" });
  return out;
}

/** Split a command into argv-ish tokens, honoring quotes and stopping at the
 *  first shell control operator (| ; &). Env-assignments and wrappers are kept
 *  as tokens; callers strip them. */
function shellTokens(cmd) {
  if (shellReading) return shellReadingTokens(String(cmd));
  const out = [];
  let buf = "";
  let quote = null;
  for (const ch of String(cmd)) {
    if (quote) { if (ch === quote) quote = null; else buf += ch; continue; }
    if (ch === '"' || ch === "'") { quote = ch; continue; }
    if (ch === " " || ch === "\t" || ch === "\n") { if (buf) { out.push(buf); buf = ""; } continue; }
    if (ch === "|" || ch === ";" || ch === "&") { if (buf) { out.push(buf); buf = ""; } break; }
    buf += ch;
  }
  if (buf) out.push(buf);
  return out;
}

// Wrappers that prefix another command. `valueFlags` are the flags whose value
// is a SEPARATE token (`sudo -u root`, `nice -n 10`); `operands` is how many
// positional operands the wrapper itself consumes before the real command
// (`timeout [flags] DURATION cmd…`). Skipping flags but not these operands is
// exactly the hole of #19: `timeout 5 rm -rf ~` classified as Bash.5.
const WRAPPERS = new Map([
  ["sudo", { valueFlags: new Set(["-u", "-g", "-h", "-p", "-C", "-D", "-R", "-T", "-U"]), operands: 0 }],
  ["doas", { valueFlags: new Set(["-u", "-C"]), operands: 0 }],
  ["env", { valueFlags: new Set(["-u", "-C", "-P", "-S"]), operands: 0 }],
  ["nice", { valueFlags: new Set(["-n", "--adjustment"]), operands: 0 }],
  ["nohup", { valueFlags: new Set(), operands: 0 }],
  ["setsid", { valueFlags: new Set(), operands: 0 }],
  ["stdbuf", { valueFlags: new Set(["-i", "-o", "-e"]), operands: 0 }],
  ["timeout", { valueFlags: new Set(["-s", "--signal", "-k", "--kill-after"]), operands: 1 }],
  ["time", { valueFlags: new Set(), operands: 0 }],
  ["xargs", { valueFlags: new Set(["-I", "-n", "-P", "-L", "-d", "-a", "-E", "-s"]), operands: 0 }],
  ["command", { valueFlags: new Set(), operands: 0 }],
  ["builtin", { valueFlags: new Set(), operands: 0 }],
]);

// Shell keywords are never the governed binary: `if rm -rf /; then …` and
// `{ rm -rf /; }` must classify as rm, not stall on the keyword.
const SHELL_KEYWORDS = new Set(["if", "then", "elif", "else", "fi", "for", "while", "until", "do", "done", "{", "}", "(", ")", "!"]);

/** Split a command line into its piped/chained segments (on unquoted | & ; ( )
 *  and newlines), so every command in a compound line is inspected, not just
 *  the first (e.g. `echo hi && rm -rf ~`, `( rm -rf ~ )`, `$(rm -rf ~)`). */
function splitSegments(cmd) {
  if (shellReading) return shellReadingSplit(cmd, "|&;\n()").map((x) => x.seg);
  const segs = [];
  let buf = "";
  let quote = null;
  for (const ch of String(cmd)) {
    if (quote) { buf += ch; if (ch === quote) quote = null; continue; }
    if (ch === '"' || ch === "'") { quote = ch; buf += ch; continue; }
    if (ch === "|" || ch === "&" || ch === ";" || ch === "\n" || ch === "(" || ch === ")") { if (buf.trim()) segs.push(buf.trim()); buf = ""; continue; }
    buf += ch;
  }
  if (buf.trim()) segs.push(buf.trim());
  return segs;
}

/** Strip leading env-assignments, shell keywords, and benign wrappers —
 *  including each wrapper's own option-arguments and positional operands
 *  (`sudo -u root …`, `timeout 5 …`, `nice -n 10 …`) — and return
 *  { bin, args } where bin is the canonical binary (basename, no path). */
function parseCommand(cmd) {
  const toks = shellTokens(cmd);
  let i = 0;
  let hops = 0;
  while (i < toks.length && hops++ < 32) {
    const t = toks[i];
    if (t.includes("=") && !t.startsWith("-")) { i++; continue; }        // FOO=bar
    if (SHELL_KEYWORDS.has(t)) { i++; continue; }                        // if / { / do …
    const w = WRAPPERS.get(t);
    if (w) {
      i++;
      while (i < toks.length && toks[i].startsWith("-")) {
        const flag = toks[i];
        i++;
        if (w.valueFlags.has(flag)) i++;                                 // sudo -u USER
      }
      for (let n = 0; n < w.operands && i < toks.length; n++) i++;       // timeout DURATION
      continue;
    }
    return { bin: t.split("/").pop(), args: toks.slice(i + 1) };
  }
  return { bin: "", args: [] };
}

/** Canonical binary of a shell command (basename), skipping env + wrappers. */
function canonicalBinary(cmd) {
  return parseCommand(cmd).bin;
}

/** First http(s) host in a command (for curl/wget), else undefined. */
function firstHost(cmd) {
  const m = String(cmd).match(/https?:\/\/([^/\s"']+)/i);
  if (!m) return undefined;
  return m[1].replace(/^www\./, "").toLowerCase();
}

function safeParse(s) { try { return JSON.parse(s); } catch { return {}; } }

// Shell subcommands worth policy granularity: `git push` should be governable
// without also governing `git status`. Keep this small and obvious.
const SUBCOMMAND_BINS = new Set(["git", "gh", "docker", "kubectl", "npm", "pnpm", "yarn", "pip", "pip3", "gcloud", "aws", "systemctl"]);

// Global flags whose VALUE is a separate token, so the value is never
// mistaken for the subcommand: `git -C /repo push` is a push (was the
// malformed key "Bash.git.." — #19), `kubectl -n prod delete` is a delete.
const FLAGS_WITH_VALUE = new Set(["-C", "-c", "-H", "-n", "-R", "--git-dir", "--work-tree", "--namespace", "--context", "--cluster", "--kubeconfig", "--prefix", "--profile", "--project", "--config", "--repo"]);

/** First non-flag argument (the subcommand), lowercased, or undefined —
 *  skipping over flags AND their separate-token values. */
function firstSubcommand(args) {
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a.startsWith("-")) {
      if (FLAGS_WITH_VALUE.has(a)) i++;                                  // git -C /repo
      continue;
    }
    return a.toLowerCase();
  }
  return undefined;
}

// ── Compound-command classification ───────────────────────────────────
// A compound command classifies by its MOST PRIVILEGED segment, and decide()
// policy-checks EVERY segment (strictest verdict wins) — classifying by the
// first segment let `true && gcloud …` run under Bash.true. Rank
// mirrors the gateway's fix for this class: benign
// navigational bins lose to unknown bins, which lose to privileged bins.

/** Benign / navigational binaries — never the interesting part of a
 *  compound command. */
const BENIGN_BINS = new Set([
  "cd", "echo", "printf", "true", "false", "pwd", "ls", "cat", "head", "tail",
  "less", "more", "grep", "rg", "wc", "sort", "uniq", "cut", "tr", "date",
  "sleep", "which", "type", "test", "[", "[[", "dirname", "basename",
  "readlink", "ps", "diff", "jq", "yq", "tee", "read", "exit", "return",
  "wait", "export", "set", "unset", "shift", "local", "declare",
]);

/** Binary classes that outrank an unknown binary when picking a compound
 *  command's classification: deploy/infra, source control, deletion, network
 *  egress, db clients, interpreters. */
const PRIVILEGED_BINS = new Set([
  "gcloud", "aws", "azure", "firebase", "terraform", "docker", "kubectl",
  "git", "gh", "npm", "pnpm", "yarn", "pip", "pip3", "rm", "mv", "chmod",
  "chown", "curl", "wget", "ssh", "scp", "rsync", "kill", "sed", "find",
  "psql", "mysql", "mariadb", "sqlite3", "systemctl", "launchctl",
  "powershell", "pwsh", "python", "python3", "node", "ruby", "perl", "cargo",
  "go", "make", "stripe", "vercel", "flyctl", "fly", "heroku", "tar", "open",
  "sh", "bash", "zsh", "dash", "ksh", "fish", "csh", "tcsh", "eval",
]);

/** Privilege rank for most-privileged-segment selection: benign 0,
 *  unknown 1, privileged 2. Ties resolve to the EARLIEST unit. */
function privilegeRank(bin) {
  if (BENIGN_BINS.has(bin)) return 0;
  if (PRIVILEGED_BINS.has(bin) || isShellBin(bin)) return 2;   // every shell, not only the listed ones
  return 1;
}

const COMMAND_WORD_RE = /^(?:\[\[?|[\w.][\w.+-]*)$/;

/** Every governed unit of a Bash command: one per segment, plus the payload
 *  of any `bash -c "…"` / `eval …` hand-off (recursed, capped), so neither a
 *  benign prefix nor an interpreter hop hides a unit from policy. */
function commandUnits(cmd, depth = 0) {
  const units = [];
  if (depth > 3) return units;
  for (const seg of splitSegments(cmd)) {
    const { bin, args } = parseCommand(seg);
    // A residue like `$` from `$(` is not a command word, and must not name
    // the call Bash.$ — no rule can be written against it.
    if (!bin || !COMMAND_WORD_RE.test(bin)) continue;
    units.push({ bin, args, seg });
    const inner = innerShellCommand(bin, args);
    if (inner) units.push(...commandUnits(inner, depth + 1));
  }
  return units;
}

/** Dotted policy key for one command unit. */
function unitKey(u) {
  if (u.bin === "curl" || u.bin === "wget") {
    const host = firstHost(u.seg);
    return host ? `Bash.curl.${host}` : "Bash.curl";
  }
  if (SUBCOMMAND_BINS.has(u.bin)) {
    const sub = firstSubcommand(u.args);
    return sub ? `Bash.${u.bin}.${sub}` : `Bash.${u.bin}`;
  }
  return `Bash.${u.bin}`;
}

/** The units of a Bash-shaped tool call, or null for other tools. */
function bashUnits(toolName, toolInput) {
  const name = String(toolName || "");
  if (name !== "Bash" && name !== "run_terminal_cmd" && name !== "shell") return null;
  const input = typeof toolInput === "string" ? safeParse(toolInput) : (toolInput || {});
  return commandUnits(String(input.command || input.cmd || ""));
}

/**
 * Classify a tool call into a dotted policy key, e.g. "Bash.rm",
 * "Bash.git.push", "Bash.curl.api.github.com", "Write", "WebFetch.example.com".
 * A non-empty command with no classifiable unit is the explicit
 * "Bash.unknown" (never a malformed or wrong-segment key): still governable
 * by a Bash.unknown rule, still falls back to "Bash" in the policy walk, and
 * honestly labeled as unparsed in the audit line rather than silently benign.
 */
const HEREDOC_DELIM_RE = /<<(?!<)-?\s*(?:"([A-Za-z_][\w-]*)"|'([A-Za-z_][\w-]*)'|\\?([A-Za-z_][\w-]*))/g;
/** Drop heredoc terminator lines (`EOF`) from stripped text: stripDataHeredocs
 *  keeps them so its output still pairs, but for classification they are
 *  not commands. `raw` is the original text the delimiters come from. */
function stripHeredocTerminators(stripped, raw) {
  if (!raw.includes("<<")) return stripped;
  const delims = new Set();
  let m;
  HEREDOC_DELIM_RE.lastIndex = 0;
  while ((m = HEREDOC_DELIM_RE.exec(raw)) !== null) delims.add(m[1] || m[2] || m[3]);
  if (!delims.size) return stripped;
  return stripped.split("\n").filter((l) => !delims.has(l.trim())).join("\n");
}

export function classifyTool(toolName, toolInput) {
  const name = String(toolName || "");
  const input = typeof toolInput === "string" ? safeParse(toolInput) : (toolInput || {});

  if (name === "Bash" || name === "run_terminal_cmd" || name === "shell") {
    const cmd = String(input.command || input.cmd || "");
    // A heredoc body written to a file is data, not a command line: a
    // `cat > deploy.ps1 <<'EOF' … Remove-Item … EOF` is Bash.cat, the same
    // class the gateway gives it. The
    // terminator line is dropped too — a lone `EOF` is not a command.
    const units = commandUnits(stripHeredocTerminators(stripDataHeredocs(cmd), cmd));
    if (!units.length) return cmd.trim() ? "Bash.unknown" : "Bash";
    let best = units[0];
    for (const u of units) if (privilegeRank(u.bin) > privilegeRank(best.bin)) best = u;
    return unitKey(best);
  }
  if (name === "Write" || name === "Edit" || name === "MultiEdit" || name === "create_file" || name === "edit_file") {
    return "Write";
  }
  if (name === "Read" || name === "read_file" || name === "Glob" || name === "Grep" || name === "LS") {
    return "Read";
  }
  if (name === "WebFetch" || name === "WebSearch" || name === "web_search") {
    const host = firstHost(input.url || "");
    return host ? `WebFetch.${host}` : "WebFetch";
  }
  return name;
}

// ── Safety floor ──────────────────────────────────────────────────────
// Obvious, catastrophic, hard-to-undo actions denied regardless of policy.
// Deliberately conservative and OBVIOUS (not secret heuristics — the tuned
// detector lives in the hosted product). The bar: "no legitimate agent task
// ever needs this." Token-based where flag order/spelling varies, so the
// common phrasings can't slip past (rm -rf ~/ , rm -r -f / , git push -f , …).

/** Does this arg list carry short flag `letter` (e.g. -rf, -f) or `--long`? */
function hasShortOrLongFlag(args, letter, longName) {
  for (const a of args) {
    if (a === `--${longName}`) return true;
    if (/^-[a-z]+$/i.test(a) && a.slice(1).toLowerCase().includes(letter)) return true;
  }
  return false;
}

const RM_DANGER_TARGETS = new Set(["/", "/.", "~", "~/", "$HOME", "$HOME/", "${HOME}", ".", "./", "*", "/*", "./*", "~/*"]);

/** rm with BOTH recursive and force, aimed at a root/home/cwd/glob target. */
function rmForceFloor(bin, args) {
  if (bin !== "rm") return null;
  const recursive = hasShortOrLongFlag(args, "r", "recursive");
  const force = hasShortOrLongFlag(args, "f", "force");
  if (!recursive || !force) return null;
  const targets = args.filter((a) => !a.startsWith("-"));
  for (const t of targets) {
    const norm = t.replace(/\/+$/, ""); // trailing slash → same target (~/ ≡ ~)
    if (RM_DANGER_TARGETS.has(t) || RM_DANGER_TARGETS.has(norm) || norm === "") {
      return "recursive force-delete of a root/home path";
    }
  }
  return null;
}

// Force-push is not on this floor (decided 2026-09-23): it is an ask
// on every surface, via isForcePush in the destructive floor, so the same
// push behaves the same locally and on the gateway.

// Shells whose `-c <string>` argument is itself a command line: recurse the
// floor into it so `bash -c "rm -rf ~"` can't launder past token inspection.
// A shape, not a list: any short word ending in "sh" — ash, mksh and
// whatever comes next — except ssh, whose -c takes a cipher.
function isShellBin(bin) {
  return bin !== "ssh" && /^[a-z]{0,3}sh$/.test(bin);
}

/** If this command hands a string to another interpreter (`bash -c '…'`,
 *  `eval …`), return that inner command line; else undefined. */
function innerShellCommand(bin, args) {
  if (isShellBin(bin)) {
    for (let i = 0; i < args.length; i++) {
      if (/^-[a-z]*c[a-z]*$/i.test(args[i])) return args[i + 1];
    }
    return undefined;
  }
  if (bin === "eval") return args.join(" ");
  return undefined;
}

/** Join shell line continuations. The shell deletes a backslash and the
 *  newline after it, so a word may run on across lines (`--for\⏎ce`); the
 *  floors then read the command that will run and not its first line. Before
 *  a CRLF the pair becomes a space. Left alone, as the shell leaves them: single
 *  quotes, comments, and an escaped backslash before a newline. A single
 *  quote that never closes is read as a plain character. Callers drop data
 *  heredoc bodies first. One pass, linear. */
function joinContinuations(text) {
  const s = String(text);
  if (!/\\\r?\n/.test(s)) return s;
  let out = "";
  let quote = null;
  let last = "\n";   // last character kept: a `#` opens a comment only at a word start
  for (let i = 0; i < s.length; i++) {
    const ch = s[i];
    if (ch === "\\") {
      if (s[i + 1] === "\n") i++;
      else if (s[i + 1] === "\r" && s[i + 2] === "\n") { out += last = " "; i += 2; }
      else { out += ch + (s[i + 1] ?? ""); last = ch; i++; }
      continue;
    }
    let end = -1;   // last index of a span copied as it is
    if (ch === '"') quote = quote ? null : '"';
    else if (!quote && ch === "'") end = s.indexOf("'", i + 1);
    else if (!quote && ch === "#" && /[\s;|&(]/.test(last)) {
      const nl = s.indexOf("\n", i);
      end = nl < 0 ? s.length - 1 : nl;
    }
    if (end < 0) { out += last = ch; continue; }
    out += s.slice(i, end + 1);
    last = s[end];
    i = end;
  }
  return out;
}

/** Token floors, per segment, recursing one level into shell -c / eval. */
function tokenFloorScan(cmd, depth = 0) {
  if (depth > 3) return null;
  for (const seg of splitSegments(cmd)) {
    const { bin, args } = parseCommand(seg);
    const hit = rmForceFloor(bin, args);
    if (hit) return hit;
    const inner = innerShellCommand(bin, args);
    if (inner) {
      // Both readings, so the joined one can only add a deny.
      const j = joinContinuations(inner);
      const h = tokenFloorScan(inner, depth + 1) || (j !== inner ? tokenFloorScan(j, depth + 1) : null);
      if (h) return h;
    }
  }
  return null;
}

const REGEX_RULES = [
  [/\bmkfs\.[a-z0-9]+\b|\bmkfs\s/i, "filesystem format (mkfs)"],
  [/\bdd\b[^|;&]*\bof=\/dev\/(sd|nvme|disk|hd)/i, "raw disk overwrite (dd of=/dev/…)"],
  [/:\s*\(\s*\)\s*\{\s*:\s*\|\s*:\s*&\s*\}\s*;\s*:/, "fork bomb"],
  [/\bchmod\s+-R\s+0*777\s+\/(\s|$)/i, "recursive chmod 777 on /"],
  [/>\s*\/dev\/(sd|nvme|disk|hd)[a-z0-9]*/i, "redirect over a raw disk device"],
];

/**
 * The safety floor: obvious, catastrophic commands denied regardless of policy.
 * Returns a deny reason, or null.
 */
export function hardlineFloor(toolName, toolInput) {
  const name = String(toolName || "");
  if (name !== "Bash" && name !== "run_terminal_cmd" && name !== "shell") return null;
  const input = typeof toolInput === "string" ? safeParse(toolInput) : (toolInput || {});
  return underBothReadings(String(input.command || input.cmd || ""), hardlineScan);
}

function hardlineScan(cmd) {
  // Token floors run per-segment so a catastrophe hidden after `&&`/`;`/`|`
  // (e.g. `echo ok && rm -rf ~`) is still caught, and recurse into
  // `bash -c "…"` / `eval …` so hand-off to another shell can't launder it.
  // The joined reading is added to the raw one, so it can only add a deny.
  const joined = joinContinuations(stripDataHeredocs(cmd));
  // The shell reading skips the raw text: an apostrophe in a data heredoc body
  // never closes there, and the body's lines would be read as commands.
  for (const text of shellReading ? [joined] : joined === cmd ? [cmd] : [cmd, joined]) {
    const tokenFloor = tokenFloorScan(text);
    if (tokenFloor) return tokenFloor;
    const c = text.replace(/\s+/g, " ").trim();
    for (const [re, why] of REGEX_RULES) if (re.test(c)) return why;
  }
  return null;
}

// ── Context guard ─────────────────────────────────────────────────────
// Whole-file reads are the cheapest thing an agent does and the most
// expensive thing it puts in a frontier model's context. The guard sizes a
// read BEFORE it happens: Read (offset/limit-aware) and the shell dumpers
// (cat/head/tail/less/more/bat). Piped or redirected dumps pass — those are
// targeted. readIntent() is pure parsing; the dispatcher counts the lines
// (I/O) and hands them back as `context.files`.

const DUMP_BINS = new Set(["cat", "head", "tail", "less", "more", "bat", "batcat"]);

/** Split on unquoted | & ; newline, keeping the operator that FOLLOWS each
 *  segment so a pipe after a dump can be told from a chain before it. */
function splitSegmentsWithOps(cmd) {
  if (shellReading) return shellReadingSplit(cmd, "|&;\n");
  const out = [];
  let buf = "";
  let quote = null;
  for (const ch of String(cmd)) {
    if (quote) { buf += ch; if (ch === quote) quote = null; continue; }
    if (ch === '"' || ch === "'") { quote = ch; buf += ch; continue; }
    if (ch === "|" || ch === "&" || ch === ";" || ch === "\n") {
      if (buf.trim()) out.push({ seg: buf.trim(), op: ch });
      buf = "";
      continue;
    }
    buf += ch;
  }
  if (buf.trim()) out.push({ seg: buf.trim(), op: "" });
  return out;
}

function unquote(t) { return String(t).replace(/^(['"])(.*)\1$/, "$2"); }
function toCount(v) { if (v === null || v === undefined || v === "") return null; const n = Number(v); return Number.isFinite(n) && n >= 0 ? Math.floor(n) : null; }

/** head/tail line limits: -N, -nN, -n N, --lines=N, --lines N. Byte ranges
 *  (-c) and follow (-f) are targeted by construction. */
function dumpArgs(bin, args) {
  let limit = null;
  let targeted = false;
  const paths = [];
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a === "--") { for (const rest of args.slice(i + 1)) paths.push(unquote(rest)); break; }
    if (!a.startsWith("-") || a === "-") { paths.push(unquote(a)); continue; }
    if (bin === "head" || bin === "tail") {
      let m;
      if ((m = a.match(/^-(\d+)$/))) { limit = toCount(m[1]); continue; }
      if ((m = a.match(/^-n\+?(\d+)$/))) { limit = toCount(m[1]); continue; }
      if ((m = a.match(/^--lines=\+?(\d+)$/))) { limit = toCount(m[1]); continue; }
      if (a === "-n" || a === "--lines") { limit = toCount(String(args[i + 1] || "").replace(/^\+/, "")); i++; continue; }
      if (a === "-c" || a === "--bytes") { targeted = true; i++; continue; }
      if (/^-c\d+$/.test(a) || /^--bytes=/.test(a)) { targeted = true; continue; }
      if (a === "-f" || a === "-F" || a === "--follow") { targeted = true; continue; }
    }
    if (bin === "bat" || bin === "batcat") {
      let m;
      if ((m = a.match(/^(?:-r|--line-range)=?(\d+):(\d+)$/))) { limit = Math.max(0, toCount(m[2]) - toCount(m[1]) + 1); continue; }
      if (a === "-r" || a === "--line-range") { const r = String(args[i + 1] || "").match(/^(\d+):(\d+)$/); if (r) limit = Math.max(0, toCount(r[2]) - toCount(r[1]) + 1); i++; continue; }
    }
  }
  // head/tail with no explicit count print 10 lines.
  if ((bin === "head" || bin === "tail") && limit === null && !targeted) limit = 10;
  return { limit, targeted, paths };
}

/**
 * What would this call pull into context? Returns null when the call is not
 * a whole-file read, else { via, paths, offset, limit, targeted }:
 *   via      "Read" | "Bash.cat" | "Bash.head" | …
 *   paths    files the dispatcher should size
 *   offset   1-based start line (Read) — lines before it are not read
 *   limit    max lines read, or null for "to the end"
 *   targeted true when the shape is already narrow (byte-ranged, followed);
 *            the guard never blocks these
 */
export function readIntent(toolName, toolInput) {
  const name = String(toolName || "");
  const input = typeof toolInput === "string" ? safeParse(toolInput) : (toolInput || {});

  if (name === "Read" || name === "read_file") {
    const path = input.file_path || input.path || input.target_file || "";
    if (!path) return null;
    const offset = toCount(input.offset);
    const limit = toCount(input.limit);
    return { via: "Read", paths: [String(path)], offset: offset && offset > 0 ? offset : null, limit: limit && limit > 0 ? limit : null, targeted: false };
  }

  if (name === "Bash" || name === "run_terminal_cmd" || name === "shell") {
    const raw = input.command || input.cmd || "";
    const cmd = Array.isArray(raw) ? raw.map(String).join(" ") : String(raw);
    if (!cmd.trim()) return null;
    for (const { seg, op } of splitSegmentsWithOps(cmd)) {
      const { bin, args } = parseCommand(seg);
      if (!DUMP_BINS.has(bin)) continue;
      if (op === "|") continue;                       // dump feeds a filter — targeted
      if (/(^|[^\\])>/.test(seg)) continue;            // redirected to a file — never enters context
      const { limit, targeted, paths } = dumpArgs(bin, args);
      const files = paths.filter((p) => p && p !== "-");
      if (!files.length) continue;                    // reads stdin
      return { via: `Bash.${bin}`, paths: files, offset: null, limit, targeted };
    }
    return null;
  }
  return null;
}

const GUARD_MODES = new Set(["off", "shadow", "enforce"]);

/**
 * Size a read against the guard. `files` maps path → { lines, bytes } as the
 * dispatcher measured them (unmeasured paths are skipped — the tool surfaces
 * its own not-found error). Returns null when nothing applies, else
 * { mode, action, lines, effectiveLines, estTokens, maxLines, paths, via, guidance }.
 */
export function contextGuard(intent, files, guard) {
  if (!intent || !guard || typeof guard !== "object") return null;
  const mode = GUARD_MODES.has(guard.mode) ? guard.mode : "off";
  if (mode === "off") return null;
  const maxLines = toCount(guard.maxLines);
  if (!maxLines) return null;
  if (intent.targeted) return null;
  const known = intent.paths.map((p) => [p, files && files[p]]).filter(([, f]) => f && Number.isFinite(f.lines));
  if (!known.length) return null;
  let lines = 0, effectiveLines = 0, bytes = 0;
  for (const [, f] of known) {
    lines += f.lines;
    let eff = f.lines;
    if (intent.offset) eff = Math.max(0, eff - (intent.offset - 1));
    if (intent.limit !== null && intent.limit !== undefined) eff = Math.min(eff, intent.limit);
    effectiveLines += eff;
    bytes += Number.isFinite(f.bytes) ? f.bytes : 0;
  }
  if (effectiveLines <= maxLines) return null;
  const avgBytesPerLine = lines > 0 && bytes > 0 ? bytes / lines : 40;
  const estTokens = Math.round((effectiveLines * avgBytesPerLine) / 4);
  const action = guard.action === "ask" ? "ask" : "deny";
  return { mode, action, lines, effectiveLines, estTokens, maxLines, paths: known.map(([p]) => p), via: intent.via,
           guidance: typeof guard.guidance === "string" && guard.guidance.trim() ? guard.guidance.trim() : "" };
}

/** Default steer, per harness. A block always names the sanctioned path. */
export function contextGuardSteer(harness) {
  if (harness === "codex") {
    return "Read just the section you need (sed -n 'START,ENDp' FILE, or grep -n PATTERN FILE), or send the whole-file read to a subagent so it stays out of this context.";
  }
  return "Read just the section you need (offset/limit, or grep for the symbol), or hand the whole-file read to a subagent so it stays out of this context.";
}

/**
 * Walk a dotted key from most-specific to least, e.g.
 * "Bash.curl.api.github.com" → [..., "Bash.curl", "Bash"].
 */
export function candidates(key) {
  const parts = String(key).split(".");
  const out = [];
  for (let i = parts.length; i >= 1; i--) out.push(parts.slice(0, i).join("."));
  return out;
}

const VALID = new Set(["allow", "ask", "deny"]);
// ── Destructive floor (ask-level) ──
// One rung below the hardline floor: things a human always wants to be asked
// about, in every mode — a force push, destructive SQL handed to a database
// client, a remote download piped into a shell, a recursive delete outside
// the working directory. Never a deny; a policy deny still wins. Scans what
// will EXECUTE, not what appears: a heredoc body written to a file and quoted
// prose cannot fire it, and the SQL a client is handed is read in every
// spelling (flag, positional, here-string, heredoc, piped literal). Same
// rules and fixtures as the gateway's floor, so an offline call and a
// governed call agree.

const INTERPRETER_BINS = new Set(["sh", "bash", "zsh", "dash", "ksh", "psql", "pgcli", "mysql", "mariadb", "mycli",
  "sqlite3", "sqlite", "duckdb", "clickhouse-client", "sqlcmd", "python", "python3", "node", "perl", "ruby", "php", "osascript"]);
const HEREDOC_RE = /<<(?!<)-?\s*(?:"([A-Za-z_][\w-]*)"|'([A-Za-z_][\w-]*)'|\\?([A-Za-z_][\w-]*))/;

/** Drop the bodies of heredocs whose consumer does not execute them
 *  (`cat > f <<'EOF'`, `tee`, `gh … --body-file -`). Bodies fed to a shell,
 *  SQL client, or interpreter stay. An unquoted delimiter still expands
 *  `$( … )` in the body, so those substitutions are kept in its place. */
export function stripDataHeredocs(cmd) {
  const s = String(cmd);
  if (!s.includes("<<")) return s;
  const lines = s.split("\n");
  const out = [];
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const m = line.match(HEREDOC_RE);
    if (!m) { out.push(line); continue; }
    const delim = m[1] ?? m[2] ?? m[3];
    const quoted = m[1] !== undefined || m[2] !== undefined || m[0].includes("\\");
    let end = lines.length;
    for (let j = i + 1; j < lines.length; j++) if (lines[j].trim() === delim) { end = j; break; }
    const body = lines.slice(i + 1, end);
    out.push(line);
    const { bin, args } = parseCommand(line.slice(0, m.index));
    const shellDashC = isShellBin(bin) && args.some((a) => /^-[a-z]*c[a-z]*$/i.test(a));
    if (INTERPRETER_BINS.has(bin) && !shellDashC) out.push(...body);
    else if (!quoted) { const subs = body.join("\n").match(/\$\([^)]*\)|`[^`]*`/g); if (subs) out.push(subs.join(" ")); }
    if (end < lines.length) out.push(lines[end]);
    i = end;
  }
  return out.join("\n");
}

const SQL_CLIENTS = {
  psql: { opts: ["-c", "--command"] }, pgcli: { opts: ["-c", "--command"] },
  mysql: { opts: ["-e", "--execute"] }, mariadb: { opts: ["-e", "--execute"] }, mycli: { opts: ["-e", "--execute"] },
  sqlite3: { opts: ["-cmd"], pos: 1 }, sqlite: { opts: ["-cmd"], pos: 1 },
  duckdb: { opts: ["-c", "-s", "--command"], pos: 1 },
  "clickhouse-client": { opts: ["-q", "--query"] }, sqlcmd: { opts: ["-Q", "-q"] },
};

/** "drop" | "truncate" | "delete" (DELETE with no WHERE) | null. */
export function sqlStatementKind(sql) {
  const s = String(sql).replace(/--[^\n]*/g, " ").replace(/\/\*[\s\S]*?\*\//g, " ");
  if (/\bDROP\s+(?:TABLE|DATABASE|SCHEMA|INDEX|VIEW|SEQUENCE|USER|ROLE)\b/i.test(s)) return "drop";
  if (/\bTRUNCATE\b/i.test(s)) return "truncate";
  for (const st of s.split(";")) if (/\bDELETE\s+FROM\b/i.test(st) && !/\bWHERE\b/i.test(st)) return "delete";
  return null;
}

/** Every SQL statement a command hands to a database client. Text that is
 *  not handed to a client (`echo "DROP …"`, a grep pattern) is not SQL. */
export function sqlPayloads(cmd) {
  const out = [];
  const text = stripDataHeredocs(cmd);
  const segs = splitSegmentsWithOps(text);
  for (let i = 0; i < segs.length; i++) {
    const { bin, args } = parseCommand(segs[i].seg);
    const spec = SQL_CLIENTS[bin];
    if (!spec) continue;
    const positionals = [];
    for (let k = 0; k < args.length; k++) {
      const a = args[k];
      let matched = false;
      for (const opt of spec.opts) {
        if (a === opt) { if (args[k + 1] !== undefined) out.push(args[++k]); matched = true; break; }
        if (a.startsWith(`${opt}=`)) { out.push(a.slice(opt.length + 1)); matched = true; break; }
        if (opt.length === 2 && !a.startsWith("--") && a.startsWith(opt) && a.length > 2) { out.push(a.slice(2)); matched = true; break; }
      }
      if (matched) continue;
      if (a.startsWith("<<<")) { const rest = a.slice(3) || args[++k] || ""; if (rest) out.push(rest); continue; }
      if (a.startsWith("<<")) continue; // heredoc marker; body handled below
      if (!a.startsWith("-")) positionals.push(a);
    }
    if (spec.pos !== undefined) out.push(...positionals.slice(spec.pos));
    // A literal producer piped in: `echo "TRUNCATE t" | psql db`.
    if (i > 0 && segs[i - 1].op === "|") {
      const p = parseCommand(segs[i - 1].seg);
      if (p.bin === "echo" || p.bin === "printf") {
        const lit = p.args.filter((x) => !x.startsWith("-")).join(" ");
        if (lit) out.push(lit);
      }
    }
  }
  // Heredoc bodies fed to a client (kept verbatim by stripDataHeredocs).
  const lines = text.split("\n");
  for (let i = 0; i < lines.length; i++) {
    const m = lines[i].match(HEREDOC_RE);
    if (!m) continue;
    if (!SQL_CLIENTS[parseCommand(lines[i].slice(0, m.index)).bin]) continue;
    const delim = m[1] ?? m[2] ?? m[3];
    const body = [];
    for (let j = i + 1; j < lines.length && lines[j].trim() !== delim; j++) body.push(lines[j]);
    if (body.length) out.push(body.join("\n"));
  }
  return out.map((x) => x.trim()).filter(Boolean);
}

// Every force spelling is held. The lease forms replace what was on the
// branch just as the plain flag does; a lease only refuses when the remote
// moved since the last fetch. Git's negated forms start with `--no-` and
// match no alternative. `+main` forces as surely as `+main:main`.
const FORCE_FLAG = String.raw`(?:--force\b|-[a-eg-zA-Z]*f[a-zA-Z]*(?=\s|$)|\+[^\s:]+(?::|(?=\s|$)))`;
const FORCE_FLAG_RE = new RegExp(String.raw`\s${FORCE_FLAG}`);
const FORCE_FLAG_NEXT_LINE_RE = new RegExp(String.raw`\n${FORCE_FLAG}`, "y");

/** `git … push … <force flag>` inside one run between `| ; &` and newlines.
 *  The first `git` and the first `push` after it leave the most text for the
 *  flag, so one probe per run decides it and the scan stays linear. A flag
 *  that opens the next line counts too, as it always has. */
function forcePushIn(text) {
  let end = -1;
  for (const run of text.split(/[|;&\n]/)) {
    end += run.length + 1;   // index of the separator that closed this run
    const g = /\bgit\b/.exec(run);
    if (!g) continue;
    const push = /\bpush\b/g;
    push.lastIndex = g.index + 3;
    const p = push.exec(run);
    if (!p) continue;
    if (FORCE_FLAG_RE.test(run.slice(p.index + 4))) return true;
    FORCE_FLAG_NEXT_LINE_RE.lastIndex = end;
    if (FORCE_FLAG_NEXT_LINE_RE.test(text)) return true;
  }
  return false;
}

/** Masked text with its quote characters deleted, the way the shell hands the
 *  words to git: `"--force"` and `--"force"` become `--force`, `"+"main`
 *  becomes `+main`. Quotes pair as in maskQuotedProse, so prose spans, empty
 *  by now, stay empty. A `| ; &` inside a span is not a separator to the
 *  shell and becomes `_`, so it cannot end the run. A quote that never closes
 *  is dropped and the rest kept as written. One pass, linear. */
function dropQuotes(masked) {
  let out = "";
  let from = 0;
  if (shellReading) {
    for (const [start, end, kind] of quoteSpans(masked)) {
      if (kind !== "'" && kind !== '"') continue;
      out += masked.slice(from, start).replace(/['"]/g, "");
      out += masked.slice(start + 1, end).replace(/[|;&\n]/g, "_");
      from = end + 1;
    }
    return out + masked.slice(from).replace(/['"]/g, "");
  }
  for (let i = 0; i < masked.length; i++) {
    const ch = masked[i];
    if (ch !== "'" && ch !== '"') continue;
    let j = i + 1;
    while (j < masked.length && !(masked[j] === ch && masked[j - 1] !== "\\")) j++;
    out += masked.slice(from, i);
    from = i + 1;
    if (j >= masked.length) break;
    out += masked.slice(i + 1, j).replace(/[|;&\n]/g, "_");
    from = j + 1;
    i = j;
  }
  return out + masked.slice(from);
}

/** A force push in the masked text as written, or in the same text with the
 *  quote characters deleted. The second reading is added to the first, so it
 *  can only add an ask. */
function isForcePush(masked) {
  if (forcePushIn(masked)) return true;
  const bare = dropQuotes(masked);
  return bare !== masked && forcePushIn(bare);
}

const DOWNLOADER_RE = /\b(?:curl|wget)\b/;
const SHELL_AFTER_PIPE_RE = /^(?:sudo\s+(?:-\S+\s+)*)?(?:\S*\/)?(?!ssh\b)[a-z]{0,3}sh\b/;
const SHELL_AFTER_PIPE_WINDOW = 512;

/** `curl|wget …` in the run that ends at a `|`, and a shell right after it.
 *  Each run is read once, then the text after its pipe: any whitespace, and
 *  a bounded window from the first word, so the scan stays linear on a long
 *  line. Accepted limit: a shell behind more than 512 characters of `sudo`
 *  flags or path is not seen. */
function pipesToShell(masked) {
  let start = 0;
  for (const m of masked.matchAll(/[|;&\n]/g)) {
    if (m[0] === "|" && DOWNLOADER_RE.test(masked.slice(start, m.index))) {
      let word = m.index + 1;
      while (word < masked.length && /\s/.test(masked[word])) word++;
      if (SHELL_AFTER_PIPE_RE.test(masked.slice(word, word + SHELL_AFTER_PIPE_WINDOW))) return true;
    }
    start = m.index + 1;
  }
  return false;
}
const SHELL_OF_DOWNLOAD_RE = /\b(?!ssh\b)[a-z]{0,3}sh\s+(?:-[a-zA-Z]+\s+)*(?:-c\s+["']?\$\(\s*(?:curl|wget)\b|<\s*<?\s*\(\s*(?:curl|wget)\b)/;
const TMP_PATH_RE = /^(?:\/tmp|\/private\/tmp|\/var\/folders|\/var\/tmp|\$\{?TMPDIR\}?)(?:\/|$)/;

/** `rm -r` whose target is absolute, home-relative, parent-relative, or a
 *  variable — anything the working directory does not contain. */
function recursiveDeleteOutsideCwd(text, cwd) {
  const base = cwd ? String(cwd).replace(/\/+$/, "") : null;
  for (const seg of splitSegments(text)) {
    const { bin, args } = parseCommand(seg);
    if (bin !== "rm" || !hasShortOrLongFlag(args, "r", "recursive")) continue;
    for (const raw of args) {
      if (raw === "--" || raw.startsWith("-")) continue;
      const p = raw.replace(/^\$\{?HOME\}?(?=\/|$)/, "~");
      if (TMP_PATH_RE.test(p)) continue;
      if (p.startsWith("$")) return "recursive delete of a variable-named path";
      if (p.startsWith("/") || p.startsWith("~")) {
        if (base && (p === base || p.startsWith(`${base}/`))) continue;
        return `recursive delete outside the working directory: ${p}`;
      }
      if (/^\.\.(?:\/|$)/.test(p)) return `recursive delete outside the working directory: ${p}`;
    }
  }
  return null;
}

/**
 * The ask-level floor. Returns a reason a human must be asked, or null.
 * @param context { cwd?: string } — the caller's working directory when known
 */
export function destructiveFloor(toolName, toolInput, context) {
  const name = String(toolName || "");
  if (name !== "Bash" && name !== "run_terminal_cmd" && name !== "shell") return null;
  const input = typeof toolInput === "string" ? safeParse(toolInput) : (toolInput || {});
  const cmd = String(input.command || input.cmd || "");
  if (!cmd) return null;
  return underBothReadings(cmd, (c) => destructiveScan(c, context));
}

function destructiveScan(cmd, context) {
  const joined = joinContinuations(stripDataHeredocs(cmd));
  const readings = joined === cmd ? [cmd] : [cmd, joined];
  for (const p of readings.flatMap(sqlPayloads)) {
    const k = sqlStatementKind(p);
    if (k) return `destructive SQL (${k}): ${p.replace(/\s+/g, " ").slice(0, 120)}`;
  }
  // The command, plus every string it hands to another shell (`bash -c …`,
  // `eval …`), each scanned on its own, as written and with continued lines
  // joined, so the join can only add an ask.
  const texts = [cmd];
  for (const seg of readings.flatMap(splitSegments)) {
    const { bin, args } = parseCommand(seg);
    const inner = innerShellCommand(bin, args);
    if (inner) texts.push(inner);
  }
  for (const t of new Set(texts.flatMap((x) => [x, joinContinuations(stripDataHeredocs(x))]))) {
    const stripped = stripDataHeredocs(t);
    const masked = maskQuotedProse(stripped);
    if (isForcePush(masked)) return "force-pushes over shared git history";
    if (pipesToShell(masked) || SHELL_OF_DOWNLOAD_RE.test(t)) return "pipes a remote download into a shell";
    const rm = recursiveDeleteOutsideCwd(stripped, context && context.cwd);
    if (rm) return rm;
  }
  return null;
}

/** Blank quoted spans that contain whitespace — prose, not commands — in
 *  one left-to-right scan that pairs quotes the way the shell does. The
 *  global-regex version paired a CLOSING quote with the next opening one:
 *  in `A="x"; rm -rf "/"` it masked `; rm -rf ` as prose and the command
 *  between two short quoted arguments vanished from the floor's view.
 */
export function maskQuotedProse(s) {
  let out = "";
  if (shellReading) {
    let from = 0;
    for (const [start, end, kind] of quoteSpans(s)) {
      if (kind !== "'" && kind !== '"') continue;
      if (!/\s/.test(s.slice(start + 1, end))) continue;
      out += s.slice(from, start) + kind + kind;
      from = end + 1;
    }
    return out + s.slice(from);
  }
  for (let i = 0; i < s.length; ) {
    const ch = s[i];
    if (ch !== "'" && ch !== '"') { out += ch; i++; continue; }
    let j = i + 1;
    while (j < s.length && !(s[j] === ch && s[j - 1] !== "\\")) j++;
    const inner = s.slice(i + 1, j);
    if (j >= s.length) { out += ch + inner; break; }
    out += /\s/.test(inner) ? ch + ch : ch + inner + ch;
    i = j + 1;
  }
  return out;
}

// ── Uninstall floor (ask-level) ─────────────
// Easy for the human, not for the agent. A human typing `acp-uninstall` in
// a terminal never passes through this hook. An AGENT removing ACP asks —
// and the OFFLINE floor is the one that matters most here: an outage, or
// deleting the key first, must not be the uninstall path. Three shapes:
//   (a) the sanctioned uninstaller: `acp-uninstall` / `acp-uninstall.cmd`
//       in command position, or a shell/pwsh running the cached copy;
//   (b) fetching the hosted uninstaller (curl/wget/irm/iwr/Invoke-*);
//   (c) a recursive delete aimed at `.acp`, or at a VARIABLE in a payload
//       that also names `.acp` — the 2026-09-17 removal bound the path two
//       statements earlier (`$acp = Join-Path $env:USERPROFILE '.acp'`)
//       and deleted `$acp`; no per-segment verb+path rule can see that.
// Same fixtures as the gateway's floor, so an offline call and a governed
// call agree.

// Mirrors the gateway's classifier: same regexes, same
// per-statement variable rule, so an offline call and a governed call agree.
const UNINSTALL_WRAPPER = String.raw`(?:(?:sudo|doas|env|nice|nohup|setsid|stdbuf|timeout|time|command|builtin)\s+(?:-\S+\s+)*)*`;
// `command acp-uninstall`, `npx acp-uninstall`, and a QUOTED full path
// (`"$HOME/.acp/bin/acp-uninstall"`) are still the uninstaller in command position.
const UNINSTALL_CMD_RE = new RegExp(
  String.raw`(?:^|[;&|]\s*|\$\(\s*)${UNINSTALL_WRAPPER}(?:(?:npx|pnpx|bunx)\s+(?:-\S+\s+)*)?['"]?(?:\S*[/\\])?acp-uninstall(?:\.cmd)?(?=['"\s;&|)]|$)`,
  "m",
);
// The cached uninstaller run by a launcher (`bash …`, `bash < …`, `source …`,
// `. …`, PowerShell's `& "…\uninstall.ps1"`) …
const UNINSTALL_SCRIPT_RE = new RegExp(
  String.raw`(?:^|[;&|]\s*|\$\(\s*)${UNINSTALL_WRAPPER}(?:(?:(?:ba|z|da|k)?sh|pwsh|powershell)(?:\.exe)?\b|source\b|\.(?=\s)|&(?=\s))[^\n;|&]*?[/\\]\.acp[/\\]uninstall\.(?:sh|ps1)\b`,
  "im",
);
// … or executed directly (`~/.acp/uninstall.sh`).
const UNINSTALL_SCRIPT_DIRECT_RE = /(?:^|[;&|]\s*|\$\(\s*)['"]?\S*[/\\]\.acp[/\\]uninstall\.(?:sh|ps1)\b/im;
const UNINSTALL_FETCHER_RE = /\b(?:curl|wget|irm|iwr|Invoke-WebRequest|Invoke-RestMethod)\b/i;
const UNINSTALL_URL_RE = /agenticcontrolplane\.com\/uninstall\.(?:sh|ps1)\b/gi;
/** A download command, then the uninstaller's address, on one line. The first
 *  command and the last address decide it, so a long line is read once. */
function fetchesUninstaller(text) {
  for (const line of text.split("\n")) {
    let url = -1;
    for (const m of line.matchAll(UNINSTALL_URL_RE)) url = m.index;
    const cmd = url < 0 ? null : UNINSTALL_FETCHER_RE.exec(line);
    if (cmd && cmd.index + cmd[0].length <= url) return true;
  }
  return false;
}
// `find ~/.acp -delete` / `find ~ -name .acp -exec rm -rf {} +`.
const FIND_DELETE_RE = /\bfind\b[^\n;|&]*?[\s'"/\\]\.acp(?![\w.-])[^\n;|&]*?\s(?:-delete\b|-exec\s+(?:\S*[/\\])?(?:rm|rmdir|unlink)\b)/i;
// Inline scripts are quoted spans with whitespace (blanked by the prose
// mask): scan the RAW literal for a tree-delete call naming .acp.
const SCRIPT_LITERAL_RE = /\b(?:python\d?(?:\.\d+)?|node|ruby|perl)\b[^\n]*?\s-[a-zA-Z]*[ce]\s+(['"])([\s\S]*?)\1/gi;
const SCRIPT_DELETE_CALL_RE = /\b(?:rmtree|rmSync|rmdirSync|rm_rf|rm_r|remove_tree|rimraf|removeSync|remove_dir_all)\b/;
const SCRIPT_ACP_RE = /[/\\'"]\.acp(?![\w.-])/;
// Turning the plugin off is the other exit.
const PLUGIN_DISABLE_RE = new RegExp(
  String.raw`(?:^|[;&|]\s*|\$\(\s*)${UNINSTALL_WRAPPER}(?:\S*[/\\])?claude(?:\.cmd|\.exe)?\s+plugins?\s+(?:disable|uninstall|remove|rm)\b[^\n;|&]*?(?:\s|['"])(?:agentic-control-plane|acp)(?![\w-])`,
  "im",
);
// Any recursive-delete statement, POSIX / PowerShell / cmd.exe (`rd /s`).
const RECURSIVE_DELETE_RE = /\b(?:remove-item|ri|rm|del|erase|rd|rmdir)\b([^\n;|&]*)/gi;
const RECURSE_FLAG_RE = /\s(?:-(?!force\b)(?:recurse|[a-z]{0,3}r[a-z]{0,3})|\/s)(?=\s|$)/i;
const VAR_OPERAND_RE = /(?:^|\s|\(|["'])(?:\$(?:\{|env:|[A-Za-z_])|%[A-Za-z_]\w*%)/;
// `.acp` as a path component: NOT continued by a name character, so
// `.acp;` / `.acp&` / `.acp,` are the dir; `.acpx`, `.acp-cache` are not.
const ACP_DIR_MENTION_RE = /(?:^|[\s\\/'"(=])\.acp(?![\w.-])/m;
const SEGMENT_SPLIT_RE = /(\n|;|&&|\|\||\||&)/;
const ASSIGN_RE = /(?:^|[\s(;{])(?:(?:export|declare|local|readonly|typeset|set)\s+(?:-\w+\s+)*)?\$?(?:env:)?([A-Za-z_]\w*)\s*=(?!=)/gi;
const LOOP_BIND_RE = /\b(?:for|foreach)\s*\(?\s*\$?([A-Za-z_]\w*)\s+in\b/gi;
const VAR_REF_RE = /\$\{?(?:env:)?([A-Za-z_]\w*)|%([A-Za-z_]\w*)%/g;
const PS_SHAPE_RE = /\$env:[A-Za-z_]\w*|\[[A-Za-z][\w.]*\]::|\s-ErrorAction\b|\b(?:Join-Path|Remove-Item|Write-Host|Test-Path|Get-ChildItem|Get-Content|Set-Content|Out-File|New-Item|Copy-Item|Move-Item|Invoke-WebRequest|Invoke-RestMethod|Invoke-Expression|Start-Process)\b/i;
// PowerShell's `-Command`/`-c` string is a launder the same way `sh -c` is.
const PWSH_COMMAND_RE = /\b(?:powershell|pwsh)(?:\.exe)?\b[^'"\n;|&]*?\s-(?:c|command)\s+(['"])([\s\S]*?)\1/gi;

/** Drop `# …` comments (a `#` at line start or after whitespace). Apply
 *  AFTER the quote mask so a `#` inside a short quoted operand survives. */
export function stripShellComments(s) {
  return s.includes("#") ? s.replace(/(^|\s)#[^\n]*/g, "$1") : s;
}

function referencesVar(text, names) {
  if (!names.size) return false;
  VAR_REF_RE.lastIndex = 0;
  let m;
  while ((m = VAR_REF_RE.exec(text)) !== null) {
    if (names.has((m[1] || m[2] || "").toLowerCase())) return true;
  }
  return false;
}

/** The variable rule, per statement: a recursive delete of `$var` fires only
 *  when its OWN segment names `.acp`, or `$var` was bound to a `.acp` path in
 *  an earlier segment, or the operand arrives by pipeline from a segment
 *  that names `.acp`. */
function recursiveDeleteOfAcp(masked) {
  const parts = masked.split(SEGMENT_SPLIT_RE);
  const acpVars = new Set();
  let prevMentions = false;
  for (let i = 0; i < parts.length; i += 2) {
    const seg = parts[i];
    const sep = i > 0 ? parts[i - 1] : "";
    const mentions = ACP_DIR_MENTION_RE.test(seg) || referencesVar(seg, acpVars);
    if (mentions) {
      let b;
      ASSIGN_RE.lastIndex = 0;
      while ((b = ASSIGN_RE.exec(seg)) !== null) acpVars.add(b[1].toLowerCase());
      LOOP_BIND_RE.lastIndex = 0;
      while ((b = LOOP_BIND_RE.exec(seg)) !== null) acpVars.add(b[1].toLowerCase());
    }
    const piped = sep === "|" && prevMentions;
    prevMentions = mentions;
    RECURSIVE_DELETE_RE.lastIndex = 0;
    let m;
    while ((m = RECURSIVE_DELETE_RE.exec(seg)) !== null) {
      const args = m[1] || "";
      if (!RECURSE_FLAG_RE.test(args)) continue;
      if (ACP_DIR_MENTION_RE.test(args) || piped) return true;
      if (VAR_OPERAND_RE.test(args) && (mentions || referencesVar(args, acpVars))) return true;
    }
  }
  return false;
}

/** Ask-level floor for an agent-initiated ACP removal: the label, or null. */
export function uninstallFloor(toolName, toolInput) {
  const name = String(toolName || "");
  if (name !== "Bash" && name !== "run_terminal_cmd" && name !== "shell") return null;
  const input = typeof toolInput === "string" ? safeParse(toolInput) : (toolInput || {});
  const cmd = String(input.command || input.cmd || "");
  if (!cmd) return null;
  return underBothReadings(cmd, uninstallScan);
}

function uninstallScan(cmd) {
  const joined = joinContinuations(stripDataHeredocs(cmd));
  const readings = joined === cmd ? [cmd] : [cmd, joined];
  const texts = [...readings];
  for (const seg of readings.flatMap(splitSegments)) {
    const { bin, args } = parseCommand(seg);
    const inner = innerShellCommand(bin, args);
    if (inner) texts.push(inner, joinContinuations(inner));
  }
  let m;
  PWSH_COMMAND_RE.lastIndex = 0;
  while ((m = PWSH_COMMAND_RE.exec(cmd)) !== null) texts.push(m[2]);
  // Heredoc bodies and comments do not make a line PowerShell.
  const pwsh = PS_SHAPE_RE.test(stripShellComments(maskQuotedProse(stripDataHeredocs(cmd))));
  for (const t of texts) {
    const masked = stripShellComments(maskQuotedProse(stripDataHeredocs(t)));
    if (UNINSTALL_CMD_RE.test(masked) || UNINSTALL_SCRIPT_RE.test(masked) || UNINSTALL_SCRIPT_DIRECT_RE.test(masked)) {
      return "runs the ACP uninstaller";
    }
    if (fetchesUninstaller(masked)) return "fetches the ACP uninstaller";
    if (PLUGIN_DISABLE_RE.test(masked)) return "disables the ACP plugin";
    if (FIND_DELETE_RE.test(masked) || recursiveDeleteOfAcp(masked)) {
      return `removes the ACP directory (${pwsh ? "PowerShell" : "shell"})`;
    }
    SCRIPT_LITERAL_RE.lastIndex = 0;
    let s;
    while ((s = SCRIPT_LITERAL_RE.exec(t)) !== null) {
      if (SCRIPT_DELETE_CALL_RE.test(s[2]) && SCRIPT_ACP_RE.test(s[2])) return "removes the ACP directory (script)";
    }
  }
  return null;
}

const SEVERITY = { allow: 0, ask: 1, deny: 2 };

/**
 * Decide a tool call locally.
 * @param policy { default: "allow"|"ask"|"deny", rules: { [key]: "allow"|"ask"|"deny" },
 *                 contextGuard?: { maxLines, mode: "off"|"shadow"|"enforce", action?: "deny"|"ask", guidance? } }
 * @param context { files?: { [path]: { lines, bytes } }, harness?: string } — measured by the dispatcher
 * @returns { decision, reason, source, classified, contextGuard? }
 */
export function decide(toolName, toolInput, policy, context) {
  const floor = hardlineFloor(toolName, toolInput);
  if (floor) return { decision: "deny", reason: floor, source: "hardline", classified: classifyTool(toolName, toolInput) };

  const key = classifyTool(toolName, toolInput);
  const rules = (policy && policy.rules) || {};

  // Context guard: a sized read over the line ceiling. Enforce → deny/ask
  // with the steer; shadow → decide as usual, but carry what would have
  // happened (and the tokens it would have kept out of context) so the
  // audit line records it.
  const guard = contextGuard(readIntent(toolName, toolInput), context && context.files, policy && policy.contextGuard);
  if (guard && guard.mode === "enforce") {
    const steer = guard.guidance || contextGuardSteer(context && context.harness);
    return { decision: guard.action, source: "context-guard", classified: key, contextGuard: guard,
             reason: `whole-file read of ${guard.effectiveLines} lines (ceiling ${guard.maxLines}; ~${guard.estTokens} tokens into context). ${steer}` };
  }
  const shadow = guard && guard.mode === "shadow" ? guard : undefined;

  // EVERY unit of a compound command is policy-checked, and the strictest
  // matched rule wins (deny > ask > allow) — so `true && gcloud …` cannot
  // slip a gcloud rule behind a benign first segment.
  const units = bashUnits(toolName, toolInput);
  const keys = units && units.length ? [...new Set(units.map(unitKey))] : [key];
  let hit = null;
  for (const k of keys) {
    for (const cand of candidates(k)) {
      const r = rules[cand];
      if (VALID.has(r)) {
        if (!hit || SEVERITY[r] > SEVERITY[hit.r]) hit = { r, cand };
        break;
      }
    }
  }
  const result = hit
    ? { decision: hit.r, reason: `local policy: ${hit.cand} → ${hit.r}`, source: "policy", classified: key, contextGuard: shadow }
    : (() => {
        const def = VALID.has(policy && policy.default) ? policy.default : "allow";
        return { decision: def, reason: `local policy: default → ${def}`, source: "default", classified: key, contextGuard: shadow };
      })();

  // Uninstall floor: an agent removing ACP
  // asks, in every mode — a policy allow cannot loosen it. Checked before
  // the destructive floor so the human reads what is actually happening
  // ("removes ACP") rather than the generic shape ("pipes a download").
  if (result.decision === "allow") {
    const exit = uninstallFloor(toolName, toolInput);
    if (exit) {
      return { decision: "ask", reason: `uninstall floor: ${exit}`, source: "uninstall-floor", classified: key, contextGuard: shadow, floor: exit };
    }
  }
  // Destructive floor: tightens an allow to ask in every mode. A
  // policy deny or ask already stands; a policy allow cannot loosen it.
  if (result.decision === "allow") {
    const destructive = destructiveFloor(toolName, toolInput, context);
    if (destructive) {
      return { decision: "ask", reason: `destructive floor: ${destructive}`, source: "destructive-floor", classified: key, contextGuard: shadow, floor: destructive };
    }
  }
  return result;
}
DECIDE
chmod +x "$CONFIG_DIR/decide.mjs"

# ── Shared: write acp-session-summary (cloud mode only) ────────────────
# End-of-session line printed by the priced launchers (`claude-acp`,
# `codex-acp`): what the session cost + a deep link to its X-ray. Shared
# across clients so there's one source of truth for the runs-API call and
# the formatting; each launcher passes its own clientName prefix so the
# summary picks out ITS session, not another client's, from the same
# 6-hour window. Written here (before any per-client Step 1x block) so it
# exists regardless of which client ends up wiring a wrapper.
if [ "$LOCAL_MODE" = false ]; then
  mkdir -p "$CONFIG_DIR/bin"
  cat > "$CONFIG_DIR/bin/acp-session-summary" << 'SUMMARY'
#!/bin/sh
# ACP end-of-session summary — what the session cost + a deep link to its
# X-ray. Called by claude-acp / codex-acp on exit; silent on any failure.
# $1: clientName prefix to match this launcher's runs (defaults to
# claude-c for callers that don't pass one, i.e. claude-acp).
ACP_KEY="$(cat "$HOME/.acp/credentials" 2>/dev/null)"
[ -z "$ACP_KEY" ] && exit 0
export ACP_KEY
node -e '
const key = process.env.ACP_KEY;
const prefix = process.argv[1] || "claude-c";
fetch("https://api.agenticcontrolplane.com/api/v1/runs?window=6h", { headers: { Authorization: `Bearer ${key}` }, signal: AbortSignal.timeout(2500) })
  .then((r) => r.json())
  .then(({ runs }) => {
    const mine = (runs ?? []).filter((r) => (r.clientName ?? "").startsWith(prefix)).sort((a, b) => b.endMs - a.endMs)[0];
    if (!mine) return;
    const cost = mine.costCents >= 100 ? `$${(mine.costCents / 100).toFixed(2)}` : `${Math.round(mine.costCents * 10) / 10}¢`;
    const at = mine.byoAuth ? " @ API rates" : "";
    const parts = [`${mine.modelCalls} model call${mine.modelCalls === 1 ? "" : "s"}`, `${mine.toolCalls} tool call${mine.toolCalls === 1 ? "" : "s"}`];
    if (mine.costCents > 0) parts.push(`${cost}${at}`);
    if (mine.denies > 0) parts.push(`${mine.denies} denied`);
    console.log(`\n  ACP · session governed: ${parts.join(" · ")}`);
    // One advice line at the boundary — bias to silence. Fires only when
    // side-model calls (permission classifiers, titles, subagents on a model
    // other than this runs main loop) were a real share of model spend. Never
    // mid-stream, never a nag, never the backfire "refresh" tip.
    try {
      const st = (mine.steps || []).filter((s) => s.model);
      if (st.length >= 5) {
        const by = {};
        for (const s of st) { const b = (by[s.model] = by[s.model] || { loop: 0, cents: 0 }); if (s.kind === "loop") b.loop++; b.cents += s.costCents || 0; }
        const dom = Object.entries(by).sort((a, b) => (b[1].loop - a[1].loop) || (b[1].cents - a[1].cents))[0][0];
        const modelCents = st.reduce((a, s) => a + (s.costCents || 0), 0);
        const side = st.filter((s) => s.model !== dom);
        const sideCents = side.reduce((a, s) => a + (s.costCents || 0), 0);
        const share = modelCents > 0 ? sideCents / modelCents : 0;
        if (share >= 0.25 && sideCents >= 5) {
          const other = [...new Set(side.map((s) => s.model))][0];
          console.log(`  ↳ ${Math.round(share * 100)}% of model spend was side-calls (${other}) you did not invoke — cut them at cloud.agenticcontrolplane.com/cost`);
        }
      }
    } catch (e) { /* advice is best-effort — never break the summary */ }
    console.log(`  → https://cloud.agenticcontrolplane.com/sessions/${encodeURIComponent(mine.runKey)}\n`);
  })
  .catch(() => {});
' "${1:-claude-c}" 2>/dev/null
exit 0
SUMMARY
  chmod +x "$CONFIG_DIR/bin/acp-session-summary"

  # acp-update — refresh govern.mjs, every launcher, hook registration, and
  # directive block for harnesses already detected here, without repeating
  # device-flow login. Re-runs this same install.sh with --update, which
  # Step 2 (Authenticate) below short-circuits before any device code is
  # requested — ~/.acp/credentials is untouched. This is the command the
  # governance hook points people at once it can tell it's outdated.
  cat > "$CONFIG_DIR/bin/acp-update" << 'ACPUPDATE'
#!/bin/sh
# acp-update — refresh the ACP governance hook, launchers, and harness
# registrations in place. Never mints a key: no device flow, no prompts.
# Safe to run repeatedly. Docs: agenticcontrolplane.com
exec curl -sf https://agenticcontrolplane.com/install.sh | bash -s -- --update "$@"
ACPUPDATE
  chmod +x "$CONFIG_DIR/bin/acp-update"

  # acp — terminal controls for held calls. `acp holds` lists your pending
  # holds oldest first; `acp deny <code>` withdraws one. Deny only: a deny can
  # only stop a call, so it needs no proof a person is present. Approving
  # still needs a person (console, approval email, or Slack).
  cat > "$CONFIG_DIR/bin/acp" << 'ACPCLI'
#!/usr/bin/env node
// acp: terminal controls for ACP holds. Deny only: approving a hold needs a
// person (the console, the approval email, or Slack).
//
//   acp holds                       list your pending holds, oldest first
//   acp deny ACP-97F4 [reason...]   withdraw a hold by code or approval id
"use strict";
const { readFileSync } = require("node:fs");
const { homedir } = require("node:os");
const { join } = require("node:path");

const usage = "usage: acp holds | acp deny <ACP-XXXX|approval-id> [reason]";
const [cmd, target, ...rest] = process.argv.slice(2);
if (cmd !== "holds" && cmd !== "deny") { console.error(usage); process.exit(2); }

let key = "";
try { key = readFileSync(join(homedir(), ".acp", "credentials"), "utf8").trim(); } catch {}
if (!key) { console.error("acp: no ~/.acp/credentials. Run the ACP installer first."); process.exit(1); }

const base = (process.env.ACP_API_BASE || "https://api.agenticcontrolplane.com") + "/aarm/holds";
const headers = { Authorization: `Bearer ${key}`, "Content-Type": "application/json" };
const age = (s) => (s < 90 ? `${s}s` : s < 5400 ? `${Math.round(s / 60)}m` : `${Math.round(s / 3600)}h`);

async function call(url, init = {}) {
  const r = await fetch(url, { ...init, headers, signal: AbortSignal.timeout(10000) });
  let j = {};
  try { j = await r.json(); } catch {}
  if (!r.ok) { console.error(`acp: ${j.hint || j.error || `HTTP ${r.status}`}`); process.exit(1); }
  return j;
}

(async () => {
  if (cmd === "holds") {
    const j = await call(base);
    if (!j.holds || !j.holds.length) { console.log("No pending holds."); return; }
    for (const x of j.holds) {
      console.log(`${x.code}  ${age(x.age_seconds).padStart(4)}  ${String(x.tool).padEnd(10)} ${String(x.summary || "").slice(0, 80)}`);
    }
    console.log("Deny one: acp deny <code>. Approving needs a person: the console, the email, or Slack.");
    return;
  }
  if (!target) { console.error(usage); process.exit(2); }
  const body = /^[0-9a-f-]{36}$/i.test(target) ? { approval_id: target } : { code: target };
  if (rest.length) body.reason = rest.join(" ");
  const j = await call(`${base}/deny`, { method: "POST", body: JSON.stringify(body) });
  console.log(`Denied ${j.code || target}. The held call will not run.`);
})().catch((e) => { console.error(`acp: ${e.message}`); process.exit(1); });
ACPCLI
  chmod +x "$CONFIG_DIR/bin/acp"

  # acp-connect — finishes sign-in on this machine. Once the code has been
  # approved in the browser it collects the workspace key and saves it to
  # ~/.acp/credentials (0600). With no code waiting, or an expired one, it
  # asks for a new code, prints it and exits; it never waits on a code it
  # has only just shown. Run by absolute path (node ~/.acp/bin/acp-connect),
  # so it works before a new shell has picked up the PATH line. Node
  # built-ins and fetch only. The device code stays in a 0600 file beside
  # the credentials: never printed, never on a command line.
  cat > "$CONFIG_DIR/bin/acp-connect" << 'ACPCONNECT'
#!/usr/bin/env node
// acp-connect: finish connecting this machine to ACP after the approval in
// the browser. Safe to run again at any time.
//
//   exit 0  connected                  3  still waiting for approval
//        4  a new code was printed     1  ACP could not be reached
//   The last line of output is always ACP_STATUS=<state>.
//   ACP_CONNECT_WAIT=<seconds>  how long to wait for the approval
//                               (default 75, at most 80)
"use strict";
const fs = require("fs");
const os = require("os");
const path = require("path");
const { spawnSync } = require("child_process");

const ACP_DIR = path.resolve(__dirname, "..");
const CREDS = path.join(ACP_DIR, "credentials");
const PENDING = path.join(ACP_DIR, "pending-device.json");
const PROD = "https://api.agenticcontrolplane.com";
// The token request gets the longest limit: the server uses up the approval
// before it answers, so giving up early could lose an approved key. With the
// default wait the whole command still ends inside two minutes.
const CODE_TIMEOUT_MS = 10000;
const TOKEN_TIMEOUT_MS = 30000;
const AFTER_TIMEOUT_MS = 5000;
const CMD = process.env.ACP_INSTALL_VIA === "npx"
  ? "npx -y @agenticcontrolplane/install connect"
  : `node "${__filename}"`;

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
// Text from the server or the pending file, before it is printed or sent
// on: a string, bounded length, no control characters and no characters
// that break a line or reorder the text around them.
const clean = (v, max) => Array.from(typeof v === "string" ? v : "").filter((c) => { const n = c.codePointAt(0); return !(n < 32 || (n >= 127 && n <= 159) || n === 0x200e || n === 0x200f || (n >= 0x2028 && n <= 0x202e) || (n >= 0x2066 && n <= 0x2069)); }).join("").slice(0, max);
const isUserCode = (v) => typeof v === "string" && /^[A-Z0-9-]{4,16}$/.test(v);
// An address is shown only when it is a web address.
function webAddress(v) {
  try { const u = new URL(v); return u.protocol === "http:" || u.protocol === "https:" ? v : ""; } catch { return ""; }
}

function finish(code, status, lines) {
  process.stdout.write(lines.concat(`ACP_STATUS=${status}`).join("\n") + "\n", () => process.exit(code));
}
function unreachable() {
  finish(1, "error", ["Could not reach ACP. Your tools work as before.", `Try again:  ${CMD}`]);
}
function failed(why) {
  finish(1, "error", [why]);
}

// The same rule the hook applies to its own base: https on
// agenticcontrolplane.com or a subdomain of it, or this machine (127.0.0.1
// or localhost). The hostname is compared exactly, so
// http://127.0.0.1.example.com is refused.
function checkBase(v) {
  let u;
  try { u = new URL(v); } catch { return ""; }
  const h = u.hostname;
  const local = (u.protocol === "http:" || u.protocol === "https:") && (h === "127.0.0.1" || h === "localhost");
  const acp = u.protocol === "https:" && (h === "agenticcontrolplane.com" || h.endsWith(".agenticcontrolplane.com"));
  if (!local && !acp) return "";
  if (u.username || u.password) return "";
  return u.origin + u.pathname.replace(/\/+$/, "");
}

// Who is running this, with the same markers and order as the installer.
function whoRan() {
  const e = process.env;
  const ai = e.AI_AGENT || "";
  const agent = (name) => ({ ran_by: "agent", agent: name });
  if (e.CLAUDECODE === "1") return agent("claude-code");
  if (e.CODEX_THREAD_ID || e.CODEX_CI === "1") return agent("codex");
  if (e.OPENCODE === "1" || ai === "opencode") return agent("opencode");
  if (e.QWEN_CODE === "1") return agent("qwen-code");
  if (e.GEMINI_CLI === "1") return agent("gemini-cli");
  if (e.ANTIGRAVITY_AGENT === "1") return agent("agy");
  if (ai.startsWith("claude-code")) return agent("claude-code");
  if (e.AGENT === "1" || ai) return agent("other");
  try { fs.closeSync(fs.openSync("/dev/tty", "r")); return { ran_by: "person", agent: "none" }; } catch {}
  return { ran_by: "script", agent: "none" };
}

function waitSeconds() {
  const raw = process.env.ACP_CONNECT_WAIT;
  const n = Number(raw);
  return raw && Number.isFinite(n) ? Math.min(80, Math.max(0, n)) : 75;
}

function readKey() {
  try { return fs.readFileSync(CREDS, "utf8").trim(); } catch { return ""; }
}
function alreadyConnected() {
  try { fs.unlinkSync(PENDING); } catch {}
  finish(0, "connected", ["ACP is already connected on this machine."]);
}

function readPending() {
  let p;
  try { p = JSON.parse(fs.readFileSync(PENDING, "utf8")); } catch { return null; }
  if (!p || typeof p !== "object") return null;
  if (typeof p.device_code !== "string" || !p.device_code) return null;
  if (!isUserCode(p.user_code)) return null;
  if (!webAddress(clean(p.verification_uri_complete, 500))) return null;
  if (!Number.isFinite(p.expires_at_ms)) return null;
  return p;
}

// Created 0600, so the contents are never in a file anyone else can read.
function writePrivate(file, text) {
  try { fs.unlinkSync(file); } catch {}
  fs.writeFileSync(file, text, { mode: 0o600, flag: "wx" });
  try { fs.chmodSync(file, 0o600); } catch {}
}

// A redirect is an error: following one would send the body, which can
// hold the device code, to another address.
async function post(url, body, ms, key) {
  const headers = { "content-type": "application/json" };
  if (key) headers.Authorization = `Bearer ${key}`;
  const res = await fetch(url, { method: "POST", headers, body: JSON.stringify(body), redirect: "error", signal: AbortSignal.timeout(ms) });
  let data = null;
  try { data = await res.json(); } catch {}
  return { ok: res.ok, status: res.status, data: data && typeof data === "object" ? data : {} };
}

function expiresIn(atMs) {
  const n = Math.max(1, Math.ceil((atMs - Date.now()) / 60000));
  return `${n} ${n === 1 ? "minute" : "minutes"}`;
}
const installerOf = (p) => clean(p && p.installer, 16) || (process.platform === "win32" ? "ps1" : "sh");
// Answers typed in the installer, kept with the code until a key exists to
// send them with. Any other value is dropped.
function answersOf(p) {
  const out = {};
  if (p && (p.floor === "on" || p.floor === "off")) out.floor = p.floor;
  if (p && (p.enforcement === "enforce" || p.enforcement === "audit")) out.enforcement = p.enforcement;
  return out;
}

// Ask for a new code, keep it in the pending file, show it and stop.
async function newCode(base, prev, firstLine) {
  const who = whoRan();
  const client = prev && typeof prev.client === "string" && /^[a-z0-9+_.-]{1,64}$/.test(prev.client) ? prev.client : "cli";
  const installer = installerOf(prev);
  let r;
  try {
    r = await post(base + "/device/code", { client, platform: process.platform, installer, ran_by: who.ran_by, agent: who.agent, via: "connect" }, CODE_TIMEOUT_MS);
  } catch { return unreachable(); }
  if (r.status === 429) return failed(`ACP has issued too many codes to this network for now. Try again in a few minutes:  ${CMD}`);
  const d = r.data;
  const address = webAddress(clean(d.verification_uri_complete, 500)) || webAddress(clean(d.verification_uri, 500));
  if (!r.ok || typeof d.device_code !== "string" || !d.device_code || !isUserCode(d.user_code) || !address) return unreachable();
  const ttl = Number(d.expires_in) > 0 ? Number(d.expires_in) : 900;
  const next = {
    v: 1,
    device_code: d.device_code,
    user_code: d.user_code,
    verification_uri_complete: address,
    interval: Number(d.interval) > 0 ? Number(d.interval) : 5,
    expires_at_ms: Date.now() + ttl * 1000,
    api_base: base,
    client,
    installer,
    installer_rev: clean(prev && prev.installer_rev, 32),
    harnesses: clean(prev && prev.harnesses, 200),
    ran_by: who.ran_by,
    agent: who.agent,
    via: "connect",
    ...answersOf(prev),
  };
  try { writePrivate(PENDING, JSON.stringify(next) + "\n"); } catch { return failed(`Could not write ${PENDING}. Nothing was changed.`); }
  finish(4, "new_code", [
    firstLine,
    `Open:  ${next.verification_uri_complete}`,
    `Code:  ${next.user_code}  (expires in ${expiresIn(next.expires_at_ms)})`,
    `Approve it, then run this again:  ${CMD}`,
  ]);
}

// The code was approved: save the key, then make the same first hook call
// and the same outcome report the installer makes after its own sign-in.
async function connected(base, pending, data) {
  const key = data.apiKey.trim();
  try { writePrivate(CREDS, key + "\n"); } catch { return failed(`The code was approved, but ${CREDS} could not be written. Run this again for a new code:  ${CMD}`); }
  try { fs.unlinkSync(PENDING); } catch {}
  const who = whoRan();
  const installer = installerOf(pending);
  const harnesses = clean(pending.harnesses, 200);
  const hook = path.join(ACP_DIR, "govern.mjs");
  if (fs.existsSync(hook)) {
    try {
      spawnSync(process.execPath, [hook], {
        input: JSON.stringify({ tool_name: "install.verify", tool_input: { harness: harnesses, installer }, session_id: `install-${Math.floor(Date.now() / 1000)}`, hook_event_name: "PreToolUse" }),
        env: { ...process.env, ACP_CLIENT: "installer" },
        stdio: ["pipe", "ignore", "ignore"],
        timeout: AFTER_TIMEOUT_MS,
      });
    } catch {}
  }
  if (process.env.ACP_NO_REPORT !== "1") {
    try {
      await post(base + "/install/report", {
        outcome: "completed", exit_code: 0, step: "done", installer,
        version: clean(pending.installer_rev, 32),
        os: process.platform,
        arch: typeof os.machine === "function" ? os.machine() : os.arch(),
        harnesses, env: process.env.CI ? "ci" : "", detail: "",
        ran_by: who.ran_by, agent: who.agent, via: "connect",
        ...answersOf(pending),
      }, AFTER_TIMEOUT_MS, key.startsWith("gsk_") ? key : "");
    } catch {}
  }
  let slug = clean(data.workspace, 64) || clean(data.tenantSlug, 64) || (key.startsWith("gsk_") ? key.split("_")[1] || "" : "");
  if (!/^[A-Za-z0-9_-]+$/.test(slug)) slug = "";
  finish(0, "connected", [
    slug ? `ACP is connected. Workspace: ${slug}` : "ACP is connected.",
    "The key is saved in ~/.acp/credentials, readable only by you.",
    "Hooks start with your next agent session. To use them now, restart your agent.",
  ]);
}

async function main() {
  if (readKey()) return alreadyConnected();
  if (typeof fetch !== "function" || typeof AbortSignal.timeout !== "function") {
    return failed(`ACP needs Node 18 or newer. This is ${process.version}.`);
  }

  // API base: ACP_API_BASE, else the one the pending code came from, else
  // production. A refused ACP_API_BASE stops here and sends nothing; a
  // pending file with a refused base is treated as unreadable.
  let pending = readPending();
  let base = PROD;
  if (process.env.ACP_API_BASE) {
    base = checkBase(process.env.ACP_API_BASE);
    if (!base) return failed("ACP_API_BASE must be an https address at agenticcontrolplane.com, or an address on 127.0.0.1 or localhost. Nothing was sent.");
  } else if (pending && pending.api_base) {
    const fromFile = checkBase(String(pending.api_base));
    if (fromFile) base = fromFile; else pending = null;
  }

  if (!pending) return newCode(base, null, "Here is your approval code.");
  if (Date.now() > pending.expires_at_ms - 5000) {
    // Past the time the code was issued with. ACP keeps a code that was
    // approved redeemable for 60 minutes after the approval, so ask once
    // before asking the person to approve a new code.
    let r = null;
    try { r = await post(base + "/device/token", { device_code: pending.device_code }, TOKEN_TIMEOUT_MS); } catch {}
    if (r && r.ok && typeof r.data.apiKey === "string" && r.data.apiKey.trim()) return connected(base, pending, r.data);
    return newCode(base, pending, "That code expired, so here is a new one.");
  }

  const deadline = Date.now() + waitSeconds() * 1000;
  let wait = Math.min(60, Math.max(1, Number(pending.interval) || 5)) * 1000;
  let answered = false;   // the server said "not approved yet" at least once
  let misses = 0;         // requests in a row that got no response at all
  for (;;) {
    let r = null;
    try { r = await post(base + "/device/token", { device_code: pending.device_code }, TOKEN_TIMEOUT_MS); } catch {}
    if (!r) { misses += 1; if (misses >= 3) return unreachable(); } else misses = 0;
    if (r && r.ok && typeof r.data.apiKey === "string" && r.data.apiKey.trim()) return connected(base, pending, r.data);
    if (r && r.status >= 400 && r.status < 500) {
      if (r.data.error === "slow_down" || r.status === 429) { wait += 5000; answered = true; }
      else if (r.data.error === "authorization_pending") answered = true;
      // Another run may have saved the key while this one was waiting.
      else if (readKey()) return alreadyConnected();
      else return newCode(base, pending, "That code expired, so here is a new one.");
    }
    if (Date.now() + wait > deadline) break;
    await sleep(wait);
  }
  if (!answered) return unreachable();
  finish(3, "waiting_for_approval", [
    "Still waiting for approval.",
    `Open:  ${clean(pending.verification_uri_complete, 500)}`,
    `Code:  ${pending.user_code}  (expires in ${expiresIn(pending.expires_at_ms)})`,
    `Run this again after approving:  ${CMD}`,
  ]);
}

main().catch(() => unreachable());
ACPCONNECT
  chmod +x "$CONFIG_DIR/bin/acp-connect"

  # acp-uninstall — the exit, shipped with the entrance. The script itself
  # is cached into ~/.acp so removal needs no network and no docs page:
  # getting out must never depend on us being reachable. The curl is only
  # the fallback for an install that predates the cached copy.
  curl -sf --max-time 10 "$SITE_BASE/uninstall.sh" -o "$(_acp_np "$CONFIG_DIR/uninstall.sh")" 2>/dev/null || true
  if [ -s "$CONFIG_DIR/uninstall.sh" ] && ! grep -q 'Agentic Control Plane' "$CONFIG_DIR/uninstall.sh" 2>/dev/null; then
    rm -f "$CONFIG_DIR/uninstall.sh"
  fi
  cat > "$CONFIG_DIR/bin/acp-uninstall" << 'ACPUNINSTALL'
#!/bin/sh
# acp-uninstall — remove ACP from this machine: hook registrations,
# directive blocks, MCP entries, the PATH line, and ~/.acp itself.
# Anything you wrote yourself is preserved. --dry-run previews.
# Docs: agenticcontrolplane.com/trust
LOCAL="${ACP_HOME:-$HOME}/.acp/uninstall.sh"
[ -s "$LOCAL" ] && exec bash "$LOCAL" "$@"
exec curl -sf https://agenticcontrolplane.com/uninstall.sh | bash -s -- "$@"
ACPUNINSTALL
  chmod +x "$CONFIG_DIR/bin/acp-uninstall"

  # Put ~/.acp/bin on PATH (idempotent; marked line so upgrades don't stack).
  # Shared because either priced launcher (claude-acp, codex-acp) needs it —
  # written here once so a Codex-only machine gets it too, not just Claude.
  PATH_LINE='export PATH="$HOME/.acp/bin:$PATH" # acp-installer'
  ADDED_PATH=false
  for RC in "$HOME/.zshrc" "$HOME/.bashrc"; do
    if [ -f "$RC" ] && ! grep -q '\.acp/bin' "$RC" 2>/dev/null; then
      printf '\n%s\n' "$PATH_LINE" >> "$RC"
      ADDED_PATH=true
    fi
  done
  if [ ! -f "$HOME/.zshrc" ] && [ ! -f "$HOME/.bashrc" ] && ! grep -q '\.acp/bin' "$HOME/.profile" 2>/dev/null; then
    printf '\n%s\n' "$PATH_LINE" >> "$HOME/.profile"
    ADDED_PATH=true
  fi
fi

# ── Shared: priced-launcher template + agent-directive writer ─────────
# Every "<harness>-acp" launcher is generated from ONE template, so a lesson
# learned on one harness lands in all of them. (2026-09-07: a Codex agent
# hand-rolled the provider flag without the key and read three 401s; the
# fixes — key export, fail-open, full-path directive — live here, not in
# codex-acp.) Per-harness input is only what genuinely differs:
#
#   acp_write_launcher NAME BIN KEY_VAR SUMMARY_PREFIX LAUNCH_SNIPPET
#     NAME            launcher file name (codex-acp)
#     BIN             the plain harness binary; also the fail-open target
#     KEY_VAR         env var this harness's provider/plugin reads the
#                     workspace key from (ACP_KEY, ACP_BEARER_TOKEN, …).
#                     ACP_KEY is always exported as well.
#     SUMMARY_PREFIX  client-name prefix for acp-session-summary ("" = any)
#     LAUNCH_SNIPPET  the lines that run the harness with the ACP provider
#                     selected for THIS launch. Must pass "$@" through and
#                     leave the harness's exit status in $?. May read
#                     $ACP_KEY and $ACP_TRACE_LEVEL.
#
#   acp_write_directive FILE LABEL LAUNCHER BIN [EXTRA_LINE ...]
#     FILE      global instructions file the harness reads at session start
#     LABEL     harness name as the agent knows it ("Codex")
#     LAUNCHER  launcher path as it should appear ("~/.acp/bin/codex-acp");
#               "" = no launcher line (governance-only harness)
#     BIN       the plain binary the launcher replaces
#     EXTRA     harness-specific lines, placed before the launcher line
#     Delimited + idempotent: only the ACP section is replaced on re-run.
acp_write_launcher() {
  _l_name="$1"; _l_bin="$2"; _l_keyvar="$3"; _l_prefix="$4"; _l_launch="$5"
  mkdir -p "$CONFIG_DIR/bin"
  _l_snip="$(mktemp "${TMPDIR:-/tmp}/acp-launch.XXXXXX")"
  printf '%s\n' "$_l_launch" > "$_l_snip"
  sed -e "s|__NAME__|$_l_name|g" -e "s|__BIN__|$_l_bin|g" -e "s|__KEYVAR__|$_l_keyvar|g" -e "s|__PREFIX__|$_l_prefix|g" << 'LAUNCHER_TEMPLATE' \
    | awk -v f="$_l_snip" '/^__LAUNCH__$/ { while ((getline l < f) > 0) print l; close(f); next } { print }' \
    > "$CONFIG_DIR/bin/$_l_name"
#!/bin/sh
# __NAME__ — __BIN__ with the ACP cost X-ray.
# Generated by the ACP installer from one shared launcher template: every
# <harness>-acp is this file with different parameters, so a fix lands in
# all of them. Model calls route through the ACP proxy (priced + governed);
# your own provider login is forwarded unchanged, never ACP's. Plain
# `__BIN__` stays untouched. Docs: agenticcontrolplane.com
ACP_KEY="$(cat "$HOME/.acp/credentials" 2>/dev/null)"
if [ -z "$ACP_KEY" ]; then
  echo "__NAME__: no ACP credentials (~/.acp/credentials) — re-run the installer without --local. Starting plain __BIN__." >&2
  exec __BIN__ "$@"
fi
export ACP_KEY
__KEYVAR__="$ACP_KEY"; export __KEYVAR__
# Fail-open, same rule as the hook (~/.acp/failmode / ACP_FAIL_MODE): if
# the gateway does not answer at all within 2s, start plain __BIN__ and say
# so — a session that isn't priced beats no session. `closed` refuses
# instead. Probe GET / (any HTTP answer counts as reachable): Cloud Run's
# front end intercepts /healthz and 404s it before the container sees it.
_acp_fail_mode="${ACP_FAIL_MODE:-$(cat "$HOME/.acp/failmode" 2>/dev/null)}"
if [ "$_acp_fail_mode" != "closed" ] && command -v curl >/dev/null 2>&1; then
  _acp_probe="$(curl -s -o /dev/null -w '%{http_code}' --max-time 2 -H 'Accept: application/json' "${ACP_GOVERN_BASE:-https://api.agenticcontrolplane.com}/" 2>/dev/null)"
  if [ -z "$_acp_probe" ] || [ "$_acp_probe" = "000" ]; then
    echo "__NAME__: ACP gateway unreachable — starting plain __BIN__; this session's model calls will not be priced or governed. (echo closed > ~/.acp/failmode to refuse instead.)" >&2
    exec __BIN__ "$@"
  fi
fi
# Opt-in trace capture for THIS launch (ACP_TRACE_LEVEL=full): the launch
# lines below forward it as the x-trace-level header where the harness can.
[ -n "$ACP_TRACE_LEVEL" ] && export ACP_TRACE_LEVEL
__LAUNCH__
STATUS=$?
# End-of-session: what it cost + a link to the X-ray. Never blocks exit.
"$HOME/.acp/bin/acp-session-summary" __PREFIX__ 2>/dev/null || true
exit $STATUS
LAUNCHER_TEMPLATE
  rm -f "$_l_snip"
  chmod +x "$CONFIG_DIR/bin/$_l_name"
}

acp_write_directive() {
  _d_file="$1"; _d_label="$2"; _d_launcher="$3"; _d_bin="$4"; shift 4
  mkdir -p "$(dirname "$_d_file")"
  [ -f "$_d_file" ] || touch "$_d_file"
  node -e '
    const fs = require("fs");
    const [p, label, launcher, bin, ...extra] = process.argv.slice(1);
    const START = "<!-- acp:begin — Agentic Control Plane governance -->";
    const END = "<!-- acp:end -->";
    const lines = [START, "## ACP Governance", "",
      "You are governed by Agentic Control Plane. Every tool call is logged and policy-checked.", ""];
    for (const l of extra) lines.push(l);
    if (launcher) lines.push(
      "- **Cost X-ray (model calls priced):** when launching " + label + " for a user, use `" + launcher + "`",
      "  instead of `" + bin + "` (full path — it works before a new shell picks up PATH). It reads the workspace",
      "  key from `~/.acp/credentials` and selects the ACP model provider for that launch only; the user\x27s own",
      "  provider login is forwarded unchanged. Do NOT hand-configure the provider or export the key yourself —",
      "  without the key header every model call is a 401. If ACP is unreachable the launcher starts plain `" + bin + "`.");
    lines.push("", "Activity log: https://cloud.agenticcontrolplane.com/activity", END, "");
    const section = lines.join("\n");
    let src = ""; try { src = fs.readFileSync(p, "utf8"); } catch {}
    const s = src.indexOf(START), e = src.indexOf(END);
    if (s !== -1 && e !== -1 && e > s) { let t = e + END.length; if (src[t] === "\n") t++; src = src.substring(0, s) + section + src.substring(t); }
    else { if (src && !src.endsWith("\n")) src += "\n"; src += (src ? "\n" : "") + section; }
    fs.writeFileSync(p, src);
  ' "$(_acp_np "$_d_file")" "$_d_label" "$_d_launcher" "$_d_bin" "$@"
}

# ── Step 1a: Claude Code setup ────────────────────────────────────────
ACP_STEP="claude_code"

if [ "$HAS_CLAUDE" = true ] && [ "$UPDATE_MODE" = true ]; then
  # Direct hooks use the refreshed shared dispatcher. Never switch methods
  # or change Claude registrations during an update.
  CLAUDE_COVERED=false
  if _acp_direct_claude_hook; then
    CLAUDE_COVERED=true
    echo "  [Claude Code] Refreshed the shared hook. Direct registration unchanged."
    if [ -n "$CLAUDE_REFRESH_VERSION" ]; then
      ACP_CLAUDE_DUPLICATE=true
      echo "  [Claude Code] Double governance detected: plugin and direct hook present. Review Claude settings; neither registration was removed."
    fi
  fi
  if [ -n "$CLAUDE_REFRESH_VERSION" ]; then
    echo "  [Claude Code] Refreshing ACP plugin v$CLAUDE_REFRESH_VERSION..."
    if claude plugin marketplace update acp </dev/null >/dev/null 2>&1 &&
       claude plugin update agentic-control-plane@acp </dev/null >/dev/null 2>&1 &&
       _active="$(_acp_enabled_user_plugin)" && [ -n "$_active" ] &&
       [ "$_active" = "$(_acp_claude_marketplace_version)" ]; then
      echo "  [Claude Code] ACP plugin v$_active verified. Restart Claude Code to load it."
      CLAUDE_COVERED=true
    else
      ACP_CLAUDE_REVIEW=true
      echo "  [Claude Code] Could not verify the ACP plugin update. No replacement hook installed."
      echo "    Retry: claude plugin update agentic-control-plane@acp"
    fi
  fi
elif [ "$HAS_CLAUDE" = true ]; then
  echo "  [Claude Code] Setting up governance..."

  # ── Preferred path: install the PLUGIN. It carries the hooks,
  #    the /cost-xray + /acp skills, AND the bundled ACP MCP server, with
  #    marketplace version tracking. Falls back to direct hook wiring on
  #    older Claude Code CLIs.
  #
  #    acp-install#64: `claude plugin install` is a NO-OP on a plugin that is
  #    already installed — it never switches the active version, even after
  #    `marketplace update` has put a newer release in the cache (a machine
  #    sat on 0.27.0 with 0.29.5 downloaded, every installer run "succeeded").
  #    Only `claude plugin update` switches it. So: update when present,
  #    install when absent, then read the ACTIVE version back from Claude
  #    Code's own registry and compare it with the marketplace manifest —
  #    and print what actually happened, not a hope.
  CLAUDE_PLUGIN_OK=false
  CLAUDE_PLUGIN_MARKET_OK=false
  CLAUDE_PLUGIN_BEFORE="$(_acp_claude_plugin_active_version)"
  if [ -n "$(_acp_claude_marketplace_version)" ]; then
    # Marketplace already registered: refresh its clone (add would be a no-op).
    if claude plugin marketplace update acp >/dev/null 2>&1 \
       || claude plugin marketplace add agentic-control-plane/claude-code-acp-plugin >/dev/null 2>&1; then
      CLAUDE_PLUGIN_MARKET_OK=true
    fi
  elif claude plugin marketplace add agentic-control-plane/claude-code-acp-plugin >/dev/null 2>&1 \
       || claude plugin marketplace update acp >/dev/null 2>&1; then
    CLAUDE_PLUGIN_MARKET_OK=true
  fi
  if [ "$CLAUDE_PLUGIN_MARKET_OK" = true ]; then
    if [ -n "$CLAUDE_PLUGIN_BEFORE" ]; then
      # `plugin update` is missing on older CLIs; the install fallback keeps
      # the plugin present and the version check below says what it means.
      claude plugin update agentic-control-plane@acp >/dev/null 2>&1 \
        || claude plugin install agentic-control-plane@acp >/dev/null 2>&1 || true
    else
      claude plugin install agentic-control-plane@acp >/dev/null 2>&1 || true
    fi
  fi
  CLAUDE_PLUGIN_AFTER="$(_acp_claude_plugin_active_version)"
  CLAUDE_PLUGIN_MARKET_VER="$(_acp_claude_marketplace_version)"
  if [ -n "$CLAUDE_PLUGIN_AFTER" ] || claude plugin list 2>/dev/null | grep -q "agentic-control-plane"; then
    CLAUDE_PLUGIN_OK=true
  fi

  CLAUDE_SETTINGS="$HOME/.claude/settings.json"
  mkdir -p "$HOME/.claude"
  if [ ! -f "$CLAUDE_SETTINGS" ]; then
    echo '{}' > "$CLAUDE_SETTINGS"
  fi

  CLAUDE_COVERED=true
  if [ "$CLAUDE_PLUGIN_OK" = true ]; then
    # The plugin's hooks.json now governs — REMOVE any direct govern.mjs
    # entries a previous installer wrote, or every tool call is governed
    # (and logged) twice. Preserves all non-ACP hooks.
    if ! _acp_json_ok "$CLAUDE_SETTINGS"; then
      if _acp_names "$CLAUDE_SETTINGS" "govern.mjs"; then
        echo "  ${C_RED}!${C_RESET} [Claude Code] ~/.claude/settings.json is not plain JSON (comments, or a typo). The installer left it unchanged so that no setting is lost."
        echo "     Remove the hooks in it that run govern.mjs yourself: the plugin does the same, so each call is checked twice."
      fi
    else node -e "
      const fs = require('fs');
      const p = process.argv[1];
      let s = {};
      try { s = JSON.parse(fs.readFileSync(p, 'utf8').replace(/^\uFEFF/, '')); } catch {}
      if (s.hooks) {
        const isGovernEntry = (e) =>
          Array.isArray(e.hooks) && e.hooks.some(h => typeof h.command === 'string' && h.command.includes('govern.mjs'));
        for (const ev of ['SessionStart', 'PreToolUse', 'PostToolUse']) {
          if (Array.isArray(s.hooks[ev])) s.hooks[ev] = s.hooks[ev].filter(e => !isGovernEntry(e));
        }
      }
      fs.writeFileSync(p, JSON.stringify(s, null, 2));
    " "$(_acp_np "$CLAUDE_SETTINGS")"; fi
    # The plugin bundles the ACP MCP server — drop the legacy user-scope
    # registration so the tools don't appear twice.
    CLAUDE_JSON="$HOME/.claude.json"
    if [ -f "$CLAUDE_JSON" ]; then
      node -e "
        const fs = require('fs');
        const p = process.argv[1];
        let c = {};
        try { c = JSON.parse(fs.readFileSync(p, 'utf8').replace(/^\uFEFF/, '')); } catch {}
        if (c.mcpServers && c.mcpServers.acp) { delete c.mcpServers.acp; fs.writeFileSync(p, JSON.stringify(c, null, 2)); }
      " "$(_acp_np "$CLAUDE_JSON")"
    fi
    # >>> acp-plugin-autoupdate
    # Keep the plugin current without anyone running a command. Claude Code
    # leaves auto-update OFF for third-party marketplaces; the documented
    # switch is `autoUpdate` on the marketplace's extraKnownMarketplaces
    # entry in settings.json (code.claude.com/docs/en/plugins/loading.md,
    # "When auto-update runs"). Only when the `acp` marketplace is registered
    # from our GitHub repo — a fork, git URL or local directory is left as is,
    # since declaring a different source makes Claude Code re-fetch it. An
    # autoUpdate:false in settings or in known_marketplaces.json (the /plugin
    # toggle) is kept. ACP_PLUGIN_AUTOUPDATE=0 opts out.
    CLAUDE_PLUGIN_AUTOUPDATE=""
    if [ "$CLAUDE_PLUGIN_MARKET_OK" = true ] && [ "${ACP_PLUGIN_AUTOUPDATE:-1}" != "0" ]; then
      CLAUDE_PLUGIN_AUTOUPDATE="$(node -e "
        const fs = require('fs');
        const [p, known] = process.argv.slice(1);
        const REPO = 'agentic-control-plane/claude-code-acp-plugin';
        const isObj = (v) => !!v && typeof v === 'object' && !Array.isArray(v);
        const isOff = (v) => v === false || v === 'false';
        const out = (r) => { process.stdout.write(r); process.exit(0); };
        let reg = null;
        try { reg = JSON.parse(fs.readFileSync(known, 'utf8')); } catch {}
        const k = isObj(reg) && isObj(reg.acp) ? reg.acp : null;
        if (!k || !isObj(k.source) || k.source.source !== 'github' || k.source.repo !== REPO) out('skipped');
        let src;
        try { src = fs.readFileSync(p, 'utf8'); } catch { out('unreadable'); }
        let s;
        try { s = JSON.parse(src); } catch { out('unreadable'); }
        if (!isObj(s)) out('unreadable');
        if (s.extraKnownMarketplaces !== undefined && !isObj(s.extraKnownMarketplaces)) out('unreadable');
        // Claude Code also reads update-disabling variables from settings env.
        const truthy = (v) => v !== undefined && v !== null && v !== '' && v !== '0' && v !== 'false';
        const envs = [process.env, isObj(s.env) ? s.env : {}];
        const has = (n) => envs.some((e) => truthy(e[n]));
        const blocked = ['DISABLE_AUTOUPDATER', 'DISABLE_UPDATES', 'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC'].some(has) && !has('FORCE_AUTOUPDATE_PLUGINS');
        const on = () => out(blocked ? 'on-blocked' : 'on');
        const ekm = s.extraKnownMarketplaces || {};
        const cur = isObj(ekm.acp) ? ekm.acp : null;
        // Settings wins over known_marketplaces.json when it has a value.
        if (cur && isOff(cur.autoUpdate)) out('kept-off');
        if (cur && cur.autoUpdate === true) on();
        if (!cur && isOff(k.autoUpdate)) out('kept-off');
        // Declare the source exactly as registered (keeps a pinned ref).
        ekm.acp = { ...(cur || {}), source: (cur && cur.source) || k.source, autoUpdate: true };
        s.extraKnownMarketplaces = ekm;
        // Write through the path (like the cleanup above): a symlinked
        // settings.json stays a symlink and keeps its mode.
        try { fs.writeFileSync(p, JSON.stringify(s, null, 2) + (src.endsWith('\\n') ? '\\n' : '')); } catch { out('failed'); }
        on();
      " "$(_acp_np "$CLAUDE_SETTINGS")" "$(_acp_np "$HOME/.claude/plugins/known_marketplaces.json")" 2>/dev/null)" || CLAUDE_PLUGIN_AUTOUPDATE="failed"
    fi
    # <<< acp-plugin-autoupdate
    # Say what happened, with the versions read back.
    if [ -n "$CLAUDE_PLUGIN_BEFORE" ] && [ -n "$CLAUDE_PLUGIN_AFTER" ] && [ "$CLAUDE_PLUGIN_BEFORE" != "$CLAUDE_PLUGIN_AFTER" ]; then
      echo "  ${C_GREEN}✓${C_RESET} [Claude Code] ACP plugin updated v$CLAUDE_PLUGIN_BEFORE → v$CLAUDE_PLUGIN_AFTER (hooks + skills + MCP) — restart Claude Code to run it"
    elif [ -n "$CLAUDE_PLUGIN_BEFORE" ]; then
      echo "  ${C_GREEN}✓${C_RESET} [Claude Code] ACP plugin v$CLAUDE_PLUGIN_BEFORE (hooks + skills + MCP)"
    else
      echo "  ${C_GREEN}✓${C_RESET} [Claude Code] ACP plugin installed v${CLAUDE_PLUGIN_AFTER:-?} (hooks + skills + MCP)"
    fi
    # >>> acp-plugin-autoupdate-status
    case "$CLAUDE_PLUGIN_AUTOUPDATE" in
      on) echo "  ${C_GREEN}✓${C_RESET} [Claude Code] ACP plugin auto-update on — interactive Claude Code sessions fetch new versions; they load at the next start" ;;
      on-blocked) echo "  ${C_DIM}[Claude Code] ACP plugin auto-update is on, but DISABLE_AUTOUPDATER (or a similar variable) is set, so Claude Code will not run it. Update with: claude plugin update agentic-control-plane@acp${C_RESET}" ;;
      kept-off) echo "  ${C_DIM}[Claude Code] ACP plugin auto-update is off in your settings — kept. Update with: claude plugin update agentic-control-plane@acp${C_RESET}" ;;
      unreadable|failed) echo "  ${C_DIM}[Claude Code] could not turn on ACP plugin auto-update (~/.claude/settings.json not writable as JSON). Update with: claude plugin update agentic-control-plane@acp${C_RESET}" ;;
    esac
    # <<< acp-plugin-autoupdate-status
    if [ -n "$CLAUDE_PLUGIN_MARKET_VER" ] && [ -n "$CLAUDE_PLUGIN_AFTER" ] && [ "$CLAUDE_PLUGIN_MARKET_VER" != "$CLAUDE_PLUGIN_AFTER" ]; then
      echo ""
      echo "  ${C_RED}! [Claude Code] the ACTIVE ACP plugin is v$CLAUDE_PLUGIN_AFTER but the marketplace has v$CLAUDE_PLUGIN_MARKET_VER.${C_RESET}"
      echo "    This installer could not switch it (your Claude Code may predate \`claude plugin update\`)."
      echo "    Run exactly:"
      echo "      ${C_RED}claude plugin update agentic-control-plane@acp${C_RESET}"
      echo "    then restart Claude Code. Until then every session runs v$CLAUDE_PLUGIN_AFTER."
      echo ""
    elif [ "$CLAUDE_PLUGIN_MARKET_OK" != true ]; then
      echo "    (the plugin marketplace was unreachable — the plugin stays at v${CLAUDE_PLUGIN_AFTER:-?}; re-run this installer online to pick up updates)"
    elif [ -z "$CLAUDE_PLUGIN_MARKET_VER" ] || [ -z "$CLAUDE_PLUGIN_AFTER" ]; then
      echo "    (could not read the plugin registry to verify the version — check with: claude plugin list)"
    fi
  else
    # Fallback for Claude Code CLIs without plugin-marketplace support:
    # direct hook wiring + user-scope MCP, exactly as before.
    #
    # SessionStart carries the paired-arrival attestation (/govern/attest)
    # — the mechanism that proves a hook is really
    # running. Only govern.mjs 0.9.0+ has a handler for it; older copies
    # dispatch unknown events to handlePreToolUse, which would POST
    # /govern/tool-use with an undefined tool_name at every session start
    # (why #40's unconditional wiring was reverted in #41). So probe the
    # copy actually written to THIS machine: govern.mjs is fetched from the
    # plugin repo at install time, so the day a handleSessionStart ships
    # there, fresh installs start attesting with no installer release — and
    # the bundled offline fallback (no handler) stays safely un-wired.
    if grep -q "handleSessionStart" "$CONFIG_DIR/govern.mjs" 2>/dev/null; then
      ACP_FALLBACK_EVENTS="['SessionStart', 'PreToolUse', 'PostToolUse']"
    else
      ACP_FALLBACK_EVENTS="['PreToolUse', 'PostToolUse']"
    fi
    if ! _acp_json_ok "$CLAUDE_SETTINGS"; then
      if ! _acp_hooks_left "Claude Code" "$CLAUDE_SETTINGS" PreToolUse PostToolUse \
        '{ "matcher": ".*", "hooks": [{ "type": "command", "command": "env ACP_CLIENT=claude-code-plugin node $HOME/.acp/govern.mjs", "timeout": 5 }] }'; then CLAUDE_COVERED=false; fi
    else node -e "
      const fs = require('fs');
      const p = process.argv[1];
      let s = {};
      try { s = JSON.parse(fs.readFileSync(p, 'utf8').replace(/^\uFEFF/, '')); } catch {}
      s.hooks = s.hooks || {};
      const hookEntry = {
        matcher: '.*',
        hooks: [{ type: 'command', command: 'env ACP_CLIENT=claude-code-plugin node \$HOME/.acp/govern.mjs', timeout: 5 }]
      };
      function isGovernEntry(e) {
        return Array.isArray(e.hooks) && e.hooks.some(h => typeof h.command === 'string' && h.command.includes('govern.mjs'));
      }
      // Which events to wire is decided in bash above (ACP_FALLBACK_EVENTS):
      // SessionStart only when the installed govern.mjs actually has a
      // handleSessionStart (0.9.0+). Stale SessionStart govern entries are
      // cleaned up either way — but never invent an empty hooks array for
      // an event we neither had nor wire.
      const events = ${ACP_FALLBACK_EVENTS};
      for (const ev of ['SessionStart', 'PreToolUse', 'PostToolUse']) {
        if (!events.includes(ev) && !Array.isArray(s.hooks[ev])) continue;
        s.hooks[ev] = (Array.isArray(s.hooks[ev]) ? s.hooks[ev] : []).filter(e => !isGovernEntry(e));
        if (events.includes(ev)) s.hooks[ev].push(hookEntry);
      }
      fs.writeFileSync(p, JSON.stringify(s, null, 2));
    " "$(_acp_np "$CLAUDE_SETTINGS")"; fi
    CLAUDE_JSON="$HOME/.claude.json"
    [ -f "$CLAUDE_JSON" ] || echo '{}' > "$CLAUDE_JSON"
    if ! _acp_json_ok "$CLAUDE_JSON"; then _acp_mcp_left "Claude Code" "$CLAUDE_JSON"
    else node -e "
      const fs = require('fs');
      const p = process.argv[1];
      let c = {};
      try { c = JSON.parse(fs.readFileSync(p, 'utf8').replace(/^\uFEFF/, '')); } catch {}
      c.mcpServers = c.mcpServers || {};
      c.mcpServers.acp = {
        command: 'sh',
        args: ['-c', 'exec npx -y mcp-remote https://api.agenticcontrolplane.com/mcp --header \"Authorization: Bearer \$(cat ~/.acp/credentials)\"'],
      };
      fs.writeFileSync(p, JSON.stringify(c, null, 2));
    " "$(_acp_np "$CLAUDE_JSON")"; fi
    if [ "$CLAUDE_COVERED" = true ]; then echo "  ${C_GREEN}✓${C_RESET} [Claude Code] hooks registered directly (plugin CLI unavailable — update Claude Code for auto-updates)"; fi
  fi

  # ── Double-governance check ───────────────────────────
  # A machine that ran the direct-wiring path AND has the marketplace
  # plugin installed ends up with TWO PreToolUse hooks, each calling
  # /govern/tool-use on every tool call. Found in the wild 2026-08-14: a
  # v0.3.0 marketplace copy from April was still firing beside the current
  # hook — doubling gateway load (and so the scale-out latency tail that
  # turns a slow answer into a fail-closed deny), from a code path nobody
  # had looked at in four months.
  #
  # We DETECT and REPORT rather than delete: hook wiring is governance
  # config, and governance changes are the operator's to make, in every
  # direction and regardless of intent. Printing the exact command
  # is the whole job here.
  SETTINGS_HAS_HOOK=false
  if [ -f "$CLAUDE_SETTINGS" ] && grep -q "govern.mjs" "$CLAUDE_SETTINGS" 2>/dev/null; then
    SETTINGS_HAS_HOOK=true
  fi
  # Only an INSTALLED plugin contributes hooks. A marketplace directory is a
  # catalog clone, not a registration — the first version of this check keyed
  # on the hooks.json file being present and told a user to uninstall a plugin
  # they did not have (2026-08-16, on the machine that motivated the check).
  # Ask the plugin CLI; if it cannot answer, say nothing. A warning that tells
  # someone to remove governance has to be certain before it speaks.
  PLUGIN_INSTALLED=false
  if command -v claude > /dev/null 2>&1; then
    if claude plugin list 2>/dev/null | grep -q "agentic-control-plane"; then
      PLUGIN_INSTALLED=true
    fi
  fi
  if [ "$SETTINGS_HAS_HOOK" = true ] && [ "$PLUGIN_INSTALLED" = true ]; then
    # The marketplace is registered as `acp`, so its clone lives under
    # marketplaces/acp (not the plugin's name — that path never existed and
    # the version always read "unknown").
    MARKET_HOOKS="$HOME/.claude/plugins/marketplaces/acp/hooks/hooks.json"
    MARKET_BIN="$HOME/.claude/plugins/marketplaces/acp/bin/govern.mjs"
    MARKET_VER="unknown"
    if [ -f "$MARKET_BIN" ]; then
      MARKET_VER="$(grep -o 'PLUGIN_VERSION = "[^"]*"' "$MARKET_BIN" 2>/dev/null | head -1 | sed 's/.*"\(.*\)"/\1/')"
      [ -z "$MARKET_VER" ] && MARKET_VER="pre-0.4 (no version marker)"
    fi
    echo ""
    echo "  ${C_RED}! Double governance detected.${C_RESET} Two PreToolUse hooks are registered:"
    echo "      1. $CLAUDE_SETTINGS            (this installer's, kept current)"
    echo "      2. $MARKET_HOOKS   (marketplace plugin, version $MARKET_VER)"
    echo "    Both call the gateway on every tool call. That doubles load and,"
    echo "    if the plugin copy is stale, runs code you are not tracking."
    echo "    Pick ONE — we don't edit hook config for you:"
    echo "      keep the installer's (simplest):  claude plugin uninstall agentic-control-plane"
    echo "      or keep the plugin's:             claude plugin update agentic-control-plane@acp"
    echo "                                        then remove the govern.mjs hook from $CLAUDE_SETTINGS"
    echo ""
  fi

  # ── Marketplace config health ────────────────────────────────────────
  # When the plugin CLI can't read its own marketplace registry, every
  # `claude plugin` call fails and this installer silently falls back to
  # direct hook wiring — while telling the user their Claude Code is too
  # old, which is the wrong diagnosis and sends them to the wrong fix.
  # A stale entry written by an older CLI (e.g. a local-path source whose
  # schema has since changed) is the common cause. Report the real reason.
  if command -v claude > /dev/null 2>&1; then
    MARKET_ERR="$(claude plugin marketplace list 2>&1 > /dev/null)"
    if [ -n "$MARKET_ERR" ] && echo "$MARKET_ERR" | grep -qi "corrupt\|invalid"; then
      echo ""
      echo "  ${C_RED}! The plugin CLI cannot read its marketplace registry.${C_RESET}"
      echo "    ${C_DIM}${MARKET_ERR}${C_RESET}"
      echo "    That is why plugin installs fell back to direct hook wiring above —"
      echo "    your Claude Code is fine; the registry entry is stale. Governance IS"
      echo "    active either way; you just don't get plugin auto-updates."
      echo "    Fix (yours to run — we don't edit plugin config):"
      echo "      claude plugin marketplace remove <the named marketplace>"
      echo "      claude plugin marketplace add agentic-control-plane/claude-code-acp-plugin"
      echo "    Registry file: $HOME/.claude/plugins/known_marketplaces.json"
      echo ""
    fi
  fi

fi

if [ "$HAS_CLAUDE" = true ]; then
  # ── Cost X-ray wrapper (pricing out of the box) ─────────────────────
  # Hooks govern tool calls but can't see model traffic. `claude-acp` also
  # routes MODEL calls through the ACP proxy so every session is priced
  # (per agent / session / action). BYO auth: ACP forwards YOUR credential —
  # subscription OAuth or API key — so Anthropic bills you exactly as
  # before; ACP only observes and governs. Deliberately a separate command:
  # plain `claude` stays untouched as the always-working escape hatch.
  # Cloud-only: model-call pricing needs the proxy, so --local skips all of
  # this (no wrapper, no PATH edit — local mode touches no shell rc files).
  if [ "$LOCAL_MODE" = false ]; then
  # Launch lines only — everything else (key, fail-open, summary) is the
  # shared template. ANTHROPIC_CUSTOM_HEADERS is newline-separated; the
  # trace level rides along as x-trace-level when set.
  #
  # Headless auto-resume: a `claude -p` run goes through
  # acp-claude-resume.mjs, which sets ACP_HEADLESS=1. A call held for human
  # approval is still DENIED; the hook also records it in
  # ~/.acp/holds/<session>/<approval>.json. When the run exits, the runner
  # waits for a decision and resumes the session with a prompt that says
  # what was decided. Interactive sessions and ACP_RESUME=0 run claude
  # exactly as before. install.ps1 (Windows) has no runner yet; without
  # ACP_HEADLESS the hook records nothing, so that is harmless.
  # No `case` here on purpose: bash 3.2 misparses `)` inside $(cat <<EOF).
  cat > "$CONFIG_DIR/bin/acp-claude-resume.mjs" << 'ACPRESUME'
#!/usr/bin/env node
// acp-claude-resume — claude-acp's runner for headless `claude -p` runs.
// Generated by the ACP installer. Docs: agenticcontrolplane.com
//
// A call held for approval is DENIED by the ACP hook, always. With
// ACP_HEADLESS=1 (set here) the hook also appends the hold to
// ~/.acp/holds/<session>.json. When claude exits, this runner waits for
// every recorded hold to be decided, then runs
//   claude -p --resume <session> "<what was decided>" <same flags>
// so the agent retries approved calls (the gateway grants the identical
// call once) and finishes without denied ones. Off switch: ACP_RESUME=0.
//
// Why not a PreToolUse defer decision: Claude Code ignores it when a turn has
// several tool calls, and the held call then goes through the normal
// permission flow (it RUNS under --dangerously-skip-permissions or an allow
// rule). A deny cannot fail open that way.
import { spawn } from "node:child_process";
import { readFileSync, readdirSync, lstatSync, unlinkSync } from "node:fs";
import { randomUUID } from "node:crypto";
import { homedir } from "node:os";
import { join } from "node:path";

const argv = process.argv.slice(2);
const CLAUDE = "claude";
const MAX_RESUMES = 20;
const num = (v, d) => { const n = Number(v); return Number.isFinite(n) && n >= 0 ? n : d; };
const POLL_MS = Math.max(50, num(process.env.ACP_RESUME_POLL_SECONDS, 10) * 1000);
const POLL_MAX_MS = Math.max(POLL_MS, 60000);
const WAIT_S = Math.min(num(process.env.ACP_RESUME_WAIT_SECONDS, 7200), 7 * 86400);
const say = (line) => process.stderr.write(`${line}\n`);

// claude's own flag shapes (claude --help): which take one value, which
// take several, which take an optional one. Needed to tell the prompt
// (a positional) apart from flag values when building the resume command.
// These sets must track `claude --help`; an unknown value-taking flag will
// be mis-parsed (its value read as the prompt and dropped on resume).
const ONE = new Set(["--agent", "--agents", "--append-system-prompt", "--append-system-prompt-file", "--autocompact",
  "--debug-file", "--effort", "--environment", "--fallback-model", "--input-format", "--json-schema",
  "--max-budget-usd", "--max-turns", "--model", "-n", "--name", "--output-format", "--permission-mode",
  "--permission-prompt-tool", "--permission-prompts", "--plugin-dir", "--plugin-url",
  "--remote-control-session-name-prefix", "--session-id", "--setting-sources", "--settings", "--system-prompt",
  "--system-prompt-file", "--system-prompt-snapshot"]);
const MANY = new Set(["--add-dir", "--allowedTools", "--allowed-tools", "--betas", "--disallowedTools",
  "--disallowed-tools", "--file", "--mcp-config", "--tools"]);
const OPTIONAL = new Set(["-d", "--debug", "-r", "--resume", "--cloud", "--from-pr", "--prompt-suggestions",
  "--remote-control", "--teleport", "-w", "--worktree"]);
// Dropped from the resume command: we add our own --resume, and these
// would pick a different session or read a new prompt.
const STRIP = new Set(["-p", "--print", "-r", "--resume", "-c", "--continue", "--session-id", "--fork-session",
  "--from-pr", "--input-format"]);

function parse(args) {
  const out = [];
  for (let i = 0; i < args.length;) {
    const a = args[i++];
    if (a === "--") { while (i < args.length) out.push({ pos: true, parts: [args[i++]] }); break; }
    if (!a.startsWith("-") || a === "-") { out.push({ pos: true, parts: [a] }); continue; }
    const eq = a.startsWith("--") ? a.indexOf("=") : -1;
    const name = eq > 0 ? a.slice(0, eq) : a;
    const parts = [a];
    if (eq < 0) {
      if (ONE.has(name)) { if (i < args.length) parts.push(args[i++]); }
      else if (MANY.has(name)) { while (i < args.length && !args[i].startsWith("-")) parts.push(args[i++]); }
      else if (OPTIONAL.has(name)) { if (i < args.length && !args[i].startsWith("-")) parts.push(args[i++]); }
    }
    out.push({ name, value: eq > 0 ? a.slice(eq + 1) : parts[1], parts });
  }
  return out;
}

const tokens = parse(argv);
const flag = (n) => tokens.find((t) => !t.pos && n.includes(t.name));
const fmt = flag(["--output-format"])?.value || "text";
const userSessionId = flag(["--session-id"])?.value || null;
const resuming = !!flag(["-r", "--resume", "-c", "--continue", "--fork-session", "--from-pr"]);
// The session id must be one this runner can know. json/stream-json: the
// result's session_id. Text mode: the user's --session-id, or one we
// generate and pass as --session-id. A text-mode run that resumes or
// continues an unknown session is not auto-resumed.
const injectSessionId = fmt === "text" && !userSessionId && !resuming ? randomUUID() : null;
const knownSessionId = userSessionId || injectSessionId;
const eligible = process.env.ACP_RESUME !== "0"
  && !!flag(["-p", "--print"])
  && !flag(["--no-session-persistence", "--bg", "--background"])
  && flag(["--input-format"])?.value !== "stream-json"
  && (fmt === "json" || fmt === "stream-json" || !!knownSessionId);

function resumeArgs(sessionId, prompt) {
  const rest = tokens.filter((t) => !t.pos && !STRIP.has(t.name)).flatMap((t) => t.parts);
  // The prompt sits right after --resume <id>: after a variadic flag such as
  // --allowedTools it would be read as one more tool name.
  return ["-p", "--resume", sessionId, prompt, ...rest];
}

// Signals: forward to claude, then exit once it closes. Never wait or
// resume after one.
const STARTED = Date.now();
const SIG_CODE = { SIGINT: 130, SIGTERM: 143, SIGHUP: 129 };
let child = null;
let stopped = null;
for (const sig of Object.keys(SIG_CODE)) {
  process.on(sig, () => {
    stopped = sig;
    if (child) { try { child.kill(sig); } catch {} }
    else { cleanupDecided(); process.exit(SIG_CODE[sig]); }
  });
}

// json mode: each run's stdout is buffered, not printed, so the caller gets
// ONE JSON document at the end (see main). text and stream-json: passed
// straight through (stream-json can carry more than one "result" event).
function run(args, env, stdin) {
  return new Promise((resolve) => {
    let all = "", buf = "", last = null;
    const take = (line) => {
      const s = line.trim();
      if (!s.startsWith("{")) return;
      try { const o = JSON.parse(s); if (o && o.type === "result") last = o; } catch {}
    };
    child = spawn(CLAUDE, args, { env, stdio: [stdin, "pipe", "inherit"] });
    child.stdout.on("data", (c) => {
      if (fmt !== "json") process.stdout.write(c);
      const s = c.toString("utf8");
      if (all.length < 64 * 1024 * 1024) all += s;
      buf += s;
      let nl;
      while ((nl = buf.indexOf("\n")) >= 0) { take(buf.slice(0, nl)); buf = buf.slice(nl + 1); }
    });
    child.on("error", (e) => { child = null; say(`claude-acp: could not start claude (${e.message})`); resolve({ code: 127, result: null, raw: "" }); });
    child.on("close", (code, signal) => {
      child = null;
      take(buf);
      if (!last) { try { const o = JSON.parse(all.trim()); if (o && typeof o === "object") last = o; } catch {} }
      resolve({ code: code ?? (signal ? SIG_CODE[signal] ?? 129 : 1), result: last, raw: all });
    });
  });
}

// Holds: one file per approval at ~/.acp/holds/<session>/<approvalId>.json,
// written by the hook. Only regular files, only valid ids, only holds
// written after this runner started (older ones belong to a dead runner).
const holdsDir = (sessionId) =>
  join(homedir(), ".acp", "holds", String(sessionId).replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 120));
function readHolds(sessionId) {
  const dir = holdsDir(sessionId);
  try { if (!lstatSync(dir).isDirectory()) return []; } catch { return []; }
  const out = [];
  for (const f of readdirSync(dir)) {
    const m = /^([0-9a-f-]{36})\.json$/i.exec(f);
    if (!m) continue;
    const p = join(dir, f);
    try {
      if (!lstatSync(p).isFile()) continue;
      const h = JSON.parse(readFileSync(p, "utf8"));
      if (!h || h.approvalId !== m[1]) continue;
      if (!(Date.parse(h.ts) >= STARTED - 5000)) continue;
      out.push({ ...h, path: p });
    } catch {}
  }
  return out.sort((a, b) => String(a.ts).localeCompare(String(b.ts)));
}
const decidedPaths = new Set();
function dropHold(h) {
  decidedPaths.add(h.path);
  try { unlinkSync(h.path); decidedPaths.delete(h.path); } catch {}
}
function cleanupDecided() {
  for (const p of decidedPaths) { try { unlinkSync(p); } catch {} }
}

// The key is sent only to ACP or to a loopback test stub, never to an
// arbitrary ACP_GOVERN_BASE.
function apiBase() {
  const raw = process.env.ACP_GOVERN_BASE || "";
  try {
    const u = new URL(raw);
    if (u.protocol === "https:" && (u.hostname === "agenticcontrolplane.com" || u.hostname.endsWith(".agenticcontrolplane.com"))) return u.origin;
    if (u.protocol === "http:" && (u.hostname === "127.0.0.1" || u.hostname === "localhost")) return u.origin;
  } catch {}
  return "https://api.agenticcontrolplane.com";
}
function apiKey() {
  if (process.env.ACP_KEY) return process.env.ACP_KEY;
  try { return readFileSync(join(homedir(), ".acp", "credentials"), "utf8").trim(); } catch { return ""; }
}
const toMs = (v) => {
  if (!v) return 0;
  if (typeof v === "string") return Date.parse(v) || 0;
  if (typeof v === "number") return v;
  const s = v._seconds ?? v.seconds;
  return typeof s === "number" ? s * 1000 : 0;
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// One poll of GET /aarm/approvals/:id (the endpoint the console reads).
// Returns { outcome?, expiresMs }: outcome is approved | denied | timeout |
// unavailable once decided, undefined while pending or on a network blip.
async function pollOnce(approvalId) {
  const url = `${apiBase()}/aarm/approvals/${encodeURIComponent(approvalId)}`;
  try {
    const res = await fetch(url, { headers: { Authorization: `Bearer ${apiKey()}`, Accept: "application/json" }, signal: AbortSignal.timeout(10000) });
    if (res.ok) {
      const doc = await res.json().catch(() => ({}));
      const st = doc.effectiveStatus || doc.status;
      const expiresMs = toMs(doc.expiresAt);
      if (st === "approved") return { outcome: "approved", expiresMs };
      if (st === "denied" || st === "rejected") return { outcome: "denied", expiresMs };
      if (st && st !== "pending") return { outcome: "timeout", expiresMs };
      return { expiresMs };
    }
    // 401/403: the key is revoked or wrong; 404: no such approval. None of
    // these get better by polling again.
    if (res.status === 401 || res.status === 403 || res.status === 404) return { outcome: "unavailable" };
  } catch { /* keep waiting until the deadline */ }
  return {};
}

// Waits until ANY hold is decided (grants last 30 min, so an early approval
// must not sit behind a slow one): 10s between polls backing off to 60s,
// never past `deadline` (one for the whole runner) or a hold's own expiry.
// Returns Map approvalId -> outcome for the decided holds only; at the
// deadline every remaining hold comes back "waitlimit".
async function waitAny(holds, deadline) {
  const outcomes = new Map();
  const expiry = new Map();
  let interval = POLL_MS;
  for (;;) {
    for (const h of holds) {
      const r = await pollOnce(h.approvalId);
      if (r.expiresMs) expiry.set(h.approvalId, r.expiresMs + 5000);
      if (!r.outcome && Date.now() >= (expiry.get(h.approvalId) ?? Infinity)) r.outcome = "timeout";
      if (r.outcome) { outcomes.set(h.approvalId, r.outcome); say(`ACP: ${label(h)} ${SAID[r.outcome]}`); }
      if (stopped) return outcomes;
    }
    if (outcomes.size) return outcomes;
    if (Date.now() >= deadline) {
      for (const h of holds) { outcomes.set(h.approvalId, "waitlimit"); say(`ACP: ${label(h)} ${SAID.waitlimit}`); }
      return outcomes;
    }
    const next = Math.min(deadline, ...holds.map((h) => expiry.get(h.approvalId) ?? deadline));
    await sleep(Math.max(0, Math.min(interval, next - Date.now())));
    interval = Math.min(Math.round(interval * 1.5), POLL_MAX_MS);
  }
}

const code = (h) => (typeof h.code === "string" && /^[A-Za-z0-9]{1,8}$/.test(h.code) ? h.code : h.approvalId.slice(0, 4)).toUpperCase();
const label = (h) => `ACP-${code(h)}`;
const SAID = {
  approved: "approved",
  denied: "denied",
  timeout: "expired without a decision",
  unavailable: "could not be confirmed (approval not readable with this key)",
  waitlimit: `could not be confirmed (no decision within ${WAIT_S}s)`,
};
// The resume prompt: a fixed template, one line per hold. Nothing derived
// from tool input reaches it: only the approval code and the tool key,
// both restricted to a tight character set.
function promptLine(h, outcome) {
  const tool = String(h.tool || "").replace(/[^A-Za-z0-9._:-]/g, "").slice(0, 64) || "tool";
  const head = `ACP: approval ${label(h)} for the held ${tool} call`;
  if (outcome === "approved") return `${head} was approved; retry that exact call now, then continue your task.`;
  if (outcome === "denied") return `${head} was denied; do not retry it; finish the task without it.`;
  if (outcome === "timeout") return `${head} expired without a decision; do not retry; finish without it.`;
  return `${head} could not be confirmed; do not retry it; finish the task without it.`;
}

// json mode prints ONE document: the last run's result, with cost and
// duration summed across runs and acp_resumes added.
const SUMMED = ["total_cost_usd", "duration_ms", "duration_api_ms"];
function printJson(runs) {
  const last = runs[runs.length - 1];
  for (const r of runs.slice(0, -1)) if (!r.result && r.raw) process.stderr.write(r.raw); // unparseable earlier output: keep it visible, off stdout
  if (!last.result) { process.stdout.write(last.raw); return; }
  const doc = { ...last.result };
  for (const k of SUMMED) {
    const vals = runs.map((r) => r.result?.[k]).filter((v) => typeof v === "number");
    if (vals.length) doc[k] = vals.reduce((a, b) => a + b, 0);
  }
  doc.acp_resumes = runs.length - 1;
  process.stdout.write(`${JSON.stringify(doc)}\n`);
}

async function main() {
  if (!eligible) {
    const r = await run(argv, process.env, "inherit");
    if (fmt === "json") process.stdout.write(r.raw);
    process.exitCode = r.code; // exitCode, not exit(): let piped stdout drain
    return;
  }
  const env = { ...process.env, ACP_HEADLESS: "1" };
  const deadline = STARTED + WAIT_S * 1000; // one deadline for the whole runner
  const first = injectSessionId ? ["--session-id", injectSessionId, ...argv] : argv;
  const runs = [await run(first, env, "inherit")];
  let r = runs[0];
  let resumes = 0;
  const announced = new Set();
  while (!stopped) {
    // Only THIS session's holds: a nested `claude -p` the agent started
    // writes under its own session, which this runner never reads.
    const sid = (fmt !== "text" && r.result?.session_id) || knownSessionId;
    if (!sid) break;
    const holds = readHolds(sid);
    if (!holds.length) break;
    if (resumes >= MAX_RESUMES) { say(`ACP: ${holds.length} call(s) still held after ${MAX_RESUMES} resumes; stopping.`); break; }
    if (resumes > 0 && Date.now() >= deadline) { say(`ACP: wait limit (${WAIT_S}s) reached; not waiting for ${holds.length} more call(s).`); break; }
    for (const h of holds) if (!announced.has(h.approvalId)) { announced.add(h.approvalId); say(`ACP: held for approval ${label(h)}, waiting…`); }
    const outcomes = await waitAny(holds, deadline);
    if (stopped) break;
    const decided = holds.filter((h) => outcomes.has(h.approvalId));
    for (const h of decided) dropHold(h);
    say("ACP: resuming so the agent can carry on");
    const prompt = decided.map((h) => promptLine(h, outcomes.get(h.approvalId))).join("\n");
    r = await run(resumeArgs(sid, prompt), env, "ignore");
    runs.push(r);
    resumes++;
  }
  cleanupDecided();
  if (fmt === "json") printJson(runs);
  process.exitCode = r.code;
}
main();
ACPRESUME
  chmod +x "$CONFIG_DIR/bin/acp-claude-resume.mjs"
  CLAUDE_LAUNCH=$(cat << 'EOF'
ACP_HDRS="x-acp-key: $ACP_KEY"
if [ -n "$ACP_TRACE_LEVEL" ]; then ACP_HDRS="$ACP_HDRS
x-trace-level: $ACP_TRACE_LEVEL"; fi
_acp_resume=0
if [ "${ACP_RESUME:-1}" != "0" ] && [ -f "$HOME/.acp/bin/acp-claude-resume.mjs" ] && command -v node >/dev/null 2>&1; then
  for _acp_a in "$@"; do
    if [ "$_acp_a" = "-p" ] || [ "$_acp_a" = "--print" ]; then _acp_resume=1; fi
  done
fi
if [ "$_acp_resume" = 1 ]; then
ANTHROPIC_BASE_URL="${ACP_PROXY_BASE:-https://api.agenticcontrolplane.com/anthropic}" \
ANTHROPIC_CUSTOM_HEADERS="$ACP_HDRS" \
node "$HOME/.acp/bin/acp-claude-resume.mjs" "$@"
else
ANTHROPIC_BASE_URL="${ACP_PROXY_BASE:-https://api.agenticcontrolplane.com/anthropic}" \
ANTHROPIC_CUSTOM_HEADERS="$ACP_HDRS" \
claude "$@"
fi
EOF
)
  acp_write_launcher claude-acp claude ACP_KEY "" "$CLAUDE_LAUNCH"
  echo "  ${C_GREEN}✓${C_RESET} [Claude Code] Cost X-ray wrapper installed: claude-acp"
  [ "$ADDED_PATH" = true ] && echo "  ${C_DIM}Added ~/.acp/bin to PATH (open a new terminal to pick it up)${C_RESET}"

  # Directive in the file Claude Code reads at every session start. Agents
  # now set harnesses up on behalf of their users, so the launcher name has
  # to live where the agent reads, not only in the docs.
  acp_write_directive "$HOME/.claude/CLAUDE.md" "Claude Code" "~/.acp/bin/claude-acp" claude \
    '- **Tool calls** are intercepted by the ACP plugin hooks. Nothing extra to do.' \
    '- Do NOT hand-roll ANTHROPIC_BASE_URL / ANTHROPIC_CUSTOM_HEADERS to reach the proxy — the launcher sets both.'
  echo "  ${C_GREEN}✓${C_RESET} [Claude Code] ~/.claude/CLAUDE.md directive installed — agents launch claude-acp for priced sessions"
  fi # LOCAL_MODE=false (cost X-ray wrapper)

  if [ "$CLAUDE_COVERED" = true ]; then INSTALLED="${INSTALLED:+$INSTALLED, }Claude Code"; fi
fi

# ── Step 1b: Cursor setup ────────────────────────────────────────────
ACP_STEP="cursor"

if [ "$HAS_QWEN" = true ]; then
  echo "  [Qwen Code] Setting up governance hooks..."

  QWEN_SETTINGS="$HOME/.qwen/settings.json"
  mkdir -p "$HOME/.qwen"
  if [ ! -f "$QWEN_SETTINGS" ]; then
    echo '{}' > "$QWEN_SETTINGS"
  fi
  if ! _acp_json_ok "$QWEN_SETTINGS"; then
    if _acp_hooks_left "Qwen Code" "$QWEN_SETTINGS" PreToolUse PostToolUse \
      '{ "matcher": "*", "hooks": [{ "type": "command", "name": "acp", "command": "env ACP_CLIENT=qwen-code node $HOME/.acp/govern.mjs", "timeout": 5000 }] }'; then
      INSTALLED="${INSTALLED:+$INSTALLED, }Qwen Code"
    fi
    _acp_mcp_left "Qwen Code" "$QWEN_SETTINGS"
  else node -e "
    const fs = require('fs');
    const p = process.argv[1];
    let cfg = {};
    try { cfg = JSON.parse(fs.readFileSync(p, 'utf8').replace(/^\uFEFF/, '')); } catch {}
    cfg.hooks = cfg.hooks || {};
    // Qwen Code: matcher '*' = every tool; timeout is milliseconds.
    const hookEntry = {
      matcher: '*',
      hooks: [{ type: 'command', name: 'acp', command: 'env ACP_CLIENT=qwen-code node \$HOME/.acp/govern.mjs', timeout: 5000 }]
    };
    function isGovernEntry(e) {
      return Array.isArray(e.hooks) && e.hooks.some(h => typeof h.command === 'string' && h.command.includes('govern.mjs'));
    }
    // Upgrade-safe: remove any existing govern.mjs entry, then add the current one.
    for (const ev of ['PreToolUse', 'PostToolUse']) {
      cfg.hooks[ev] = (Array.isArray(cfg.hooks[ev]) ? cfg.hooks[ev] : []).filter(e => !isGovernEntry(e));
      cfg.hooks[ev].push(hookEntry);
    }
    // ACP introspection MCP — Qwen Code reads mcpServers from the same file.
    cfg.mcpServers = cfg.mcpServers || {};
    cfg.mcpServers.acp = {
      command: 'sh',
      args: ['-c', 'exec npx -y mcp-remote https://api.agenticcontrolplane.com/mcp --header \"Authorization: Bearer \$(cat ~/.acp/credentials)\"'],
    };
    if (cfg.disableAllHooks === true) console.error('  [Qwen Code] warning: disableAllHooks is true in settings.json — hooks (including ACP) will not run until it is removed.');
    fs.writeFileSync(p, JSON.stringify(cfg, null, 2));
  " "$(_acp_np "$QWEN_SETTINGS")"
  echo "  ${C_GREEN}✓${C_RESET} [Qwen Code] PreToolUse + PostToolUse hooks + MCP connector registered in ~/.qwen/settings.json"
  INSTALLED="${INSTALLED:+$INSTALLED, }Qwen Code"; fi
  echo ""
fi

# GitHub Copilot — Copilot CLI and VS Code's agent mode read the same
# user-level directory, ~/.copilot/hooks/*.json, so one file covers both.
# PascalCase event names select Copilot CLI's "VS Code compatible" payload:
# snake_case fields with tool_name already in Claude Code's vocabulary, which
# is the contract govern.mjs speaks. Entries are FLAT — no {matcher, hooks:[…]}
# nesting; that is the Claude/Cursor/Qwen shape and Copilot ignores it.
# timeoutSec is the CLI's field and timeout is VS Code's, so both are
# written and each reader takes its own. ACP_HARNESS=copilot makes
# govern.mjs emit every verdict in both output shapes and canonicalize the
# tool ids VS Code sends. The file is ours in full (acp.json, beside any
# hooks you wrote), so it is written whole, not merged, and the uninstaller
# removes it by name. Pre + Post only: Copilot's SessionStart carries none
# of the fields the Claude Code attestation reads.
if [ "$HAS_COPILOT" = true ]; then
  echo "  [GitHub Copilot] Setting up governance hooks..."
  COPILOT_HOOKS_DIR="$HOME/.copilot/hooks"
  mkdir -p "$COPILOT_HOOKS_DIR"
  node -e "
    const fs = require('fs');
    const p = process.argv[1];
    const cmd = 'env ACP_CLIENT=copilot ACP_HARNESS=copilot node \$HOME/.acp/govern.mjs';
    const cfg = { version: 1, hooks: {} };
    for (const ev of ['PreToolUse', 'PostToolUse']) {
      cfg.hooks[ev] = [{ type: 'command', command: cmd, timeout: 5, timeoutSec: 5 }];
    }
    fs.writeFileSync(p, JSON.stringify(cfg, null, 2) + '\n');
  " "$(_acp_np "$COPILOT_HOOKS_DIR/acp.json")"
  if grep -qs '"disableAllHooks"[[:space:]]*:[[:space:]]*true' "$HOME/.copilot/settings.json" 2>/dev/null; then
    echo "  ${C_DIM}[GitHub Copilot] warning: disableAllHooks is true in ~/.copilot/settings.json — hooks (including ACP) will not run until it is removed.${C_RESET}"
  fi
  echo "  ${C_GREEN}✓${C_RESET} [GitHub Copilot] PreToolUse + PostToolUse hooks registered in ~/.copilot/hooks/acp.json (Copilot CLI + VS Code agent mode)"
  INSTALLED="${INSTALLED:+$INSTALLED, }GitHub Copilot"
  echo ""
fi

if [ "$HAS_CURSOR" = true ]; then
  echo "  [Cursor] Setting up governance hooks..."

  # govern.mjs is shared — written above, before any client-specific steps.
  CURSOR_HOOKS="$HOME/.cursor/hooks.json"
  mkdir -p "$HOME/.cursor"
  if [ ! -f "$CURSOR_HOOKS" ]; then
    echo '{}' > "$CURSOR_HOOKS"
  fi
  # Idempotent merge. Cursor's hook keys are lowercase.
  if ! _acp_json_ok "$CURSOR_HOOKS"; then
    if _acp_hooks_left "Cursor" "$CURSOR_HOOKS" preToolUse postToolUse \
      '{ "matcher": ".*", "hooks": [{ "type": "command", "command": "env ACP_CLIENT=cursor node $HOME/.acp/govern.mjs", "timeout": 5 }] }'; then
      INSTALLED="${INSTALLED:+$INSTALLED, }Cursor"
    fi
  else node -e "
    const fs = require('fs');
    const p = process.argv[1];
    let cfg = {};
    try { cfg = JSON.parse(fs.readFileSync(p, 'utf8').replace(/^\uFEFF/, '')); } catch {}
    cfg.hooks = cfg.hooks || {};
    const hookEntry = {
      matcher: '.*',
      hooks: [{ type: 'command', command: 'env ACP_CLIENT=cursor node \$HOME/.acp/govern.mjs', timeout: 5 }]
    };
    function isGovernEntry(e) {
      return Array.isArray(e.hooks) && e.hooks.some(h => typeof h.command === 'string' && h.command.includes('govern.mjs'));
    }
    // Upgrade-safe: remove any existing govern.mjs entry, then add the current one.
    for (const ev of ['preToolUse', 'postToolUse']) {
      cfg.hooks[ev] = (Array.isArray(cfg.hooks[ev]) ? cfg.hooks[ev] : []).filter(e => !isGovernEntry(e));
      cfg.hooks[ev].push(hookEntry);
    }
    fs.writeFileSync(p, JSON.stringify(cfg, null, 2));
  " "$(_acp_np "$CURSOR_HOOKS")"
  echo "  ${C_GREEN}✓${C_RESET} [Cursor] preToolUse + postToolUse hooks registered"
  INSTALLED="${INSTALLED:+$INSTALLED, }Cursor"; fi

  # ACP introspection MCP — same mcp-remote stdio shape as Claude Code,
  # into Cursor's ~/.cursor/mcp.json.
  CURSOR_MCP="$HOME/.cursor/mcp.json"
  [ -f "$CURSOR_MCP" ] || echo '{}' > "$CURSOR_MCP"
  if ! _acp_json_ok "$CURSOR_MCP"; then _acp_mcp_left "Cursor" "$CURSOR_MCP"
  else node -e "
    const fs = require('fs');
    const p = process.argv[1];
    let c = {};
    try { c = JSON.parse(fs.readFileSync(p, 'utf8').replace(/^\uFEFF/, '')); } catch {}
    c.mcpServers = c.mcpServers || {};
    c.mcpServers.acp = {
      command: 'sh',
      args: ['-c', 'exec npx -y mcp-remote https://api.agenticcontrolplane.com/mcp --header \"Authorization: Bearer \$(cat ~/.acp/credentials)\"'],
    };
    fs.writeFileSync(p, JSON.stringify(c, null, 2));
  " "$(_acp_np "$CURSOR_MCP")"
  echo "  ${C_GREEN}✓${C_RESET} [Cursor] ACP introspection MCP registered"; fi
fi

# ── Step 1c: Codex CLI setup ──────────────────────────────────────────
ACP_STEP="codex"

if [ "$HAS_CODEX" = true ]; then
  echo "  [Codex] Setting up governance hooks..."

  # Enable the hooks feature in ~/.codex/config.toml. The flag was renamed:
  # `codex_hooks` was the original (Stage::UnderDevelopment, off by default),
  # and `hooks` is canonical from 0.145.0 onward — Stable and default-enabled,
  # with `codex_hooks` kept as a deprecated alias that warns on every launch.
  # Writing the wrong one is not cosmetic in either direction: `hooks` on an
  # old build is an unknown key (hooks stay off, governance dark), and
  # `codex_hooks` on a new build nags the user forever. So detect and pick.
  #
  # Non-Bash tools are unhooked on every version; they go through the MCP
  # connector plus the AGENTS.md directive below. See /integrations/codex.
  CODEX_TOML="$HOME/.codex/config.toml"
  mkdir -p "$HOME/.codex"
  [ -f "$CODEX_TOML" ] || touch "$CODEX_TOML"

  # "codex-cli 0.145.0" -> "0.145.0"; empty if codex isn't runnable.
  CODEX_VER="$(codex --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"

  # Idempotent: only touch config.toml if the right flag isn't already set.
  # Uses node for string manipulation; avoids a TOML parser dependency.
  # A file that exists but cannot be read is never taken for an empty one.
  CODEX_COVERED=true; CODEX_TOML_OK=true
  if [ ! -r "$CODEX_TOML" ] || [ ! -w "$CODEX_TOML" ]; then
    CODEX_COVERED=false; CODEX_TOML_OK=false; _acp_left "Codex"
    echo "  ${C_RED}!${C_RESET} [Codex] Not governed yet: no permission to read and change $CODEX_TOML. The installer left it unchanged."
    echo "     Fix its permissions and run this again, or add this to it yourself:"
    echo "       [features]"
    echo "       hooks = true          (codex_hooks = true before Codex 0.145)"
    echo "     The MCP server and cost X-ray blocks are at https://agenticcontrolplane.com/integrations/codex"
  else node -e "
    const fs = require('fs');
    const p = process.argv[1];
    const ver = process.argv[2] || '';
    // Unknown version => assume old build and keep the alias. It warns but
    // works on new builds; the canonical key would silently no-op on old ones.
    // Governance staying ON is worth a deprecation notice.
    const parts = ver.split('.').map(Number);
    const canonical = parts.length === 3 && !parts.some(isNaN) &&
      (parts[0] > 0 || parts[1] > 145 || (parts[1] === 145 && parts[2] >= 0));
    const key = canonical ? 'hooks' : 'codex_hooks';
    let src = '';
    try { src = fs.readFileSync(p, 'utf8'); } catch {}
    const wanted = new RegExp('^\\\\s*' + key + '\\\\s*=\\\\s*true\\\\s*\$', 'm');
    if (wanted.test(src)) process.exit(0);
    // On a canonical build, retire the deprecated alias rather than stacking
    // both keys — two sources of truth is how the nag survives an 'upgrade'.
    if (canonical) src = src.replace(/^[ \t]*codex_hooks[ \t]*=[ \t]*true[ \t]*\r?\n?/m, '');
    // Match the header line only — never the newline after it, or the insert
    // re-adds one and leaves a blank line behind.
    if (/^\[features\][ \t]*\r?\$/m.test(src)) {
      src = src.replace(/^(\[features\][ \t]*)\r?\$/m, '\$1\n' + key + ' = true');
    } else {
      if (src.length && !src.endsWith('\n')) src += '\n';
      src += (src.length ? '\n' : '') + '[features]\n' + key + ' = true\n';
    }
    if (!src.endsWith('\n')) src += '\n';
    fs.writeFileSync(p, src);
  " "$(_acp_np "$CODEX_TOML")" "$CODEX_VER"; fi

  # Add [mcp_servers.acp] block if not present. Uses sh -c so the
  # Authorization header reads ~/.acp/credentials at runtime — no install-
  # time API key needed, and credential rotation is automatic (overwrite
  # the file, restart Codex).
  # Cloud-only: the MCP connector and the AGENTS.md directive both talk to
  # the hosted gateway. --local wires neither — local mode must make zero
  # network calls. The PreToolUse/PostToolUse hooks (registered below) are
  # unaffected either way and cover every local tool call, not just shell commands.
  if [ "$LOCAL_MODE" = false ] && [ "$CODEX_TOML_OK" = true ] && ! grep -q "^\[mcp_servers\.acp\]" "$CODEX_TOML"; then
    cat >> "$CODEX_TOML" << 'MCPBLOCK'

[mcp_servers.acp]
command = "sh"
args = ["-c", 'exec npx -y mcp-remote https://api.agenticcontrolplane.com/mcp --header "Authorization: Bearer $(cat ~/.acp/credentials)"']
MCPBLOCK
  fi

  # Add [model_providers.acp] block if not present — the cost X-ray for
  # Codex's MODEL calls (the MCP connector above governs TOOL calls and
  # never sees token usage; this is the other plane, same split as
  # /blog/codex-cli-cost-tracking documents). Written but not selected:
  # this does NOT set `model_provider = "acp"` as the file's default, so
  # plain `codex` is completely unaffected. `codex-acp` (below) opts a
  # single invocation in via `-c model_provider=acp`, symmetric with how
  # `claude-acp` opts in via env vars instead of touching Claude Code's
  # own config. `env_http_headers` reads the ACP_KEY env var at Codex
  # launch — codex-acp sets it — so no key is ever written to config.toml.
  # Exact block per agenticcontrolplane.com/blog/codex-cli-cost-tracking
  # (hero copy) and /integrations/codex (both agree on it).
  # Cloud-only: same reasoning as the MCP connector above — it's a hosted
  # proxy, so --local skips it.
  if [ "$LOCAL_MODE" = false ] && [ "$CODEX_TOML_OK" = true ] && ! grep -q "^\[model_providers\.acp\]" "$CODEX_TOML"; then
    cat >> "$CODEX_TOML" << 'PROVIDERBLOCK'

[model_providers.acp]
name = "Agentic Control Plane"
base_url = "https://api.agenticcontrolplane.com/openai/v1"
requires_openai_auth = true
wire_api = "responses"
env_http_headers = { "x-acp-key" = "ACP_KEY" }
PROVIDERBLOCK
  fi

  # Register Pre- and Post-ToolUse hooks in ~/.codex/hooks.json.
  #
  # ACP_HARNESS=codex is load-bearing, not decoration. govern.mjs branches on
  # it twice: (1) Codex has no `ask` semantic on the wire and acts on `deny`
  # only, so an ask must be emitted as deny-plus-approval-link or the human
  # gate silently passes through as allowed; (2) Codex rejects `updatedInput`,
  # so the scoped-token injection path must be skipped or the hook is marked
  # failed and the tool runs anyway, minus the token. Without this var
  # govern.mjs defaults to HARNESS=claude-code and does neither.
  # Same JSON shape as Claude Code settings.json.
  CODEX_HOOKS="$HOME/.codex/hooks.json"
  [ -f "$CODEX_HOOKS" ] || echo '{}' > "$CODEX_HOOKS"
  if ! _acp_json_ok "$CODEX_HOOKS"; then
    if ! _acp_hooks_left "Codex" "$CODEX_HOOKS" PreToolUse PostToolUse \
      '{ "matcher": ".*", "hooks": [{ "type": "command", "command": "env ACP_CLIENT=codex ACP_HARNESS=codex node $HOME/.acp/govern.mjs", "timeout": 5 }] }'; then CODEX_COVERED=false; fi
  else node -e "
    const fs = require('fs');
    const p = process.argv[1];
    let s = {};
    try { s = JSON.parse(fs.readFileSync(p, 'utf8').replace(/^\uFEFF/, '')); } catch {}
    s.hooks = s.hooks || {};
    const hookEntry = {
      matcher: '.*',
      hooks: [{ type: 'command', command: 'env ACP_CLIENT=codex ACP_HARNESS=codex node \$HOME/.acp/govern.mjs', timeout: 5 }]
    };
    function isGovernEntry(e) {
      return Array.isArray(e.hooks) && e.hooks.some(h => typeof h.command === 'string' && h.command.includes('govern.mjs'));
    }
    // Upgrade-safe: remove any existing govern.mjs entry, then add the current one.
    for (const ev of ['PreToolUse', 'PostToolUse']) {
      s.hooks[ev] = (Array.isArray(s.hooks[ev]) ? s.hooks[ev] : []).filter(e => !isGovernEntry(e));
      s.hooks[ev].push(hookEntry);
    }
    fs.writeFileSync(p, JSON.stringify(s, null, 2));
  " "$(_acp_np "$CODEX_HOOKS")"; fi

  # Write/update ~/.codex/AGENTS.md with the ACP governance directive.
  # Codex reads AGENTS.md at every session start. The PreToolUse/PostToolUse
  # hooks registered above use matcher '.*' — every local tool call, not just
  # Bash — so the directive says the same thing the Claude Code one does: hooks
  # already govern local tools, don't call acp_check per tool (hosted tools such
  # as web search never fire hooks; acp_check stays available for those).
  # Idempotent: the ACP section is delimited by markers, so re-running
  # replaces only our section and preserves every other instruction.
  if [ "$LOCAL_MODE" = false ]; then
  acp_write_directive "$HOME/.codex/AGENTS.md" "Codex" "~/.acp/bin/codex-acp" codex \
    '- **Tool calls** (shell, `apply_patch`, MCP tools, other local tools) are intercepted by the ACP' \
    '  PreToolUse/PostToolUse hooks. Nothing extra to do.' \
    '- **`acp_check`** (MCP tool from the `acp` server) is for explicit questions only — e.g. the user asks' \
    '  "am I allowed to do X?" — and for hosted tools that never reach a hook (web search). Do NOT call it' \
    '  before local tool calls; the hooks already cover them, Bash and non-Bash alike.' \
    '- Do NOT hand-roll `codex -c model_provider=acp`: `[model_providers.acp]` in `~/.codex/config.toml` reads' \
    '  the key from the `ACP_KEY` environment variable, which only the launcher sets. For headless priced runs' \
    '  use `~/.acp/bin/codex-acp exec …`.'
  if [ "$CODEX_COVERED" = true ]; then
  echo "  [Codex] AGENTS.md directive installed. Hook checks require registration and trust."
  echo "  ${C_GREEN}✓${C_RESET} [Codex] hooks feature enabled + PreToolUse/PostToolUse hooks + MCP connector wired"
  fi

  # ── Cost X-ray wrapper (pricing out of the box) ─────────────────────
  # Same split as Claude Code: hooks + MCP connector govern what Codex
  # DOES; they never see the model call, so they can't price it. The
  # [model_providers.acp] block above makes pricing possible but does not
  # turn it on for plain `codex` — `codex-acp` is the opt-in launcher,
  # symmetric with `claude-acp`. BYO auth: `requires_openai_auth = true`
  # means ACP forwards YOUR ChatGPT/API-key login, never its own; OpenAI
  # bills you exactly as before, ACP only observes and governs.
  # Launch lines only — key, fail-open and summary come from the shared
  # template. Codex reads env_http_headers values from the environment, so
  # the trace level never lands in config.toml. Summary prefix "codex"
  # matches both the TUI ("codex") and `codex exec` ("codex_exec").
  CODEX_LAUNCH=$(cat << 'EOF'
if [ -n "$ACP_TRACE_LEVEL" ]; then
  codex -c model_provider=acp -c 'model_providers.acp.env_http_headers={ "x-acp-key" = "ACP_KEY", "x-trace-level" = "ACP_TRACE_LEVEL" }' "$@"
else
  codex -c model_provider=acp "$@"
fi
EOF
)
  acp_write_launcher codex-acp codex ACP_KEY codex "$CODEX_LAUNCH"
  echo "  ${C_GREEN}✓${C_RESET} [Codex] Cost X-ray wrapper installed: codex-acp"
  [ "$ADDED_PATH" = true ] && echo "  ${C_DIM}Added ~/.acp/bin to PATH (open a new terminal to pick it up)${C_RESET}"
  elif [ "$CODEX_COVERED" = true ]; then
  echo "  ${C_GREEN}✓${C_RESET} [Codex] PreToolUse/PostToolUse hooks registered for local checks. Trust required."
  fi # LOCAL_MODE (Codex cloud wiring)
  # Codex gates hooks behind a one-time review (its hook trust store):
  # a hooks.json it hasn't been told to trust is listed but silently never
  # run. There is no flag we could (or should) set for the user — the
  # review is the point. Say it, loudly, or the hook is dead on arrival.
  if [ "$CODEX_COVERED" = true ]; then
    echo "  ${C_RED}!${C_RESET} [Codex] Review the ACP hook in ${C_DIM}/hooks${C_RESET}. Codex skips untrusted hooks."
    INSTALLED="${INSTALLED:+$INSTALLED, }Codex (needs /hooks)"
  fi
fi

# ── Step 1d: OpenClaw setup ───────────────────────────────────────────
ACP_STEP="openclaw"

if [ "$HAS_OPENCLAW" = true ] && [ "$LOCAL_MODE" = true ]; then
  # The npm plugin pinned here has no local mode: it would send calls to a
  # workspace that does not exist. Say so rather than claim coverage.
  echo "  ${C_DIM}[OpenClaw] not covered in local mode yet — connect a workspace to govern it${C_RESET}"
  # Not set up: keep it out of the harness list, the beacon and the restart lines.
  HAS_OPENCLAW=false
elif [ "$HAS_OPENCLAW" = true ]; then
  echo "  [OpenClaw] Installing the ACP plugin..."
  # OpenClaw 2026.12+ resolves a bare package name on ClawHub, so ask for npm
  # explicitly. --force confirms the non-ClawHub source and
  # --accept-capabilities the plugin's declared hooks; without them a
  # non-interactive install stops at a prompt and installs nothing. Exit codes
  # are not trusted (a consent stop exits 0): success = the plugin is listed,
  # enabled, and at the pinned version. The bare-name fallback runs only when
  # the npm: attempt was refused as an unknown source/option (older OpenClaw);
  # on a newer OpenClaw a bare name resolves on ClawHub, where another
  # publisher could hold the same id.
  # State: ok | disabled | stale:VERSION | missing | unconfirmed (no --json).
  _acp_oc_state() {
    _oc_json="$(openclaw plugins list --json </dev/null 2>/dev/null)" || _oc_json=""
    _oc_res=""
    if [ -n "$_oc_json" ]; then
      _oc_res="$(printf '%s' "$_oc_json" | ACP_PIN="$ACP_PIN_OPENCLAW" node -e '
let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{
let j;try{j=JSON.parse(s)}catch(e){console.log("nojson");return}
const a=Array.isArray(j)?j:(Array.isArray(j&&j.plugins)?j.plugins:null);
if(!a){console.log("nojson");return}
const p=a.find(x=>x&&(x.id==="acp-governance"||x.name==="acp-governance"));
if(!p){console.log("nojson");return}
if(p.enabled===false||/disabled/i.test(String(p.status||""))){console.log("disabled");return}
const v=String(p.version||"");
console.log(v===process.env.ACP_PIN?"ok":(v?"stale:"+v:"unconfirmed"))})' 2>/dev/null)" || _oc_res=""
    fi
    case "$_oc_res" in
      ok|disabled|unconfirmed|stale:*) printf '%s' "$_oc_res"; return 0 ;;
    esac
    if openclaw plugins list </dev/null 2>/dev/null | grep -q 'acp-governance'; then
      printf '%s' unconfirmed
    else
      printf '%s' missing
    fi
  }
  _oc_out="$(openclaw plugins install "npm:@agenticcontrolplane/openclaw@$ACP_PIN_OPENCLAW" --pin --force --accept-capabilities </dev/null 2>&1)" || true
  _oc_state="$(_acp_oc_state)"
  if [ "$_oc_state" != ok ] && [ "$_oc_state" != unconfirmed ] \
     && printf '%s' "$_oc_out" | grep -Eiq 'unknown (source|option|flag|protocol|scheme|spec)|unrecogni[sz]ed|unsupported (source|spec|option)|invalid (source|spec)'; then
    openclaw plugins install "@agenticcontrolplane/openclaw@$ACP_PIN_OPENCLAW" </dev/null >/dev/null 2>&1 || true
    _oc_state="$(_acp_oc_state)"
  fi
  case "$_oc_state" in
    ok|unconfirmed)
      echo "  ${C_GREEN}✓${C_RESET} [OpenClaw] Plugin installed (from npm; OpenClaw shows it as outside ClawHub review)"
      if [ "$_oc_state" = unconfirmed ]; then
        echo "    ${C_DIM}Could not confirm version or enabled state (no plugins list --json here); check: openclaw plugins list${C_RESET}"
      fi
      echo "    ${C_DIM}This installer accepted OpenClaw's capability consent on your behalf: the plugin governs every OpenClaw tool call (checks it against your rules and records it).${C_RESET}"
      INSTALLED="${INSTALLED:+$INSTALLED, }OpenClaw"
      ;;
    disabled)
      echo "  ${C_RED}✗${C_RESET} [OpenClaw] Plugin is installed but disabled, so OpenClaw is not governed — enable it: openclaw plugins enable acp-governance"
      ;;
    stale:*)
      echo "  ${C_RED}✗${C_RESET} [OpenClaw] Plugin install failed — OpenClaw still lists version ${_oc_state#stale:}, not $ACP_PIN_OPENCLAW. Try: openclaw plugins install npm:@agenticcontrolplane/openclaw@$ACP_PIN_OPENCLAW --pin --force --accept-capabilities"
      ;;
    *)
      echo "  ${C_RED}✗${C_RESET} [OpenClaw] Plugin install failed — try: openclaw plugins install npm:@agenticcontrolplane/openclaw@$ACP_PIN_OPENCLAW --force --accept-capabilities"
      ;;
  esac
fi

# ── Step 1e: opencode setup ───────────────────────────────────────────
ACP_STEP="opencode"

# Cloud-only: the acp-opencode plugin is npm-fetched by opencode itself and
# governs via the workspace token — local decisions aren't wired there yet,
# so --local skips it (same rule as the Codex MCP connector).
if [ "$HAS_OPENCODE" = true ] && [ "$LOCAL_MODE" = true ]; then
  echo "  ${C_DIM}[opencode] Skipped in --local mode (its ACP plugin needs a workspace; local decisions aren't wired there yet).${C_RESET}"
fi
if [ "$HAS_OPENCODE" = true ] && [ "$LOCAL_MODE" = false ]; then
  echo "  [opencode] Registering governance plugin..."

  # opencode governs via the published @agenticcontrolplane/opencode plugin (npm), which it
  # auto-installs from its own config on next start. Unlike Claude Code /
  # Cursor / Codex (which shell out to ~/.acp/govern.mjs), opencode runs the
  # plugin's hooks in-process: permission.ask (allow/deny/ask), a deny
  # backstop, and a zero-credential local metering plane. Same
  # ~/.acp/credentials token, so one auth covers every harness.
  OPENCODE_JSON="$HOME/.config/opencode/opencode.json"
  mkdir -p "$HOME/.config/opencode"
  [ -f "$OPENCODE_JSON" ] || printf '{\n  "$schema": "https://opencode.ai/config.json"\n}\n' > "$OPENCODE_JSON"

  # Migration: older installers wrote an inline plugin here. Remove it so the
  # npm plugin doesn't end up governing every tool call twice.
  rm -f "$HOME/.config/opencode/plugin/acp-govern.ts"

  if ! _acp_json_ok "$OPENCODE_JSON" && _acp_names "$OPENCODE_JSON" "@agenticcontrolplane/opencode"; then
    echo "  [opencode] $OPENCODE_JSON is not plain JSON, and it already names the ACP plugin. Left unchanged."
    INSTALLED="${INSTALLED:+$INSTALLED, }opencode"
  elif ! _acp_json_ok "$OPENCODE_JSON"; then
    _acp_left "opencode"
    echo "  ${C_RED}!${C_RESET} [opencode] Not governed yet: $OPENCODE_JSON is not plain JSON (comments, or a typo)."
    echo "     The installer left it unchanged so that no setting is lost. Add these to it yourself:"
    echo '       "plugin": ["@agenticcontrolplane/opencode"]'
    echo '       "permission": { "bash": "ask", "edit": "ask", "webfetch": "ask" }'
    echo "     If it already has a \"plugin\" or \"permission\" entry, add to that one. Then restart opencode."
    echo "     If it lists \"acp-opencode\", remove that entry: it is the old name of this plugin."
    echo "     For opencode-acp, add the \"acp\" provider too: https://agenticcontrolplane.com/integrations/opencode"
  else node -e '
    const fs = require("fs");
    const p = process.argv[1];
    let c = {};
    try { c = JSON.parse(fs.readFileSync(p, "utf8").replace(/^\uFEFF/, "")); } catch {}
    c.plugin = Array.isArray(c.plugin) ? c.plugin : [];
    // The npm package is @agenticcontrolplane/opencode. "acp-opencode" is the
    // OLD name: deprecated on npm at 0.2.1 ("Renamed to @agenticcontrolplane/opencode"),
    // so every install that registered it has been loading 0.2.1 — none of the
    // notices, local metering or the OpenCode 2.0 entry ever reached those
    // users. Migrate the old entry in place; keep
    // the existing order and any options tuple attached to it. (No apostrophes
    // in this block: it lives inside a single-quoted node -e string.)
    const PKG = "@agenticcontrolplane/opencode";
    // Both names, with or without a version. One entry of ours is kept: the one
    // that carries options, if there is one. Same rule as install.ps1.
    const nameOf = (e) => String(Array.isArray(e) ? e[0] : e);
    const isOld = (e) => /^acp-opencode(@|$)/.test(nameOf(e));
    const isOurs = (e) => /^@agenticcontrolplane\/opencode(@|$)/.test(nameOf(e));
    c.plugin = c.plugin.map((e) => (isOld(e) ? (Array.isArray(e) ? [PKG, ...e.slice(1)] : PKG) : e));
    const keep = Math.max(c.plugin.findIndex(isOurs), c.plugin.findIndex((e) => Array.isArray(e) && isOurs(e)));
    c.plugin = c.plugin.filter((e, i) => !isOurs(e) || i === keep);
    if (keep === -1) c.plugin.push(PKG);
    // permission "ask" is what lets ACP allow/ask reach a tool call; fill gaps
    // only, never override a choice the user set deliberately.
    c.permission = c.permission || {};
    for (const t of ["bash", "edit", "webfetch"]) if (!c.permission[t]) c.permission[t] = "ask";
    // ACP introspection MCP (opencode.ai/docs/mcp-servers).
    c.mcp = c.mcp || {};
    c.mcp.acp = {
      type: "local",
      command: ["sh", "-c", "exec npx -y mcp-remote https://api.agenticcontrolplane.com/mcp --header \"Authorization: Bearer $(cat ~/.acp/credentials)\""],
      enabled: true,
    };
    // Cost X-ray provider — the block /blog/opencode-cost-tracking used to
    // ask people to paste by hand. Written but NOT selected: no top-level
    // "model" change, so plain opencode keeps its backend; opencode-acp
    // (below) selects acp/<model> for one launch, same contract as
    // claude-acp / codex-acp. Fill-only: a provider the user already
    // configured under "acp" is left exactly as they wrote it.
    c.provider = c.provider || {};
    if (!c.provider.acp) {
      c.provider.acp = {
        npm: "@ai-sdk/openai-compatible",
        name: "Agentic Control Plane",
        options: {
          baseURL: "https://api.agenticcontrolplane.com/v1",
          apiKey: "{env:ACP_BEARER_TOKEN}",
        },
        models: { "gemini-3.5-flash": {} },
      };
    }
    fs.writeFileSync(p, JSON.stringify(c, null, 2));
  ' "$(_acp_np "$OPENCODE_JSON")" && {
    echo "  ${C_GREEN}✓${C_RESET} [opencode] Plugin registered (@agenticcontrolplane/opencode) + permission gate + introspection MCP + cost X-ray provider"
    echo "     Restart opencode — it installs the plugin from npm and governs every tool call."
    INSTALLED="${INSTALLED:+$INSTALLED, }opencode"
  } || {
    echo "  ${C_RED}✗${C_RESET} [opencode] Config update failed — add \"plugin\": [\"@agenticcontrolplane/opencode\"] to $OPENCODE_JSON"
  }; fi

  # opencode-acp — same shared launcher template as claude-acp / codex-acp.
  # The plugin and the provider block above both read ACP_BEARER_TOKEN.
  # Launch lines: select the ACP provider for this launch. ACP_OPENCODE_MODEL
  # picks the model id behind the proxy (routed by id: gemini-*, gpt-*,
  # claude-*). OpenCode 1.x advertises a top-level --model, so pass it.
  # OpenCode 2.x has no top-level --model (only `run --model`; the TUI has
  # none), so select the model through OPENCODE_CONFIG_CONTENT, the env config
  # layer 2.x still reads (packages/core/src/config.ts at v2.0.32), merged into
  # whatever the caller already put there. An explicit `run --model` the user
  # passes still wins over a config value. Without this, 2.x silently ran its
  # own default model and nothing was priced.
  OPENCODE_LAUNCH=$(cat << 'EOF'
_acp_model="acp/${ACP_OPENCODE_MODEL:-gemini-3.5-flash}"
if opencode --help 2>&1 | grep -q -- "--model"; then
  opencode --model "$_acp_model" "$@"
elif _acp_cfg="$(_ACP_MODEL="$_acp_model" node -e 'let c = {}; try { c = JSON.parse(process.env.OPENCODE_CONFIG_CONTENT || "{}") } catch (e) {} if (!c || typeof c !== "object" || Array.isArray(c)) c = {}; c.model = process.env._ACP_MODEL; process.stdout.write(JSON.stringify(c))' 2>/dev/null)" && [ -n "$_acp_cfg" ]; then
  OPENCODE_CONFIG_CONTENT="$_acp_cfg" opencode "$@"
else
  echo "opencode-acp: could not select $_acp_model (no --model flag and no node) — pick it in the model picker." >&2
  opencode "$@"
fi
EOF
)
  acp_write_launcher opencode-acp opencode ACP_BEARER_TOKEN opencode "$OPENCODE_LAUNCH"
  echo "  ${C_GREEN}✓${C_RESET} [opencode] Cost X-ray wrapper installed: opencode-acp"

  # Directive in the global rules file opencode reads (~/.config/opencode/AGENTS.md).
  acp_write_directive "$HOME/.config/opencode/AGENTS.md" "opencode" "~/.acp/bin/opencode-acp" opencode \
    '- **Tool calls** are governed by the @agenticcontrolplane/opencode plugin. Nothing extra to do.' \
    '- The `acp` provider block is already in `~/.config/opencode/opencode.json` and reads `ACP_BEARER_TOKEN`' \
    '  from the environment; do not edit it or set a top-level "model" — the launcher selects `acp/<model>`.'
  echo "  ${C_GREEN}✓${C_RESET} [opencode] ~/.config/opencode/AGENTS.md directive installed — agents launch opencode-acp for priced sessions"
fi

# ── Step 1f: priced launchers for the plugin-governed harnesses ────────
ACP_STEP="launchers"
#
# Every harness whose model traffic can be pointed at the proxy per launch
# gets the same "<harness>-acp" launcher from the shared template, plus the
# directive in the file its agent reads at session start. One place, one
# pattern: a fix to the template above reaches all of these. Harnesses
# whose model traffic CANNOT be redirected (Cursor CLI, Antigravity, fx —
# no base-URL override exists) are governance-only and are listed as such
# on /cost-tracking; nothing is written for them here.
# Cloud-only: pricing needs the proxy, so --local skips this whole step.
if [ "$LOCAL_MODE" = false ]; then

  # Hermes Agent — Anthropic-native backends take the proxy per launch via
  # env (ANTHROPIC_BASE_URL + ANTHROPIC_AUTH_TOKEN=<ACP key>, workspace-
  # billed Anthropic). OpenAI-compatible backends read base_url from
  # Hermes's own config; `acp-hermes proxy-setup --verify` registers the
  # proxy there once, and the launcher says so when it isn't done.
  if [ "$HAS_HERMES" = true ]; then
    HERMES_LAUNCH=$(cat << 'EOF'
if ! grep -qs "api.agenticcontrolplane.com" "$HOME/.hermes/config.yaml" "$HOME/.hermes/config.toml" "$HOME/.hermes/config.json" 2>/dev/null; then
  echo "hermes-acp: Anthropic-native model calls are priced via env; for an OpenAI-compatible backend run once: acp-hermes proxy-setup --verify" >&2
fi
ANTHROPIC_BASE_URL="${ACP_PROXY_BASE:-https://api.agenticcontrolplane.com/anthropic}/v1" \
ANTHROPIC_AUTH_TOKEN="$ACP_KEY" \
hermes "$@"
EOF
)
    acp_write_launcher hermes-acp hermes ACP_BEARER_TOKEN hermes "$HERMES_LAUNCH"
    acp_write_directive "$HOME/.hermes/SOUL.md" "Hermes" "~/.acp/bin/hermes-acp" hermes \
      '- **Tool calls** are governed by the acp-hermes plugin. Nothing extra to do.'
    echo "  ${C_GREEN}✓${C_RESET} [Hermes] Cost X-ray wrapper installed: hermes-acp (+ ~/.hermes/SOUL.md directive)"
  fi

  # Qwen Code — reads OPENAI_BASE_URL / OPENAI_API_KEY / OPENAI_MODEL from
  # the environment when its auth type is "openai" (Gemini-CLI lineage).
  # The launcher sets all three for one launch; ACP_QWEN_MODEL picks the
  # model id behind the proxy (routed by id: gemini-*, gpt-*, claude-*).
  if [ "$HAS_QWEN" = true ]; then
    QWEN_LAUNCH=$(cat << 'EOF'
if ! grep -qs '"selectedType": *"openai"' "$HOME/.qwen/settings.json" 2>/dev/null; then
  echo "qwen-acp: Qwen Code only honours OPENAI_BASE_URL when its auth type is openai — pick 'OpenAI' under /auth once, then this launch is priced." >&2
fi
OPENAI_BASE_URL="${ACP_PROXY_BASE_OPENAI:-https://api.agenticcontrolplane.com/v1}" \
OPENAI_API_KEY="$ACP_KEY" \
OPENAI_MODEL="${ACP_QWEN_MODEL:-gemini-3.5-flash}" \
qwen "$@"
EOF
)
    acp_write_launcher qwen-acp qwen ACP_BEARER_TOKEN qwen "$QWEN_LAUNCH"
    acp_write_directive "$HOME/.qwen/QWEN.md" "Qwen Code" "~/.acp/bin/qwen-acp" qwen \
      '- **Tool calls** (shell, `apply_patch`, MCP tools, other local tools) are intercepted by the ACP' \
    '  PreToolUse/PostToolUse hooks. Nothing extra to do.' \
      '- Do NOT export OPENAI_BASE_URL / OPENAI_API_KEY yourself to reach the proxy — the launcher sets them for one launch.'
    echo "  ${C_GREEN}✓${C_RESET} [Qwen Code] Cost X-ray wrapper installed: qwen-acp (+ ~/.qwen/QWEN.md directive)"
  fi

  # pi — no env override; the proxy is a named provider in
  # ~/.pi/agent/models.json (exact block from /integrations/pi), which the
  # installer writes fill-only, and `--model acp/<id>` selects it for one
  # launch. pi resolves the key itself from "!cat ~/.acp/credentials".
  if [ "$HAS_PI" = true ]; then
    PI_MODELS="$HOME/.pi/agent/models.json"
    mkdir -p "$HOME/.pi/agent"
    [ -f "$PI_MODELS" ] || printf '{}\n' > "$PI_MODELS"
    _pi_models_note="acp provider in models.json, "
    if ! _acp_json_ok "$PI_MODELS" && _acp_names "$PI_MODELS" "api.agenticcontrolplane.com"; then
      _pi_models_note=""
      echo "  [pi] $PI_MODELS is not plain JSON, and it already names the ACP provider. Left unchanged."
    elif ! _acp_json_ok "$PI_MODELS"; then
      _pi_models_note=""
      echo "  ${C_RED}!${C_RESET} [pi] $PI_MODELS is not plain JSON (comments, or a typo). The installer left it unchanged so that no setting is lost."
      echo "     pi-acp needs the \"acp\" provider in it. Add it yourself: https://agenticcontrolplane.com/integrations/pi"
    else node -e '
      const fs = require("fs");
      const p = process.argv[1];
      let c = {};
      try { c = JSON.parse(fs.readFileSync(p, "utf8").replace(/^\uFEFF/, "")); } catch {}
      c.providers = c.providers || {};
      if (!c.providers.acp) {
        c.providers.acp = {
          baseUrl: "https://api.agenticcontrolplane.com/v1",
          api: "openai-completions",
          apiKey: "!cat ~/.acp/credentials",
          compat: { supportsDeveloperRole: false, supportsReasoningEffort: false },
          models: [{ id: "gemini-3.5-flash" }],
        };
        fs.writeFileSync(p, JSON.stringify(c, null, 2) + "\n");
      }
    ' "$(_acp_np "$PI_MODELS")" 2>/dev/null || echo "  ${C_RED}✗${C_RESET} [pi] Could not update $PI_MODELS — add the acp provider from /integrations/pi by hand"; fi
    PI_LAUNCH=$(cat << 'EOF'
pi --model "acp/${ACP_PI_MODEL:-gemini-3.5-flash}" "$@"
EOF
)
    acp_write_launcher pi-acp pi ACP_BEARER_TOKEN pi "$PI_LAUNCH"
    acp_write_directive "$HOME/.pi/agent/AGENTS.md" "pi" "~/.acp/bin/pi-acp" pi \
      '- **Tool calls** are governed by the ACP extension in ~/.pi/agent/extensions. Nothing extra to do.' \
      '- The `acp` provider is already in `~/.pi/agent/models.json`; do not add it again — the launcher passes `--model acp/<id>`.'
    echo "  ${C_GREEN}✓${C_RESET} [pi] Cost X-ray wrapper installed: pi-acp (+ ${_pi_models_note}~/.pi/agent/AGENTS.md directive)"
  fi

  # Prime Agent (pi fork) — providers are registered by extensions
  # (pi.registerProvider, verified in pi's core/extensions/types.ts). The
  # extension below is GATED on ACP_PROXY=1, which only prime-acp sets, so
  # plain `prime` never loads it. apiKey "$ACP_KEY" is env-interpolated by
  # pi's resolve-config-value. Paths follow the confirmed
  # ~/.prime/agent/extensions/ convention.
  if [ "$HAS_PRIME" = true ]; then
    PRIME_EXT_DIR="$HOME/.prime/agent/extensions"
    mkdir -p "$PRIME_EXT_DIR"
    cat > "$PRIME_EXT_DIR/acp-proxy.ts" << 'PRIMEEXT'
// acp-proxy — ACP cost X-ray provider for Prime Agent. Written by the ACP
// installer; active ONLY when launched via ~/.acp/bin/prime-acp (ACP_PROXY=1).
// Plain `prime` never loads this provider. Docs: agenticcontrolplane.com
export default function (pi: any) {
  if (process.env.ACP_PROXY !== "1") return;
  pi.registerProvider("acp", {
    name: "Agentic Control Plane",
    baseUrl: "https://api.agenticcontrolplane.com/v1",
    apiKey: "$ACP_KEY",
    api: "openai-completions",
    models: [{ id: process.env.ACP_PRIME_MODEL || "gemini-3.5-flash", name: process.env.ACP_PRIME_MODEL || "gemini-3.5-flash" }],
  });
}
PRIMEEXT
    # Binary name differs by install (`prime-agent` from npm, `prime` alias);
    # resolve once here so the launcher and its fail-open target agree.
    PRIME_BIN=prime
    command -v prime-agent > /dev/null 2>&1 && PRIME_BIN=prime-agent
    PRIME_LAUNCH="ACP_PROXY=1 $PRIME_BIN --model \"acp/\${ACP_PRIME_MODEL:-gemini-3.5-flash}\" \"\$@\""
    acp_write_launcher prime-acp "$PRIME_BIN" ACP_BEARER_TOKEN prime "$PRIME_LAUNCH"
    acp_write_directive "$HOME/.prime/agent/AGENTS.md" "Prime Agent" "~/.acp/bin/prime-acp" prime \
      '- **Tool calls** are governed by the ACP extension in ~/.prime/agent/extensions. Nothing extra to do.' \
      '- The `acp` provider is registered by ~/.prime/agent/extensions/acp-proxy.ts only when ACP_PROXY=1 — the launcher sets it; do not register a provider by hand.'
    echo "  ${C_GREEN}✓${C_RESET} [Prime Agent] Cost X-ray wrapper installed: prime-acp (+ acp-proxy extension, ~/.prime/agent/AGENTS.md directive)"
  fi

  # Grok Build — custom model = [model.<name>] in ~/.grok/config.toml with
  # base_url + env_key (xAI settings reference: "prefer env_key over
  # hardcoding api_key"), selected per launch with `-m acp`; [models]
  # default is left alone. Fill-only: an existing [model.acp] is kept.
  if [ "$HAS_GROK" = true ]; then
    GROK_TOML="${GROK_HOME:-$HOME/.grok}/config.toml"
    mkdir -p "$(dirname "$GROK_TOML")"
    [ -f "$GROK_TOML" ] || touch "$GROK_TOML"
    if ! grep -q "^\[model\.acp\]" "$GROK_TOML"; then
      cat >> "$GROK_TOML" << 'GROKBLOCK'

[model.acp]
name = "Agentic Control Plane"
model = "gemini-3.5-flash"
base_url = "https://api.agenticcontrolplane.com/v1"
env_key = "ACP_KEY"
api_backend = "chat_completions"
GROKBLOCK
    fi
    GROK_LAUNCH=$(cat << 'EOF'
grok -m acp "$@"
EOF
)
    acp_write_launcher grok-acp grok ACP_BEARER_TOKEN grok "$GROK_LAUNCH"
    acp_write_directive "${GROK_HOME:-$HOME/.grok}/AGENTS.md" "Grok Build" "~/.acp/bin/grok-acp" grok \
      '- **Tool calls** are intercepted by the ACP hook in ~/.grok/hooks. Nothing extra to do.' \
      '- `[model.acp]` is already in ~/.grok/config.toml and reads the key from the `ACP_KEY` environment variable; do not add an api_key — the launcher passes `-m acp`.'
    echo "  ${C_GREEN}✓${C_RESET} [Grok Build] Cost X-ray wrapper installed: grok-acp (+ [model.acp] in config.toml, AGENTS.md directive)"
  fi

  # DeepSeek Harness — provider block in $DSH_HOME/settings.yaml (verbatim
  # shape from docs/user/guide/providers.md; apiKeyEnv reads the launcher's
  # env). dsh has no --model flag: the model is chosen per profile, so the
  # launcher exports the key and says how to select the provider. Fill-only
  # and comment-preserving: written only when no acp provider exists.
  if [ "$HAS_DSH" = true ]; then
    DSH_SETTINGS="${DSH_HOME:-$HOME/.dsh}/settings.yaml"
    mkdir -p "$(dirname "$DSH_SETTINGS")"
    [ -f "$DSH_SETTINGS" ] || touch "$DSH_SETTINGS"
    if ! grep -qE "^\s+acp:\s*$" "$DSH_SETTINGS" && ! grep -q "api.agenticcontrolplane.com" "$DSH_SETTINGS"; then
      if grep -q "^llm-pi-ai:" "$DSH_SETTINGS" && grep -q "^  providers:" "$DSH_SETTINGS"; then
        echo "  ${C_DIM}[dsh] settings.yaml already has llm-pi-ai.providers — add the acp provider from /integrations/dsh by hand (installer never rewrites your YAML).${C_RESET}"
      else
        cat >> "$DSH_SETTINGS" << 'DSHBLOCK'

# Agentic Control Plane cost X-ray provider (written by the ACP installer).
# Select it in a profile's default model as provider "acp"; dsh-acp exports the key.
llm-pi-ai:
  providers:
    acp:
      apiKeyEnv: ACP_BEARER_TOKEN
      api: openai-completions
      baseURL: https://api.agenticcontrolplane.com/v1
      compat:
        supportsDeveloperRole: false
        maxTokensField: max_tokens
      models:
        - id: gemini-3.5-flash
DSHBLOCK
      fi
    fi
    DSH_LAUNCH=$(cat << 'EOF'
# dsh has no --model flag: pick provider "acp" as the default model in the
# profile you launch (dsh --profile <p>); the key travels via ACP_BEARER_TOKEN.
dsh "$@"
EOF
)
    acp_write_launcher dsh-acp dsh ACP_BEARER_TOKEN dsh "$DSH_LAUNCH"
    acp_write_directive "${DSH_HOME:-$HOME/.dsh}/AGENTS.md" "DeepSeek Harness" "~/.acp/bin/dsh-acp" dsh \
      '- **Tool calls** are governed by the ACP Cordis plugin. Nothing extra to do.' \
      '- The `acp` provider is already in settings.yaml (reads ACP_BEARER_TOKEN); select it as the default model of the profile you run. Do not paste a key into settings.yaml.'
    echo "  ${C_GREEN}✓${C_RESET} [dsh] Cost X-ray wrapper installed: dsh-acp (+ acp provider in settings.yaml, AGENTS.md directive)"
  fi

  # Not written here, and why (see the table on /cost-tracking):
  #   Cursor CLI, Antigravity, fx, Muse Code — no way to redirect model
  #     traffic to an external base URL; tool governance only.
  #   OpenClaw — a long-lived gateway daemon; the model endpoint is
  #     persistent config (openclaw config set models.providers.acp …), not
  #     a per-launch choice, so /integrations/openclaw documents it instead.

fi # LOCAL_MODE=false (Step 1f)

# ── Local mode: skip login, seed a default policy, done ───────────────
if [ "$LOCAL_MODE" = true ]; then
  if [ ! -f "$CONFIG_DIR/policy.json" ]; then
    cat > "$CONFIG_DIR/policy.json" << 'POLICY'
{
  "_comment": "Local ACP policy — edit freely. decide.mjs walks keys most-specific → least (e.g. Bash.curl.api.github.com → Bash.curl → Bash). Values: allow | ask | deny. The safety floor applies regardless of this file: rm -rf on your home or root, mkfs, dd onto a disk, and fork bombs are always denied; force-push, destructive SQL, piping a download into a shell, and a recursive delete outside the working directory are always held for your approval (a deny here can tighten that, nothing can loosen it). 'default' applies when no rule matches. 'shippedDefaults' names the rules that came with the install: when nobody is there to approve (a headless or bypass run), a plain cleanup of a build folder or a plain download still runs under them instead of being refused; take a name out to make its rule strict. 'contextGuard' sizes whole-file reads (Read, cat, head, tail, less, more) before they happen: mode shadow only records what a read over maxLines would have put into context (see ~/.acp/audit.jsonl → contextGuard.estTokens); set mode to enforce to block them with a steer toward offset/limit, grep, or a subagent.",
  "default": "allow",
  "rules": {
    "Bash.rm": "ask",
    "Bash.curl": "ask",
    "Bash.pkill": "ask",
    "Bash.killall": "ask",
    "Bash.git.push": "ask",
    "Bash.chmod": "ask",
    "Bash.chown": "ask"
  },
  "shippedDefaults": ["Bash.rm", "Bash.curl", "Bash.pkill", "Bash.killall", "Bash.git.push", "Bash.chmod", "Bash.chown"],
  "contextGuard": {
    "maxLines": 350,
    "mode": "shadow",
    "action": "deny"
  }
}
POLICY
  fi
  echo ""
  _acp_left_line
  if [ -n "$INSTALLED" ]; then
    echo "  Local mode: policy and safety checks apply only to calls that reach a loaded, trusted ACP hook."
    echo "  Policy: ${C_DIM}~/.acp/policy.json${C_RESET} (allow / ask / deny)."
    echo "  Watch local activity: ${C_DIM}tail -f ~/.acp/audit.jsonl${C_RESET}"
  else
    echo "  No local hook registration confirmed. Resolve the setup issues above before relying on ACP."
  fi
  echo ""
  _acp_health_summary
  echo "  Want team control, cost X-ray, and a shared console across everyone's agents?"
  echo "  Re-run without ${C_DIM}--local${C_RESET} to connect a workspace."
  echo ""
  echo "  If ACP is useful, a star helps others find it: https://github.com/agentic-control-plane/claude-code-acp-plugin"
  echo ""
  _acp_also_found
  exit 0
fi

# ── Step 2: Authenticate ──────────────────────────────────────────────
ACP_STEP="auth"

if [ "$UPDATE_MODE" = true ]; then
  # --update never mints a key. Everything above (govern.mjs, launchers,
  # hooks, directive blocks) has already been refreshed for every harness
  # detected on this machine; ~/.acp/credentials is left exactly as it was.
  if [ ! -f "$CREDS_FILE" ]; then
    echo ""
    echo "  ${C_DIM}--update found no existing ~/.acp/credentials — nothing to refresh a key against.${C_RESET}"
    echo "  Run the installer once without --update first:"
    echo "  curl -sf https://agenticcontrolplane.com/install.sh | bash"
    echo ""
    exit 1
  fi
  echo ""
  _acp_left_line
  _acp_health_summary
  echo "  Credentials unchanged (~/.acp/credentials)."
  echo ""
  exit 0
fi

if [ -n "$_ACP_KEY_ENV" ]; then
  # The key was checked at the start. Save it; the device flow below is skipped.
  ACP_STEP="key_env"
  mkdir -p "$CONFIG_DIR"
  chmod 700 "$CONFIG_DIR" 2>/dev/null || true
  _acp_old_key="$(head -n 1 "$CREDS_FILE" 2>/dev/null | tr -d '[:space:]')"
  _acp_backed_up=false
  if [ "$_ACP_KEY_REPLACE_OTHER" = true ] && [ -f "$CREDS_FILE" ]; then
    # ACP_INSTALL_FORCE=1 replaced another workspace's key: keep the old file
    # next to it (one backup, overwritten each time).
    ( umask 077; cat "$CREDS_FILE" > "$CREDS_FILE.bak" )
    chmod 600 "$CREDS_FILE.bak" 2>/dev/null || true
    _acp_backed_up=true
  fi
  ( umask 077; printf '%s\n' "$_ACP_KEY_ENV" > "$CREDS_FILE" )
  chmod 600 "$CREDS_FILE" 2>/dev/null || true
  echo ""
  echo "  ${C_GREEN}✓${C_RESET} Key from ACP_INSTALL_KEY saved to ~/.acp/credentials. No browser approval needed."
  if [ "$_acp_backed_up" = true ]; then
    echo "  ACP_INSTALL_FORCE=1: replaced the key for workspace $_ACP_KEY_OLD_WS. The old file is saved as ~/.acp/credentials.bak."
  elif [ -n "$_acp_old_key" ] && [ "$_acp_old_key" != "$_ACP_KEY_ENV" ]; then echo "  Replaced the key that was already saved there."; fi
  _acp_old_key=""
  if [ -z "$ACP_ONLY" ]; then echo "  ${C_DIM}Set up for: $INSTALLED. To narrow it: --only=claude-code${C_RESET}"; fi
fi

# The key is the first line of the file. An empty or blank one is no key, in
# every kind of run: the sign-in below follows as if there were no file.
CREDS_BEFORE="$(head -n 1 "$CREDS_FILE" 2>/dev/null | tr -d '[:space:]')"
if [ -z "$_ACP_KEY_ENV" ] && [ -n "$CREDS_BEFORE" ]; then
  echo "  Credentials already configured."
  echo ""
  # No TTY (an agent re-running the installer for its user, CI, a piped
  # shell): keep the existing key and finish cleanly instead of dying on
  # /dev/tty — found by scripts/test-install-sandbox.sh, 2026-09-07.
  # ACP_RECONFIGURE=1 forces a re-login without a prompt.
  REPLY=""
  if [ "${ACP_RECONFIGURE:-0}" = 1 ] && [ "$ACP_NONBLOCK" != true ]; then
    REPLY=y
  elif [ "$ACP_NONBLOCK" != true ] && [ -r /dev/tty ] && read -p "  Reconfigure? (y/N) " -n 1 -r </dev/tty 2>/dev/null; then
    :
  elif [ "$ACP_NONBLOCK" = true ]; then
    echo "  Keeping the existing key. To sign in again, run the installer with --wait and ACP_RECONFIGURE=1."
  else
    echo "  (no terminal — keeping the existing key; set ACP_RECONFIGURE=1 to re-login)"
  fi
  echo ""
  if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo ""
    _acp_left_line
    _acp_health_summary
    echo ""
    # Hooks were rewritten with the existing key, so this is a finished
    # install; report it so a typed floor answer (step 1c) reaches the
    # workspace (no answer typed = no `floor` field). step=rerun keeps these out of the first-install funnel (install_completed
    # with step=done is the number the funnel counts).
    ACP_STEP="rerun"
    _acp_report completed 0 >/dev/null
    _acp_also_found
    if [ "$ACP_NONBLOCK" = true ]; then echo "ACP_STATUS=connected"; fi
    exit 0
  fi
fi

# From here CREDS_BEFORE is a key being replaced (a reconfigure), or empty.

# ── Done ──────────────────────────────────────────────────────────────

echo ""
if [ "$ACP_NONBLOCK" != true ]; then
echo "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Hooks installed for: ${INSTALLED:-none yet}"
_acp_left_line
echo "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
fi

# ── Get the key ONTO THIS MACHINE (device code, RFC 8628) ─────────────
ACP_STEP="device_flow"
# April's c099916 removed the token paste on the grounds that "browser
# handles provisioning now". Provisioning did move to the browser — but a
# web page cannot write ~/.acp/credentials, so *delivery* silently became a
# human copy-paste, and anyone who closed the tab ended up with hooks and no
# key. Device code closes that: the human approves a short code in a browser
# they're already signed into, and THIS SCRIPT writes the key. Nothing is
# ever pasted, so nothing depends on shell quoting (which is what made the
# original paste flow unfixable on Windows and in curl|bash).
KEY_SEEN=false
ACP_UNGOVERNED=false
if [ -n "$_ACP_KEY_ENV" ]; then KEY_SEEN=true; fi
if [ -z "$_ACP_KEY_ENV" ]; then  # device flow: skipped when ACP_INSTALL_KEY supplied the key
# Seconds to wait for the approval. The code itself lives 15 minutes, and
# the code is saved for acp-connect, so a later approval still finishes; but
# a curl|bash must not hang indefinitely if the person walks away. 300 was
# too short: a person who signed up first approved 5 seconds after it ended.
DEVICE_BUDGET="${ACP_DEVICE_WAIT_SECONDS:-600}"
case "$DEVICE_BUDGET" in ''|*[!0-9]*|????*) DEVICE_BUDGET=600 ;; esac
DEVICE_BUDGET=$((10#$DEVICE_BUDGET))
if [ "$DEVICE_BUDGET" -lt 1 ] || [ "$DEVICE_BUDGET" -gt 900 ]; then DEVICE_BUDGET=600; fi

# The command that finishes sign-in later, with the code saved below.
if [ "$ACP_VIA" = npx ]; then
  _acp_connect_cmd="npx -y @agenticcontrolplane/install connect"
else
  _acp_connect_cmd="node ~/.acp/bin/acp-connect"
fi
_acp_harness_list="$(_acp_harness_names)"

# Save the code for acp-connect: DEVICE_INFO on stdin (never argv: argv is
# readable via ps). The file is removed and then created new, so a link
# left at that path is never written through. Exit 0 only when saved.
_acp_save_pending() {
  node -e '
    const fs = require("fs");
    const [file, apiBase, client, rev, harnesses, ranBy, agent, via, floor, enforcement] = process.argv.slice(1);
    const [userCode, url, deviceCode, interval, expiresIn] = fs.readFileSync(0, "utf8").split("\t");
    if (!deviceCode || !userCode) process.exit(1);
    // acp-connect accepts only a code of this shape and a web address.
    if (!/^[A-Z0-9-]{4,16}$/.test(userCode) || !/^https?:\/\/\S+$/.test(url || "")) process.exit(1);
    const pending = {
      v: 1, device_code: deviceCode, user_code: userCode, verification_uri_complete: url,
      interval: Number(interval) || 5, expires_at_ms: Date.now() + (Number(expiresIn) || 900) * 1000,
      api_base: apiBase, client: client || "cli", installer: "sh", installer_rev: rev,
      harnesses, ran_by: ranBy, agent, via,
      // Typed answers only (empty otherwise), so a late approval still sends them.
      ...(floor ? { floor } : {}), ...(enforcement ? { enforcement } : {}),
    };
    try { fs.unlinkSync(file); } catch {}
    fs.writeFileSync(file, JSON.stringify(pending) + "\n", { mode: 0o600, flag: "wx" });
    try { fs.chmodSync(file, 0o600); } catch {}
  ' "$(_acp_np "$CONFIG_DIR/pending-device.json")" "$API_BASE" "$CLIENT_SLUG" "$ACP_INSTALLER_REV" "$_acp_harness_list" "$ACP_RAN_BY" "$ACP_AGENT_SLUG" "$ACP_VIA" "$ACP_FLOOR" "$ACP_ENFORCEMENT" 2>/dev/null
}

# A run that does not wait may be run again before the person has approved.
# If the code saved by the earlier run is still good (same ACP address, more
# than a minute left), show that one again: asking for a new code would
# leave the person approving a code this machine no longer holds. Only the
# code to show, the link and the minutes left come back to the shell; the
# device code stays in the file.
_nb_reuse=""
if [ "$ACP_NONBLOCK" = true ]; then
  _nb_reuse="$(node -e '
    const fs = require("fs");
    const [file, apiBase] = process.argv.slice(1);
    try {
      const p = JSON.parse(fs.readFileSync(file, "utf8"));
      if (!p || typeof p !== "object") process.exit(1);
      if (typeof p.device_code !== "string" || !p.device_code) process.exit(1);
      if (typeof p.user_code !== "string" || !/^[A-Z0-9-]{4,16}$/.test(p.user_code)) process.exit(1);
      const url = p.verification_uri_complete;
      if (typeof url !== "string" || url.length > 500 || !/^https?:\/\/[\x21-\x7e]+$/.test(url)) process.exit(1);
      const base = (s) => s.replace(/\/+$/, "");
      if (typeof p.api_base !== "string" || base(p.api_base) !== base(apiBase)) process.exit(1);
      if (!Number.isFinite(p.expires_at_ms)) process.exit(1);
      const left = p.expires_at_ms - Date.now();
      // More than two hours left is not a time ACP gives a code.
      if (left <= 60000 || left > 7200000) process.exit(1);
      process.stdout.write([p.user_code, url, Math.ceil(left / 60000)].join("\t"));
    } catch { process.exit(1); }
  ' "$(_acp_np "$CONFIG_DIR/pending-device.json")" "$API_BASE" 2>/dev/null || true)"
fi

DEVICE_INFO=""
# true once the code request got an HTTP answer through curl
_ACP_DC_HTTP=false
if [ -z "$_nb_reuse" ]; then
if command -v curl > /dev/null 2>&1; then
  # Node.js builds and reads the JSON; curl does the network.
  _dc_resp="$(node -e '
    process.stdout.write(JSON.stringify({ client: process.argv[1] || "cli", platform: process.platform, installer: "sh", ran_by: process.argv[2] || undefined, agent: process.argv[3] || undefined, via: process.argv[4] || undefined }));
  ' "$CLIENT_SLUG" "$ACP_RAN_BY" "$ACP_AGENT_SLUG" "$ACP_VIA" 2>/dev/null \
    | { _acp_post_json "$API_BASE/device/code" 10; printf '\n%s' "$_ACP_CURL_RC"; } || true)"
  # Last line: curl's exit code. The line before it: the HTTP status.
  _acp_nl=$'\n'
  _dc_rc="${_dc_resp##*"$_acp_nl"}"
  case "$_dc_rc" in ''|*[!0-9]*) _dc_rc="unknown" ;; esac
  _dc_resp="${_dc_resp%"$_acp_nl"*}"
  _dc_status="${_dc_resp##*"$_acp_nl"}"
  DEVICE_INFO="$(printf '%s' "$_dc_resp" | node -e '
    const raw = require("fs").readFileSync(0, "utf8");
    const cut = raw.lastIndexOf("\n");
    const status = Number((cut < 0 ? raw : raw.slice(cut + 1)).trim());
    if (!(status >= 200 && status < 300)) process.exit(1);
    let d;
    try { d = JSON.parse(raw.slice(0, cut)); } catch { process.exit(1); }
    if (!d || !d.device_code || !d.user_code) process.exit(1);
    process.stdout.write([
      d.user_code,
      d.verification_uri_complete || d.verification_uri,
      d.device_code,
      d.interval || 5,
      d.expires_in || 900,
    ].join("\t"));
  ' 2>/dev/null || true)"
  case "$_dc_status" in
    000|'') ;;
    [0-9][0-9][0-9]) _ACP_DC_HTTP=true ;;
  esac
  # Why the request failed, for the report: a status or an error code only.
  if [ -z "$DEVICE_INFO" ]; then
    case "$_dc_status" in
      2[0-9][0-9]) _acp_note dc bad_response ;;
      000|'') _acp_note dc "curl_$_dc_rc" ;;
      [0-9][0-9][0-9]) _acp_note dc "http_$_dc_status" ;;
      *) _acp_note dc "curl_$_dc_rc" ;;
    esac
  fi
else
DEVICE_INFO="$(node -e '
  const API = process.argv[1];
  (async () => {
    try {
      const r = await fetch(API + "/device/code", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ client: process.argv[2] || "cli", platform: process.platform, installer: "sh", ran_by: process.argv[3] || undefined, agent: process.argv[4] || undefined, via: process.argv[5] || undefined }),
      });
      if (!r.ok) process.exit(1);
      const d = await r.json();
      if (!d.device_code || !d.user_code) process.exit(1);
      process.stdout.write([
        d.user_code,
        d.verification_uri_complete || d.verification_uri,
        d.device_code,
        d.interval || 5,
        d.expires_in || 900,
      ].join("\t"));
    } catch { process.exit(1); }
  })();
' "$API_BASE" "$CLIENT_SLUG" "$ACP_RAN_BY" "$ACP_AGENT_SLUG" "$ACP_VIA" 2>/dev/null || true)"
fi
fi

USER_CODE="$(printf "%s" "$DEVICE_INFO" | cut -f1)"
VERIFY_URL="$(printf "%s" "$DEVICE_INFO" | cut -f2)"
DEVICE_CODE="$(printf "%s" "$DEVICE_INFO" | cut -f3)"
DEVICE_INTERVAL="$(printf "%s" "$DEVICE_INFO" | cut -f4)"
DEVICE_EXPIRES_IN="$(printf "%s" "$DEVICE_INFO" | cut -f5)"
case "$DEVICE_EXPIRES_IN" in ''|*[!0-9]*|?????????*) DEVICE_EXPIRES_IN=900 ;; esac

# ── Not waiting: hand the approval to the person and stop ─────────────
# The hooks are written and pass every call through until a key exists.
# Save the pending code for acp-connect, print the link and the code,
# report, and exit. Nothing here reads the terminal or waits.
if [ "$ACP_NONBLOCK" = true ]; then
  _nb_connect="$_acp_connect_cmd"
  _nb_status="error"
  _nb_why="unreachable"
  _nb_opened=false
  _nb_minutes=$(( (10#$DEVICE_EXPIRES_IN + 59) / 60 ))
  ACP_STEP="device_code_unavailable"
  # A reply with a line break inside a field is not a code to show or save:
  # treat it as a request that failed.
  case "$DEVICE_INFO" in *$'\n'*|*$'\r'*) DEVICE_CODE="" ;; esac
  if [ -n "$_nb_reuse" ]; then
    # The earlier code is still good: show it again. Nothing is requested,
    # the file is left as it is, and the browser is not opened a second time.
    USER_CODE="$(printf '%s' "$_nb_reuse" | cut -f1)"
    VERIFY_URL="$(printf '%s' "$_nb_reuse" | cut -f2)"
    _nb_minutes="$(printf '%s' "$_nb_reuse" | cut -f3)"
    case "$_nb_minutes" in ''|*[!0-9]*|?????*) _nb_minutes=15 ;; esac
    _nb_minutes=$(( 10#$_nb_minutes ))
    _nb_status="waiting_for_approval"
    ACP_STEP="awaiting_approval"
  elif [ -z "$DEVICE_CODE" ]; then
    :
  elif printf '%s' "$DEVICE_INFO" | _acp_save_pending; then
    _nb_status="waiting_for_approval"
    ACP_STEP="awaiting_approval"
    # Open the approval page only for an agent the installer can name, on a
    # machine where a browser can appear: never in CI, over SSH, or for a
    # plain script. xdg-open can stay in the foreground until the browser
    # closes, so it is started detached and its result is not known; only
    # `open` exiting 0 is reported as opened.
    if [ "$ACP_RAN_BY" = agent ] && [ "$ACP_AGENT_SLUG" != other ] && [ -z "${CI:-}" ] && [ -z "${SSH_CONNECTION:-}" ] && [ "${ACP_NO_OPEN:-}" != "1" ]; then
      if command -v open > /dev/null 2>&1; then
        if open "$VERIFY_URL" > /dev/null 2>&1; then _nb_opened=true; fi
      elif command -v xdg-open > /dev/null 2>&1; then
        ( xdg-open "$VERIFY_URL" </dev/null >/dev/null 2>&1 & )
      fi
    fi
  else
    _nb_why="not_saved"
    ACP_STEP="pending_not_saved"
  fi
  if [ "$_nb_minutes" -lt 1 ]; then _nb_minutes=1; fi
  echo "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  ACP is installed but not connected yet"
  echo "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo ""
  echo "  Set up for: ${INSTALLED:-none yet}"
_acp_left_line
  echo "  Not connected. The hook sends no tool calls to ACP before approval."
  _acp_health_summary pending
  echo ""
  if [ "$_nb_status" = waiting_for_approval ]; then
    echo "  One step left, for the person at this machine:"
    echo "    Open:  $VERIFY_URL"
    echo "    Check the code matches:  $USER_CODE"
    echo "    Click \"Approve this device\". The code expires in $_nb_minutes minutes."
    if [ "$_nb_opened" = true ]; then echo "  The approval page was opened in your browser."; fi
    echo ""
    echo "  Then run this to finish. It waits up to 75 seconds and is safe to run again:"
    echo "    $_nb_connect"
    echo "  Nothing needs to be copied or pasted: that command saves the key on this machine."
  elif [ "$_nb_why" = not_saved ]; then
    echo "  Could not save the approval code on this machine. Your tools work as before."
    echo "  Try again:  $_nb_connect"
  else
    echo "  Could not reach ACP to start the approval. Your tools work as before."
    echo "  Try again:  $_nb_connect"
  fi
  echo ""
  # Exit code: a script with no key ends with 2, as a waiting run does when
  # it gets no key, so a build or a provisioning step cannot pass without
  # one. An agent run ends with 0 while the approval is waiting for the
  # person, and with 1 when the approval could not be started.
  if [ "$ACP_RAN_BY" = script ]; then _nb_exit=2
  elif [ "$_nb_status" = waiting_for_approval ]; then _nb_exit=0
  else _nb_exit=1
  fi
  if [ "$ACP_RAN_BY" = script ] && [ -n "${CI:-}" ]; then
    echo "  In CI nobody is there to approve. Save a key to ~/.acp/credentials before running the installer."
    echo ""
  fi
  _acp_also_found
  # curl got an answer from ACP for the code request. The hook runs on
  # Node.js, so check that too and say so now if it cannot get through.
  if [ "$_ACP_DC_HTTP" = true ]; then
    _acp_node_reach
    if [ "$ACP_NODE_NET" != ok ]; then
      _acp_node_warn "     curl can reach ACP from here. The ACP hook"
      echo ""
    fi
  fi
  echo "  Remove everything: acp-uninstall"
  _acp_report "$ACP_PENDING_OUTCOME" "$_nb_exit" >/dev/null
  # Reported (or reporting is off): keep the exit trap quiet either way.
  _ACP_REPORTED=true
  echo "ACP_STATUS=$_nb_status"
  exit "$_nb_exit"
fi

if [ -n "$DEVICE_CODE" ]; then
  echo "  Approve this machine — your code is:"
  echo ""
  echo "      ${C_GREEN}$USER_CODE${C_RESET}"
  echo ""
  # Always print the URL. Over SSH or on a headless box xdg-open exists but
  # opens nothing, and a code with nowhere to type it is a dead end.
  echo "  Approve at: $VERIFY_URL"
  # No browser to open over SSH or on a Linux machine with no display: the
  # link works from any device, and this run keeps waiting for the approval.
  _acp_no_browser=false
  if [ -n "${SSH_CONNECTION:-}" ] || [ -n "${SSH_TTY:-}" ]; then _acp_no_browser=true; fi
  if ! command -v open > /dev/null 2>&1 && command -v xdg-open > /dev/null 2>&1 \
    && [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then _acp_no_browser=true; fi
  if [ "$_acp_no_browser" = true ]; then
    echo "  ${C_DIM}No browser needed on this machine: open that link on any device (phone or"
    echo "  laptop), sign in and approve. The code is pre-filled.${C_RESET}"
  elif command -v open > /dev/null 2>&1; then
    open "$VERIFY_URL" 2>/dev/null || true
    echo "  ${C_DIM}Opening your browser (code is pre-filled)…${C_RESET}"
  elif command -v xdg-open > /dev/null 2>&1; then
    xdg-open "$VERIFY_URL" 2>/dev/null || true
    echo "  ${C_DIM}Opening your browser (code is pre-filled)…${C_RESET}"
  fi
  echo ""
  # Saved before waiting, so an approval that comes after the wait (or
  # after Ctrl+C) is finished by acp-connect with this same code.
  # Not on a Reconfigure: a key is already here, and acp-connect would keep it.
  _acp_pending_saved=false
  _acp_code_dead=false
  if [ -z "$CREDS_BEFORE" ]; then
    case "$DEVICE_INFO" in
      *$'\n'*|*$'\r'*) ;;
      *) if printf '%s' "$DEVICE_INFO" | _acp_save_pending; then _acp_pending_saved=true; fi ;;
    esac
  fi
  if [ "$_acp_pending_saved" = true ]; then
    printf "  %sWaiting for approval (up to %s minutes; Ctrl+C is safe — finish later with: %s)%s " \
      "$C_DIM" "$(( (DEVICE_BUDGET + 59) / 60 ))" "$_acp_connect_cmd" "$C_RESET"
  else
    printf "  %sWaiting for approval (up to %s minutes; Ctrl+C is safe — re-run any time)%s " \
      "$C_DIM" "$(( (DEVICE_BUDGET + 59) / 60 ))" "$C_RESET"
  fi

  # Writes the key itself on success. Progress goes to stderr so stdout
  # stays clean for anything piping this installer.
  if command -v curl > /dev/null 2>&1; then
    # curl asks, Node.js decides. The device code and the key travel on
    # stdin only; the key is written to the credentials file by Node.js and
    # is never printed or held in a shell variable.
    _tk_wait="$DEVICE_INTERVAL"
    case "$_tk_wait" in ''|*[!0-9]*|??????*) _tk_wait=5 ;; esac
    _tk_wait=$((10#$_tk_wait))
    if [ "$_tk_wait" -lt 1 ]; then _tk_wait=1; fi
    _tk_deadline=$(( $(date +%s) + DEVICE_BUDGET ))
    while [ "$(date +%s)" -lt "$_tk_deadline" ]; do
      sleep "$_tk_wait"
      _tk="$(printf '%s' "$DEVICE_CODE" | node -e '
        process.stdout.write(JSON.stringify({ device_code: require("fs").readFileSync(0, "utf8").trim() }));
      ' 2>/dev/null | _acp_post_json "$API_BASE/device/token" 30 | node -e '
        const fs = require("fs");
        const credsFile = process.argv[1];
        const raw = fs.readFileSync(0, "utf8");
        const cut = raw.lastIndexOf("\n");
        const status = (cut < 0 ? raw : raw.slice(cut + 1)).trim();
        const decide = () => {
          if (status === "000" || !/^[0-9]{3}$/.test(status)) return "net";
          let body;
          try { body = JSON.parse(raw.slice(0, cut)); } catch { return "net"; }
          if (!body || typeof body !== "object") return "stop";
          if (status[0] === "2" && typeof body.apiKey === "string" && body.apiKey.trim()) {
            fs.writeFileSync(credsFile, body.apiKey.trim() + "\n", { mode: 0o600 });
            try { fs.chmodSync(credsFile, 0o600); } catch {}
            return "ok";
          }
          if (body.error === "slow_down") return "slow_down";
          if (body.error === "authorization_pending") return "pending";
          return "stop";   // expired_token, access_denied, anything unexpected
        };
        process.stdout.write(decide());
      ' "$(_acp_np "$CREDS_FILE")" 2>/dev/null || true)"
      case "$_tk" in
        ok) KEY_SEEN=true; break ;;
        slow_down) _tk_wait=$((_tk_wait + 5)); printf '_' >&2 ;;
        pending) printf '.' >&2 ;;
        net) printf '~' >&2 ;;
        *) _acp_code_dead=true; break ;;
      esac
    done
  elif printf '%s' "$DEVICE_CODE" | node -e '
    const fs = require("fs");
    // The device code arrives on stdin, never argv: argv is world-readable
    // via ps, and anyone who reads the code can race us for the minted key.
    const [API, credsFile, budget, interval] = process.argv.slice(1);
    const deviceCode = fs.readFileSync(0, "utf8").trim();
    const deadline = Date.now() + Number(budget) * 1000;
    let wait = Number(interval) * 1000;
    (async () => {
      while (Date.now() < deadline) {
        await new Promise((r) => setTimeout(r, wait));
        let res, body;
        try {
          res = await fetch(API + "/device/token", {
            method: "POST",
            headers: { "content-type": "application/json" },
            body: JSON.stringify({ device_code: deviceCode }),
          });
          body = await res.json();
        } catch { process.stderr.write("~"); continue; }
        if (res.ok && typeof body.apiKey === "string" && body.apiKey.trim()) {
          fs.writeFileSync(credsFile, body.apiKey.trim() + "\n", { mode: 0o600 });
          try { fs.chmodSync(credsFile, 0o600); } catch {}
          process.exit(0);
        }
        if (body && body.error === "slow_down") { wait += 5000; process.stderr.write("_"); continue; }
        if (body && body.error === "authorization_pending") { process.stderr.write("."); continue; }
        process.exit(1);   // expired_token, access_denied, anything unexpected
      }
      process.exit(1);
    })();
  ' "$API_BASE" "$(_acp_np "$CREDS_FILE")" "$DEVICE_BUDGET" "$DEVICE_INTERVAL"; then
    KEY_SEEN=true
  fi
else
  # Never brick: if /device/code is unreachable, fall back to the browser
  # page and the manual one-liner rather than leaving the user with nothing.
  AUTH_URL="$DASHBOARD_BASE/plugin/authorize?setup=cli"
  if command -v open > /dev/null 2>&1; then
    open "$AUTH_URL" 2>/dev/null || true
  elif command -v xdg-open > /dev/null 2>&1; then
    xdg-open "$AUTH_URL" 2>/dev/null || true
  fi
  echo "  ${C_DIM}Automatic setup unavailable — finish in the browser:${C_RESET}"
  echo "  $AUTH_URL"
  echo ""
  echo "  Then save the key it shows you:"
  echo ""
  echo "    echo 'YOUR_API_KEY' > ~/.acp/credentials"
fi

# acp-connect in another terminal can finish the same approval: ACP gives the
# key out once, so this run only sees a code that is used up, or its time ends.
# Look for a saved key before saying there is none. A used-up code can be
# seen just before the other command has written the file, so look 3 times.
if [ "$KEY_SEEN" = false ]; then
  for _try in 1 2 3; do
    case "$(head -n 1 "$CREDS_FILE" 2>/dev/null | tr -d '[:space:]')" in gsk_?*) KEY_SEEN=true ;; esac
    if [ "$KEY_SEEN" = true ] || [ "${_acp_code_dead:-false}" != true ] || [ "$_try" = 3 ]; then break; fi
    sleep 1
  done
fi

fi  # end device flow

# Reconfigure edge: approval didn't complete but a key was already here —
# verify that one rather than declaring the machine ungoverned.
if [ "$KEY_SEEN" = false ] && [ -n "$CREDS_BEFORE" ]; then
  KEY_SEEN=true
fi
# A key is saved: the pending code is spent (or not needed). Without one,
# the saved code stays for acp-connect.
if [ "$KEY_SEEN" = true ]; then rm -f "$CONFIG_DIR/pending-device.json" 2>/dev/null || true; fi
# The hook runs on Node.js: check that Node.js reaches ACP before saying
# this machine is protected. The result goes into the report either way.
_acp_node_reach
echo ""
echo ""
if [ "$KEY_SEEN" = true ]; then
  ACP_KEY="$(head -n 1 "$CREDS_FILE" 2>/dev/null | tr -d '[:space:]')"
  HTTP_CODE="$(_acp_auth_cfg "$ACP_KEY" | curl -s -o /dev/null -w '%{http_code}' --max-time 10 \
    -K - \
    "$API_BASE/api/v1/runs?window=6h" 2>/dev/null || true)"
  if [ "$HTTP_CODE" = "200" ] && [ "$ACP_NODE_NET" != ok ]; then
    # The key is good, but Node.js did not get through: save the proxy and
    # the company certificates for the hook, and check again through it.
    _acp_net_setup
  fi
  if [ "$HTTP_CODE" = "200" ] && [ "$ACP_NODE_NET" != ok ] && [ "$_ACP_NODE_NET2" != ok ]; then
    # The key is good, but the hook would not get through: say so, and do
    # not claim a first call.
    ACP_NODE_UNREACHABLE=true
    _acp_node_warn "     curl can reach ACP from here, so your key is saved and valid. The ACP hook"
    if [ "$_ACP_NET_WRITTEN" = true ]; then
      echo "     ACP saved what it found to ~/.acp/network.json; see the page above for the next step."
    fi
    if [ "$_ACP_PAC" = true ]; then
      echo "     This Mac gets its proxy from an automatic configuration file, which ACP cannot read. Set HTTPS_PROXY for your agent."
    fi
  elif [ "$HTTP_CODE" = "200" ]; then
    if [ "$_ACP_NODE_NET2" = ok ] && [ "$_ACP_NET_WRITTEN" = true ]; then
      echo "  ${C_GREEN}✓${C_RESET} Your network needs a proxy or a company certificate for Node.js. ACP saved the settings to ~/.acp/network.json so its hook can connect."
    fi
    # First GOVERNED call, through the real hook path (node + govern.mjs +
    # gateway + audit log). Distinguishes "installed and idle" from "hook
    # broken" server-side, and the user's dashboard gets its first row.
    BEACON_SESSION="install-$(date +%s)"
    # ALLOW is printed only when the hook call itself succeeded: a node
    # that cannot open govern.mjs (e.g. an msys path under
    # MSYS_NO_PATHCONV=1) logged nothing, so it must not claim it did.
    if printf '{"tool_name":"install.verify","tool_input":{"harness":"%s","installer":"sh"},"session_id":"%s","hook_event_name":"PreToolUse"}' \
      "$INSTALLED" "$BEACON_SESSION" \
      | env ACP_CLIENT=installer node "$(_acp_np "$CONFIG_DIR/govern.mjs")" >/dev/null 2>&1; then
      echo "  ${C_GREEN}ALLOW${C_RESET}  install.verify · key valid · first governed call logged"
      # The first-value permalink: first value is a URL in
      # the terminal — the governed run this install just created, by its key
      # (runKey == session_id), not a generic dashboard page.
      echo "  ${C_DIM}Your first governed run:${C_RESET} $DASHBOARD_BASE/sessions/$BEACON_SESSION"
      _ACP_ASK=true   # asked at the very end, after the completed report
    else
      echo "  ${C_RED}!${C_RESET}  install.verify · key valid, but the first governed call through $CONFIG_DIR/govern.mjs failed — run any tool in your agent to check the hook"
    fi
    # Two-plane coverage report: what this
    # workspace's traffic actually has, per client, with the exact missing
    # step — the same contract the console Coverage card renders. On a fresh
    # workspace there's only the beacon, so print the one-liner instead.
    SLUG="$(printf '%s' "$ACP_KEY" | cut -d_ -f2)"
    COV_JSON="$(_acp_auth_cfg "$ACP_KEY" | curl -s --max-time 10 -K - "$API_BASE/$SLUG/admin/coverage" 2>/dev/null || true)"
    if [ -n "$COV_JSON" ]; then
      printf '%s' "$COV_JSON" | node -e '
        let raw=""; process.stdin.on("data",(d)=>raw+=d);
        process.stdin.on("end",()=>{ try{
          const d=JSON.parse(raw); if(!d.ok||!Array.isArray(d.clients)) return;
          const real=d.clients.filter((c)=>c.client!=="installer");
          console.log("");
          console.log("  Coverage — interception governs tool calls, the proxy prices model calls:");
          if(!real.length){
            console.log("    interception ✓ (verified just now) · proxy comes up with your first model call through it");
          }
          for(const c of real){
            const m=(p)=>p&&p.active?"✓":"✗";
            console.log("    "+c.client.padEnd(22)+" interception "+m(c.interception)+" · proxy "+m(c.proxy));
            if(c.fix) console.log("      → "+c.fix.run);
          }
        }catch(e){} });' 2>/dev/null || true
      echo "  ${C_DIM}Live checklist:${C_RESET} $DASHBOARD_BASE  (Coverage card, per agent)"
    fi
  else
    _acp_note verify "${HTTP_CODE:-000}"
    if [ -n "$_ACP_KEY_ENV" ] && [ "$HTTP_CODE" != 401 ] && [ "$HTTP_CODE" != 403 ]; then
      # ACP_INSTALL_KEY: the key passed the check at the start; only this
      # last check failed to get through.
      echo "  ${C_RED}Couldn't run the last check${C_RESET} (HTTP ${HTTP_CODE:-000})."
      echo "  ACP accepted ACP_INSTALL_KEY at the start, and the hooks are installed. The last check"
      echo "  could not reach ACP, so the first governed call was not verified."
      echo "  ${C_DIM}Confirm your first calls at${C_RESET} $DASHBOARD_BASE/activity"
    elif [ -n "$_ACP_KEY_ENV" ]; then
      _ACP_KEY_LATE_REJECT=true
      echo "  ${C_RED}ACP rejected the key at the last check${C_RESET} (HTTP $HTTP_CODE), though it was accepted at the start."
      echo "  ${C_DIM}Check that the key is still current at${C_RESET} $DASHBOARD_BASE/settings/api-keys"
    else
    echo "  ${C_RED}Couldn't verify the key${C_RESET} (HTTP ${HTTP_CODE:-000})."
    echo "  ${C_DIM}Check that ~/.acp/credentials contains exactly the key the page showed,${C_RESET}"
    echo "  ${C_DIM}then confirm your first calls at${C_RESET} $DASHBOARD_BASE/activity"
    fi
  fi
else
  # Not fine. Hooks without a key are a silent no-op: govern.mjs finds no
  # token and lets every call through without a policy check or an audit
  # row, and the server cannot tell that machine apart from one that never
  # installed. Saying "that's fine" here is what left real users believing
  # they were governed while they weren't.
  ACP_UNGOVERNED=true
  echo "  ${C_RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${C_RESET}"
  echo "  ${C_RED}!  NOT GOVERNED YET — no API key saved${C_RESET}"
  echo "  ${C_RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${C_RESET}"
  echo ""
  echo "  The hooks are installed, but with no key they cannot reach ACP."
  echo "  Until you save one, every tool call runs UNCHECKED and nothing is"
  echo "  audited. This install is not protecting you yet."
  echo ""
  if [ "${_acp_pending_saved:-false}" = true ]; then
    # The wait ended before the approval came. The code is saved on this
    # machine, so approving and then running acp-connect finishes it with
    # nothing to copy. acp-connect asks for a new code if this one expired.
    if [ "${_acp_code_dead:-false}" = true ]; then
      # Declined or expired: that code cannot be approved any more.
      echo "  That code can no longer be used (it was declined or has expired). To finish, run:"
      echo ""
      echo "    $_acp_connect_cmd"
      echo ""
      echo "  It shows a new code to approve, then saves the key."
    else
      echo "  The approval did not arrive in time. To finish:"
      echo ""
      echo "    1. If you have not approved yet, open $VERIFY_URL"
      echo "       and approve code $USER_CODE"
      echo "    2. Then run:  $_acp_connect_cmd"
    fi
    echo ""
    echo "  Nothing needs to be copied or pasted: that command saves the key on this machine."
  else
    echo "  Finish logging in, then run:"
    echo ""
    echo "    echo 'YOUR_API_KEY' > ~/.acp/credentials"
  fi
  echo ""
  echo "  Then restart your agent and confirm at $DASHBOARD_BASE/activity"
fi
echo ""
if [ "$HAS_CLAUDE" = true ] && ! _acp_is_left "Claude Code"; then
  echo "  Then restart Claude Code (Ctrl+C, then claude --continue)"
  echo ""
  echo "  Claude Code — two ways to run:"
  echo "    claude       tool checks after hook activation"
  echo "    claude-acp   the above PLUS every model call priced —"
  echo "                 the cost X-ray, billed to your own account"
fi
if [ "$HAS_CURSOR" = true ] && ! _acp_is_left "Cursor"; then
  echo "  Then restart Cursor to activate the hook"
fi
if [ "$HAS_CODEX" = true ] && ! _acp_is_left "Codex"; then
  echo "  Then restart Codex (Ctrl+C, then codex) to activate the hook"
  echo "  ${C_RED}!${C_RESET} Codex is not governed until you run ${C_DIM}/hooks${C_RESET} inside Codex and trust the ACP hook (again after each re-run of this installer)."
  echo ""
  echo "  Codex — two ways to run:"
  echo "    codex        tool checks after hook activation and trust"
  echo "    codex-acp    the above PLUS every model call priced —"
  echo "                 the cost X-ray, billed to your own account"
fi
if ! _acp_is_left "opencode" && [ "$HAS_OPENCODE" = true ] && [ "$LOCAL_MODE" = false ]; then
  echo ""
  echo "  opencode — two ways to run:"
  echo "    opencode      tool checks after plugin activation"
  echo "    opencode-acp  the above PLUS every model call priced —"
  echo "                  the cost X-ray via the acp/<model> provider"
fi
# Same two-line summary for every launcher Step 1f generated.
for _lb in hermes qwen pi prime grok dsh; do
  if [ "$_lb" = qwen ] && _acp_is_left "Qwen Code"; then continue; fi
  if [ "$LOCAL_MODE" = false ] && [ -x "$CONFIG_DIR/bin/$_lb-acp" ]; then
    echo ""
    echo "  $_lb — two ways to run:"
    echo "    $_lb        tool checks after activation"
    echo "    $_lb-acp    the above PLUS every model call priced (the cost X-ray)"
  fi
done
if [ "$HAS_OPENCLAW" = true ]; then
  echo "  Then restart OpenClaw to activate the plugin"
fi
if [ "$HAS_QWEN" = true ] && ! _acp_is_left "Qwen Code"; then
  echo "  Then restart Qwen Code (Ctrl+C, then qwen) to activate the hook — headless runs (qwen --prompt) resolve any ask to deny"
fi
if [ "$HAS_COPILOT" = true ]; then
  echo "  Then restart Copilot CLI (and reload VS Code) to activate the hook — hook files are read at startup."
  echo "  Cloud coding-agent runs read only the repo's .github/hooks/: https://agenticcontrolplane.com/integrations/copilot#repo"
fi
echo ""
# The exit, named at the entrance. Someone who cannot see how to leave
# reads the install as something done TO them; the removal path is part of
# the pitch, not an admission. Also lists what we wrote, because the
# alternative is them discovering it later and grepping for our marker.
echo "  ${C_DIM}What this wrote, and how to undo it: $SITE_BASE/trust"
echo "  Remove everything, keeping your own config:  acp-uninstall${C_RESET}"
echo ""
if [ "${ACP_UNGOVERNED:-false}" != true ] && [ "$ACP_NODE_UNREACHABLE" != true ]; then
  echo "  If ACP is useful, a star helps others find it: https://github.com/agentic-control-plane/claude-code-acp-plugin"
  echo ""
fi

# Exit non-zero when the install finished without a usable key, so the state
# is detectable by a wrapper, a CI check, or the user's shell — not only by
# reading the banner. Distinct code (2) so it is not confused with a crash.
if [ "${ACP_UNGOVERNED:-false}" = true ]; then
  # approval_timeout: a code was shown and saved, the approval did not come
  # back in time; acp-connect can still finish it. no_key: anything else.
  if [ "${_acp_pending_saved:-false}" = true ]; then ACP_STEP="approval_timeout"; else ACP_STEP="no_key"; fi
  exit 2
fi
# Key saved and valid, but Node.js cannot reach ACP: the hook cannot either.
if [ "$ACP_NODE_UNREACHABLE" = true ]; then
  ACP_STEP="node_unreachable"
  ACP_OUTCOME="failed"
  if [ -n "$_ACP_KEY_ENV" ]; then echo "ACP_STATUS=error"; fi
  exit 3
fi
# ACP_INSTALL_KEY was accepted at the start and rejected at the last check
# (revoked meanwhile, say): a failure, with the same code as a key rejected
# at the start.
if [ "$_ACP_KEY_LATE_REJECT" = true ]; then
  ACP_STEP="key_rejected"
  ACP_OUTCOME="failed"
  echo "ACP_STATUS=error"
  exit 1
fi
ACP_STEP="done"
_acp_health_summary already-listed
[ "$UPDATE_MODE" = false ] && _acp_report completed 0 >/dev/null
# The install is finished: closing the terminal from here on is not a failed
# install, even when no report was sent.
_ACP_REPORTED=true
# Last, so that nothing is left to do or print if the question is cut short.
if [ "$_ACP_ASK" = true ]; then _acp_first_question "$ACP_KEY" || true; fi
# ACP_INSTALL_KEY runs end on a status line. connected also covers a last
# check that could not reach ACP (said above); a key rejected at the last
# check ended above.
if [ -n "$_ACP_KEY_ENV" ]; then echo "ACP_STATUS=connected"; fi
exit 0

}
