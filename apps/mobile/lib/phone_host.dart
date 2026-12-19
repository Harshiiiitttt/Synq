import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'lan_discovery.dart';
import 'file_digest.dart';
import 'session_tls.dart';
import 'trust_store.dart';

typedef JsonMap = Map<String, dynamic>;
typedef LoadAsset = Future<List<int>> Function(String path);

final _random = Random.secure();
String _token() =>
    base64Url.encode(List.generate(24, (_) => _random.nextInt(256)));
const _maxBytes = 8 * 1024 * 1024 * 1024;
const _syncInterval = 8 * 1024 * 1024;
const _guestLife = 8 * 60 * 60;
const _presenceGraceMs = 30000;
const _phone = 'phone';
final _digest = RegExp(r'^[a-f0-9]{64}$');

class _Problem implements Exception {
  final int status;
  final String message;
  _Problem(this.status, this.message);
  @override
  String toString() => message;
}

String _name(dynamic input, {bool file = false}) {
  if (input is! String ||
      input.trim().isEmpty ||
      RegExp(r'[\x00-\x1f\x7f]').hasMatch(input) ||
      (file
          ? utf8.encode(input).length > 255 ||
                input == '.' ||
                input == '..' ||
                RegExp(r'[<>:"/\\|?*]').hasMatch(input)
          : input.length > 40)) {
    throw _Problem(400, file ? 'Invalid file name.' : 'Invalid device name.');
  }
  return file ? input : input.trim();
}

class _Guest {
  final String id;
  String name;
  final int expires;
  int seen;
  String? invite;
  int inviteUntil = 0;
  _Guest(this.id, this.name, this.seen) : expires = seen + _guestLife * 1000;
}

class _Stats {
  String? mode;
  final samples = <double>[];
  final interval = Stopwatch()..start();
  int chunks = 0, lastBytes = 0, activeUs = 0, resumes = 0;
  bool resuming = false;
  _Stats(this.mode);

  void checkpoint(String? nextMode) {
    resuming = chunks > 0;
    if (mode != nextMode) mode = resuming ? null : nextMode;
    interval.reset();
  }

  void acknowledge(int bytes) {
    final us = max(1, interval.elapsedMicroseconds);
    interval.reset();
    activeUs += us;
    chunks++;
    lastBytes = bytes;
    if (resuming) resumes++;
    resuming = false;
    samples.add(bytes * 1000000 / us);
    if (samples.length > 30) samples.removeAt(0);
  }

  JsonMap get summary => {
    'mode': mode,
    'chunks': chunks,
    'lastChunkBytes': lastBytes,
    'activeMs': activeUs / 1000,
    'samples': [...samples],
    'resumes': resumes,
  };
}

class _Entry {
  final String id, owner, name;
  final File file;
  final int size;
  String hash;
  final _Stats? stats;
  int offset = 0;
  RandomAccessFile? writer;
  Future<void> closeWriter() async {
    final open = writer;
    writer = null;
    await open?.close();
  }

  bool failed = false;
  // True when [file] belongs to the user, not to this session's folder.
  bool borrowed = false;
  bool get waiting =>
      offset < size && stats != null && stats!.interval.elapsed.inSeconds >= 8;
  _Entry(
    this.id,
    this.owner,
    this.name,
    this.file,
    this.size,
    this.hash,
    this.stats,
  );
  JsonMap get metadata => {
    'id': id,
    'name': name,
    'size': size,
    'sha256': hash,
  };
}

/// Foreground LAN host. Only bundled assets are served before pairing.
/// Uploaded bytes live in a separate, private, session-specific directory.
class PhoneHost {
  final HttpServer _server;
  final Directory _directory;
  final LoadAsset _loadAsset;
  final String fingerprint;
  final TrustStore? _trustStore;
  final LanDiscovery? _discovery;
  final _cookie = 'synq_${_token()}';
  final _clock = Stopwatch()..start();
  final _guests = <String, _Guest>{};
  final String hostName;
  final _pending = <String, _Entry>{};
  final _published = <String, _Entry>{};
  final _locks = <String, Completer<void>>{};
  bool _closed = false;
  int _pinUntil = 0, _attempts = 0, _revision = 0;
  String _pin = '';
  String _qrToken = '';
  int _qrUntil = 0;

