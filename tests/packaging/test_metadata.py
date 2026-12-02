import importlib.util
from pathlib import Path
import plistlib
import sys
import subprocess
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('kit_packager', ROOT / 'scripts/build-iappskit.py')
PACKAGER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PACKAGER)


@unittest.skipUnless(sys.platform == 'darwin', 'ditto metadata fixture requires macOS')
class PackagingMetadataTests(unittest.TestCase):
    def test_real_packager_omits_appledouble_and_preserves_app_contents(self):
        with tempfile.TemporaryDirectory(prefix='kit-package-fixture-') as temp:
            root = Path(temp)
            app = root / 'Fixture.app'
            widget = app / 'PlugIns/Fixture.appex'
            widget.mkdir(parents=True)
            info = {'CFBundleIdentifier': 'ir.iapps.kit', 'CFBundleDisplayName': 'iApps Kit',
                    'CFBundleVersion': '70004', 'CFBundleShortVersionString': '0.7.0', 'MinimumOSVersion': '18.0'}
            (app / 'Info.plist').write_bytes(plistlib.dumps(info))
            (widget / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier': 'ir.iapps.kit.fixture'}))
            (app / 'Fixture').write_bytes(b'public packaging fixture')
            subprocess.run(['xattr', '-wx', 'com.apple.FinderInfo', (b'TESTTEST' + bytes(24)).hex(), str(widget)], check=True)
            original_run = PACKAGER.run
            try:
                # Prove the public fixture actually exposes the old ditto behavior.
                PACKAGER.run = lambda *args: original_run(*(arg for arg in args if arg not in ['--norsrc', '--noextattr', '--noacl']))
                PACKAGER.package(app, root / 'legacy')
                with zipfile.ZipFile(root / 'legacy/IAppsKit.ipa') as archive:
                    self.assertTrue(any(Path(name).name.startswith('._') for name in archive.namelist()))
            finally:
                PACKAGER.run = original_run
            PACKAGER.package(app, root / 'current')
            with zipfile.ZipFile(root / 'current/IAppsKit.ipa') as archive:
                self.assertFalse(any(Path(name).name.startswith('._') or '__MACOSX' in Path(name).parts for name in archive.namelist()))
                self.assertEqual(archive.read('Payload/IAppsKit.app/Fixture'), b'public packaging fixture')
                self.assertEqual(plistlib.loads(archive.read('Payload/IAppsKit.app/Info.plist')), info)

    def test_production_ipa_does_not_advertise_manual_file_import(self):
        with tempfile.TemporaryDirectory(prefix='kit-import-fixture-') as temp:
            root = Path(temp)
            app = root / 'Fixture.app'
            app.mkdir()
            base = {'CFBundleIdentifier': 'ir.iapps.kit', 'CFBundleDisplayName': 'iApps Kit',
                    'CFBundleVersion': '70005', 'CFBundleShortVersionString': '0.7.0', 'MinimumOSVersion': '18.0',
                    'CFBundleDocumentTypes': [{'CFBundleTypeName': 'iOS App'}]}
            for flag, expected in [('', False), ('IAPPS_KIT_TEST_IMPORT', True)]:
                info = dict(base, IAppsKitTestImport=flag)
                (app / 'Info.plist').write_bytes(plistlib.dumps(info))
                output = root / ('test' if expected else 'production')
                PACKAGER.package(app, output)
                with zipfile.ZipFile(output / 'IAppsKit.ipa') as archive:
                    result = plistlib.loads(archive.read('Payload/IAppsKit.app/Info.plist'))
                self.assertEqual('CFBundleDocumentTypes' in result, expected)
                self.assertEqual(result['CFBundleIdentifier'], base['CFBundleIdentifier'])
                self.assertEqual(result['CFBundleVersion'], base['CFBundleVersion'])


if __name__ == '__main__':
    unittest.main()
