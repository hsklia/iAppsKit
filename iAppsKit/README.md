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
   Keychain read-back and read-only Apple team validation succeed. Recovery keeps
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

Backend catalog access / signed iApps commands are separate future integration;
this fork currently retains SideStore's generic app/source import features. It
must not be described as enforcing exclusive iApps purchases before that work.
