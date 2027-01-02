"""Local, network-free tests for the terminal watchdog."""
import os
import pathlib
import runpy
import tempfile
import unittest

terminal = runpy.run_path(str(pathlib.Path(__file__).with_name('terminal-upgrade.py')))['terminal']


class TerminalTests(unittest.TestCase):
    def test_open_input(self):
        with tempfile.TemporaryDirectory() as home:
            out = terminal(['/bin/sh', '-c', 'test -t 0 && test -t 1 && test -t 2 && echo ready >/dev/tty'], home, {'PATH': os.defpath}, 5)
            self.assertEqual(out.strip(), 'ready')

    def test_invisible_prompt_fails(self):
        with tempfile.TemporaryDirectory() as home:
            with self.assertRaisesRegex(RuntimeError, 'no keyboard input'):
                terminal(['/bin/sh', '-c', 'read answer >/dev/null 2>&1'], home, {'PATH': os.defpath}, 1)

    def test_dev_tty_prompt_fails(self):
        with tempfile.TemporaryDirectory() as home:
            with self.assertRaisesRegex(RuntimeError, 'no keyboard input'):
                terminal(['/bin/sh', '-c', 'read answer </dev/tty'], home, {'PATH': os.defpath}, 1)

    def test_child_failure_is_not_a_pass(self):
        with tempfile.TemporaryDirectory() as home:
            with self.assertRaisesRegex(RuntimeError, 'exit 3'):
                terminal(['/bin/sh', '-c', 'exit 3'], home, {'PATH': os.defpath}, 5)


if __name__ == '__main__':
    unittest.main()
