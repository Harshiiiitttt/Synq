import 'dart:convert';
import 'dart:io';

const _repository = 'Harshiiiitttt/Synq';
final _versionPattern = RegExp(
  r'^v?(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})$',
);

typedef AndroidUpdate = ({String version, Uri download});

Future<AndroidUpdate?> checkAndroidUpdate(
  String installedVersion,
  String abi,
) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    return await (() async {
      final request = await http.getUrl(
        Uri.https('api.github.com', '/repos/$_repository/releases/latest'),
      );
      request.followRedirects = false;
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) return null;
      final bytes = <int>[];
      await for (final chunk in response) {
        if (bytes.length + chunk.length > 512 * 1024) return null;
        bytes.addAll(chunk);
      }
      return updateFromRelease(
        jsonDecode(utf8.decode(bytes)),
        installedVersion,
        abi,
      );
    })().timeout(const Duration(seconds: 8));
  } on Exception {
    // An unavailable release feed shouldn't interrupt local sharing.
    return null;
  } finally {
    http.close(force: true);
  }
}

AndroidUpdate? updateFromRelease(
  Object? payload,
  String installedVersion,
  String abi,
) {
  if (payload is! Map ||
      payload['draft'] != false ||
      payload['prerelease'] != false) {
    return null;
  }
  final tag = payload['tag_name'];
  final assets = payload['assets'];
  if (tag is! String || assets is! List) return null;
  final candidate = _versionPattern.firstMatch(tag);
  final installed = _versionPattern.firstMatch(installedVersion);
  if (candidate == null || installed == null) return null;

  int compare = 0;
  for (var i = 1; i <= 3 && compare == 0; i++) {
    compare = int.parse(candidate[i]!).compareTo(int.parse(installed[i]!));
  }
  if (compare <= 0) return null;
  final version = candidate.groups([1, 2, 3]).join('.');
  final suffix = switch (abi) {
    'arm64-v8a' => 'arm64',
    'armeabi-v7a' => 'armv7',
    'x86_64' => 'x64',
    _ => null,
  };
  final preferred = [
    if (suffix != null) 'Synq-$version-$suffix-android.apk',
    'Synq-$version-android.apk',
  ];
  for (final name in preferred) {
    final download = Uri.https(
      'github.com',
      '/$_repository/releases/download/$tag/$name',
    );
    if (assets.any(
      (asset) =>
          asset is Map &&
          asset['name'] == name &&
          asset['state'] == 'uploaded' &&
          asset['browser_download_url'] == download.toString(),
    )) {
      return (version: version, download: download);
    }
  }
  return null;
}
