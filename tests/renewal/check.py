from pathlib import Path
import subprocess,tempfile,plistlib
root=Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory(prefix='kit-renewal-contract-') as directory:
    p=Path(directory)
    source=(root/'SideStore/IAppsKit/IAppsKitAutoRefresh.swift').read_text()
    for name in ['@preconcurrency import UIKit','import BackgroundTasks','import Combine','import CoreData','import UserNotifications']:
        source=source.replace(name,'')
    app=p/'RenewalTests.app/Contents';(app/'MacOS').mkdir(parents=True)
    (app/'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier':'ir.iapps.fixture.TEAM','CFBundleExecutable':'checks','CFBundlePackageType':'APPL'}))
    binary=app/'MacOS/checks'
    (p/'Companion.swift').write_text((root/'SideStore/IAppsKit/IAppsKitCompanion.swift').read_text().replace('@preconcurrency import UIKit','import Foundation'))
    (p/'Service.swift').write_text('import Foundation\n'+source)
    subprocess.run(['swiftc','-parse-as-library','-swift-version','5',str(root/'SideStore/IAppsKit/IAppsKitProduct.swift'),str(root/'SideStore/IAppsKit/KitRenewalPolicy.swift'),str(root/'SideStore/IAppsKit/CompanionLink.swift'),str(p/'Companion.swift'),str(p/'Service.swift'),str(root/'tests/renewal/fakes.swift'),str(root/'tests/renewal/main.swift'),'-o',str(binary)],check=True)
    subprocess.run([str(binary)],check=True)
    subprocess.run([str(binary),"--resume"],check=True)