  PhoneHost._(
    this._server,
    this._directory,
    this._loadAsset,
    this.fingerprint,
    this._trustStore,
    this._discovery,
    this.hostName,
  );
  static Future<PhoneHost> start({
    required InternetAddress address,
    required LoadAsset loadAsset,
    String? deviceName,
    TrustStore? trustStore,
    LanDiscovery? discovery,
    Directory? storageRoot,
  }) async {
    final ip = address.rawAddress;
    if (address.type != InternetAddressType.IPv4 ||
        !(address.isLoopback ||
            ip[0] == 10 ||
            (ip[0] == 192 && ip[1] == 168) ||
            (ip[0] == 172 && ip[1] >= 16 && ip[1] <= 31))) {
      throw ArgumentError('Select a private Wi-Fi address.');
    }
    final tls = await sessionTls(address);
    final server = await HttpServer.bindSecure(address, 0, tls.context);
    try {
      final base = storageRoot ?? Directory.systemTemp;
      if (!await base.exists()) await base.create(recursive: true);
      final dir = await base.createTemp('synq-');
      final host =
          PhoneHost._(
              server,
              dir,
              loadAsset,
              tls.fingerprint,
              trustStore,
              discovery,
              _name(
                deviceName ?? (Platform.isIOS ? 'iPhone' : 'Android phone'),
              ),
            )
            ..renewPin()
            ..renewQr();
      server.idleTimeout = const Duration(seconds: 30);
      server.listen(host._handle, onError: (Object _) {});
      return host;
    } catch (_) {
      await server.close(force: true);
      rethrow;
    }
  }

  int get _now => _clock.elapsedMilliseconds;
  late final String _authority = '${_server.address.address}:${_server.port}';
  String get origin => 'https://$_authority';
  String get hostId => _trustStore?.hostId ?? _cookie;
  String get pin => !_closed && _attempts > 0 && _now < _pinUntil ? _pin : '';
  int get pinRemainingSeconds =>
      pin.isEmpty ? 0 : ((_pinUntil - _now) / 1000).ceil().clamp(0, 300);
  void renewPin() {
    _pin = _random.nextInt(1000000).toString().padLeft(6, '0');
    _pinUntil = _now + 300000;
    _attempts = 5;
  }

  String get qrToken =>
      !_closed && _qrToken.isNotEmpty && _now < _qrUntil ? _qrToken : '';
  String get qrUrl =>
      qrToken.isEmpty ? '' : '$origin/?pair=$qrToken&fp=$fingerprint';
  int get qrRemainingSeconds =>
      qrToken.isEmpty ? 0 : ((_qrUntil - _now) / 1000).ceil().clamp(0, 600);
  void renewQr() {
    _qrToken = _token();
    _qrUntil = _now + 600000;
  }

  Iterable<_Guest> get _online => _guests.values.where(
    (g) => g.expires > _now && _now - g.seen < _presenceGraceMs,
  );
  Map<String, String> get connectedGuests => {
    for (final guest in _online) guest.id: guest.name,
  };
  List<String> get devices => _online.map((g) => g.name).toList();
  List<JsonMap> get files => _list(_phone);
  int get fileCount => _published.length;

  // These rows are local to the host. Browser listings and fileFor() only
  // expose files whose complete SHA-256 has been verified.
  List<JsonMap> get incoming => [
    for (final entry in _pending.values)
      if (entry.owner != _phone)
        {
          ...entry.metadata,
          'isOwn': false,
          'senderId': entry.owner,
          'sender': _guests.values
              .where((g) => g.id == entry.owner)
              .firstOrNull
              ?.name,
          'verifiedBytes': entry.offset,
          'failed': entry.failed,
          'waiting': entry.waiting,
          if (entry.stats != null && entry.stats!.samples.isNotEmpty)
            'bytesPerSec': entry.stats!.samples.last,
        },
  ];

