import 'dart:async';
import 'dart:convert';
import 'dart:io';

const discoveryGroupAddress = '239.255.77.77';
const discoveryPort = 53539;
const _beaconInterval = Duration(seconds: 2);
const _peerTtl = Duration(seconds: 10);

class DiscoveredPeer {
  const DiscoveredPeer({
    required this.id,
    required this.name,
    required this.platform,
    required this.origin,
    required this.hasPin,
    this.fingerprint,
  });

  final String id;
  final String name;
  final String platform;
  final String origin;
  final bool hasPin;
  final String? fingerprint;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'platform': platform,
    'origin': origin,
    'hasPin': hasPin,
    if (fingerprint != null) 'fingerprint': fingerprint,
  };
}

class _PeerRecord {
  _PeerRecord(this.peer, this.lastSeen);
  final DiscoveredPeer peer;
  final DateTime lastSeen;
}

/// Lightweight UDP multicast + broadcast discovery for Synq peers on the same Wi-Fi.
class LanDiscovery {
  LanDiscovery({
    required this.selfId,
    this.port = discoveryPort,
    this.onChanged,
  });

  final String selfId;
  final int port;
  final void Function(List<DiscoveredPeer> peers)? onChanged;

  RawDatagramSocket? _socket;
  Timer? _beaconTimer;
  Timer? _pruneTimer;
  final Map<String, _PeerRecord> _peers = {};

  String? _advertisedName;
  String? _advertisedOrigin;
  String? _advertisedFingerprint;

  bool get isRunning => _socket != null;

  List<DiscoveredPeer> get peers {
    final cutoff = DateTime.now().subtract(_peerTtl);
    _peers.removeWhere((_, record) => record.lastSeen.isBefore(cutoff));
    final list = [for (final record in _peers.values) record.peer]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  List<Map<String, dynamic>> get peersJson => [
    for (final peer in peers) peer.toJson(),
  ];

  String get _platformName {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isWindows) return 'windows';
    if (Platform.isLinux) return 'linux';
    return 'mobile';
  }

  Future<void> start() async {
    if (_socket != null) return;
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
      socket.broadcastEnabled = true;
      socket.multicastHops = 1;
      try {
        socket.joinMulticast(InternetAddress(discoveryGroupAddress));
      } catch (_) {
        // Broadcast still works on networks where multicast join is restricted.
      }
      _socket = socket;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        Datagram? packet;
        while ((packet = socket.receive()) != null) {
          ingest(packet!.data);
        }
      }, onError: (_) {});
      _pruneTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        final before = _peers.length;
        final current = peers;
        if (_peers.length != before) onChanged?.call(current);
      });
    } catch (_) {
      // Discovery is best-effort; manual IP & QR pairing remain available.
    }
  }

  void setAdvertising({
    required String? origin,
    String? name,
    String? fingerprint,
  }) {
    _advertisedOrigin = origin;
    _advertisedName = name;
    _advertisedFingerprint = fingerprint;
    _beaconTimer?.cancel();
    _beaconTimer = null;
    if (origin != null) {
      _sendBeacon();
      _beaconTimer = Timer.periodic(_beaconInterval, (_) => _sendBeacon());
    }
  }

  List<int> buildPayload() {
    final map = <String, dynamic>{
      'service': 'synq',
      'version': 1,
      'id': selfId,
      'name': _advertisedName ?? 'Synq phone',
      'platform': _platformName,
      'origin': _advertisedOrigin,
      'hasPin': true,
      if (_advertisedFingerprint != null) 'fingerprint': _advertisedFingerprint,
    };
    return utf8.encode(jsonEncode(map));
  }

  void _sendBeacon() {
    final socket = _socket;
    if (socket == null || _advertisedOrigin == null) return;
    final bytes = buildPayload();
    for (final target in [
      InternetAddress(discoveryGroupAddress),
      InternetAddress('255.255.255.255'),
    ]) {
      try {
        socket.send(bytes, target, port);
      } catch (_) {}
    }
  }

  void ingest(List<int> raw) {
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Map<String, dynamic> || decoded['service'] != 'synq') {
        return;
      }
      final id = decoded['id'];
      final origin = decoded['origin'];
      final name = decoded['name'];
      if (id is! String ||
          id.isEmpty ||
          id == selfId ||
          origin is! String ||
          !(origin.startsWith('http://') || origin.startsWith('https://')) ||
          name is! String ||
          name.trim().isEmpty) {
        return;
      }
      final fp = decoded['fingerprint'];
      final peer = DiscoveredPeer(
        id: id,
        name: name.trim(),
        platform: (decoded['platform'] as String?) ?? 'unknown',
        origin: origin,
        hasPin: decoded['hasPin'] != false,
        fingerprint: fp is String && fp.length == 64 ? fp.toUpperCase() : null,
      );
      final existing = _peers[id]?.peer;
      _peers[id] = _PeerRecord(peer, DateTime.now());
      if (existing == null ||
          existing.origin != peer.origin ||
          existing.name != peer.name) {
        onChanged?.call(peers);
      }
    } catch (_) {
      // Ignore malformed UDP datagrams on the LAN.
    }
  }

  void stop() {
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _socket?.close();
    _socket = null;
    _peers.clear();
  }
}
