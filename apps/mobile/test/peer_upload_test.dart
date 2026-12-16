import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:synq_mobile/peer_client.dart';
import 'package:synq_mobile/phone_host.dart';

void main() {
  const mib = 1024 * 1024;

  test('native uploads follow the web chunk thresholds and size limits', () {
    int next(int size, int ms) =>
        nextUploadChunkBytes(size, Duration(milliseconds: ms));

    expect(next(mib, 124), 2 * mib);
    expect(next(4 * mib, 5), 4 * mib);
    expect(next(mib, 125), mib);
    expect(next(mib, 500), mib);
    expect(next(mib, 501), mib ~/ 2);
    expect(next(mib ~/ 4, 900), mib ~/ 4);
  });

  test('peer reports verified offsets and cancels before publishing', () async {
    final directory = await Directory.systemTemp.createTemp('synq-upload-');
    addTearDown(() => directory.delete(recursive: true));
    final host = await PhoneHost.start(
      address: InternetAddress.loopbackIPv4,
      loadAsset: (_) async => [],
    );
    addTearDown(host.close);
    final peer = await PeerClient.pairWithQr(host.qrUrl);
    addTearDown(peer.close);

    final source = File('${directory.path}/sample.bin');
    final bytes = Uint8List(mib + 23)..last = 42;
    await source.writeAsBytes(bytes);
    final progress = <int>[];
    final preparing = <int>[];
    await peer.upload(
      source,
      'sample.bin',
      progress.add,
      onPreparing: preparing.add,
    );

    expect(preparing.last, bytes.length);
    expect(progress, [mib, bytes.length]);
    final file = host.files.single;
    expect(file['sha256'], sha256.convert(bytes).toString());
    final stats = await host.stats(file['id'] as String);
    expect(stats?['mode'], 'adaptive');
    expect(stats?['chunks'], 2);
    expect(stats?['lastChunkBytes'], 23);

    var cancel = false;
    await expectLater(
      peer.upload(
        source,
        'cancelled.bin',
        (offset) => cancel = offset == bytes.length,
        cancelled: () => cancel,
      ),
      throwsA(isA<PeerClientException>()),
    );
    expect(host.incoming, isEmpty);
    expect(host.fileCount, 1);
  });
}
