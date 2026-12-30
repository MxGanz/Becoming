# Becoming

Becoming is a local Android timeline for trans and nonbinary people. It tracks body measurements, lab results, photos, medication notes, journal entries, and milestones. Version 0.1.0 is a prototype. Use fictional records for testing. The app has no accounts, analytics, server, or cloud sync.

## Run on Windows

Use Flutter 3.50.4 (Dart 3.14.4), Android SDK 36, NDK 28.2.13676358, and JDK 17 or 21. Connect a USB debugging device or start an emulator. From this folder in PowerShell run

    flutter doctor -v
    flutter pub get
    flutter analyze
    flutter test
    flutter run

For a sideloadable development build run `flutter build apk --debug`. Output is `build/app/outputs/flutter-apk/app-debug.apk`. Build dependencies require internet on first setup. Running the app is local.

## First test with fictional records

1. Add two Body entries on different dates. Try chest, waist, navel, high hip, full hip and thigh. Use Trends to select one series. Change display units and check both records.
2. Add Labs with estradiol and total testosterone. Select the correct units in Settings before entry. Date and time refer to the blood draw, in local wall time. Describe dose timing in notes. Medication, milestone and journal entries are free text.
3. Try both **Take photo** and **Choose from device**. Open the vault again when the camera or picker returns. A camera photo is resized and saved automatically. A file photo opens in the editor for review and saving. Compare two photos, pinch to zoom, and tap a thumbnail to edit.
4. Set a vault password, go to the Android home screen, and return. Open Becoming again and verify the password prompt. Export a protected `.becoming` file to local storage, add another record, then restore. Open the vault again after selecting the backup. Verify wrong passwords leave current records intact and a successful restore replaces all entries after confirmation.

### Moving from Phases

Becoming uses a new Android application ID and installs as a separate app. Export a password-protected backup from Phases before uninstalling it. Set up the encrypted vault in Becoming before restoring that backup. The restore picker accepts existing `.phases` files within the limits below, and new exports use `.becoming`.

## Privacy and limits

New vaults require a password and are encrypted on creation. When opening an existing unencrypted vault, Becoming offers to encrypt it or continue. You can suppress the reminder in the popup and turn it back on under **Settings → Device privacy**. Passwords have no recovery. Encrypted files use AES-256-GCM with a random nonce and PBKDF2-HMAC-SHA256 (600,000 iterations, random salt). Plain files are JSON with Base64 images. A restore keeps the destination vault's encryption setting.

Becoming locks when it goes into the background, including when the camera or system file picker opens. Open the vault again to complete the import. Other unsaved editor changes are discarded when the app locks. The optional decoy screen changes what the app displays. Becoming requests Android screenshot protection, disables OS backups, and excludes vault files and preferences from standard Android device transfers. Check manufacturer transfer tools separately. Choose local folders in system pickers. The app removes camera temporary files it receives after processing. Source photos, older exports, and deleted storage blocks remain outside vault protection.

File photo imports accept JPEGs and PNGs up to 16 MiB and 24 megapixels. Camera captures are requested at a reduced size and aren't subject to those file-import limits. Stored photos are re-encoded as JPEGs with a longest edge of up to 1280 pixels. Backup files are limited to 32 MiB. The whole vault is loaded into memory and rewritten on save, so keep albums small and verify exported files separately. Restores replace the current vault after confirmation. Removing the app removes its private data.

## Before distributing APKs

Release builds use a production keystore configured locally in `android/key.properties`. Set `storeFile` (absolute path or relative to `android/`), `storePassword`, `keyAlias`, and `keyPassword`, then run `flutter build apk --release`. Release builds without this file are unsigned. Keep the signing file and keystore outside version control.

Before distributing APKs, review dependency licenses, privacy disclosures, distribution requirements, and security. Test interrupted writes, accessibility, process death, storage pressure, offline restore, and device transfer on physical Android devices.

## License

Becoming is licensed under the GNU General Public License version 3 ([GPL-3.0-only](LICENSE)).
