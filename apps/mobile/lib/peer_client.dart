import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'trust_store.dart';
import 'file_digest.dart';

final _rng = Random.secure();
const _mib = 1024 * 1024;

/// Match the web sender's policy and the 4 MiB limit on both hosts.
int nextUploadChunkBytes(int bytes, Duration elapsed) {
  if (elapsed < const Duration(milliseconds: 125)) {
    return min(bytes * 2, 4 * _mib);
  }
  if (elapsed > const Duration(milliseconds: 500)) {
    return max(bytes ~/ 2, _mib ~/ 4);
  }
  return bytes;
}

String _hexId() => List.generate(
  16,
  (_) => _rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

class PeerClientException implements Exception {
  PeerClientException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class ParsedPairingLink {
  const ParsedPairingLink({required this.origin, this.code, this.fingerprint});

  final String origin;
  final String? code;
  final String? fingerprint;

  static ParsedPairingLink? parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    Uri? uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    // Unwrap synq://pair?url=... deep links if used.
    if (uri.scheme == 'synq') {
      final nested = uri.queryParameters['url'];
      if (nested != null && nested.isNotEmpty) {
        uri = Uri.tryParse(nested);
      } else {
        final origin = uri.queryParameters['origin'];
        if (origin != null) {
          return ParsedPairingLink(
            origin: origin.replaceAll(RegExp(r'/$'), ''),
            code: uri.queryParameters['pair'],
            fingerprint: uri.queryParameters['fp']?.toUpperCase(),
          );
        }
      }
      if (uri == null) return null;
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    if (uri.host.isEmpty) return null;
    final portPart = uri.hasPort ? ':${uri.port}' : '';
    final origin = '${uri.scheme}://${uri.host}$portPart';
    String? code = uri.queryParameters['pair'];
    if ((code == null || code.isEmpty) && uri.fragment.isNotEmpty) {
      final fragParams = Uri.splitQueryString(uri.fragment);
      code = fragParams['pair'];
    }
    final fp = uri.queryParameters['fp'];
    return ParsedPairingLink(
      origin: origin,
      code: (code != null && code.isNotEmpty) ? code : null,
      fingerprint: (fp != null && fp.length == 64) ? fp.toUpperCase() : null,
    );
  }
}

/// Native mobile client for connecting phone-to-phone or phone-to-PC.
class PeerClient {
  PeerClient._({
    required this.origin,
    required HttpClient http,
    required String cookie,
    required this.hostName,
    this.hostId,
    this.fingerprint,
  }) : _http = http,
       _cookie = cookie;

  final String origin;
  final HttpClient _http;
  final String _cookie;
  final String? hostId;
  final String? fingerprint;
  String hostName;
  String? localName;

  List<String> devices = [];
  Map<String, String> connectedDevices = {};
  List<Map<String, dynamic>> files = [];
  bool _closed = false;

  static HttpClient _buildHttpClient({String? expectedFingerprint}) {
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(seconds: 8);
    if (expectedFingerprint != null && expectedFingerprint.isNotEmpty) {
      final expected = expectedFingerprint.toUpperCase();
      client.badCertificateCallback = (cert, host, port) =>
          sha256.convert(cert.der).toString().toUpperCase() == expected;
    }
    return client;
  }

  static Future<PeerClient> pairWithQr(
    String qrRaw, {
    TrustStore? trustStore,
    String? deviceName,
    String? fallbackFingerprint,
  }) async {
    final parsed = ParsedPairingLink.parse(qrRaw);
    if (parsed == null || parsed.code == null) {
      throw PeerClientException(
        'This QR code is not a valid Synq pairing link.',
      );
    }
    return pairWithCode(
      origin: parsed.origin,
      code: parsed.code!,
      fingerprint: parsed.fingerprint ?? fallbackFingerprint,
      trustStore: trustStore,
      deviceName: deviceName,
    );
  }

  static Future<PeerClient> pairWithCode({
    required String origin,
    required String code,
    String? fingerprint,
    TrustStore? trustStore,
    String? deviceName,
  }) async {
    final cleanOrigin = origin.trim().replaceAll(RegExp(r'/$'), '');
    final http = _buildHttpClient(expectedFingerprint: fingerprint);
    try {
      final response = await _sendJson(
        http,
        cleanOrigin,
        'POST',
        '/api/pair',
        body: {
          'code': code.trim(),
          'name': ?deviceName,
          if (trustStore != null) 'deviceId': trustStore.deviceId,
          'trust': trustStore != null,
        },
      );
      final cookie = response.cookie;
      if (cookie == null || cookie.isEmpty) {
        throw PeerClientException('The host did not issue a session cookie.');
      }
      final data = response.json;
      final trust = data['trust'];
      if (trustStore != null && trust is Map<String, dynamic>) {
        final hostId = trust['hostId'] as String?;
        final hostName = (trust['hostName'] as String?) ?? 'Synq host';
        final deviceId = trust['deviceId'] as String?;
        final trustToken = trust['trustToken'] as String?;
        if (hostId != null && deviceId != null && trustToken != null) {
          trustStore.saveTrustedHost(
            TrustedHost(
              hostId: hostId,
              hostName: hostName,
              origin: cleanOrigin,
              deviceId: deviceId,
              trustToken: trustToken,
              lastSeen: DateTime.now().millisecondsSinceEpoch / 1000.0,
              fingerprint: fingerprint,
            ),
          );
        }
      }
      final client = PeerClient._(
        origin: cleanOrigin,
        http: http,
        cookie: cookie,
        hostName: (data['hostName'] as String?) ?? 'Synq host',
        hostId: data['hostId'] as String?,
        fingerprint: fingerprint,
      );
      client._applyStatus(data);
      return client;
    } catch (_) {
      http.close(force: true);
      rethrow;
    }
  }

  static Future<PeerClient> pairTrusted(
    TrustedHost trusted, {
    String? originOverride,
    String? fingerprintOverride,
    TrustStore? trustStore,
    String? deviceName,
  }) async {
    final targetOrigin = (originOverride ?? trusted.origin).replaceAll(
      RegExp(r'/$'),
      '',
    );
    final fp = fingerprintOverride ?? trusted.fingerprint;
    final http = _buildHttpClient(expectedFingerprint: fp);
    try {
      final response = await _sendJson(
        http,
        targetOrigin,
        'POST',
        '/api/pair/trusted',
        body: {
          'deviceId': trusted.deviceId,
          'trustToken': trusted.trustToken,
          'name': ?deviceName,
        },
      );
      final cookie = response.cookie;
      if (cookie == null || cookie.isEmpty) {
        throw PeerClientException('The host did not issue a session cookie.');
      }
      final data = response.json;
      if (trustStore != null) {
        trustStore.saveTrustedHost(
          TrustedHost(
            hostId: trusted.hostId,
            hostName: (data['hostName'] as String?) ?? trusted.hostName,
            origin: targetOrigin,
            deviceId: trusted.deviceId,
            trustToken: trusted.trustToken,
            lastSeen: DateTime.now().millisecondsSinceEpoch / 1000.0,
            fingerprint: fp,
          ),
        );
      }
      final client = PeerClient._(
        origin: targetOrigin,
        http: http,
        cookie: cookie,
        hostName: (data['hostName'] as String?) ?? trusted.hostName,
        hostId: trusted.hostId,
        fingerprint: fp,
      );
      client._applyStatus(data);
      return client;
    } catch (err) {
      http.close(force: true);
      if (err is PeerClientException && err.statusCode == 401) {
        trustStore?.removeTrustedHost(trusted.hostId);
      }
      rethrow;
    }
  }

  void _applyStatus(Map<String, dynamic> data) {
    localName = data['name'] as String?;
    if (data['hostName'] is String && (data['hostName'] as String).isNotEmpty) {
      hostName = data['hostName'] as String;
    }
    final rawDevices = data['devices'];
    if (rawDevices is List) {
      connectedDevices = {
        for (final item in rawDevices)
          if (item is Map && item['id'] is String && item['name'] is String)
            item['id'] as String: item['name'] as String,
      };
      devices = [
        for (final item in rawDevices)
          if (item is Map && item['name'] is String) item['name'] as String,
      ];
    }
  }

  Future<void> refresh() async {
    if (_closed) return;
    final statusResp = await _sendJson(
      _http,
      origin,
      'GET',
      '/api/session',
      cookie: _cookie,
    );
    _applyStatus(statusResp.json);
    final filesResp = await _sendAny(
      _http,
      origin,
      'GET',
      '/api/files',
      cookie: _cookie,
    );
    if (filesResp is List) {
      files = [
        // Phone hosts publish in insertion order. Desktop hosts already return newest first.
        for (final item
            in connectedDevices.containsKey('phone')
                ? filesResp.reversed
                : filesResp)
          if (item is Map<String, dynamic>) item,
      ];
    }
  }

  Future<String> upload(
    File file,
    String name,
    void Function(int sentBytes) onProgress, {
    TransferPause? pause,
    bool Function()? cancelled,
    void Function(int bytes)? onPreparing,
  }) async {
    if (_closed) throw PeerClientException('Disconnected.');
    final size = await file.length();
    var prepared = 0;
    final digest = await prepareDigest(file.path, (total) {
      if (_closed || cancelled?.call() == true) {
        throw PeerClientException('Cancelled.');
      }
      prepared = total;
      onPreparing?.call(prepared);
    }, pause: pause);
    if (_closed || cancelled?.call() == true) {
      throw PeerClientException('Cancelled.');
    }
    if (prepared != size) throw PeerClientException('The source file changed.');
    final transferId = _hexId();
    final manifestResp = await _sendJson(
      _http,
      origin,
      'PUT',
      '/api/transfers/$transferId',
      cookie: _cookie,
      body: {'name': name, 'size': size, 'sha256': digest, 'mode': 'adaptive'},
    );
    var offset = (manifestResp.json['offset'] as num?)?.toInt() ?? 0;
    var chunkSize = _mib;
    final reader = await file.open();
    try {
      await reader.setPosition(offset);
      while (true) {
        if (pause != null && pause.paused) await pause.wait();
        if (_closed || cancelled?.call() == true) {
          await _cancelTransfer(transferId);
          throw PeerClientException('Cancelled.');
        }
        if (offset >= size) break;
        final toRead = min(chunkSize, size - offset);
        final chunk = await reader.read(toRead);
        if (chunk.isEmpty) {
          throw PeerClientException('The source file changed.');
        }
        final chunkHash = chunk.length == size
            ? digest
            : await chunkDigest(chunk);
        final timer = Stopwatch()..start();
        final req = await _http.openUrl(
          'PUT',
          Uri.parse('$origin/api/transfers/$transferId/chunk?offset=$offset'),
        );
        req.headers
          ..set('Origin', origin)
          ..set('X-Synq-Request', '1')
          ..set('Cookie', _cookie)
          ..set('X-Chunk-SHA256', chunkHash)
          ..contentType = ContentType.binary;
        req.contentLength = chunk.length;
        req.add(chunk);
        final resp = await req.close().timeout(const Duration(seconds: 60));
        final rawBody = await resp
            .timeout(const Duration(seconds: 15))
            .fold<List<int>>([], (a, b) => a..addAll(b));
        timer.stop();
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw PeerClientException(
            _extractError(rawBody, 'Chunk upload failed.'),
            statusCode: resp.statusCode,
          );
        }
        final ack = jsonDecode(utf8.decode(rawBody));
        if (ack is! Map || ack['offset'] != offset + chunk.length) {
          throw PeerClientException('The host returned an invalid checkpoint.');
        }
        offset += chunk.length;
        chunkSize = nextUploadChunkBytes(chunkSize, timer.elapsed);
        onProgress(offset);
      }
    } finally {
      await reader.close();
    }
    await _sendJson(
      _http,
      origin,
      'POST',
      '/api/transfers/$transferId/complete',
      cookie: _cookie,
    );
    return digest;
  }

  Future<void> _cancelTransfer(String transferId) async {
    try {
      await _sendAny(
        _http,
        origin,
        'DELETE',
        '/api/transfers/$transferId',
        cookie: _cookie,
      );
    } catch (_) {}
  }

  Future<File> downloadToTemp(
    String fileId,
    String fileName, {
    int? maxBytes,
  }) async {
    final req = await _http.openUrl(
      'GET',
      Uri.parse('$origin/api/files/$fileId'),
    );
    req.headers.set('Cookie', _cookie);
    final resp = await req.close().timeout(const Duration(seconds: 60));
    if (maxBytes != null &&
        (resp.statusCode != 200 ||
            resp.contentLength < 0 ||
            resp.contentLength > maxBytes)) {
      final subscription = resp.listen(null);
      await subscription.cancel();
      throw PeerClientException('Preview unavailable.');
    }
    if (resp.statusCode != 200) {
      final raw = await resp
          .timeout(const Duration(seconds: 15))
          .fold<List<int>>([], (a, b) => a..addAll(b));
      throw PeerClientException(
        _extractError(raw, 'Could not download file.'),
        statusCode: resp.statusCode,
      );
    }
    final expectedHash = resp.headers.value('x-content-sha256');
    final dir = await Directory.systemTemp.createTemp('synq-dl-');
    final safeName = fileName.replaceAll(RegExp(r'[/\\]'), '_');
    final outFile = File('${dir.path}${Platform.pathSeparator}$safeName');
    try {
      await resp.pipe(outFile.openWrite());
      if (expectedHash != null && expectedHash.length == 64) {
        final actual = await fileDigest(outFile.path);
        if (actual != expectedHash) {
          throw PeerClientException(
            'Downloaded file failed SHA-256 verification.',
          );
        }
      }
      return outFile;
    } catch (_) {
      await dir.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _sendAny(
        _http,
        origin,
        'POST',
        '/api/session/leave',
        cookie: _cookie,
      );
    } catch (_) {}
    _http.close(force: true);
  }

  static Future<({Map<String, dynamic> json, String? cookie})> _sendJson(
    HttpClient http,
    String origin,
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? cookie,
  }) async {
    final req = await http.openUrl(method, Uri.parse('$origin$path'));
    if (method != 'GET') {
      req.headers
        ..set('Origin', origin)
        ..set('X-Synq-Request', '1');
    }
    if (cookie != null) req.headers.set('Cookie', cookie);
    if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      req.headers.contentType = ContentType.json;
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final resp = await req.close().timeout(const Duration(seconds: 15));
    final raw = await resp
        .timeout(const Duration(seconds: 15))
        .fold<List<int>>([], (a, b) => a..addAll(b));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw PeerClientException(
        _extractError(raw, 'Could not complete request.'),
        statusCode: resp.statusCode,
      );
    }
    final setCookie = resp.cookies.isNotEmpty
        ? '${resp.cookies.first.name}=${resp.cookies.first.value}'
        : null;
    final decoded = raw.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(raw));
    if (decoded is! Map<String, dynamic>) {
      throw PeerClientException('Unexpected host response.');
    }
    return (json: decoded, cookie: setCookie);
  }

  static Future<dynamic> _sendAny(
    HttpClient http,
    String origin,
    String method,
    String path, {
    String? cookie,
  }) async {
    final req = await http.openUrl(method, Uri.parse('$origin$path'));
    if (method != 'GET') {
      req.headers
        ..set('Origin', origin)
        ..set('X-Synq-Request', '1');
    }
    if (cookie != null) req.headers.set('Cookie', cookie);
    final resp = await req.close().timeout(const Duration(seconds: 15));
    final raw = await resp
        .timeout(const Duration(seconds: 15))
        .fold<List<int>>([], (a, b) => a..addAll(b));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw PeerClientException(
        _extractError(raw, 'Could not complete request.'),
        statusCode: resp.statusCode,
      );
    }
    if (raw.isEmpty) return null;
    return jsonDecode(utf8.decode(raw));
  }

  static String _extractError(List<int> raw, String fallback) {
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is Map && decoded['detail'] is String) {
        return decoded['detail'] as String;
      }
    } catch (_) {}
    return fallback;
  }
}
