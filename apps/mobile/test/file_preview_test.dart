import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:synq_mobile/file_preview.dart';

void main() {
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
