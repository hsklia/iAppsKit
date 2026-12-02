#!/usr/bin/env python3
"""Build an unsigned iApps Kit and export real release metadata. No Apple login."""
import argparse
import datetime
import hashlib
import json
import plistlib
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent
KIT = ROOT.parent
CONFIG = json.loads((KIT / 'iAppsKit/release.json').read_text())


def run(*args):
    subprocess.run(args, cwd=KIT, check=True)


def package(app, output):
    plist = plistlib.loads((app / 'Info.plist').read_bytes())
    if plist['CFBundleIdentifier'] != CONFIG['bundleID'] or plist.get('CFBundleDisplayName') != CONFIG['displayName']:
        raise ValueError('Built app identity does not match this fork')
    if (app / 'embedded.mobileprovision').exists():
        raise ValueError('Distribution input must not contain an operator provisioning profile')
    for info in app.glob('PlugIns/*.appex/Info.plist'):
        if not plistlib.loads(info.read_bytes())['CFBundleIdentifier'].startswith(CONFIG['bundleID'] + '.'):
            raise ValueError('Extension belongs to another app')
    output.mkdir(parents=True, exist_ok=True)
    ipa = output / 'IAppsKit.ipa'
    with tempfile.TemporaryDirectory(dir=output) as tmp:
        payload = Path(tmp) / 'Payload'
        payload.mkdir()
        shutil.copytree(app, payload / 'IAppsKit.app', symlinks=True)
        copied_info = payload / 'IAppsKit.app/Info.plist'
        if plist.get('IAppsKitTestImport') != 'IAPPS_KIT_TEST_IMPORT':
            # The production artifact must not advertise manual file import.
            production_info = plistlib.loads(copied_info.read_bytes())
            production_info.pop('CFBundleDocumentTypes', None)
            copied_info.write_bytes(plistlib.dumps(production_info, sort_keys=False))
        run('ditto', '-c', '-k', '--keepParent', '--norsrc', '--noextattr', '--noacl', str(payload), str(ipa))
    with zipfile.ZipFile(ipa) as archive:
        if archive.testzip() is not None:
            raise ValueError('IPA archive is corrupt')
    hasher = hashlib.sha256()
    with ipa.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            hasher.update(chunk)
    digest = hasher.hexdigest()
    size = ipa.stat().st_size
    now = datetime.datetime.now(datetime.timezone.utc).isoformat()
    base = CONFIG['releaseBase']
    source = {
        'version': 2, 'name': 'iApps Kit', 'identifier': CONFIG['bundleID'],
        'sourceURL': base + '/source.json', 'website': 'https://iapps.ir',
        'apps': [{
            'name': 'iApps Kit', 'bundleIdentifier': CONFIG['bundleID'],
            'developerName': 'iApps', 'localizedDescription': 'Install and refresh your apps on this device.',
            'iconURL': base + '/icon.png', 'versions': [{
                'version': plist['CFBundleShortVersionString'], 'buildVersion': plist['CFBundleVersion'],
                'date': now, 'downloadURL': base + '/IAppsKit.ipa', 'size': size, 'sha256': digest,
                'minOSVersion': plist['MinimumOSVersion'], 'channel': 'alpha',
            }], 'appPermissions': {'entitlements': [], 'privacy': {}},
        }], 'news': [],
    }
    (output / 'source.json').write_text(json.dumps(source, indent=2) + '\n')
    (output / 'default-sources.json').write_text(json.dumps({'default': [], 'blocked': []}) + '\n')
    shutil.copyfile(KIT / 'iAppsKit/icon.png', output / 'icon.png')
    manifest = {'schema': 1, 'published': True, 'upstream': CONFIG['commit'], 'bundleID': CONFIG['bundleID'],
                'url': base + '/IAppsKit.ipa', 'bytes': size, 'sha256': digest, 'signed': False}
    (output / 'bootstrap.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print('Unsigned IPA and measured metadata: ' + str(output))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--simulator', action='store_true')
    parser.add_argument('--package-only', type=Path)
    parser.add_argument('--test-import', action='store_true',
                        help='Explicit test build only: include manual IPA import')
    args = parser.parse_args()
    if args.package_only:
        package(args.package_only.resolve(), KIT / '.build/releases/iappskit')
    else:
        sdk = 'iphonesimulator' if args.simulator else 'iphoneos'
        destination = 'generic/platform=iOS Simulator' if args.simulator else 'generic/platform=iOS'
        derived = KIT / ('.build/IAppsKitSimulator' if args.simulator else '.build/IAppsKitDevice')
        run('xcodebuild', '-project', 'AltStore.xcodeproj', '-scheme', 'SideStore',
            '-configuration', 'Release', '-sdk', sdk, '-destination', destination,
            '-derivedDataPath', str(derived), '-clonedSourcePackagesDirPath', str(KIT / '.build/IAppsKitPackages'),
            'CODE_SIGNING_ALLOWED=NO', 'CODE_SIGNING_REQUIRED=NO',
            'DEVELOPMENT_TEAM=', 'ARCHS=arm64',
            'IAPPS_KIT_TEST_IMPORT_FLAG=' + ('IAPPS_KIT_TEST_IMPORT' if args.test_import else ''),
            'build')
        if not args.simulator:
            package(derived / 'Build/Products/Release-iphoneos/IAppsKit.app', KIT / '.build/releases/iappskit')
