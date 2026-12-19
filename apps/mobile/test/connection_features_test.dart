import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:synq_mobile/lan_discovery.dart';
import 'package:synq_mobile/peer_client.dart';
import 'package:synq_mobile/phone_host.dart';
import 'package:synq_mobile/trust_store.dart';

void main() {
  test(
    'a phone room assigns distinct names and consistent sender IDs',
    () async {
      final host = await PhoneHost.start(
        address: InternetAddress.loopbackIPv4,
        loadAsset: (_) async => [],
      );
      addTearDown(host.close);
      final one = await PeerClient.pairWithQr(host.qrUrl, deviceName: 'iPad');
      addTearDown(one.close);
      host.renewQr();
      final two = await PeerClient.pairWithQr(host.qrUrl, deviceName: 'iPad');
      addTearDown(two.close);
      expect(one.localName, 'iPad');
      expect(two.localName, 'iPad 2');
      expect({host.hostName, one.localName, two.localName}, hasLength(3));
      expect(two.devices, containsAll([host.hostName, one.localName]));
      final temp = await Directory.systemTemp.createTemp('synq-room-');
      addTearDown(() => temp.delete(recursive: true));
      final source = await File('${temp.path}/test.txt').writeAsString('hello');
      final digest = await one.upload(source, 'test.txt', (_) {});
      await two.refresh();
      expect(two.files.single['sender'], one.localName);
      expect(two.connectedDevices[two.files.single['senderId']], one.localName);
      expect(two.files.single['senderId'], host.files.single['senderId']);
      expect(two.files.single['sha256'], digest);
      final fileId = two.files.single['id'] as String;
      await expectLater(
        two.downloadToTemp(fileId, 'test.txt', maxBytes: 4),
        throwsA(isA<PeerClientException>()),
      );
      final fetched = await two.downloadToTemp(fileId, 'test.txt', maxBytes: 5);
      addTearDown(() => fetched.parent.delete(recursive: true));
      expect(await fetched.readAsString(), 'hello');
    },
  );

  test(
    'phone-to-phone QR pairing without verification code, file transfer, and trusted reconnect',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('synq-p2p-test-');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final hostTrust = await TrustStore.open(
        file: File('${tempDir.path}${Platform.pathSeparator}host_trust.json'),
      );
      final clientTrust = await TrustStore.open(
        file: File('${tempDir.path}${Platform.pathSeparator}client_trust.json'),
      );

      final host = await PhoneHost.start(
        address: InternetAddress.loopbackIPv4,
        loadAsset: (path) async => utf8.encode('asset:$path'),
        trustStore: hostTrust,
      );
      addTearDown(host.close);

      // Host exposes both a 5-minute PIN countdown and a single-use QR URL.
      expect(host.pin, matches(RegExp(r'^\d{6}$')));
      expect(host.pinRemainingSeconds, inInclusiveRange(290, 300));
      expect(host.qrUrl, startsWith('${host.origin}/?pair='));
      expect(host.qrUrl, contains('&fp=${host.fingerprint}'));

      // Second phone scans QR -> connects directly without entering any 6-digit code.
      final peer = await PeerClient.pairWithQr(
        host.qrUrl,
        trustStore: clientTrust,
        deviceName: 'Second Phone',
      );
      addTearDown(peer.close);

      // QR token is single-use.
      expect(host.qrToken, isEmpty);
      expect(host.devices, ['Second Phone']);

      // Upload a file from second phone -> host phone.
      final sampleFile = File(
        '${tempDir.path}${Platform.pathSeparator}hello.txt',
      );
      await sampleFile.writeAsString('phone to phone transfer works!');
      await peer.upload(sampleFile, 'hello.txt', (_) {});
      expect(host.files.length, 1);
      expect(host.files.first['name'], 'hello.txt');

      // Share a file from host phone -> second phone and download + verify SHA-256.
      final replyFile = File(
        '${tempDir.path}${Platform.pathSeparator}reply.txt',
      );
      await replyFile.writeAsString('reply from host phone');
      await host.share(replyFile, 'reply.txt', (_) {});
      await peer.refresh();
      final incoming = peer.files.firstWhere((f) => f['name'] == 'reply.txt');
      final downloaded = await peer.downloadToTemp(
        incoming['id'] as String,
        'reply.txt',
      );
      expect(await downloaded.readAsString(), 'reply from host phone');
      await downloaded.parent.delete(recursive: true);

      // Close first connection and reconnect seamlessly via Trusted Devices (no PIN or QR!).
      await peer.close();
      final savedHost = clientTrust.trustedHostFor(host.hostId);
      expect(savedHost, isNotNull);

      hostTrust.labelClient(savedHost!.deviceId, 'My tablet');
      final reconnected = await PeerClient.pairTrusted(
        savedHost,
        trustStore: clientTrust,
        deviceName: 'Second Phone',
      );
      addTearDown(reconnected.close);
      expect(host.devices, ['Second Phone']);

      expect(hostTrust.listClients().single['label'], 'My tablet');
      // Revoking trust on host blocks future trusted reconnections.
      expect(hostTrust.revokeClient(savedHost.deviceId), isTrue);
      await expectLater(
        () => PeerClient.pairTrusted(savedHost, trustStore: clientTrust),
        throwsA(isA<PeerClientException>()),
      );
    },
  );

  test('LanDiscovery builds and ingests peer beacons while ignoring self', () {
    final received = <List<DiscoveredPeer>>[];
    final discovery = LanDiscovery(
      selfId: 'self-id-1234',
      onChanged: received.add,
    );
    discovery.setAdvertising(
      origin: 'https://192.168.1.5:40000',
      name: 'My Phone',
    );
    // Self packet should be ignored.
    discovery.ingest(discovery.buildPayload());
    expect(discovery.peers, isEmpty);

    // Another peer's packet should be discovered.
    discovery.ingest(
      utf8.encode(
        jsonEncode({
          'service': 'synq',
          'version': 1,
          'id': 'pc-host-9999',
          'name': 'Desktop PC',
          'platform': 'windows',
          'origin': 'http://192.168.1.10:54321',
          'hasPin': true,
        }),
      ),
    );
    expect(discovery.peers.length, 1);
    expect(discovery.peers.first.name, 'Desktop PC');
    expect(discovery.peers.first.origin, 'http://192.168.1.10:54321');
    expect(received.length, 1);
  });

  test('idle phones discover each other and invitations target one peer', () {
    final invited = <DiscoveredPeer>[];
    final first = LanDiscovery(selfId: 'phone-one', onInvitation: invited.add);
    final second = LanDiscovery(selfId: 'phone-two');
    final third = LanDiscovery(selfId: 'phone-three');
    addTearDown(first.stop);
    addTearDown(second.stop);
    addTearDown(third.stop);
    first.setAdvertising(origin: null, name: 'Phone One');
    second.setAdvertising(origin: null, name: 'Phone Two');
    first.ingest(
      second.buildPayload(),
      address: InternetAddress('192.168.1.2'),
    );
    second.ingest(first.buildPayload());
    expect(first.peers.single.name, 'Phone Two');
    expect(first.peers.single.address?.address, '192.168.1.2');
    expect(second.peers.single.name, 'Phone One');
    expect(first.peers.single.isHosting, isFalse);
    expect(first.peersJson, isEmpty);

    second.setAdvertising(
      origin: 'https://192.168.1.2:40000',
      name: 'Phone Two',
    );
    final invitation =
        jsonDecode(utf8.decode(second.buildPayload())) as Map<String, dynamic>;
    invitation['kind'] = 'invite';
    invitation['target'] = first.selfId;
    final packet = utf8.encode(jsonEncode(invitation));
    first.ingest(packet);
    first.ingest(packet);
    third.ingest(packet);
    expect(invited, hasLength(1));
    expect(invited.single.isHosting, isTrue);
    expect(first.peersJson.single['origin'], 'https://192.168.1.2:40000');
    expect(third.peers, isEmpty);

    second.setAdvertising(origin: null, name: 'Phone Two');
    first.ingest(second.buildPayload());
    expect(first.peers.single.isHosting, isFalse);
    expect(first.peersJson, isEmpty);
  });
}
