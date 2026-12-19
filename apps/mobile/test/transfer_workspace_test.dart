import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:synq_mobile/dashboard.dart';
import 'package:synq_mobile/smart_transfer.dart';
import 'package:synq_mobile/synq_theme.dart';

void main() {
  for (final width in [360.0, 393.0, 412.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('Android $width $brightness selection, dock and layout', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        Set<String>? saved;
        var openedHistory = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: SynqColors(brightness).theme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: const EdgeInsets.only(top: 34, bottom: 24),
                disableAnimations: width == 393,
              ),
              child: child!,
            ),
            home: Dashboard(
              address: 'https://localhost',
              pin: '123456',
              devices: const ['Phone', 'Laptop'],
              connectedDevices: const {'a': 'Phone', 'b': 'Laptop'},
              files: [
                for (int i = 0; i < 8; i++)
                  {
                    'name': 'image-$i.jpg',
                    'id': '$i',
                    'size': 4096,
                    'senderId': i < 4 ? 'a' : 'b',
                  },
              ],
              busy: false,
              history: () => openedHistory++,
              preferences: () {},
              changeTheme: (_) {},
              openTrusted: () {},
              fingerprint: 'ab' * 32,
              start: () {},
              stop: () {},
              renew: () {},
              send: () {},
              open: (_) {},
              saveFile: (_) {},
              saveSelection: (ids) => saved = ids,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Verify connection'), findsOneWidget);
        await tester.tap(find.text('Transfer history'));
        await tester.pumpAndSettle();
        expect(openedHistory, 1);
        expect(find.text('Settings'), findsNothing);
        final dock = find.byType(BackdropFilter);
        expect(tester.getBottomLeft(dock).dy, 772);
        expect(tester.getSize(dock).height, 62);
        expect(
          tester.getBottomLeft(find.text('Send')).dy,
          lessThan(tester.getTopLeft(dock).dy),
        );
        await tester.tap(find.text('Save all').first);
        expect(saved, {'0', '1', '2', '3'});
        for (int i = 0; i < 2; i++) {
          await tester.longPress(find.text('image-$i.jpg'));
          await tester.pumpAndSettle();
        }
        final batch = find.text('2 selected · Save');
        expect(
          tester.getTopRight(batch).dx,
          lessThan(tester.getTopLeft(find.text('Send')).dx),
        );
        await tester.tap(find.byTooltip('List view'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Save image-0.jpg'), findsOneWidget);
        await tester.tap(batch);
        expect(saved, {'0', '1'});
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Grid view'));
        await tester.pumpAndSettle();
        await tester.fling(
          find.byType(CustomScrollView),
          const Offset(0, -620),
          1800,
        );
        await tester.pumpAndSettle();
        expect(
          tester.getBottomLeft(find.text('image-7.jpg')).dy,
          lessThan(tester.getTopLeft(find.text('Send')).dy - 12),
        );
        await tester.tap(find.text('Devices (2)'));
        await tester.pumpAndSettle();
        expect(find.text('Connected devices'), findsOneWidget);
        await tester.tap(find.text('More'));
        await tester.pumpAndSettle();
        expect(find.text('End session'), findsOneWidget);
        final start = tester.getCenter(find.text('More').last);
        final middle = tester.getCenter(find.text('Devices (2)'));
        final drag = await tester.startGesture(start);
        await drag.moveTo(Offset.lerp(start, middle, .7)!);
        await tester.pump();
        await drag.moveTo(middle);
        await tester.pump();
        expect(find.text('End session'), findsOneWidget);
        await drag.up();
        await tester.pumpAndSettle();
        expect(find.text('Connected devices'), findsOneWidget);
        await tester.dragFrom(middle, Offset(-width / 3, 0));
        await tester.pumpAndSettle();
        expect(find.text('Send'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Copy uses the full digest and clears feedback', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final digest = '12345678' * 8;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSmartTransfer(
              context,
              file: {'name': 'document', 'size': 42, 'sha256': digest},
              stats: Future.value(null),
              save: null,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Copy SHA-256'));
    await tester.pumpAndSettle();
    expect(copied, digest);
    expect(find.byTooltip('Copied'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Copy SHA-256'), findsOneWidget);
  });
}
