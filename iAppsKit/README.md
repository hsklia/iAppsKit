# iApps Kit experimental fork

This is iApps' SideStore fork, based on upstream develop at
`4f3d18d98c5fbee72c80f787ceb2e8e09ded60a6`. Upstream credit, licenses and history
are retained. Fork changes include AI assistance and are not an upstream contribution. This is a device-test build, not a claim of production readiness.

## Two-app flow

1. MeloHarbor downloads a hash-pinned IPA and the signed, external siboot engine.
2. siboot pairs locally, signs `ir.iapps.kit` with the user's selected Apple team,
   installs it and writes a private, bounded account hand-off through House Arrest.
3. Kit restores the exact team, existing certificate/key, Xcode token and anisette
   identity. Its exact anisette server is persisted in the local server list with automatic list replacement disabled. No Apple password is transferred. The file is removed only after
   Keychain read-back and read-only Apple team validation succeed. A new hand-off
   also reapplies the RP protocol preferences inside Kit and rebinds minimuxer
   from the transferred file, replacing any cached pairing from an earlier run.
   Recovery keeps
   existing app data and refuses to switch an existing Kit to another Apple ID.
4. Kit owns app installation, refresh and self-refresh. MeloHarbor owns the local
   packet tunnel and its optional Apple/Anisette-only Xray route. SideInstaller is
   a Rust dependency of siboot, not a third installed app.
5. If the real local peer is unavailable during a foreground operation, Kit opens
   `meloharbor://connection?request=<canonical-uuid>`. The helper connects and
   returns `iappskit://connection?request=<same-uuid>&status=ready`. Only the matching
   pending request is accepted, then the real device connection is checked again.
   The connection gate runs before the first device-readiness/preflight check.
   Background refresh never opens another app. A callback cannot install an app.

Account material remains in the app sandbox / device-only, non-synchronizing
Keychain. Deep links and public receipts contain no credentials, certificate,
private key, pairing contents or device identifier. Do not publish device reports.

## Build and verify

Clone recursively. No operator Apple identity is configured by this fork.

```sh
git submodule update --init --recursive
swiftc SideStore/IAppsKit/CompanionLink.swift tests/companion/main.swift -o /tmp/kit-links
/tmp/kit-links
python3 tests/companion/preflight.py
python3 tests/bootstrap/check.py
python3 tests/packaging/test_metadata.py
python3 Dependencies/SideSign/scripts/test-anisette-wire.py
python3 scripts/build-iappskit.py
```

The build is unsigned. `--simulator` builds arm64 simulator; `--package-only PATH`
packages a previously built device app. Artifacts and measured metadata go to
`.build/releases/iappskit`. Never upload an operator-signed IPA or provisioning
profile. Publish the unsigned IPA, icon, source.json, default-sources.json,
bootstrap.json and a recursive source archive under the immutable test tag.
`iAppsKit/release.json` supplies the owned release URL and identity.

The IPA packager excludes macOS resource forks, extended attributes and ACLs.
Its regression uses a real FinderInfo attribute, first verifies that the old
ditto invocation creates AppleDouble sidecars, then verifies their absence and
unchanged app contents with the production packager. Existing source IPAs are
not rewritten by this packaging correction.

The owned SideSign dependency retains the original 16-byte V3 Anisette
identifier in both HTTP and WebSocket requests using standard padded Base64.
Its remote manager derives the default local-user header from the SHA-256 of
those same bytes, retaining explicit caller overrides. The imported ADI blob,
UUID, exact server and account are preserved; no re-provisioning/reset is used
as a workaround. Eleven SideSign tests pass, including actual loopback HTTP/
WebSocket requests and an imported-identity manager test that forbids a new
provisioning request. These checks do not establish real Apple acceptance.

## In-place update for the Anisette correction

Build 70004 (`v0.7.0-iapps.4`) must be signed through the normal helper with the
same user account/team as the installed Kit. Keep Kit installed and preserve its
data and Keychain. Do not sign it with the helper developer's team, remove the
ADI blob, rotate servers, or delete the private hand-off to clear the error.
The private hand-off is retried after an unsuccessful account validation and
removed only after the existing restore checks pass. First verify account
restoration and real Anisette fetching; then verify a permitted app install,
foreground refresh and self-refresh with data retained. Record these results
separately from the successful helper install and the offline wire tests.

## Physical acceptance still required

- First pairing, sign-in/2FA, direct Kit install, Trust, automatic account restore.
- Install a permitted test IPA, foreground refresh, self-refresh with no data loss.
- Turn off local VPN, request an operation and verify helper -> Kit return.
- Lock/background/reboot, actual expiry/renewal, failed/expired session recovery.
- Verify native Apple/Anisette HTTPS uses the Xray route while local peer and
  unrelated browsing remain direct; simulator cannot prove this.
