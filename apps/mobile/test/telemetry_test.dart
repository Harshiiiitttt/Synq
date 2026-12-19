import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:synq_mobile/telemetry.dart';

void main() {
  test('sanitizeErrorText strips paths, IPs, URLs, emails, and hashes', () {
    final raw =
        'Failed C:\\Users\\Alice\\file.mkv at https://192.168.1.40:8080/?pair=secret '
        'for bob@example.com /storage/emulated/0/Download/clip.mp4 '
        '${List.filled(64, 'a').join()}';
    final cleaned = sanitizeErrorText(raw);
    expect(cleaned.contains('Alice'), isFalse);
    expect(cleaned.contains('file.mkv'), isFalse);
    expect(cleaned.contains('192.168.1.40'), isFalse);
    expect(cleaned.contains('secret'), isFalse);
    expect(cleaned.contains('bob@example.com'), isFalse);
    expect(cleaned.contains('clip.mp4'), isFalse);
    expect(cleaned.contains(List.filled(64, 'a').join()), isFalse);
    expect(cleaned.contains('<path>'), isTrue);
    expect(cleaned.contains('<url>'), isTrue);
    expect(cleaned.contains('<email>'), isTrue);
    expect(cleaned.contains('<hex>'), isTrue);
  });

  test('sizeBucket maps byte counts to expected ranges', () {
    expect(sizeBucket(1024), '<1MB');
    expect(sizeBucket(5 * 1024 * 1024), '1-10MB');
    expect(sizeBucket(50 * 1024 * 1024), '10-100MB');
    expect(sizeBucket(500 * 1024 * 1024), '100MB-1GB');
    expect(sizeBucket(2 * 1024 * 1024 * 1024), '1GB+');
  });

  test('unconfigured telemetry never queues events', () {
    final unconfigured = SynqTelemetry(endpoint: '');
    expect(unconfigured.enabled, isFalse);
    unconfigured.record('app_started');
    expect(unconfigured.queuedCount, 0);
  });

  test('offline endpoint fails silently without throwing', () async {
    final telemetry = SynqTelemetry(
      endpoint: 'http://127.0.0.1:9',
      timeout: const Duration(milliseconds: 200),
    );
    expect(telemetry.enabled, isTrue);
    telemetry.record('app_started', {'os_version': '15'});
    await telemetry.flush();
    expect(telemetry.queuedCount, 0);
  });

  test('configured telemetry posts sanitized event batch over HTTP', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    Map<String, dynamic>? received;
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      received = jsonDecode(body) as Map<String, dynamic>;
      req.response.statusCode = HttpStatus.accepted;
      await req.response.close();
    });

    final telemetry = SynqTelemetry(
      endpoint: 'http://127.0.0.1:${server.port}',
      platform: 'android-arm64',
    );
    expect(telemetry.enabled, isTrue);
    telemetry.record('pair_result', {'method': 'qr', 'success': true});
    await telemetry.flush();

    expect(received, isNotNull);
    final events = received!['events'] as List<dynamic>;
    expect(events, hasLength(1));
    expect((events.first as Map<String, dynamic>)['event'], 'pair_result');
    expect((events.first as Map<String, dynamic>)['platform'], 'android-arm64');
  });
}
