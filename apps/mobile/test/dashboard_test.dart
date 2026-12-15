import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:synq_mobile/dashboard.dart';
import 'package:synq_mobile/lan_discovery.dart';
import 'package:synq_mobile/send_queue.dart';
import 'package:file_picker/file_picker.dart';

final class _Picked extends PlatformFile {
  _Picked(this.name);
  @override
  final String name;
  @override
  int lengthSync() => 2048;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('selection keeps native order, supports reordering and removal', (
    tester,
  ) async {
    final selected = [_Picked('z.pdf'), _Picked('a.mp4'), _Picked('c.zip')];
    List<PlatformFile>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await reviewQueue(context, selected);
              },
              child: const Text('Pick'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pick'));
    await tester.pumpAndSettle();
    expect(find.text('1. z.pdf'), findsOneWidget);
    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorder(2, 0);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove z.pdf'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send 2 files'));
    await tester.pumpAndSettle();
    expect(result!.map((f) => f.name), ['c.zip', 'a.mp4']);
  });
  for (final size in [
    const Size(320, 568),
    const Size(393, 852),
    const Size(852, 393),
    const Size(1024, 768),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('welcome, pairing and file access at $size and ${scale}x', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var opened = false;
        const address = 'http://192.168.123.234:65535';
        Future<void> render(String? origin, bool connected) async {
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  padding: const EdgeInsets.only(top: 38, bottom: 22),
                ),
                child: child!,
              ),
              home: Dashboard(
                address: origin,
                pin: connected ? '' : '048239',
                devices: connected
                    ? ['A very long device name on this network']
                    : [],
                files: connected
                    ? [
                        {
                          'name': 'Incoming-archive.zip',
                          'isOwn': false,
                          'sender': 'Desktop',
                          'verifiedBytes': 1024,
                          'size': 4096,
                        },
                        {
                          'name': 'Archive-${'Z' * 160}.zip',
                          'isOwn': false,
                          'sender': 'Desktop',
                        },
                      ]
                    : [],
                busy: false,
                start: () {},
                send: () {},
                stop: () {},
                renew: () {},
                open: (_) => opened = true,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await render(null, false);
        expect(find.text('Start sharing'), findsOneWidget);
        await render(address, false);
        expect(find.text('048 239'), findsOneWidget);
        await render(address, true);
        expect(find.text('25% received'), findsOneWidget);
        final name = find.textContaining('Archive-');
        await tester.ensureVisible(name);
        await tester.pumpAndSettle();
        await tester.tap(name);
        expect(opened, isTrue);
      });
    }
  }

  testWidgets(
    'Dashboard renders QR code, 5-minute countdown next to PIN, and nearby Wi-Fi peers',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Dashboard(
            address: null,
            pin: '',
            devices: const [],
            files: const [],
            busy: false,
            start: () {},
            stop: () {},
            send: () {},
            renew: () {},
            open: (_) {},
            scanQr: () {},
            manualConnect: () {},
            discoveredPeers: const [
              DiscoveredPeer(
                id: 'pc-1',
                name: 'Office Laptop',
                platform: 'windows',
                origin: 'http://192.168.1.20:51234',
                hasPin: true,
              ),
            ],
            trustedHostIds: const {'pc-1'},
            onConnectPeer: (_) {},
          ),
        ),
      );
      expect(find.text('Scan QR'), findsOneWidget);
      expect(find.text('Nearby on Wi-Fi'), findsOneWidget);
      expect(find.text('Office Laptop'), findsOneWidget);
      expect(find.text('Trusted · Tap to reconnect'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Dashboard(
            address: 'https://192.168.1.50:54321',
            pin: '123456',
            pinRemainingSeconds: 299,
            qrUrl: 'https://192.168.1.50:54321/?pair=token123',
            renewQr: () {},
            devices: const [],
            files: const [],
            busy: false,
            start: () {},
            stop: () {},
            send: () {},
            renew: () {},
            open: (_) {},
          ),
        ),
      );
      expect(find.text('123 456'), findsOneWidget);
      expect(find.text('4:59'), findsOneWidget);
      expect(find.text('New QR code'), findsOneWidget);

      // Once a device connects, the QR & pairing card collapses until tapped.
      await tester.pumpWidget(
        MaterialApp(
          home: Dashboard(
            address: 'https://192.168.1.50:54321',
            pin: '',
            fingerprint: 'ab' * 32,
            pinRemainingSeconds: 0,
            qrUrl: 'https://192.168.1.50:54321/?pair=token123',
            renewQr: () {},
            devices: const ['Windows computer'],
            files: const [],
            busy: false,
            start: () {},
            stop: () {},
            send: () {},
            renew: () {},
            open: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pair another device'), findsOneWidget);
      expect(find.text('Hide QR & code'), findsNothing);
      await tester.tap(find.text('Pair another device'));
      await tester.pumpAndSettle();
      expect(find.text('Hide QR & code'), findsOneWidget);
      expect(find.text('Verify fingerprint'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Before you open the link')).dy,
        lessThan(tester.getTopLeft(find.text('New QR code')).dy),
      );
    },
  );

  testWidgets(
    'Dashboard shows waiting radar, connected pill, speed/ETA, and Save all',
    (tester) async {
      var savedAll = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Dashboard(
            address: 'https://192.168.1.50:54321',
            pin: '654321',
            devices: const [],
            files: const [],
            busy: false,
            start: () {},
            stop: () {},
            send: () {},
            renew: () {},
            open: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Waiting for a device…'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Dashboard(
            address: 'https://192.168.1.50:54321',
            pin: '',
            devices: const ['Harsh MacBook'],
            files: const [
              {
                'id': '1',
                'name': 'photo-1.jpg',
                'isOwn': false,
                'sender': 'Harsh MacBook',
                'size': 2048,
              },
              {
                'id': '2',
                'name': 'photo-2.jpg',
                'isOwn': false,
                'sender': 'Harsh MacBook',
                'size': 4096,
              },
              {
                'id': '3',
                'name': 'video.mov',
                'isOwn': false,
                'sender': 'Harsh MacBook',
                'verifiedBytes': 1024 * 1024,
                'size': 4 * 1024 * 1024,
                'bytesPerSec': 1024 * 1024.0,
              },
            ],
            busy: false,
            saveAll: () => savedAll = true,
            start: () {},
            stop: () {},
            send: () {},
            renew: () {},
            open: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Connected to Harsh MacBook · Local Wi-Fi'), findsOneWidget);
      expect(find.text('1.0 MiB/s · 3s left'), findsOneWidget);
      expect(find.text('Save all'), findsOneWidget);
      await tester.tap(find.text('Save all'));
      expect(savedAll, isTrue);
    },
  );
}
