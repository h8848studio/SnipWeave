"""Run from the repository root. No SSH, signing, or real compiler."""
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path("Scripts").resolve()))
import build_load as gate


def sample(cpu=20, load=2, pressure=1, swap=9999):
    return ("12:00:00", cpu, 10, load, pressure, swap)


ok = [sample()] * 3
hot = [sample(cpu=85), sample(load=10), sample()]


@patch.dict("os.environ", CI="", GITHUB_ACTIONS="")
class Gate(unittest.TestCase):
    def test_thresholds(self):
        self.assertFalse(gate.busy([sample(cpu=99), *ok[:2]]))
        self.assertTrue(gate.busy(hot))
        self.assertTrue(gate.busy([sample(pressure=2), sample(pressure=4), sample()]))
        self.assertFalse(gate.busy([sample(swap=n) for n in (0, 500, 1000)]))

    def test_routes(self):
        for remote, local, expected in [(hot, ok, 0), (hot, hot, 75), (None, ok, 0),
                                        (hot, None, 75), (ok, hot, 75)]:
            with self.subTest(remote=remote, local=local), patch.object(
                    gate, 'probe', side_effect=[remote, local]) as probe, patch.object(
                    gate, 'report') as report, patch.object(gate, 'approved', return_value=False), patch.object(
                    gate, 'compile_check', return_value=0) as build:
                self.assertEqual(gate.run(True), expected)
                self.assertEqual([c.args for c in probe.call_args_list], [(True,), (False,)])
                self.assertEqual(report.call_count, int(expected == 75))
                self.assertEqual([c.args for c in build.call_args_list], [] if expected else [(False,)])

    def test_no_retry_on_compiler_failure(self):
        with patch.object(gate, 'probe', return_value=ok) as probe, patch.object(
                gate, 'approved', return_value=True), patch.object(gate, 'compile_check', return_value=7) as build:
            self.assertEqual(gate.run(True), 7)
            probe.assert_called_once_with(True)
            build.assert_called_once_with(True)

    def test_group(self):
        rows = '3 200 /A/Foo Bar.app/Contents/MacOS/Foo\n5 300 /A/Foo Bar.app/Helpers/H.app/x'
        self.assertEqual(gate.groups(rows), {'Foo Bar': [8, 500, 2]})


    def test_shell_entry(self):
        # Only replace host readings and the toolchain in a disposable copy.
        import os
        import subprocess
        import tempfile
        from shutil import copyfile

        for local, expected in [(ok, 0), (hot, 75)]:
            with tempfile.TemporaryDirectory(dir='.') as tmp:
                root = Path(tmp).resolve()
                (root / 'Scripts').mkdir()
                copyfile('build.sh', root / 'build.sh')
                copyfile('Scripts/sources.sh', root / 'Scripts/sources.sh')
                (root / 'Sources/nested').mkdir(parents=True)
                (root / 'Sources/main.swift').touch()
                (root / 'Sources/nested/Example.swift').touch()
                source = Path('Scripts/build_load.py').read_text()
                marker = "if __name__ == '__main__':"
                self.assertIn(marker, source)
                fixture = f'def probe(remote): return {hot!r} if remote else {local!r}\n'
                fixture += "def read(*args): return '5 100 /A/X.app/a\\n3 200 /A/X.app/b\\n2 123 /B\\n9 99 /C'\n"
                (root / 'Scripts/build_load.py').write_text(source.replace(marker, fixture + marker))
                compiler = root / 'swiftc'
                compiler.write_text('#!/bin/sh\necho "$@" >> invoked\n')
                compiler.chmod(0o700)
                env = dict(os.environ, PATH=f'{root}:/usr/bin:/bin', CI='', GITHUB_ACTIONS='')
                result = subprocess.run(['bash', 'build.sh', '--compat'], cwd=root,
                                        env=env, capture_output=True, text=True)
                self.assertEqual(result.returncode, expected, result.stderr)
                self.assertIn('MBA 高负载，回退到本机', result.stderr)
                self.assertEqual((root / 'build').exists(), expected == 0)
                if expected == 0:
                    args = (root / 'invoked').read_text().splitlines()
                    self.assertEqual(len(args), 1)
                    self.assertIn('Sources/nested/Example.swift', args[0])
                    self.assertIn('arm64-apple-macos14.0', args[0])
                else:
                    self.assertFalse((root / 'invoked').exists())
                    for part in ['暂停构建', 'CPU', '内存 RSS', 'X: 8.0%', '2 个进程']:
                        self.assertIn(part, result.stderr)
                    for flags in ([[], ['--tests']] if gate.PROJECT == 'SnipWeave' else [[]]):
                        result = subprocess.run(['bash', 'build.sh', *flags], cwd=root,
                                                env=env, capture_output=True, text=True)
                        self.assertEqual(result.returncode, 75, result.stderr)
                        self.assertNotIn('MBA', result.stderr)
                        self.assertFalse((root / 'build').exists())

    def test_ci_stays_local(self):
        with patch.dict('os.environ', CI='true'), patch.object(gate, 'probe', return_value=ok) as probe, patch.object(
                gate, 'compile_check', return_value=0) as build:
            self.assertEqual(gate.run(True), 0)
            probe.assert_called_once_with(False)
            build.assert_called_once_with(False)

    def test_hosted_load_is_advisory(self):
        for readings in (hot, None, ok):
            with self.subTest(readings=readings), patch.dict(
                    'os.environ', GITHUB_ACTIONS='true', RUNNER_ENVIRONMENT='github-hosted'), patch.object(
                    gate, 'probe', return_value=readings) as probe, patch.object(
                    gate, 'report') as report, patch.object(gate, 'compile_check', return_value=7) as build:
                self.assertEqual(gate.run(False), 0)
                build.assert_not_called()
                self.assertEqual(gate.run(True), 7)
                self.assertEqual([c.args for c in probe.call_args_list], [(False,), (False,)])
                build.assert_called_once_with(False)
                report.assert_not_called()

    def test_non_hosted_load_still_blocks(self):
        for actions, runner in [('true', 'self-hosted'), ('true', ''), ('', 'github-hosted')]:
            for readings in (hot, None):
                with self.subTest(actions=actions, runner=runner, readings=readings), patch.dict(
                        'os.environ', CI='true', GITHUB_ACTIONS=actions, RUNNER_ENVIRONMENT=runner), patch.object(
                        gate, 'probe', return_value=readings), patch.object(gate, 'report') as report:
                    self.assertEqual(gate.run(False), 75)
                    report.assert_called_once_with()

    def test_unapproved_sha(self):
        with patch.dict('os.environ', WEAVE_APPROVED_SHA='main'), patch.object(gate, 'read') as read:
            self.assertFalse(gate.approved())
            read.assert_not_called()

    def test_parse(self):
        rows = ['2026-12-31 10:19:05 +0800', '13.99%', '10',
                '{ 13.09 12.1 11.5 }', '2', 'total = 17408.00M  used = 17129.90M']
        self.assertEqual(gate.parse(rows)[1:], (86.01, 10, 13.09, 2, 17129.9))
        with self.assertRaises(ValueError):
            gate.parse(rows[:4] + ['0', rows[-1]])


if __name__ == '__main__':
    unittest.main()
