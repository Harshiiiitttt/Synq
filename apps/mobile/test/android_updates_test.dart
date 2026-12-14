import 'package:flutter_test/flutter_test.dart';
import 'package:synq_mobile/android_updates.dart';

const _repo = 'https://github.com/Harshiiiitttt/Synq';

Map<String, Object> release(
  String tag,
  List<String> names, {
  bool prerelease = false,
}) => {
  'tag_name': tag,
  'draft': false,
  'prerelease': prerelease,
  'assets': [
    for (final name in names)
      {
        'name': name,
        'state': 'uploaded',
        'browser_download_url': '$_repo/releases/download/$tag/$name',
      },
  ],
};

void main() {
  test('compares version segments and prefers a matching ABI asset', () {
    final data = release('v0.3.10', [
      'Synq-0.3.10-android.apk',
      'Synq-0.3.10-arm64-android.apk',
    ]);
    final update = updateFromRelease(data, '0.3.9', 'arm64-v8a');
    expect(update?.version, '0.3.10');
    expect(update?.download.pathSegments.last, 'Synq-0.3.10-arm64-android.apk');
    expect(updateFromRelease(data, '0.3.10', 'arm64-v8a'), isNull);
    expect(updateFromRelease(data, '1.0.0', 'arm64-v8a'), isNull);
    expect(
      updateFromRelease(data, '0.3.9', 'x86_64')?.download.pathSegments.last,
      'Synq-0.3.10-android.apk',
    );
  });

  test('ignores prereleases, incompatible APKs and replaced download URLs', () {
    final beta = release('v0.4.0', [
      'Synq-0.4.0-android.apk',
    ], prerelease: true);
    expect(updateFromRelease(beta, '0.3.5', 'arm64-v8a'), isNull);
    final data = release('v0.4.0', ['Synq-0.4.0-x64-android.apk']);
    expect(updateFromRelease(data, '0.3.5', 'arm64-v8a'), isNull);
    final asset = (data['assets'] as List).single as Map;
    asset['browser_download_url'] =
        'https://example.org/Synq-0.4.0-x64-android.apk';
    expect(updateFromRelease(data, '0.3.5', 'x86_64'), isNull);
  });
}
