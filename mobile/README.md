# ShelfCheck staff · Flutter

Use a Flutter SDK compatible with the lockfile (tested with Flutter 3.38.9 and Dart 3.10), Android Studio and an Android 7+ device, or Xcode and a supported iOS device. The camera requires permission. The server origin must use HTTPS and a certificate trusted by the device. Do not include a trailing slash or the API path.

```bash
cd mobile
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=SHELF_API=https://your-host.example
```

No keys, credentials or production hosts are bundled. Configure your organisation's application identifiers and signing before distribution. The Android template uses debug signing for development. Verify iOS Keychain entitlements, camera permission and local data removal on target devices.

## Staff workflow

1. Register a login on the website. Ask the owner to add that login under Team. Sign in online, then choose a business if prompted.
2. Scan a barcode or search by product, lot or barcode. For a new lot, choose **Add batch** online. An owner must list the product before staff can create a batch. For supplier-linked receipts use the web dashboard.
3. Select an existing batch. Enter a positive receipt, negative usage, damage or disposal, or a signed correction. Verify the displayed quantity only after counting the actual packs.
4. With connectivity disabled, save one change per batch. The signed delta, observed rowversion and UUID are persisted separately from the cached count. Counts displayed in the list remain last-known server values.
5. Restore connectivity and sync. A stale operation remains in review. Compare the latest count, discard the blocked command and recount before entering a replacement. A lost response retains the original UUID for a safe retry.

## Boundaries

Flutter secure storage holds the bearer session, a small cached snapshot and separate operation records scoped by server, user and tenant. The foreground sync runs on resume, manually and every 40 seconds while active. Android WorkManager also schedules connected periodic work at a requested 15-minute interval. The OS controls actual scheduling. iOS uses foreground and resume sync. Signing out clears the active snapshot and token. Pending records remain scoped to the same login and business. Wiping app data or uninstalling can lose unsent changes.

This is designed for small inventories. Before a larger rollout, load-test secure storage, migrate large snapshots to an encrypted local database and validate offline access timeouts and revocation on managed devices. The automated tests use mock secure storage. Native camera scanning, OS scheduling and signed device builds still require hardware testing.
