import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  testWidgets(
    'invite sheet keeps the countdown live and closes when another peer arrives',
    (tester) async {
      Future<void> render(int seconds, {bool joined = false}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Dashboard(
              address: 'https://192.168.1.3:5678',
              qrUrl: 'https://192.168.1.3:5678/?pair=abc',
              pin: '012345',
              pinRemainingSeconds: seconds,
              devices: ['Fuzzy Owl', if (joined) 'Sleepy Fox'],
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
      }

      String? clipboard;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await render(130);
      await tester.tap(find.byTooltip('Pair another device'));
      await tester.pumpAndSettle();
      expect(find.text('2:10'), findsOneWidget);
      await tester.ensureVisible(find.text('Copy invite link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy invite link'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(clipboard, 'https://192.168.1.3:5678/?pair=abc');
      expect(find.text('Copied'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Copy invite link'), findsOneWidget);
      await render(129);
      expect(find.text('2:09'), findsOneWidget);
      await render(128, joined: true);
      expect(find.text('Copy invite link'), findsNothing);
      expect(find.text('2 devices'), findsOneWidget);
    },
  );

  testWidgets('pull to refresh and QR remain usable without any nearby hosts', (
    tester,
  ) async {
    var refreshed = false;
    var scanned = false;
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
          refresh: () async {
            refreshed = true;
            await Future<void>.delayed(const Duration(milliseconds: 300));
          },
          scanQr: () {
            scanned = true;
          },
          manualConnect: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 350));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));
    expect(refreshed, isTrue);
    await tester.tap(find.text('Scan QR'));
    expect(scanned, isTrue);
  });

  testWidgets('selection keeps native order, supports reordering and removal', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final longName = '${'long' * 42}.mp4';
    final selected = [_Picked('z.pdf'), _Picked(longName), _Picked('c.zip')];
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
    final label = find.text('2. $longName');
    expect(tester.getSize(label).width, greaterThan(140));
    expect(tester.getSize(label).height, lessThan(32));
    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorder(2, 0);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove z.pdf'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send 2 files'));
    await tester.pumpAndSettle();
    expect(result!.map((f) => f.name), ['c.zip', longName]);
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
                scanQr: () {},
                manualConnect: () {},
                send: () {},
                stop: () {},
                renew: () {},
                open: (_) => opened = true,
              ),
            ),
          );
          if (origin == null) {
            await tester.pump(const Duration(milliseconds: 400));
          } else {
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
        }

        await render(null, false);
        expect(find.text('Start sharing'), findsOneWidget);
        await tester.ensureVisible(find.text('Enter code'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Enter code').hitTestable(), findsOneWidget);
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
    'swipe, sender filter, direct saves and sending stay independent',
    (tester) async {
      var saves = 0;
      var sends = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Dashboard(
            address: 'https://192.168.1.2:5555',
            pin: '',
            devices: const ['Happy Fox', 'Tiny Duck'],
            connectedDevices: const {'a': 'Happy Fox', 'b': 'Tiny Duck'},
            files: const [
              {'name': 'mine.jpg', 'isOwn': true, 'id': '1'},
              {'name': 'fox.pdf', 'senderId': 'a', 'id': '2'},
              {'name': 'duck.jpg', 'senderId': 'b', 'id': '3'},
            ],
            busy: false,
            start: () {},
            stop: () {},
            send: () {
              sends++;
            },
            renew: () {},
            open: (_) {},
            saveFile: (_) {
              saves++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Save mine.jpg'), findsNothing);
      await tester.fling(find.text('All'), const Offset(-200, 0), 650);
      await tester.pumpAndSettle();
      expect(find.text('mine.jpg'), findsOneWidget);
      expect(find.text('fox.pdf'), findsNothing);
      await tester.tap(find.text('2 devices'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Happy Fox'));
      await tester.pumpAndSettle();
      expect(find.text('duck.jpg'), findsNothing);
      expect(find.text('mine.jpg'), findsNothing);
      await tester.tap(find.byTooltip('Save fox.pdf'));
      await tester.tap(find.text('Send files'));
      expect((saves, sends), (1, 1));
    },
  );

  testWidgets('progress resets per file with reduced motion and can cancel', (
    tester,
  ) async {
    var cancelled = false;
    for (final index in [0, 1]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: SendProgress(
                names: const ['a.jpg', 'b.zip'],
                index: index,
                fraction: index == 0 ? 1 : .25,
                cancel: () => cancelled = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        index == 0 ? 1 : .25,
      );
    }
    await tester.tap(find.byTooltip('Cancel remaining files'));
    expect(cancelled, isTrue);
  });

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
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('1 nearby on Wi-Fi · Tap to connect'), findsOneWidget);
      expect(find.text('Office Laptop'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Trusted · Tap to reconnect')),
        findsOneWidget,
      );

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
      expect(find.byTooltip('Pair another device'), findsOneWidget);
      expect(find.text('Before you open the link'), findsNothing);
      await tester.tap(find.byTooltip('Pair another device'));
      await tester.pumpAndSettle();
      expect(find.text('Before you open the link'), findsOneWidget);
      expect(find.text('Verify fingerprint'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Before you open the link')).dy,
        lessThan(tester.getTopLeft(find.text('New QR code')).dy),
      );
    },
  );

  testWidgets(
    'Dashboard shows waiting status, connected device, speed/ETA, and Save all',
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
      expect(find.text('Harsh MacBook'), findsOneWidget);
      expect(find.text('1.0 MiB/s · 3s left'), findsOneWidget);
      expect(find.text('Save all'), findsOneWidget);
      await tester.tap(find.text('Save all'));
      expect(savedAll, isTrue);
    },
  );
}
