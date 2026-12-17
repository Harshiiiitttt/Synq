import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:synq_mobile/file_preview.dart';

void main() {
  testWidgets(
    'image thumbnails appear automatically during send and after receipt',
    (tester) async {
      const channel = MethodChannel('synq/sharing');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final previews = FilePreviews();
      final file = File('picker/photo.PNG');
      final reads = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        reads.add(call.arguments['type'] as String);
        return base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        );
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final prepared = previews.prepareImage(file, 'photo.PNG');
      Future<void> check(Widget? child) async {
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
        await tester.pumpAndSettle();
        expect(find.byType(Image), findsOneWidget);
      }

      await check(previews.sendingThumbnail(prepared));
      await previews.remember(file, 'photo.PNG', 'abc', prepared: prepared);
      await check(
        previews.thumbnail(
          {'id': '1', 'name': 'photo.PNG', 'isOwn': true, 'sha256': 'abc'},
          null,
          null,
        ),
      );
      expect(reads, ['image']);
      await check(
        previews.thumbnail(
          {'id': '2', 'name': 'photo.PNG', 'isOwn': false},
          (_) => file,
          null,
        ),
      );
      expect(reads, ['image', 'image']);
    },
  );
  testWidgets(
    'sender can preview a cached excerpt without fetching their own file',
    (tester) async {
      final previews = FilePreviews();
      const metadata = {
        'id': '1',
        'name': 'report.docx',
        'sha256': 'abc',
        'isOwn': true,
      };
      const channel = MethodChannel('synq/sharing');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'fileThumbnail');
        expect(call.arguments['type'], 'docx');
        return 'December report';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await previews.remember(File('picker/report.docx'), 'report.docx', 'abc');
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: previews.build(metadata, null, null))),
      );
      await tester.pumpAndSettle();
      expect(find.text('December report'), findsOneWidget);
    },
  );

  test('partial, failed and unsupported files are never read', () {
    final previews = FilePreviews();
    for (final file in [
      {'name': 'sample.pdf', 'verifiedBytes': 25},
      {'name': 'sample.mp4', 'failed': true},
      {'name': 'sample.bin'},
    ]) {
      expect(
        previews.build(file, (_) => fail('unexpected local read'), null),
        isNull,
      );
    }
  });
}
