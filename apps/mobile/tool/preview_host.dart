// Check the mobile-hosted desktop site without a phone. Only binds loopback.
import 'dart:io';
import 'package:synq_mobile/phone_host.dart';

Future<void> main() async {
  final root = File.fromUri(
    Platform.script,
  ).parent.parent.uri.resolve('web_client/');
  final host = await PhoneHost.start(
    address: InternetAddress.loopbackIPv4,
    loadAsset: (name) => File.fromUri(root.resolve(name)).readAsBytes(),
  );
  try {
    stdout.writeln('Check certificate SHA-256: ${host.fingerprint}');
    stdout.writeln('Open ${host.origin} and enter ${host.pin}.');
    stdout.writeln('Press Enter to end this test session.');
    await stdin.first;
  } finally {
    await host.close();
  }
}
