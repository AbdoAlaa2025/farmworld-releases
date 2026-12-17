# Signing — the release key (read before any build)

## The truth about v0.1.0 → v0.4.6 (published)

Every published build was signed with **Godot's Android *debug* keystore**
(`~/.local/share/godot/keystores/debug.keystore`, alias `androiddebugkey`):

- Certificate: `CN=Android Debug, O=Android, C=US`
- SHA-256: `36:3E:FB:2B:0E:60:10:7A:10:50:AB:18:0A:05:07:D2:BA:44:35:FD:AA:FD:52:4A:48:B5:C3:30:7C:26:A9:B1`
- The builds also came from the Gradle **Debug** variant (`packageStandardDebug`),
  so `android:debuggable` was true on them.

A debug key is generated per environment, is not a release identity, and is not
a key we control. Earlier notes in this repo that called it "the app key" were
wrong. The `farmworld-release-2026-12-17.p12` file is a **copy of that same debug
keystore** (same subject, same fingerprint) and must not be used for releases.

## The real release key (from 2026-12-17, versionCode 13)

- File: kept off the repo (private backup). PKCS12, alias `farmworld`.
- Subject: `CN=Farm World Aladdin Release, OU=Aladdin, O=Aladdin, L=Cairo, C=EG`
- RSA 4096, SHA384withRSA, valid 2026-12-17 → 2056-12-09
- **Certificate SHA-256: `81:23:46:80:01:41:19:F7:5A:59:F0:F7:34:19:C1:90:2D:60:46:31:95:14:68:E3:5D:3D:6C:2D:74:F9:FF:95`**
  (short form `81234680 014119F7`)
- Password: 32 random chars, kept only in the vault entry
  "Farm World REAL release keystore (2026-12-17)" and a private offline backup.
  It is never written into this repo.

### Every build from now on
1. `export_presets.cfg` → `keystore/release` points at this file, `keystore/release_user="farmworld"`.
2. Build the **Release** Gradle variant (`packageStandardRelease`), never `packageStandardDebug`.
3. `zipalign -p -f 4` then `apksigner sign --ks <this file> --ks-key-alias farmworld`.
4. Verify and paste into the release record:
   - `aapt2 dump badging <apk>` → versionCode / versionName
   - `aapt2 dump badging <apk> | grep application-debuggable` → **must print nothing**
   - `apksigner verify --print-certs <apk>` → must print `81234680…F9FF95`

Losing this key means every installed copy has to be uninstalled (save data lost)
before a new build can install. Keep the vault entry and the Drive backup.

## First build with the real key (includes the updater rework)

| Field | Value |
|---|---|
| versionCode / versionName | 13 / 0.5.0 |
| Size | 51,845,772 bytes |
| sha256 | 2d75a332282b2a077a65c88015a94b55316bf968c4cdc28c1d0db6db86ceb97f |
| Certificate | `81234680014119f75a59f0f73419c1902d604631951468e35d3d6c2d74f9ff95` |
| `application-debuggable` | absent (false) |
| ABIs | arm64-v8a, armeabi-v7a |
| Published | **no** (held by instruction) |
