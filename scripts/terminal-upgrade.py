"""Linux CI: run the public npx update in a PTY, never type into it.

Uses an isolated HOME and a synthetic Hermes CLI whose enable command asks
for an optional privilege. The harness canary separately installs real Hermes.
"""
import errno
import os
import pathlib
import pty
import re
import select
import time
import shutil
import signal
import tempfile


def terminal(argv, home, env, seconds):
    # forkpty gives the installer /dev/tty as well as terminal stdin/out/err.
    pid, master = pty.fork()
    if pid == 0:
        try:
            os.chdir(home)
            os.execvpe(argv[0], argv, env)
        finally:
            os._exit(127)
    deadline = time.monotonic() + seconds
    output = bytearray()
    reaped = False
    try:
        while time.monotonic() < deadline:
            if not select.select([master], [], [], 0.1)[0]:
                continue
            try:
                data = os.read(master, 65536)
            except OSError as exc:
                if exc.errno != errno.EIO:
                    raise
                data = b''
            if data:
                output.extend(data)
                del output[:-262144]
                continue
            done, status = os.waitpid(pid, os.WNOHANG)
            if done:
                reaped = True
                code = os.waitstatus_to_exitcode(status)
                if code:
                    raise RuntimeError(f'Update failed with exit {code}')
                return output.decode(errors='replace')
            time.sleep(0.01)
        raise RuntimeError(f'Update exceeded {seconds}s with no keyboard input')
    finally:
        try:
            if not reaped:
                # Closing the PTY first may deliver SIGHUP before cleanup.
                try:
                    os.killpg(pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                os.waitpid(pid, 0)
        finally:
            os.close(master)


def check():
    if os.environ.get('GITHUB_ACTIONS') != 'true' or os.environ.get('RUNNER_OS') != 'Linux':
        raise SystemExit('Only run on an isolated Linux Actions runner')
    version = os.environ.get('VERIFIED_VERSION', '')
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version):
        raise SystemExit('Expected the verified public version')
    with tempfile.TemporaryDirectory() as root:
        home = pathlib.Path(root)
        tools = home / 'bin'
        for d in [tools, home / '.hermes', home / '.acp']:
            d.mkdir(mode=0o700)
        key = home / '.acp/credentials'
        key.write_text('gsk_test_terminal_upgrade_fixture\n')
        key.chmod(0o600)
        initial = key.read_bytes()
        (home / '.hermes/SOUL.md').write_text('<!-- acp:begin -->\n<!-- acp:end -->\n')
        for name in ['node', 'npx']:
            (tools / name).symlink_to(shutil.which(name))
        for name in ['pip', 'pipx', 'uv', 'open', 'xdg-open', 'curl', 'hermes']:
            body = 'exit 0' if name != 'curl' else 'exit 22'
            if name == 'hermes':
                body = '''if [ "$*" = 'plugins enable acp' ]; then
  if IFS= read -r reply; then exit 2; fi
  touch "$HOME/enabled"
fi
exit 0'''
            path = tools / name
            path.write_text('#!/bin/sh\n' + body + '\n')
            path.chmod(0o700)
        env = {'PATH': f'{tools}:/usr/bin:/bin', 'HOME': root, 'ACP_NO_REPORT': '1',
               'npm_config_ignore_scripts': 'true', 'npm_config_prefer_online': 'true',
               'npm_config_fetch_retries': '1', 'npm_config_fetch_timeout': '15000'}
        out = terminal(['npx', '-y', f'@agenticcontrolplane/install@{version}', '--update'], home, env, 90)
        if not (home / 'enabled').is_file() or 'Hermes governed' not in out:
            raise RuntimeError('Update skipped Hermes or failed to enable it')
        if key.read_bytes() != initial or not (home / '.acp/govern.mjs').is_file():
            raise RuntimeError('Update lost credentials or missed the shared hook')
        print('Published npx upgrade completed with terminal input open and no user interaction')


if __name__ == '__main__':
    check()