  // Sample only while the sheet is open, independent of the chunk rate.
  Stream<JsonMap> watchUpload(String id) async* {
    final entry = _pending[id] ?? _published[id];
    if (entry == null || entry.stats == null) {
      yield {'cancelled': true};
      return;
    }
    (int, bool)? previous;
    while (_pending[id] == entry && !entry.failed && !_closed) {
      final current = (entry.offset, entry.waiting);
      if (current != previous) {
        previous = current;
        yield {
          ...entry.stats!.summary,
          'verifiedBytes': entry.offset,
          'waiting': entry.waiting,
        };
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    if (entry.failed) {
      yield {'failed': true};
    } else if (_published[id] == entry) {
      yield entry.stats!.summary;
    } else {
      yield {'cancelled': true};
    }
  }

  File fileFor(String id) =>
      _published[id]?.file ?? (throw _Problem(404, 'File unavailable.'));
  Future<JsonMap?> stats(String id) async => _published[id]?.stats?.summary;

  List<JsonMap> _list(String viewer) {
    final names = {
      _phone: hostName,
      for (final guest in _guests.values) guest.id: guest.name,
    };
    return [
      for (final entry in _published.values)
        {
          ...entry.metadata,
          'isOwn': entry.owner == viewer,
          'sender': names[entry.owner],
          'senderId': entry.owner,
        },
    ];
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _server.close(force: true);
    await Future.wait(_locks.values.map((lock) => lock.future));
    _guests.clear();
    await Future.wait(_pending.values.map((entry) => entry.closeWriter()));
    _pending.clear();
    _published.clear();
    if (await _directory.exists()) await _directory.delete(recursive: true);
  }

  // Serialize checkpoint reads, writes and cancellation for each transfer.
  Future<T> _locked<T>(String id, Future<T> Function() action) async {
    while (_locks.containsKey(id)) {
      await _locks[id]!.future;
    }
    if (_closed) throw _Problem(410, 'Session ended.');
    final lock = _locks[id] = Completer<void>();
    try {
      return await action();
    } finally {
      _locks.remove(id);
      lock.complete();
    }
  }

  Future<_Entry> _reserve(
    String id,
    String owner,
    String name,
    int size,
    String hash,
    _Stats? stats, {
    File? source,
  }) async {
    if (size < 0 || size > _maxBytes) {
      throw _Problem(413, 'Files are limited to 8 GiB.');
    }
    final all = _pending.values.followedBy(_published.values);
    if (_pending.length >= 16 ||
        all.length >= 256 ||
        all.fold<int>(size, (n, e) => n + e.size) > 2 * _maxBytes) {
      throw _Problem(409, 'Session storage is full.');
    }
    if (source != null) {
      // Files shared from this phone are served from where they already are,
      // so a full second copy never has to fit in the phone's free space.
      return _pending[id] = _Entry(id, owner, name, source, size, hash, stats)
        ..borrowed = true;
    }
    if (!await _directory.exists()) {
      await _directory.create(recursive: true);
    }
    final file = File('${_directory.path}${Platform.pathSeparator}$id');
    final entry = _pending[id] = _Entry(
      id,
      owner,
      name,
      file,
      size,
      hash,
      stats,
    );
    try {
      await file.create(exclusive: true);
      return entry;
    } catch (_) {
      _pending.remove(id);
      rethrow;
    }
  }

  void _publish(_Entry entry) {
    _pending.remove(entry.id);
    _published[entry.id] = entry;
  }

  Future<void> share(
    File file,
    String name,
    void Function(int bytes) onProgress, {
    TransferPause? pause,
    bool Function()? cancelled,
  }) async {
    final id = _token();
    _name(name, file: true);
    final size = await file.length();
    await _locked(id, () async {
      if (_online.isEmpty) {
        throw _Problem(412, 'Pair a computer before sharing.');
      }
      final entry = await _reserve(
        id,
        _phone,
        name,
        size,
        '',
        null,
        source: file,
      );
      try {
        // Only read the file to fingerprint it. Downloads stream from it later.
        entry.hash = await prepareDigest(file.path, (total) {
          if (cancelled?.call() == true) throw _Problem(409, 'Cancelled.');
          if (_closed || total > size) {
            throw _Problem(409, 'The session ended or the file changed.');
          }
          entry.offset = total;
          onProgress(total);
        }, pause: pause);
        if (cancelled?.call() == true) throw _Problem(409, 'Cancelled.');
        if (entry.offset != size) throw _Problem(409, 'The file changed.');
        if (_closed || _online.isEmpty) {
          throw _Problem(412, 'The computer disconnected.');
        }
        _publish(entry);
      } finally {
        _pending.remove(id);
      }
    });
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    response.headers
      ..set('Cache-Control', 'no-store')
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Referrer-Policy', 'no-referrer')
      ..set(
        'Content-Security-Policy',
        "default-src 'self'; img-src 'self' blob:; media-src 'self' blob:; "
            "object-src 'none'; base-uri 'none'; frame-ancestors 'none'",
      );
    try {
      final headers = request.headers;
      if (headers.value('host') != _authority ||
          (request.method != 'GET' &&
              (headers.value('origin') != origin ||
                  headers.value('x-synq-request') != '1'))) {
        throw _Problem(403, 'Origin rejected.');
      }
      final data = await _route(request);
      if (data != null) {
        response.headers.contentType = ContentType.json;
        final payload = utf8.encode(jsonEncode(data));
        response.contentLength = payload.length;
        response.add(payload);
      }
    } catch (error) {
      final problem = switch (error) {
        _Problem e => e,
        TimeoutException() => _Problem(408, 'Request timed out.'),
        FileSystemException e => _Problem(
          507,
          (e.osError?.errorCode == 28 || e.osError?.errorCode == 112)
              ? 'Check free space on the phone.'
              : 'Could not write the file on the phone. Try again.',
        ),
        _ => _Problem(400, 'Invalid or interrupted request.'),
      };
      try {
        response.statusCode = problem.status;
        response.headers.contentType = ContentType.json;
        response.write(jsonEncode({'detail': problem.message}));
      } catch (_) {
        // A response that already started streaming cannot change status.
      }
    } finally {
      try {
        await response.close();
      } catch (_) {
        /* Peer disconnected. */
      }
    }
  }

  Future<Object?> _route(HttpRequest r) async {
    final path = r.uri.path;
    final method = r.method;
    if (!path.startsWith('/api/')) {
      if (method != 'GET') throw _Problem(405, 'Use GET.');
      await _asset(path, r.response);
      return null;
    }
    final key = r.cookies.where((c) => c.name == _cookie).firstOrNull?.value;
    _guests.removeWhere((_, guest) => guest.expires <= _now);
    if (path == '/api/info' && method == 'GET') {
      return {
        'hostId': hostId,
        'hostName': hostName,
        'platform': Platform.isAndroid
            ? 'android'
            : Platform.isIOS
            ? 'ios'
            : 'mobile',
        'hasPin': pin.isNotEmpty,
        'fingerprint': fingerprint,
        'version': 1,
      };
    }
    if (path == '/api/discovery' && method == 'GET') {
      return _discovery?.peersJson ?? <JsonMap>[];
    }
    if (path == '/api/pair' && method == 'POST') {
      return _pair(await _json(r), key, r.response);
    }
    if (path == '/api/pair/trusted' && method == 'POST') {
      return _pairTrusted(await _json(r), key, r.response);
    }
    final guest = _guests[key];
    if (guest == null) throw _Problem(401, 'Pair with the phone to continue.');
    guest.seen = _now;
    switch ((method, path)) {
      case ('GET', '/api/session'):
        return _status(guest);
      case ('POST', '/api/session/leave'):
        guest.seen = -_presenceGraceMs;
        r.response.statusCode = 204;
        return null;
      case ('POST', '/api/session/name'):
        guest.name = _name((await _json(r))['name']);
        _trustStore?.renameClient(guest.id, guest.name);
        return {'name': guest.name};
      case ('POST' || 'GET', '/api/invite'):
        if (method == 'POST') {
          guest.invite = _token();
          guest.inviteUntil = _now + 600000;
          _revision++;
        }
        if (guest.invite == null || guest.inviteUntil <= _now) {
          throw _Problem(404, 'Create a new invitation.');
        }
        final fpQuery = fingerprint.isNotEmpty ? '&fp=$fingerprint' : '';
        return {
          'url': '$origin/?pair=${guest.invite}$fpQuery',
          'revision': _revision,
          'expiresIn': ((guest.inviteUntil - _now) / 1000).ceil(),
        };
      case ('GET', '/api/files'):
        return _list(guest.id);
    }
    final file = RegExp(r'^/api/files/([\w-]{32})(/stats)?$').firstMatch(path);
    if (method == 'GET' && file != null) {
      final entry = _published[file[1]!];
      if (file[2] != null) {
        return entry?.stats?.summary ??
            (throw _Problem(404, 'Upload statistics are unavailable.'));
      }
      if (entry == null) throw _Problem(404, 'File unavailable.');
      if (entry.owner == guest.id) {
        throw _Problem(403, 'This file was sent from this device.');
      }
      await _download(r, entry);
      return null;
    }
    final transfer = RegExp(
      r'^/api/transfers/([a-f0-9]{32})(/chunk|/complete)?$',
    ).firstMatch(path);
    if (transfer == null) throw _Problem(404, 'Not found.');
    final id = transfer[1]!;
    return _locked(id, () => _transfer(r, guest.id, id, transfer[2]));
  }

  JsonMap _status(_Guest viewer) {
    final peers = [
      {'id': _phone, 'name': hostName, 'role': 'host'},
      for (final other in _online.where((g) => g != viewer))
        {'id': other.id, 'name': other.name, 'role': 'guest'},
    ];
    return {
      'name': viewer.name,
      'role': 'guest',
      'hostId': hostId,
      'hostName': hostName,
      'devices': peers,
      'resumableUploads': true,
      'requiresConnectedRecipient': true,
      'connectedDevices': peers.length,
    };
  }

  String _availableName(String base, String? id) {
    final taken = {
      hostName,
      for (final guest in _guests.values)
        if (guest.id != id) guest.name,
    };
    var name = base;
    for (var n = 2; taken.contains(name); n++) {
      final suffix = ' $n';
      name =
          '${base.length + suffix.length > 40 ? base.substring(0, 40 - suffix.length) : base}$suffix';
    }
    return name;
  }

  JsonMap _pair(JsonMap body, String? key, HttpResponse response) {
    final code = body['code'];
    final old = _guests[key];
    final baseName = body['name'] == null
        ? old?.name ?? 'Browser'
        : _name(body['name']);
    if (_guests.length >= 32 && old == null) {
      throw _Problem(409, 'Session full.');
    }
    if (code is! String || code.isEmpty) {
      throw _Problem(400, 'Enter your code.');
    }
    if (pin.isNotEmpty && code == pin) {
      _attempts = 0;
    } else if (qrToken.isNotEmpty && code == qrToken) {
      _qrToken = '';
      _qrUntil = 0;
    } else {
      final inviter = _guests.values
          .where((g) => g.invite == code && g.inviteUntil > _now)
          .firstOrNull;
      if (inviter == null) {
        if (_attempts > 0 && code.length == 6) _attempts--;
        throw _Problem(401, 'Invalid or expired code. Check the phone.');
      }
      if (inviter == old) {
        throw _Problem(409, 'Open this invitation on another device.');
      }
      inviter.invite = null;
    }
    _guests.remove(key);
    final preferredId = body['deviceId'];
    final guestId =
        old?.id ??
        (preferredId is String &&
                RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(preferredId)
            ? preferredId
            : _token());
    final token = _token();
    final name = _availableName(baseName, guestId);
    final guest = _guests[token] = _Guest(guestId, name, _now);
    response.cookies.add(
      Cookie(_cookie, token)
        ..secure = true
        ..httpOnly = true
        ..sameSite = SameSite.strict
        ..maxAge = _guestLife
        ..path = '/',
    );
    final result = _status(guest);
    if (body['trust'] != false && _trustStore != null) {
      final trustToken = _trustStore.issueClientToken(guest.id, guest.name);
      result['trust'] = {
        'hostId': hostId,
        'hostName': hostName,
        'deviceId': guest.id,
        'trustToken': trustToken,
      };
    }
    return result;
  }

  JsonMap _pairTrusted(JsonMap body, String? key, HttpResponse response) {
    final store = _trustStore;
    if (store == null) {
      throw _Problem(401, 'Trusted device reconnection is unavailable.');
    }
    final deviceId = body['deviceId'];
    final trustToken = body['trustToken'];
    if (deviceId is! String || trustToken is! String) {
      throw _Problem(400, 'Missing trusted device credentials.');
    }
    final old = _guests[key];
    if (_guests.length >= 32 && old == null) {
      throw _Problem(409, 'Session full.');
    }
    final requestedName = body['name'] is String ? _name(body['name']) : null;
    final verified = store.verifyClient(
      deviceId,
      trustToken,
      name: requestedName,
    );
    if (verified == null) {
      throw _Problem(401, 'This device is no longer trusted. Pair again.');
    }
    _guests.remove(key);
    final token = _token();
    final name = _availableName(requestedName ?? verified.name, verified.id);
    if (name != verified.name) store.renameClient(verified.id, name);
    final guest = _guests[token] = _Guest(verified.id, name, _now);
    response.cookies.add(
      Cookie(_cookie, token)
        ..secure = true
        ..httpOnly = true
        ..sameSite = SameSite.strict
        ..maxAge = _guestLife
        ..path = '/',
    );
    return _status(guest);
  }

  Future<Object?> _transfer(
    HttpRequest r,
    String owner,
    String id,
    String? action,
  ) async {
    final done = _published[id];
    final entry = done ?? _pending[id];
    if (entry != null && entry.owner != owner) {
      throw _Problem(404, 'Transfer unavailable.');
    }
    if (action == null && r.method == 'DELETE') {
      if (done != null) throw _Problem(409, 'Already sent.');
      if (entry != null) {
        await entry.closeWriter();
        await entry.file.delete();
        _pending.remove(id);
      }
      return {};
    }
    if (action == null && r.method == 'PUT') {
      final manifest = await _json(r);
      final name = _name(manifest['name'], file: true);
      final size = manifest['size'],
          hash = manifest['sha256'],
          mode = manifest['mode'];
      if (size is! int ||
          hash is! String ||
          !_digest.hasMatch(hash) ||
          ![null, 'adaptive', 'fixed'].contains(mode)) {
        throw _Problem(400, 'Invalid file details.');
      }
      if (entry == null) {
        await _reserve(id, owner, name, size, hash, _Stats(mode));
      } else if (entry.name != name ||
          entry.size != size ||
          entry.hash != hash) {
        throw _Problem(409, 'The source file changed.');
      } else if (entry.offset < size) {
        entry.stats!.checkpoint(mode);
      }
      return {'offset': entry?.offset ?? 0, 'complete': done != null};
    }
    if (entry == null || done != null) {
      throw _Problem(404, 'Transfer unavailable.');
    }
    if (r.method == 'PUT' && action == '/chunk') {
      if (r.uri.queryParameters['offset'] != entry.offset.toString()) {
        throw _Problem(409, 'Resume from the last verified offset.');
      }
      final checksum = r.headers.value('x-chunk-sha256') ?? '';
      if (!_digest.hasMatch(checksum)) {
        throw _Problem(400, 'Missing chunk hash.');
      }
      final bytes = await _read(
        r,
        min(4 * 1024 * 1024, entry.size - entry.offset),
        checksum: checksum,
      );
      final out = entry.writer ??= await entry.file.open(mode: FileMode.append);
      try {
        // Append starts at EOF. Only a failed write should leave a partial tail.
        if (await out.position() != entry.offset) {
          await out.truncate(entry.offset);
          await out.setPosition(entry.offset);
        }
        await out.writeFrom(bytes);
        // Keep the handle between chunks. Flush on a checkpoint or completion.
        final end = entry.offset + bytes.length;
        if (end == entry.size ||
            end ~/ _syncInterval != entry.offset ~/ _syncInterval) {
          await out.flush();
        }
        if (end == entry.size) await entry.closeWriter();
      } catch (_) {
        await entry.closeWriter();
        rethrow;
      }
      entry.offset += bytes.length;
      entry.stats!.acknowledge(bytes.length);
      return {'offset': entry.offset, 'complete': false};
    }
    if (r.method == 'POST' && action == '/complete') {
      if (entry.offset != entry.size) throw _Problem(409, 'Missing chunks.');
      if (await fileDigest(entry.file.path) != entry.hash) {
        entry.failed = true;
        throw _Problem(422, 'File checksum verification failed.');
      }
      _publish(entry);
      return entry.metadata;
    }
    throw _Problem(405, 'Invalid transfer action.');
  }

  Future<void> _download(HttpRequest r, _Entry entry) async {
    final response = r.response;
    response.headers
      ..contentType = ContentType.binary
      ..set('Accept-Ranges', 'bytes')
      ..set('X-Content-SHA256', entry.hash)
      ..set(
        'Content-Disposition',
        "attachment; filename*=UTF-8''${Uri.encodeComponent(entry.name)}",
      );
    int start = 0, end = entry.size;
    final range = RegExp(
      r'^bytes=(\d+)-(\d*)$',
    ).firstMatch(r.headers.value('range') ?? '');
    if (range != null) {
      start = int.tryParse(range[1]!) ?? end;
      final last = int.tryParse(range[2]!);
      if (last != null && last < end) end = last + 1;
      if (start >= end) {
        response.statusCode = 416;
        response.headers.set('Content-Range', 'bytes */${entry.size}');
        return;
      }
      response.statusCode = 206;
      response.headers.set(
        'Content-Range',
        'bytes $start-${end - 1}/${entry.size}',
      );
    }
    if (entry.borrowed) {
      var length = -1;
      try {
        length = await entry.file.length();
      } on FileSystemException {
        // Reported below.
      }
      if (length != entry.size) {
        throw _Problem(
          410,
          'The phone no longer has this file. Share it again.',
        );
      }
    }
    response.contentLength = end - start;
    if (end > start) await response.addStream(entry.file.openRead(start, end));
  }

  Future<void> _asset(String path, HttpResponse response) async {
    const types = {
      'html': 'text/html; charset=utf-8',
      'js': 'text/javascript',
      'mjs': 'text/javascript',
      'css': 'text/css',
      'svg': 'image/svg+xml',
      'woff2': 'font/woff2',
      'png': 'image/png',
    };
    final key = path == '/' ? 'index.html' : path.substring(1);
    final mime = types[key.split('.').last];
    if (mime == null || !RegExp(r'^(assets/)?[\w-]+\.\w+$').hasMatch(key)) {
      throw _Problem(404, 'Unknown asset.');
    }
    try {
      final bytes = await _loadAsset(key);
      response.headers.set('Content-Type', mime);
      response.add(bytes);
    } catch (_) {
      throw _Problem(404, 'Unknown asset.');
    }
  }
}

Future<Uint8List> _read(HttpRequest r, int limit, {String? checksum}) async {
  final length = r.contentLength;
  if (length > limit) throw _Problem(413, 'Request too large.');
  final buffer = length >= 0 ? Uint8List(length) : null;
  final parts = buffer == null ? BytesBuilder(copy: false) : null;
  var received = 0;
  await for (final bytes in r.timeout(const Duration(seconds: 30))) {
    final end = received + bytes.length;
    if (end > (buffer?.length ?? limit)) {
      throw _Problem(413, 'Request too large.');
    }
    if (buffer != null) {
      buffer.setRange(received, end, bytes);
    } else {
      parts!.add(bytes);
    }
    received = end;
  }
  if (length >= 0 && received != length) {
    throw _Problem(400, 'Interrupted request.');
  }
  final data = buffer ?? parts!.takeBytes();
  if (checksum != null &&
      (received == 0 || await chunkDigest(data) != checksum)) {
    throw _Problem(422, 'Chunk checksum verification failed.');
  }
  return data;
}

Future<JsonMap> _json(HttpRequest r) async {
  final data = jsonDecode(utf8.decode(await _read(r, 4096)));
  if (data is! JsonMap) throw _Problem(400, 'Invalid request.');
  return data;
}
