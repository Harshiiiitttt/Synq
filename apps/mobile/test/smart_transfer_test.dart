import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:synq_mobile/smart_transfer.dart';

const _stats = <String, dynamic>{
  'mode': 'adaptive',
  'chunks': 3,
  'lastChunkBytes': 512 * 1024,
  'activeMs': 1000,
  'samples': [1048576, 2097152, 1572864],
  'resumes': 1,
};

Future<void> _open(
  WidgetTester tester, {
  Size screen = const Size(390, 844),
  double scale = 1,
  bool own = false,
  String name = 'notes.pdf',
  int bytes = 2 * 1024 * 1024,
  Map<String, dynamic>? stats = _stats,
  Future<void> Function()? save,
  Stream<Map<String, dynamic>>? updates,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = screen;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSmartTransfer(
              context,
              file: {
                'id': 'file1',
                'name': name,
                'size': bytes,
                'isOwn': own,
                'sha256': 'a' * 64,
                'sender': 'PC',
              },
              stats: Future.value(stats),
              save: save,
              updates: updates,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'an open sheet uses received bytes and waits for full verification',
    (tester) async {
      final changes = StreamController<Map<String, dynamic>>();
      addTearDown(changes.close);
      changes.add({..._stats, 'verifiedBytes': 1048576});
      await _open(tester, updates: changes.stream, save: () async {});
      expect(find.text('1.0 MiB of 2.0 MiB received'), findsOneWidget);
      expect(find.text('1.0 MiB/s'), findsOneWidget);
      expect(find.text('About 1.0 s left at this speed'), findsOneWidget);
      expect(find.text('Save file'), findsNothing);
      expect(find.text('SHA-256 checksum'), findsNothing);
      changes.add({..._stats, 'verifiedBytes': 1048576, 'waiting': true});
      await tester.pumpAndSettle();
      expect(find.textContaining('left at this speed'), findsNothing);
      expect(find.textContaining('Waiting for the next chunk'), findsOneWidget);
      changes.add({..._stats, 'verifiedBytes': 2097152});
      await tester.pumpAndSettle();
      expect(find.text('Verifying file…'), findsOneWidget);
      expect(find.text('Save file'), findsNothing);
      changes.add(_stats);
      await tester.pumpAndSettle();
      expect(find.text('2.0 MiB/s'), findsOneWidget);
      expect(find.text('Save file'), findsOneWidget);
      expect(find.text('SHA-256 checksum'), findsOneWidget);
    },
  );

  testWidgets('cancelled uploads cannot be saved', (tester) async {
    await _open(
      tester,
      updates: Stream.value({'cancelled': true}),
      save: () async {},
    );
    expect(find.text('The upload was cancelled.'), findsOneWidget);
    expect(find.text('Save file'), findsNothing);
  });

  testWidgets('shows measured upload speed and saves received files', (
    tester,
  ) async {
    var calls = 0;
    await _open(
      tester,
      save: () async {
        calls++;
      },
    );
    expect(find.text('Smart Transfer'), findsOneWidget);
    expect(find.text('Adaptive'), findsOneWidget);
    expect(find.text('2.0 MiB/s'), findsOneWidget);
    expect(find.text('512.0 KiB'), findsOneWidget);
    expect(find.text('Speed over the last 3 chunks'), findsOneWidget);
    await tester.tap(find.text('Save file'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Smart Transfer'), findsNothing);
  });

  testWidgets('phone shares omit upload readings and sender save', (
    tester,
  ) async {
    await _open(tester, stats: null, own: true, save: () async {});
    expect(find.textContaining('Shared directly'), findsOneWidget);
    expect(find.text('Save file'), findsNothing);
    expect(find.text('Average upload speed'), findsNothing);
    await tester.tap(find.text('SHA-256 checksum'));
    await tester.pumpAndSettle();
    expect(find.text('a' * 64), findsOneWidget);
  });

  testWidgets('empty file does not invent a rate or a chunk size', (
    tester,
  ) async {
    await _open(
      tester,
      bytes: 0,
      stats: {
        ..._stats,
        'mode': 'fixed',
        'activeMs': 0,
        'chunks': 0,
        'samples': [],
      },
    );
    expect(find.text('Fixed'), findsOneWidget);
    expect(find.text('Average upload speed'), findsNothing);
    expect(find.text('Last chunk'), findsNothing);
  });

  for (final screen in [
    const Size(320, 568),
    const Size(667, 320),
    const Size(768, 1024),
  ]) {
    testWidgets('scrolls at $screen with large text and long filenames', (
      tester,
    ) async {
      await _open(
        tester,
        screen: screen,
        scale: 2,
        name: '${"x" * 160}.jpg',
        save: () async {},
      );
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('SHA-256 checksum'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SHA-256 checksum'));
      await tester.pumpAndSettle();
      expect(find.text('a' * 64), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
