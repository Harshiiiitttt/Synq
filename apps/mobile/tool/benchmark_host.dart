import 'dart:convert';
import 'dart:io';

import 'package:synq_mobile/phone_host.dart';

Future<void> main() async {
  final host = await PhoneHost.start(
    address: InternetAddress.loopbackIPv4,
    loadAsset: (_) async => [],
  );
  try {
    stdout.writeln(host.origin);
    await for (final _
        in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
      host.renewQr();
      stdout.writeln(host.qrToken);
    }
  } finally {
    await host.close();
  }
}
