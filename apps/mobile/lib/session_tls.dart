import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart'
    show CryptoUtils, X509Utils, Pkcs12Utils;
import 'package:crypto/crypto.dart';
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart' show ECPrivateKey, ECPublicKey;

/// Issue a short-lived leaf for the selected interface. The phone displays
/// the DER fingerprint so the PC can verify the self-signed identity offline.
Future<({SecurityContext context, String fingerprint})> sessionTls(
  InternetAddress address,
) async {
  final ip = address.rawAddress;
  final identity = await Isolate.run(() => _issue(ip));
  final context = SecurityContext(withTrustedRoots: false)
    ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2;
  if (Platform.isIOS) {
    final password = base64Url.encode(
      List.generate(24, (_) => Random.secure().nextInt(256)),
    );
    final bundle = Pkcs12Utils.generatePkcs12(
      identity.key,
      [identity.certificate],
      password: password,
      certPbe: 'PBE-SHA1-3DES',
    );
    context.usePrivateKeyBytes(bundle, password: password);
  } else {
    context
      ..useCertificateChainBytes(utf8.encode(identity.certificate))
      ..usePrivateKeyBytes(utf8.encode(identity.key));
  }
  return (context: context, fingerprint: identity.fingerprint);
}

({String certificate, String key, String fingerprint}) _issue(Uint8List ip) {
  final keys = CryptoUtils.generateEcKeyPair();
  final private = keys.privateKey as ECPrivateKey;
  final public = keys.publicKey as ECPublicKey;
  final name = X509Utils.encodeDN({'CN': 'Synq phone'});
  final now = DateTime.now().toUtc();
  final algorithm = ASN1Sequence(
    elements: [
      ASN1ObjectIdentifier.fromIdentifierString('1.2.840.10045.4.3.2'),
    ],
  );
  final random = Random.secure();
  final serial = BigInt.parse(
    List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join(),
    radix: 16,
  );
  // X.509 iPAddress is a context-specific octet string, not a DNS name.
  final san = ASN1Sequence(elements: [ASN1OctetString(tag: 0x87, octets: ip)]);
  final extensions = ASN1Sequence(
    elements: [
      ASN1Sequence(
        elements: [
          ASN1ObjectIdentifier.fromIdentifierString('2.5.29.17'),
          ASN1OctetString(octets: san.encode()),
        ],
      ),
    ],
  );
  final body = ASN1Sequence(
    elements: [
      ASN1Sequence(tag: 0xa0, elements: [ASN1Integer(BigInt.two)]),
      ASN1Integer(serial),
      algorithm,
      name,
      ASN1Sequence(
        elements: [
          ASN1UtcTime(now.subtract(const Duration(minutes: 10))),
          ASN1UtcTime(now.add(const Duration(days: 1))),
        ],
      ),
      name,
      ASN1Sequence(
        elements: [
          ASN1Sequence(
            elements: [
              ASN1ObjectIdentifier.fromName('ecPublicKey'),
              ASN1ObjectIdentifier.fromName('prime256v1'),
            ],
          ),
          ASN1BitString(stringValues: public.Q!.getEncoded(false)),
        ],
      ),
      ASN1Sequence(tag: 0xa3, elements: [extensions]),
    ],
  );
  final signature = X509Utils.eccSign(body.encode(), private, 'SHA-256');
  final encodedSignature = ASN1Sequence(
    elements: [ASN1Integer(signature.r), ASN1Integer(signature.s)],
  );
  final der = ASN1Sequence(
    elements: [
      body,
      algorithm,
      ASN1BitString(stringValues: encodedSignature.encode()),
    ],
  ).encode();
  final pem = base64
      .encode(der)
      .replaceAllMapped(RegExp('.{64}'), (m) => '${m[0]}\n');
  return (
    certificate:
        '-----BEGIN CERTIFICATE-----\n${pem.trim()}\n-----END CERTIFICATE-----\n',
    key: CryptoUtils.encodeEcPrivateKeyToPem(private),
    fingerprint: sha256.convert(der).toString().toUpperCase(),
  );
}
