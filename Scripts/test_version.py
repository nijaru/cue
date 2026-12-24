import os
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import version


class VersionTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(directory.name)
        # version.PLIST is resolved from the script location; point it at the
        # temp dir so tests never touch the real Resources/Info.plist.
        self.plist_patch = patch.object(version, 'PLIST', Path(directory.name) / 'Resources' / 'Info.plist')
        self.plist_patch.start()
        self.addCleanup(self.plist_patch.stop)
        version.PLIST.parent.mkdir()
        self.info = {version.MARKETING: '0.0.1', version.BUILD: '1', 'CFBundleIdentifier': 'test'}
        version.PLIST.write_bytes(plistlib.dumps(self.info))
        git = patch('version.subprocess.check_output', return_value='')
        self.git = git.start()
        self.addCleanup(git.stop)

    def invoke(self, *args):
        with patch.object(sys, 'argv', ['version.py', *args]):
            version.main()

    def test_preview_and_apply(self):
        self.invoke('--next', '0.0.2')
        self.assertEqual(version.read(version.PLIST)[0], self.info)
        self.invoke('--next', '0.0.2', '--write')
        self.assertEqual(version.read(version.PLIST)[1:], ((0, 0, 2), 2))
        package = Path('package.plist')
        package.write_bytes(plistlib.dumps({**self.info, version.MARKETING: '0.0.2'}))
        with self.assertRaises(SystemExit):
            self.invoke('--check', str(package))

    def test_refuse_reuse_and_invalid_versions(self):
        with self.assertRaises(SystemExit):
            self.invoke('--signable')
        for target in ('0.0.0', '0.0.1', '0.00.2', '1.2', '1.2.3-beta'):
            with self.subTest(target=target), self.assertRaises(SystemExit):
                self.invoke('--next', target, '--write')
        self.assertEqual(version.read(version.PLIST)[0], self.info)

    def test_tagged_build_must_increase_even_with_newer_marketing_version(self):
        self.git.side_effect = ['v0.0.2\n', plistlib.dumps({version.BUILD: '2'})]
        with self.assertRaisesRegex(SystemExit, 'v0.0.2'):
            self.invoke('--next', '0.0.3', '--write')


if __name__ == '__main__':
    unittest.main()
