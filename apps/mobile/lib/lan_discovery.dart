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
    this.address,
  });

  final String id;
  final String name;
  final String platform;
  final String origin;
  final bool hasPin;
  final String? fingerprint;
  final InternetAddress? address;

  bool get isHosting => origin.isNotEmpty;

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
    this.onInvitation,
  });

  final String selfId;
  final int port;
  final void Function(List<DiscoveredPeer> peers)? onChanged;
  final void Function(DiscoveredPeer peer)? onInvitation;

  RawDatagramSocket? _socket;
  Timer? _beaconTimer;
  Timer? _pruneTimer;
  final Map<String, _PeerRecord> _peers = {};
  final Map<String, DateTime> _invitations = {};
  final Set<InternetAddress> _broadcasts = {};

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
    for (final peer in peers)
      if (peer.isHosting) peer.toJson(),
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
          final received = packet!;
          ingest(received.data, address: received.address);
        }
      }, onError: (_) {});
      _pruneTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        final before = _peers.length;
        final current = peers;
        if (_peers.length != before) onChanged?.call(current);
      });
      await refresh();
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
    if (origin != null || name != null) {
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
      'hasPin': _advertisedOrigin != null,
      if (_advertisedOrigin == null) 'kind': 'presence',
      if (_advertisedFingerprint != null) 'fingerprint': _advertisedFingerprint,
    };
    return utf8.encode(jsonEncode(map));
  }

  void setBroadcastAddresses(Iterable<String> addresses) {
    _broadcasts
      ..clear()
      ..addAll(addresses.map(InternetAddress.new));
    _sendBeacon();
  }

  void _sendBeacon() {
    if (_advertisedOrigin == null && _advertisedName == null) return;
    _send(buildPayload());
  }

  Future<void> refresh() async {
    final socket = _socket;
    if (socket == null) return;
    // Join any new Wi-Fi interface when the phone returns to the app or
    // changes networks. A repeated join may report an existing membership.
    try {
      for (final interface in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      )) {
        try {
          socket.joinMulticast(
            InternetAddress(discoveryGroupAddress),
            interface,
          );
        } catch (_) {}
      }
    } catch (_) {}
    _sendBeacon();
  }

  void invite(DiscoveredPeer peer) {
    if (_advertisedOrigin == null) return;
    final payload =
        jsonDecode(utf8.decode(buildPayload())) as Map<String, dynamic>;
    payload['kind'] = 'invite';
    payload['target'] = peer.id;
    _send(utf8.encode(jsonEncode(payload)), direct: peer.address);
  }

  void _send(List<int> bytes, {InternetAddress? direct}) {
    final socket = _socket;
    if (socket == null) return;
    for (final target in {
      InternetAddress(discoveryGroupAddress),
      InternetAddress('255.255.255.255'),
      ..._broadcasts,
      ?direct,
    }) {
      try {
        socket.send(bytes, target, port);
      } catch (_) {}
    }
  }

  void ingest(List<int> raw, {InternetAddress? address}) {
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Map<String, dynamic> || decoded['service'] != 'synq') {
        return;
      }
      final id = decoded['id'];
      final origin = decoded['origin'];
      final name = decoded['name'];
      final presence = decoded['kind'] == 'presence' && origin == null;
      final invitation = decoded['kind'] == 'invite';
      if (id is! String ||
          id.isEmpty ||
          id == selfId ||
          (invitation && decoded['target'] != selfId) ||
          (!presence &&
              (origin is! String ||
                  !(origin.startsWith('http://') ||
                      origin.startsWith('https://')))) ||
          name is! String ||
          name.trim().isEmpty) {
        return;
      }
      final fp = decoded['fingerprint'];
      final peer = DiscoveredPeer(
        id: id,
        name: name.trim(),
        platform: (decoded['platform'] as String?) ?? 'unknown',
        origin: presence ? '' : origin as String,
        hasPin: !presence && decoded['hasPin'] != false,
        address: address,
        fingerprint: fp is String && fp.length == 64 ? fp.toUpperCase() : null,
      );
      final existing = _peers[id]?.peer;
      _peers[id] = _PeerRecord(peer, DateTime.now());
      if (existing == null ||
          existing.origin != peer.origin ||
          existing.name != peer.name ||
          existing.fingerprint != peer.fingerprint ||
          existing.address != peer.address) {
        onChanged?.call(peers);
      }
      if (invitation) {
        final now = DateTime.now();
        _invitations.removeWhere((_, seen) => now.difference(seen) > _peerTtl);
        if (_invitations.containsKey(id)) return;
        _invitations[id] = now;
        onInvitation?.call(peer);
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
    _invitations.clear();
  }
}