- Optional On Demand is experimental and not per-app VPN. Another VPN may replace
  it. Background execution is scheduled by iOS, never guaranteed every 7 days.

## Already-installed Kit hand-off (build 70007)

A physical build-70006 recovery exposed a late-delivery race: Kit launched about
three seconds before the helper committed its fresh pairing file. Its account
hand-off was consumed, but minimuxer retained the old pairing in memory. Native
operations failed pair verification (103/5); restarting Kit loaded the new file,
passed the live device query, and the same IPA installed successfully.

Build 70007 rebinds the transferred pairing before consuming the account hand-off.
Foreground activation retries a pending hand-off. Before the launch UI shows an
invalid-setup warning, that specific path waits up to five seconds for late file
delivery and checks the real peer again. Normal launches with no pending hand-off
do not wait. Concurrent import triggers coalesce; failed import retains the file;
an older import does not delete a newer payload that arrived during validation.
No password is persisted, no certificate is created/revoked, and existing apps,
account guards, Keychain and team identity are retained. Sign an in-place update
through the helper with the same personal team; never substitute the helper's
operator signing identity. The new build's physical race test remains pending.

## Persian consumer interface

The native My Apps controller, list layout, app cards, progress and operation
pipeline are retained. The consumer tabs are My Apps and Account/Help, with Persian
copy, right-to-left layout, IranSansX and iApps blue. Generic news/source/browse,
developer settings, JIT, profile/certificate editors and backup controls have no
consumer entry. Open-source credits remain in Account/Help and repository licenses.
App information reads the current persisted profile expiry and refresh time;
successful foreground refresh now has explicit Persian feedback.

Production builds disable manual IPA import at compile time and omit document
import registration from the packaged IPA. Test builds require the explicit
--test-import build option (IAPPS_KIT_TEST_IMPORT_FLAG=IAPPS_KIT_TEST_IMPORT).
Incoming install/source/certificate/pairing URLs cannot enable these capabilities.

    python3 tests/consumer/check.py
    python3 tests/packaging/test_metadata.py
    python3 scripts/build-iappskit.py --test-import

Simulator UI testing uses Xcode's local ad-hoc signing with the declared App Group.
Debug simulator code resolves the declared group because the signing parser reads
the device signature rather than Xcode's simulated entitlement section. Device
builds continue to require the real signed entitlement; no private-database
fallback, account reset, bundle-ID change or database migration is introduced.

Backend catalog access / authenticated iApps commands remain future integration.
The production manual-import gate does not establish purchase authorization or
exclusive iApps installation. Background renewal behavior and acceptance are described below.

## Background renewal (build 70006)

Kit registers exactly one BGAppRefresh task during launch. Its identifier is
`<actual signed bundle identifier>.renewal`; the declared task ID is rewritten
by the existing signing pipeline with the user team suffix. The host does not
schedule Kit work, and no server or Apple password is introduced.

An enabled task requests opportunities at most a day apart, refreshes active
apps (including Kit) inside their four-day expiry window, and avoids retrying
a recently refreshed app within six hours. Failed attempts back off from fifteen
minutes to six hours. iOS chooses actual execution; a submitted earliest date
is not a scheduled appointment. A retry is queued before work starts. Expiration
or the 25-second budget cancels the underlying pipeline and completes the system
task once. No silent audio loop is used by the new scheduler.

The local host VPN and, when configured, its Apple/Anisette route must already
be available. Kit never opens the host or changes its VPN configuration from a
background task. The user can enable the host's existing optional On Demand,
keep its local connection active, or set a personal Shortcuts automation with
Set VPN followed by the Persian Kit renewal action. Force-quitting Kit, Low
Power Mode, unavailable Background App Refresh, expired login and pre-first-unlock
protected data can prevent unattended renewal. After-first-unlock Keychain
access remains unchanged; the screen being locked alone does not block a run
when the existing database and credentials are accessible.

Renewal is reported only after the actual pipeline returns and persisted
profile expiry advances. An unchanged but still-valid profile is reported as
already current. Missing/failed results, interruption and unavailable connectivity
never become success. Account/Help shows the latest attempt. The bounded public
`Documents/iapps-renewal-status.json` contains only fixed outcomes, timestamps,
counts and scheduling flags. Never export the full container or signing material.

    python3 tests/renewal/check.py

The contract runs the actual service with framework/device collaborators replaced.
It covers task registration, runtime bundle ID, protected-data/account/connection
gates, unchanged/advanced/partial/missing/duplicate results, overlap, cancellation,
expiration, disable, safe reports and interrupted-process recovery. These tests
and a successful build do not prove iOS will schedule real execution. Physical
acceptance requires the existing authorized iPad: update in place with the same
user team, run the Shortcuts action with connection available/unavailable, observe
expiry advance for Kit and a permitted app, then verify a real background launch
and a locked-screen attempt from the public status file. A debugger-triggered
task is plumbing evidence only; an overnight naturally scheduled run is separate.
