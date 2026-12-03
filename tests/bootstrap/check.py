from pathlib import Path
import plistlib
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory(prefix='kit-bootstrap-reconcile-') as directory:
    path = Path(directory)
    app = path / 'BootstrapChecks.app/Contents'
    (app / 'MacOS').mkdir(parents=True)
    (app / 'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleIdentifier': 'ir.iapps.kit.TESTTEAM01',
        'CFBundleExecutable': 'checks', 'CFBundlePackageType': 'APPL',
    }))
    source = (root / 'SideStore/IAppsKit/IAppsKitBootstrap.swift').read_text()
    for module in ['SideSign', 'CoreData', 'MinimuxerCommon']:
        source = source.replace('import ' + module, '')
    (path / 'Bootstrap.swift').write_text(source)
    binary = app / 'MacOS/checks'
    subprocess.run(['swiftc', '-parse-as-library', '-swift-version', '5',
                    str(path / 'Bootstrap.swift'), str(root / 'tests/bootstrap/fakes.swift'),
                    str(root / 'tests/bootstrap/main.swift'), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
