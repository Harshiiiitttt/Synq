# Synq

Synq is a local-network file sharing app for Android, iOS, Windows, macOS, and Linux. Devices on the same Wi-Fi or Ethernet network discover each other automatically and transfer files peer-to-peer without internet access.

## Features

- **Automatic LAN Discovery**: Detects nearby Synq hosts on the same Wi-Fi network via UDP multicast/broadcast.
- **QR Code Pairing**: Scan a single-use QR code from the Synq mobile app (or any camera) to connect phone-to-PC or phone-to-phone directly without entering a verification code.
- **Six-Digit Pairing**: Connect manually using a temporary six-digit code with a 5-minute countdown timer and 5-attempt limit.
- **Trusted Devices**: Remembers previously paired devices using hashed trust tokens so returning phones and browsers reconnect automatically.
- **Smart Transfer**: Resumable chunked uploads with per-chunk and whole-file SHA-256 verification, adaptive chunk sizing, and live throughput stats.
- **Manual Fallback**: Direct IP/URL pairing remains available when multicast discovery is restricted.

## Architecture

- `apps/mobile`: Flutter app (Android & iOS) that hosts a local TLS 1.2+ server (`PhoneHost`), serves the bundled web client, discovers LAN peers, scans QR codes, and connects to other phones or desktop hosts (`PeerClient`).
- `apps/desktop-host`: Python FastAPI companion (`synq`) with LAN discovery, trusted-device store, six-digit pairing, and QR invitations.
- `apps/web`: React + TypeScript + Vite web client served by both the mobile app and desktop host.

## Development & Verification

### Web client

```sh
npm --prefix apps/web ci
npm --prefix apps/web run build
```

### Desktop host (Python)

```sh
python -m pip install -r apps/desktop-host/requirements-dev.txt
python -m pytest -q
cd apps/desktop-host
python -m synq --http --open
```

### Mobile app (Flutter)

```sh
cd apps/mobile
dart tool/bundle_web.dart
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/debug-info
```

### Android updates

Synq checks [GitHub Releases](https://github.com/Harshiiiitttt/Synq/releases) once at startup. With internet access, Android users on version 0.3.5 or later see **Update available** on the home screen when a newer stable release offers a compatible APK.

1. Bump the version and build number in `apps/mobile/pubspec.yaml`. Sign with the same key as the installed APKs and make sure the Android version code increases. Keep using split builds for devices that received a split APK, since Android uses their ABI-specific version codes.
2. Publish a stable GitHub release marked **Latest** with a matching tag, such as `v0.3.6`.
3. Attach a universal APK named `Synq-0.3.6-android.apk` or split APKs named `Synq-0.3.6-arm64-android.apk`, `Synq-0.3.6-armv7-android.apk`, and `Synq-0.3.6-x64-android.apk` for the architectures supported.

The button opens the APK in the default browser. Users confirm installation through Android.
