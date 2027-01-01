"""Linux CI: run the public npx update in a PTY, never type into it.

Uses an isolated HOME and a synthetic Hermes CLI whose enable command asks
for an optional privilege. The harness canary separately installs real Hermes.
"""
import os
import pathlib
import pty
import shutil
import signal
import subprocess
import tempfile


def terminal(argv, home, env, seconds):
    master, slave = pty.openpty()
    try:
        # Keep the master open: a hidden read must block, not receive EOF.
        with subprocess.Popen(argv, cwd=home, env=env, stdin=slave,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              start_new_session=True, text=True) as proc:
            try:
                output, _ = proc.communicate(timeout=seconds)
            except subprocess.TimeoutExpired:
                os.killpg(proc.pid, signal.SIGKILL)
                proc.communicate()
                raise RuntimeError(f'Update exceeded {seconds}s with no keyboard input') from None
            if proc.returncode:
                raise RuntimeError(f'Update failed with exit {proc.returncode}')
            return output
    finally:
        os.close(slave)
        os.close(master)


def check():
    if os.environ.get('GITHUB_ACTIONS') != 'true' or os.environ.get('RUNNER_OS') != 'Linux':
        raise SystemExit('Only run on an isolated Linux Actions runner')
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
        out = terminal(['npx', '-y', '@agenticcontrolplane/install@latest', '--update'], home, env, 90)
        if not (home / 'enabled').is_file() or 'Hermes governed' not in out:
            raise RuntimeError('Update skipped Hermes or failed to enable it')
        if key.read_bytes() != initial or not (home / '.acp/govern.mjs').is_file():
            raise RuntimeError('Update lost credentials or missed the shared hook')
        print('Published npx upgrade completed with terminal input open and no user interaction')


if __name__ == '__main__':
    check()
