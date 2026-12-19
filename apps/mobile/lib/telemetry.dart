import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

const _defaultTelemetryUrl = String.fromEnvironment('SYNQ_TELEMETRY_URL');
const _appVersion = '0.3.19';

final _urlRe = RegExp(r'''https?://[^\s'"<>]+''', caseSensitive: false);
final _emailRe = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}');
final _winPathRe = RegExp(r'''[A-Za-z]:\\(?:[^\\\s'"]+[\\/])*[^\\\s'"]*''');
final _posixPathRe = RegExp(
  r'''/(?:Users|home|storage|data|sdcard|var|tmp|opt|mnt|Volumes)/[^\s'"]+''',
);
final _ipv4Re = RegExp(r'\b(?:\d{1,3}\.){3}\d{1,3}(?::\d{1,5})?\b');
final _ipv6Re = RegExp(r'\b(?:[0-9a-fA-F]{0,4}:){2,7}[0-9a-fA-F]{0,4}\b');
final _hexTokenRe = RegExp(r'\b[0-9a-fA-F]{32,64}\b');
final _wsRe = RegExp(r'\s+');

String sizeBucket(int bytes) {
  if (bytes < 1024 * 1024) return '<1MB';
  if (bytes < 10 * 1024 * 1024) return '1-10MB';
  if (bytes < 100 * 1024 * 1024) return '10-100MB';
  if (bytes < 1024 * 1024 * 1024) return '100MB-1GB';
  return '1GB+';
}

String sanitizeErrorText(String raw, {int maxLength = 300}) {
  var cleaned = raw
      .replaceAll(_urlRe, '<url>')
      .replaceAll(_emailRe, '<email>')
      .replaceAll(_winPathRe, '<path>')
      .replaceAll(_posixPathRe, '<path>')
      .replaceAll(_ipv4Re, '<ip>')
      .replaceAll(_ipv6Re, '<ip>')
      .replaceAll(_hexTokenRe, '<hex>')
      .replaceAll(_wsRe, ' ')
      .trim();
  if (cleaned.length > maxLength) {
    cleaned = cleaned.substring(0, maxLength);
  }
  return cleaned;
}

String generateInstallId([Random? rng]) {
  final random = rng ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int start, int end) => bytes
      .sublist(start, end)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

String defaultMobilePlatform([String? abi]) {
  if (Platform.isIOS) return 'ios';
  if (!Platform.isAndroid) return Platform.operatingSystem;
  return switch (abi) {
    'arm64-v8a' => 'android-arm64',
    'armeabi-v7a' => 'android-armv7',
    'x86_64' => 'android-x64',
    _ => 'android',
  };
}

class SynqTelemetry {
  SynqTelemetry({
    String endpoint = _defaultTelemetryUrl,
    this.appVersion = _appVersion,
    String? platform,
    String? installId,
    this.maxQueue = 50,
    this.timeout = const Duration(seconds: 3),
  }) : endpoint = endpoint.trim().replaceFirst(RegExp(r'/+$'), ''),
       platform = platform ?? defaultMobilePlatform(),
       installId = installId ?? generateInstallId();

  final String endpoint;
  final String appVersion;
  String platform;
  String installId;
  final int maxQueue;
  final Duration timeout;

  final Queue<Map<String, dynamic>> _queue = Queue<Map<String, dynamic>>();
  Future<void>? _inFlight;

  bool get enabled => endpoint.isNotEmpty;
  bool get configured => endpoint.isNotEmpty;
  int get queuedCount => _queue.length;

  void record(String event, [Map<String, dynamic> payload = const {}]) {
    if (endpoint.isEmpty) return;
    if (_queue.length >= maxQueue) {
      _queue.removeFirst();
    }
    _queue.addLast({
      'install_id': installId,
      'event': event,
      'ts': DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
      'app_version': appVersion,
      'platform': platform,
      'payload': payload,
    });
    if (_inFlight == null) {
      unawaited(flush());
    }
  }

  Future<void> flush() async {
    if (_inFlight != null) {
      await _inFlight;
      if (_queue.isEmpty || endpoint.isEmpty) return;
    }
    if (_queue.isEmpty || endpoint.isEmpty) return;
    final run = _drain();
    _inFlight = run;
    try {
      await run;
    } finally {
      if (identical(_inFlight, run)) {
        _inFlight = null;
      }
    }
  }

  Future<void> _drain() async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      while (_queue.isNotEmpty) {
        final batch = <Map<String, dynamic>>[];
        while (_queue.isNotEmpty && batch.length < 20) {
          batch.add(_queue.removeFirst());
        }
        final uri = Uri.parse('$endpoint/v1/events');
        final request = await client.postUrl(uri).timeout(timeout);
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode({'events': batch}));
        final response = await request.close().timeout(timeout);
        await response.drain<void>().timeout(timeout);
      }
    } catch (_) {
      // Offline-safe: silently drop on error so LAN sharing is never affected.
    } finally {
      client.close(force: true);
    }
  }
}
