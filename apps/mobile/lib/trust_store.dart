import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

final _rng = Random.secure();

String _randomHex(int bytes) => List.generate(
  bytes,
  (_) => _rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

String _randomToken() =>
    base64Url.encode(List.generate(32, (_) => _rng.nextInt(256)));

String _hashToken(String token) =>
    sha256.convert(utf8.encode(token)).toString();

bool _constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

class TrustedClient {
  TrustedClient({
    required this.id,
    required this.name,
    required this.tokenHash,
    this.label,
    required this.addedAt,
    required this.lastSeen,
  });

  final String id;
  String name;
  String tokenHash;
  String? label;
  final double addedAt;
  double lastSeen;

  Map<String, dynamic> toPublicJson() => {
    'id': id,
    'name': name,
    if (label != null) 'label': label,
    'addedAt': addedAt,
    'lastSeen': lastSeen,
  };

  Map<String, dynamic> toStorageJson() => {
    ...toPublicJson(),
    'tokenHash': tokenHash,
  };

  static TrustedClient? fromJson(String id, dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final tokenHash = raw['tokenHash'];
    if (tokenHash is! String || tokenHash.isEmpty) return null;
    return TrustedClient(
      id: id,
      name: (raw['name'] as String?) ?? 'Trusted device',
      tokenHash: tokenHash,
      label: raw['label'] as String?,
      addedAt: (raw['addedAt'] as num?)?.toDouble() ?? 0,
      lastSeen: (raw['lastSeen'] as num?)?.toDouble() ?? 0,
    );
  }
}

class TrustedHost {
  TrustedHost({
    required this.hostId,
    required this.hostName,
    required this.origin,
    required this.deviceId,
    required this.trustToken,
    required this.lastSeen,
    this.fingerprint,
  });

  final String hostId;
  String hostName;
  String origin;
  final String deviceId;
  String trustToken;
  double lastSeen;
  String? fingerprint;

  Map<String, dynamic> toJson() => {
    'hostId': hostId,
    'hostName': hostName,
    'origin': origin,
    'deviceId': deviceId,
    'trustToken': trustToken,
    'lastSeen': lastSeen,
    if (fingerprint != null) 'fingerprint': fingerprint,
  };

  static TrustedHost? fromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final hostId = raw['hostId'];
    final hostName = raw['hostName'];
    final origin = raw['origin'];
    final deviceId = raw['deviceId'];
    final trustToken = raw['trustToken'];
    if (hostId is! String ||
        hostName is! String ||
        origin is! String ||
        deviceId is! String ||
        trustToken is! String) {
      return null;
    }
    return TrustedHost(
      hostId: hostId,
      hostName: hostName,
      origin: origin,
      deviceId: deviceId,
      trustToken: trustToken,
      lastSeen: (raw['lastSeen'] as num?)?.toDouble() ?? 0,
      fingerprint: raw['fingerprint'] as String?,
    );
  }
}

/// Persistent trust store for both hosting (trusted clients) and joining (trusted hosts).
class TrustStore {
  TrustStore._(this._file, this.hostId, this.deviceId);

  final File? _file;
  final String hostId;
  final String deviceId;
  final Map<String, TrustedClient> _clients = {};
  final Map<String, TrustedHost> _hosts = {};

  static Future<TrustStore> open({File? file}) async {
    String hostId = _randomHex(16);
    String deviceId = _randomHex(16);
    Map<String, dynamic>? parsed;
    if (file != null && await file.exists()) {
      try {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map<String, dynamic>) {
          parsed = raw;
          if (raw['hostId'] is String &&
              (raw['hostId'] as String).length >= 16) {
            hostId = raw['hostId'] as String;
          }
          if (raw['deviceId'] is String &&
              (raw['deviceId'] as String).length >= 16) {
            deviceId = raw['deviceId'] as String;
          }
        }
      } catch (_) {
        // Start fresh if the file is unreadable or corrupt.
      }
    }
    final store = TrustStore._(file, hostId, deviceId);
    if (parsed != null) {
      final clients = parsed['clients'];
      if (clients is Map<String, dynamic>) {
        for (final entry in clients.entries) {
          final parsedClient = TrustedClient.fromJson(entry.key, entry.value);
          if (parsedClient != null) store._clients[entry.key] = parsedClient;
        }
      }
      final hosts = parsed['hosts'];
      if (hosts is Map<String, dynamic>) {
        for (final entry in hosts.entries) {
          final parsedHost = TrustedHost.fromJson(entry.value);
          if (parsedHost != null) store._hosts[entry.key] = parsedHost;
        }
      }
    }
    await store._save();
    return store;
  }

  double get _nowSec => DateTime.now().millisecondsSinceEpoch / 1000.0;

  Future<void> _save() async {
    final file = _file;
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      final payload = jsonEncode({
        'hostId': hostId,
        'deviceId': deviceId,
        'clients': {
          for (final entry in _clients.entries)
            entry.key: entry.value.toStorageJson(),
        },
        'hosts': {
          for (final entry in _hosts.entries) entry.key: entry.value.toJson(),
        },
      });
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      // Ignore storage write errors in restricted test sandboxes.
    }
  }

  String issueClientToken(String clientId, String name) {
    final rawToken = _randomToken();
    final now = _nowSec;
    final existing = _clients[clientId];
    _clients[clientId] = TrustedClient(
      id: clientId,
      name: name,
      tokenHash: _hashToken(rawToken),
      addedAt: existing?.addedAt ?? now,
      label: existing?.label,
      lastSeen: now,
    );
    _save();
    return rawToken;
  }

  TrustedClient? verifyClient(
    String clientId,
    String rawToken, {
    String? name,
  }) {
    if (clientId.isEmpty || rawToken.isEmpty) return null;
    final entry = _clients[clientId];
    if (entry == null) return null;
    if (!_constantTimeEquals(_hashToken(rawToken), entry.tokenHash)) {
      return null;
    }
    entry.lastSeen = _nowSec;
    if (name != null && name.trim().isNotEmpty) {
      entry.name = name.trim();
    }
    _save();
    return entry;
  }

  void renameClient(String clientId, String name) {
    final entry = _clients[clientId];
    if (entry != null) {
      entry.name = name;
      entry.lastSeen = _nowSec;
      _save();
    }
  }

  void labelClient(String id, String value) {
    final client = _clients[id];
    if (client == null) return;
    client.label = value.trim().isEmpty ? null : value.trim();
    _save();
  }

  List<Map<String, dynamic>> listClients() {
    final items = _clients.values.toList()
      ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
    return [for (final item in items) item.toPublicJson()];
  }

  bool revokeClient(String clientId) {
    final removed = _clients.remove(clientId) != null;
    if (removed) _save();
    return removed;
  }

  void saveTrustedHost(TrustedHost host) {
    _hosts[host.hostId] = host;
    _save();
  }

  TrustedHost? trustedHostFor(String hostId) => _hosts[hostId];

  List<TrustedHost> listTrustedHosts() {
    final items = _hosts.values.toList()
      ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
    return items;
  }

  bool removeTrustedHost(String hostId) {
    final removed = _hosts.remove(hostId) != null;
    if (removed) _save();
    return removed;
  }
}
