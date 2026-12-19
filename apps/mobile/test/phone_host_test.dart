import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:synq_mobile/peer_client.dart';
import 'package:synq_mobile/phone_host.dart';

void main() {
  late PhoneHost host;
  late HttpClient browser;
  late String cookie;

  setUp(() async {
    host = await PhoneHost.start(
      address: InternetAddress.loopbackIPv4,
      loadAsset: (path) async => utf8.encode('asset: $path'),
    );
    expect(host.origin, startsWith('https://'));
    browser = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..badCertificateCallback = (cert, address, port) =>
          sha256.convert(cert.der).toString().toUpperCase() == host.fingerprint;
    cookie = '';
  });
  tearDown(() async {
    browser.close(force: true);
    await host.close();
  });

  Future<dynamic> call(
    String method,
    String path, {
    Object? body,
    String? checksum,
    String? range,
    String? origin,
    bool chunked = false,
    int status = 200,
  }) async {
    final request = await browser.openUrl(
      method,
      Uri.parse('${host.origin}$path'),
    );
    request.headers
      ..set('Origin', origin ?? host.origin)
      ..set('X-Synq-Request', '1');
    if (cookie.isNotEmpty) request.headers.set('Cookie', cookie);
    if (checksum != null) request.headers.set('X-Chunk-SHA256', checksum);
    if (range != null) request.headers.set('Range', range);
    if (body != null) {
      final bytes = body is List<int> ? body : utf8.encode(jsonEncode(body));
      if (chunked) {
        request.headers.chunkedTransferEncoding = true;
      } else {
        request.contentLength = bytes.length;
      }
      request.headers.contentType = body is List<int>
          ? ContentType.binary
          : ContentType.json;
      request.add(bytes);
    }
    final response = await request.close();
    final content = await response.fold<List<int>>(
      [],
      (all, bytes) => all..addAll(bytes),
    );
    expect(
      response.statusCode,
      status,
      reason: '$method $path ${utf8.decode(content, allowMalformed: true)}',
    );
    if (response.cookies.isNotEmpty) {
      final auth = response.cookies.single;
      expect(auth.httpOnly, isTrue);
      expect(auth.secure, isTrue);
      expect(auth.sameSite, SameSite.strict);
      cookie = '${auth.name}=${auth.value}';
    }
    if (content.isEmpty) return null;
    return response.headers.contentType?.mimeType == 'application/json'
        ? jsonDecode(utf8.decode(content))
        : content;
  }

  Future<dynamic> pair(String code, {int status = 200}) => call(
    'POST',
    '/api/pair',
    body: {'code': code, 'name': 'Laptop'},
    status: status,
  );

  test(
    'bundled site, origin policy, PIN limits, single-use links and presence',
    () async {
      expect(await call('GET', '/'), utf8.encode('asset: index.html'));
      expect(
        await call('GET', '/assets/a-b.js'),
        utf8.encode('asset: assets/a-b.js'),
      );
      await call('GET', '/api/files', status: 401);
      await call(
        'POST',
        '/api/pair',
        origin: 'http://other.example',
        status: 403,
      );
      final pin = host.pin;
      expect(pin, matches(RegExp(r'^\d{6}$')));
      for (var i = 0; i < 5; i++) {
        await pair(pin == '123456' ? '000001' : '123456', status: 401);
      }
      expect(host.pin, isEmpty);
      await pair(pin, status: 401);
      host.renewPin();
      final freshPin = host.pin;
      expect((await pair(freshPin))['connectedDevices'], 1);
      expect(host.pin, isEmpty);
      await pair(freshPin, status: 401);
      await call('POST', '/api/session/name', body: {'name': 'PC'});
      expect(host.devices, ['PC']);
      final invitation = await call('POST', '/api/invite');
      final inviteUri = Uri.parse(invitation['url']);
      final code = inviteUri.queryParameters['pair']!;
      expect(inviteUri.queryParameters['fp'], host.fingerprint);
      await pair(code, status: 409);
      cookie = '';
      expect((await pair(code))['connectedDevices'], 2);
      await pair(code, status: 401);
      await call('POST', '/api/session/leave', status: 204);
      expect(host.devices, ['PC']);
    },
  );

  test(
    'phone streams a file to a connected browser and cleans up on close',
    () async {
      final temp = await Directory.systemTemp.createTemp('synq-test-');
      addTearDown(() => temp.delete(recursive: true));
      final source = File.fromUri(temp.uri.resolve('original'));
      final bytes = List.generate(128 * 1024, (index) => index % 256);
      await source.writeAsBytes(bytes);
      await expectLater(host.share(source, 'doc.txt', (_) {}), throwsException);
      await pair(host.pin);
      int progress = 0;
      await host.share(source, 'résumé.txt', (n) => progress = n);
      expect(progress, bytes.length);
      expect(host.files.single['isOwn'], isTrue);
      final shared = (await call('GET', '/api/files')).single;
      expect(shared['isOwn'], isFalse);
      expect(shared['sha256'], sha256.convert(bytes).toString());
      final path = '/api/files/${shared['id']}';
      await call('GET', '$path/stats', status: 404);
      expect(
        await call('GET', path, range: 'bytes=200-270', status: 206),
        bytes.sublist(200, 271),
      );
      expect(await call('GET', path), bytes);
      final sharedFile = host.fileFor(shared['id']);
      expect(sharedFile.path, source.path);
      await host.close();
      expect(() => host.fileFor(shared['id']), throwsException);
      expect(await source.exists(), isTrue);
    },
  );

  const id = '0123456789abcdef0123456789abcdef';
  test('keeps picker order and drops only the cancelled copy', () async {
    await pair(host.pin);
    final temporary = await Directory.systemTemp.createTemp('synq-order-');
    addTearDown(() => temporary.delete(recursive: true));
    final file = await File.fromUri(
      temporary.uri.resolve('sample'),
    ).writeAsString('sample');
    for (final name in ['z.txt', 'a.txt', 'm.txt']) {
      await host.share(file, name, (_) {});
    }
    await expectLater(
      host.share(file, 'cancel.txt', (_) {}, cancelled: () => true),
      throwsException,
    );
    final List files = await call('GET', '/api/files');
    expect(files.map((entry) => entry['name']), ['z.txt', 'a.txt', 'm.txt']);
    expect(host.files.map((entry) => entry['name']), [
      'z.txt',
      'a.txt',
      'm.txt',
    ]);
  });

  test(
    'each session uses a different certificate and rejects an untrusted pin',
    () async {
      final other = await PhoneHost.start(
        address: InternetAddress.loopbackIPv4,
        loadAsset: (_) async => [],
      );
      addTearDown(other.close);
      expect(other.fingerprint, isNot(host.fingerprint));
      await expectLater(
        browser.getUrl(Uri.parse(other.origin)),
        throwsA(isA<HandshakeException>()),
      );
    },
  );
  const path = '/api/transfers/$id';
  final data = utf8.encode('hello world');
  final manifest = {
    'name': 'file.bin',
    'size': data.length,
    'sha256': sha256.convert(data).toString(),
    'mode': 'adaptive',
  };

  test(
    'streaming checksums handle fragmented and chunked request bodies',
    () async {
      await pair(host.pin);
      final first = Uint8List(128 * 1024 + 17);
      for (var i = 0; i < first.length; i++) {
        first[i] = i & 255;
      }
      final all = Uint8List.fromList([...first, ...data]);
      await call(
        'PUT',
        path,
        body: {
          ...manifest,
          'size': all.length,
          'sha256': sha256.convert(all).toString(),
        },
      );
      await call(
        'PUT',
        '$path/chunk?offset=0',
        body: first,
        checksum: sha256.convert(first).toString(),
      );
      final tail = '$path/chunk?offset=${first.length}';
      await call(
        'PUT',
        tail,
        body: [...data, 1],
        checksum: sha256.convert([...data, 1]).toString(),
        status: 413,
      );
      expect(host.incoming.single['verifiedBytes'], first.length);
      await call(
        'PUT',
        tail,
        body: data,
        checksum: sha256.convert(data).toString(),
        chunked: true,
      );
      await call('POST', '$path/complete');
      expect(await host.fileFor(id).readAsBytes(), all);
    },
  );

  test(
    'browser resumes from a verified chunk and the phone sees Smart Transfer stats',
    () async {
      await pair(host.pin);
      await call(
        'PUT',
        path,
        body: {...manifest, 'name': '../file'},
        status: 400,
      );
      expect((await call('PUT', path, body: manifest))['offset'], 0);
      await call(
        'PUT',
        '$path/chunk?offset=0',
        body: data,
        checksum: '0' * 64,
        status: 422,
      );
      await call('POST', '$path/complete', status: 409);
      final first = data.sublist(0, 5);
      final rest = data.sublist(5);
      await call(
        'PUT',
        '$path/chunk?offset=0',
        body: first,
        checksum: sha256.convert(first).toString(),
      );
      expect(host.files, isEmpty);
      expect(host.incoming.single['verifiedBytes'], 5);
      expect(host.incoming.single['sender'], 'Laptop');
      expect(await call('GET', '/api/files'), isEmpty);
      expect(() => host.fileFor(id), throwsException);
      final progress = host.watchUpload(id).asBroadcastStream();
      final finalReading = progress.last;
      expect((await progress.first)['verifiedBytes'], 5);
      expect((await call('PUT', path, body: manifest))['offset'], 5);
      await call(
        'PUT',
        '$path/chunk?offset=0',
        body: first,
        checksum: sha256.convert(first).toString(),
        status: 409,
      );
      await call(
        'PUT',
        '$path/chunk?offset=5',
        body: rest,
        checksum: sha256.convert(rest).toString(),
      );
      await call('POST', '$path/complete');
      expect((await call('PUT', path, body: manifest))['complete'], isTrue);
      await call('GET', '/api/files/$id', status: 403);
      expect(await host.fileFor(id).readAsBytes(), data);
      expect(host.files.single['isOwn'], isFalse);
      final stats = await host.stats(id);
      expect(host.incoming, isEmpty);
      expect(await finalReading, stats);
      expect(stats, await call('GET', '/api/files/$id/stats'));
      expect(stats!['mode'], 'adaptive');
      expect(stats['chunks'], 2);
      expect(stats['lastChunkBytes'], rest.length);
      expect(stats['resumes'], 1);
      expect(stats['samples'], hasLength(2));
    },
  );

  test(
    'failed whole-file verification and cancellation never publish a file',
    () async {
      await pair(host.pin);
      await call('PUT', path, body: {...manifest, 'sha256': '0' * 64});
      await call(
        'PUT',
        '$path/chunk?offset=0',
        body: data,
        checksum: sha256.convert(data).toString(),
      );
      await call('POST', '$path/complete', status: 422);
      expect(host.incoming.single['failed'], true);
      expect((await host.watchUpload(id).first)['failed'], true);
      final sender = cookie;
      cookie = '';
      host.renewPin();
      await pair(host.pin);
      await call('DELETE', path, status: 404);
      cookie = sender;
      await call('DELETE', path);
      expect(host.files, isEmpty);
      expect(host.incoming, isEmpty);
      expect((await host.watchUpload(id).first)['cancelled'], true);
    },
  );

  test(
    'second phone can pair using guest /api/invite QR URL over self-signed TLS',
    () async {
      await pair(host.pin);
      final invitation = await call('POST', '/api/invite');
      final inviteUrl = invitation['url'] as String;
      final peer = await PeerClient.pairWithQr(
        inviteUrl,
        deviceName: 'Second phone',
      );
      addTearDown(peer.close);
      expect(host.devices, contains('Second phone'));
    },
  );
}
