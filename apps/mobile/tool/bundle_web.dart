import 'dart:io';

// Build the desktop site first. Only copy production client assets.
void main() {
  final mobile = File.fromUri(Platform.script).parent.parent;
  final dist = Directory.fromUri(mobile.uri.resolve('../web/dist/'));
  final target = Directory.fromUri(mobile.uri.resolve('web_client/'));
  if (!File.fromUri(dist.uri.resolve('index.html')).existsSync()) {
    throw StateError('Build apps/web before bundling the phone app.');
  }
  final names = [
    'index.html',
    'inbox.svg',
    'plane.svg',
    'synq-logo.svg',
    for (final file in Directory.fromUri(
      dist.uri.resolve('assets/'),
    ).listSync())
      if (file is File) 'assets/${file.uri.pathSegments.last}',
  ];
  Directory.fromUri(target.uri.resolve('assets/')).createSync(recursive: true);
  for (final name in names) {
    File.fromUri(
      dist.uri.resolve(name),
    ).copySync(target.uri.resolve(name).toFilePath());
  }
  // Remove obsolete Vite hashes from this generated directory only.
  for (final file in Directory.fromUri(
    target.uri.resolve('assets/'),
  ).listSync(followLinks: false)) {
    if (file is File &&
        !names.contains('assets/${file.uri.pathSegments.last}')) {
      file.deleteSync();
    }
  }
}
