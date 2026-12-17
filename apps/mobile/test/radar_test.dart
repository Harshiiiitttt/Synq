import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:synq_mobile/dashboard.dart';
import 'package:synq_mobile/lan_discovery.dart';
import 'package:synq_mobile/synq_theme.dart';

void main() {
  for (final width in [360.0, 393.0, 412.0]) {
    for (final brightness in Brightness.values) {
      for (final reduced in [true, false]) {
        testWidgets('Radar $width $brightness reduced=$reduced', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          String? connected;
          ThemeMode? requested;
          int starts = 0;
          Future<void> render(int count) async {
            await tester.pumpWidget(
              MaterialApp(
                theme: SynqColors(brightness).theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    disableAnimations: reduced,
                    padding: const EdgeInsets.only(top: 32, bottom: 24),
                  ),
                  child: child!,
                ),
                home: Dashboard(
                  address: null,
                  pin: '',
                  devices: const [],
                  files: const [],
                  busy: false,
                  start: () => starts++,
                  stop: () {},
                  send: () {},
                  renew: () {},
                  open: (_) {},
                  scanQr: () {},
                  manualConnect: () {},
                  changeTheme: (value) => requested = value,
                  onConnectPeer: (p) => connected = p.id,
                  discoveredPeers: [
                    for (int i = 0; i < count; i++)
                      DiscoveredPeer(
                        id: '$i',
                        name: 'Work PC $i',
                        platform: 'windows',
                        origin: 'https://192.168.1.$i:34124',
                        hasPin: true,
                      ),
                  ],
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 350));
            expect(tester.takeException(), isNull);
            expect(find.text('Enter code').hitTestable(), findsOneWidget);
            expect(find.text('Scan QR').hitTestable(), findsOneWidget);
          }

          await render(0);
          expect(find.textContaining('Listening on Wi-Fi'), findsOneWidget);
          await tester.tap(find.byTooltip('Start a session'));
          await tester.tap(find.text('Start sharing'));
          expect(starts, 2);
          final dark = brightness == Brightness.dark;
          await tester.tap(find.byTooltip(dark ? 'Light mode' : 'Dark mode'));
          expect(requested, dark ? ThemeMode.light : ThemeMode.dark);
          await render(2);
          final chip = find.text('Work PC 1');
          final y = tester.getCenter(chip).dy;
          await tester.pump(const Duration(milliseconds: 700));
          expect(tester.getCenter(chip).dy == y, reduced);
          await tester.tap(chip);
          expect(connected, '1');
          await render(5);
          await tester.tap(find.textContaining('5 nearby'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.tap(find.text('Work PC 4'));
          expect(connected, '4');
        });
      }
    }
  }
  testWidgets('received groups precede my sent files', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Dashboard(
          address: 'https://localhost',
          pin: '',
          devices: const ['PC'],
          files: const [
            {'name': 'mine', 'id': 'a', 'isOwn': true},
            {'name': 'new', 'id': 'b', 'sender': 'PC'},
          ],
          busy: false,
          start: () {},
          stop: () {},
          send: () {},
          renew: () {},
          open: (_) {},
        ),
      ),
    );
    expect(
      tester.getTopLeft(find.text('PC')).dy,
      lessThan(tester.getTopLeft(find.text('Sent by you')).dy),
    );
  });
}
