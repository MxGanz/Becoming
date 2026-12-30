# Becoming

Becoming is a local Android timeline for trans and nonbinary people. It tracks body measurements, lab results, photos, medication notes, journal entries, and milestones. Version 0.1.0 is a prototype. Use fictional records for testing. The app has no accounts, analytics, server, or cloud sync.

## Run on Windows

Use Flutter 3.50.4 (Dart 3.14.4), Android SDK 36, NDK 28.2.13676358, and JDK 17 or 21. Connect a USB debugging device or start an emulator. From this folder in PowerShell run

    flutter doctor -v
    flutter pub get
    flutter analyze
    flutter test
    flutter run --release

For a sideloadable test build run `flutter build apk --release`. Output is build/app/outputs/flutter-apk/app-release.apk. The template currently signs with a development key. Build dependencies require internet on first setup. Running the app is local.

## First test with fictional records

1. Add two Body entries on different dates. Try chest, waist, navel, high hip, full hip and thigh. Use Trends to select one series. Change display units and check both records.
2. Add Labs with estradiol and total testosterone. Select the correct units in Settings before entry. Date and time refer to the blood draw, in local wall time. Describe dose timing in notes. Medication, milestone and journal entries are free text.
3. Pick two nonsensitive JPEGs or PNGs from local storage. Compare, pinch to zoom, and tap a thumbnail to edit. Imported copies are re-encoded as JPEG at up to 1280 px on the long edge. Keep originals separately.
4. Enable device encryption, lock, and reopen. Export a protected `.becoming` file to a local folder or USB drive. Save another record, then restore. Verify wrong passwords leave current records intact and successful restore replaces all entries after confirmation. Check photos, timestamps and preferences. Try a second device before relying on backups.

### Moving from Phases

Becoming uses a new Android application ID and installs as a separate app. Export a password-protected backup from Phases before uninstalling it. Enable device encryption in Becoming before restoring that backup. The restore picker accepts existing `.phases` files, and new exports use `.becoming`.

## Privacy and limits

Use sample data until physical-device testing and security review. Settings apply independently to the device and each export. Device protection defaults off. Passwords have no recovery. Encrypted files use AES-256-GCM with a random nonce and PBKDF2-HMAC-SHA256 (600,000 iterations, random salt). Plain files are JSON with Base64 images. A restore keeps the destination device's encryption setting. A protected export restored onto an unprotected device will be stored in plain form.

Manual lock or process restart requires the password when encryption is enabled. Backgrounding alone leaves the vault unlocked. The optional decoy screen only changes what the app displays. Android screenshot protection is requested. The manifest disables OS backups. Check manufacturer transfer tools separately. System pickers can expose third-party storage providers. Choose local folders. The app attempts to clear file picker caches. Camera captures can leave temporary copies outside the vault. Source photos, older files, memory, device transfers and deleted storage blocks are outside the vault's protection.

The entire vault is loaded into memory and rewritten on save. Use small test albums. Large imports may exhaust memory. Restore only trusted files. Backups are checked in memory before export. Verify the saved file separately. No automatic backups or merge. Removing the app removes its private data.

## Before distributing APKs

Replace the launcher art and development signing. Review dependency licenses, privacy disclosures, distribution requirements and security. Test interrupted writes, accessibility, process death, storage pressure, offline restore and unit conversions. Move photos to separate encrypted files and add streaming backups before using large albums. Flutter UI and storage are shared Dart code. iOS platform setup, fitness and nutrition integrations are deferred.

## License

Becoming is licensed under the GNU General Public License version 3 ([GPL-3.0-only](LICENSE)).
