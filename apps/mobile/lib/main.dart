import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:file_picker/file_picker.dart';

import 'dashboard.dart';
import 'synq_theme.dart';
import 'file_digest.dart';
import 'file_preview.dart';
import 'android_updates.dart';
import 'lan_discovery.dart';
import 'peer_client.dart';
import 'phone_host.dart';
import 'qr_scanner_page.dart';
import 'send_queue.dart';
import 'smart_transfer.dart';
import 'trust_store.dart';

const _themeChannel = MethodChannel('synq/theme');
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      SynqColors(
        WidgetsBinding.instance.platformDispatcher.platformBrightness,
      ).system,
    );
  }
  if (Platform.isAndroid) {
    const channel = MethodChannel('synq/digest');
    nativeDigest = (data) async {
      final result = await channel.invokeMethod<Uint8List>('sha256', data);
      if (result == null || result.length != 32) {
        throw StateError('Invalid digest');
      }
      return result;
    };
  }
  final saved = Platform.isAndroid
      ? await _themeChannel.invokeMethod<String>('read')
      : null;
  runApp(
    SynqApp(
      initial:
          ThemeMode.values.where((m) => m.name == saved).firstOrNull ??
          ThemeMode.system,
    ),
  );
}

class SynqApp extends StatefulWidget {
  const SynqApp({super.key, this.initial = ThemeMode.system});
  final ThemeMode initial;
  @override
  State<SynqApp> createState() => _SynqAppState();
}

class _SynqAppState extends State<SynqApp> {
  late ThemeMode mode = widget.initial;
  void change(ThemeMode next) {
    setState(() => mode = next);
    if (Platform.isAndroid) {
      unawaited(_themeChannel.invokeMethod<void>('write', next.name));
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Synq',
    themeMode: mode,
    debugShowCheckedModeBanner: false,
    theme: const SynqColors(Brightness.light).theme,
    darkTheme: const SynqColors(Brightness.dark).theme,
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: context.colors.system,
      child: child!,
    ),
    home: PhoneSession(changeTheme: change),
  );
}

bool privateAddress(InternetAddress address) {
  final ip = address.rawAddress;
  return ip.length == 4 &&
      (ip[0] == 10 ||
          (ip[0] == 172 && ip[1] >= 16 && ip[1] <= 31) ||
          (ip[0] == 192 && ip[1] == 168));
}

class PhoneSession extends StatefulWidget {
  const PhoneSession({super.key, this.changeTheme});
  final ValueChanged<ThemeMode>? changeTheme;
  @override
  State<PhoneSession> createState() => _PhoneSessionState();
}

class _PhoneSessionState extends State<PhoneSession> {
  String deviceName = Platform.isIOS ? 'iPhone' : 'Android phone';
  static const _sharing = MethodChannel('synq/sharing');
  static const _links = MethodChannel('synq/links');
  static const _updates = MethodChannel('synq/updates');

  AndroidUpdate? _update;

  Future<void> _stopBackgroundSharing() async {
    if (Platform.isAndroid) {
      try {
        await _sharing.invokeMethod<void>('stop');
      } catch (_) {}
    }
  }

  Directory? appStorageDir;
  TrustStore? trustStore;
  LanDiscovery? discovery;
  List<DiscoveredPeer> discoveredPeers = [];

  PhoneHost? host;
  PeerClient? client;
  FilePreviews previews = FilePreviews();
  Timer? timer;
  String? error;
  bool busy = false;
  bool savingAll = false;
  double progress = 0;
  bool preparing = true;
  double sendBytesPerSec = 0;
  int? sendRemainingSeconds;
  Future<Object?>? sendingImage;
  List<String> queue = [];
  int current = 0;
  bool cancelled = false;
  final pause = TransferPause();
  final sendClock = Stopwatch();

  Future<void> _clearPickerTempFiles() async {
    if (!Platform.isAndroid) return;
    try {
      await FilePicker.clearTemporaryFiles();
    } on PlatformException {
      // The Android cache can also be reclaimed by the system.
    }
  }

  String _describeShareError(Object err) {
    if (err is FileSystemException) {
      final code = err.osError?.errorCode;
      final msg = '${err.message} ${err.osError?.message ?? ''}'.toLowerCase();
      if (code == 28 || code == 112 || msg.contains('no space')) {
        return 'Phone storage is full. Free up space on this phone and try again.';
      }
      return 'Could not read the selected file on this phone.';
    }
    if (err is PeerClientException) {
      if (err.statusCode == 507) {
        return 'The receiving device does not have enough free storage.';
      }
      if (err.message.isNotEmpty) return err.message;
    }
    if (err is SocketException || err is TimeoutException) {
      return 'Connection lost. Check that both devices are on the same Wi-Fi.';
    }
    if (err is PlatformException) {
      final msg = '${err.code} ${err.message ?? ''}'.toLowerCase();
      if (msg.contains('space') ||
          msg.contains('storage') ||
          msg.contains('enospc')) {
        return 'Phone storage is full. Free up space on this phone and try again.';
      }
    }
    final text = err.toString().trim();
    if (text.isNotEmpty &&
        !text.startsWith('Instance of') &&
        text.length < 140) {
      return text;
    }
    return 'Could not share. Check your Wi-Fi connection and file size.';
  }

  String _mimeTypeFor(String name) {
    return switch (name.split('.').last.toLowerCase()) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'heic' => 'image/heic',
      'svg' => 'image/svg+xml',
      'mp4' => 'video/mp4',
      'mov' => 'video/quicktime',
      'mkv' => 'video/x-matroska',
      'webm' => 'video/webm',
      'mp3' => 'audio/mpeg',
      'wav' => 'audio/wav',
      'm4a' => 'audio/mp4',
      'pdf' => 'application/pdf',
      'txt' || 'md' => 'text/plain',
      'zip' => 'application/zip',
      'json' => 'application/json',
      _ => 'application/octet-stream',
    };
  }

  @override
  void initState() {
    super.initState();
    unawaited(_initServices());
    if (Platform.isAndroid) unawaited(_checkUpdate());
  }

  Future<void> _checkUpdate() async {
    try {
      final info = await _updates.invokeMapMethod<String, String>('installed');
      final version = info?['version'];
      if (version == null) return;
      final update = await checkAndroidUpdate(version, info?['abi'] ?? '');
      if (mounted && update != null) setState(() => _update = update);
    } on PlatformException {
      // Updates are optional and independent of the sharing session.
    }
  }

  Future<void> _openUpdate(Uri url) async {
    try {
      await _updates.invokeMethod<void>('open', url.toString());
    } on PlatformException {
      notify('Could not open the update download.');
    }
  }

  Future<void> _initServices() async {
    Directory baseDir = Directory.systemTemp;
    try {
      final path = await _sharing.invokeMethod<String>('storageDir');
      if (path != null && path.isNotEmpty) baseDir = Directory(path);
    } catch (_) {
      // Fallback to systemTemp on platforms without custom channel implementation.
    }
    try {
      final model = await _sharing.invokeMethod<String>('deviceName');
      if (model != null &&
          model.trim().isNotEmpty &&
          model.length <= 40 &&
          !RegExp(r'[\x00-\x1f\x7f]').hasMatch(model)) {
        deviceName = model.trim();
      }
    } on MissingPluginException {
      // Other platforms use the device type.
    } on PlatformException {
      // Model unavailable.
    }
    appStorageDir = baseDir;
    // Clean up any leftover temporary session folders from a previous crash.
    final staleSessions = Directory(
      '${baseDir.path}${Platform.pathSeparator}synq_sessions',
    );
    try {
      if (await staleSessions.exists()) {
        await staleSessions.delete(recursive: true);
      }
    } catch (_) {}
    await _clearPickerTempFiles();
    final store = await TrustStore.open(
      file: File('${baseDir.path}${Platform.pathSeparator}synq_trust.json'),
    );
    final lan = LanDiscovery(
      selfId: store.hostId,
      onChanged: (peers) {
        if (mounted) setState(() => discoveredPeers = peers);
      },
    );
    await lan.start();
    if (!mounted) {
      lan.stop();
      return;
    }
    setState(() {
      trustStore = store;
      discovery = lan;
      discoveredPeers = lan.peers;
    });
    _links.setMethodCallHandler((call) async {
      if (call.method == 'openLink' && call.arguments is String) {
        await _handleIncomingLink(call.arguments as String);
      }
    });
    try {
      final initial = await _links.invokeMethod<String>('initialLink');
      if (initial != null && initial.isNotEmpty) {
        await _handleIncomingLink(initial);
      }
    } catch (_) {}
  }

  Future<void> _handleIncomingLink(String raw) async {
    if (!mounted || host != null || client != null || busy) return;
    final parsed = ParsedPairingLink.parse(raw);
    if (parsed == null || parsed.code == null) return;
    await _connectWithQrRaw(raw);
  }

  @override
  void dispose() {
    pause.resume();
    _messageTimer?.cancel();
    timer?.cancel();
    discovery?.stop();
    unawaited(host?.close());
    unawaited(client?.close());
    if (host != null) unawaited(_stopBackgroundSharing());
    super.dispose();
  }

  Timer? _messageTimer;
  void notify(String message) {
    if (!mounted) return;
    _messageTimer?.cancel();
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearMaterialBanners()
      ..showMaterialBanner(
        MaterialBanner(
          content: Text(message),
          actions: [
            IconButton(
              tooltip: 'Dismiss',
              onPressed: messenger.hideCurrentMaterialBanner,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      );
    _messageTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) messenger.hideCurrentMaterialBanner();
    });
  }

  Future<void> start() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      final addresses = {
        for (final network in interfaces)
          for (final ip in network.addresses)
            if (privateAddress(ip)) ip: network.name,
      };
      if (!mounted) return;
      if (addresses.isEmpty) {
        setState(() => error = 'Join a private Wi-Fi network, then try again.');
        return;
      }
      final address = addresses.length == 1
          ? addresses.keys.first
          : await showDialog<InternetAddress>(
              context: context,
              builder: (ctx) => SimpleDialog(
                title: const Text('Choose the network your computer uses'),
                children: [
                  for (final entry in addresses.entries)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, entry.key),
                      child: Text('${entry.value} · ${entry.key.address}'),
                    ),
                ],
              ),
            );
      if (!mounted || address == null) return;
      final server = await PhoneHost.start(
        address: address,
        loadAsset: (path) async {
          final data = await rootBundle.load('web_client/$path');
          return data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
        },
        deviceName: deviceName,
        trustStore: trustStore,
        discovery: discovery,
        storageRoot: appStorageDir == null
            ? null
            : Directory(
                '${appStorageDir!.path}${Platform.pathSeparator}synq_sessions',
              ),
      );
      try {
        if (Platform.isAndroid && mounted) {
          await _sharing
              .invokeMethod<void>('start')
              .timeout(const Duration(seconds: 8));
        }
      } catch (_) {
        await server.close();
        await _stopBackgroundSharing();
        rethrow;
      }
      if (!mounted) {
        await server.close();
        await _stopBackgroundSharing();
        return;
      }
      discovery?.setAdvertising(
        origin: server.origin,
        name: server.hostName,
        fingerprint: server.fingerprint,
      );
      setState(() => host = server);
      var last = '';
      final announced = <String>{};
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        final devices = server.connectedGuests;
        final signature =
            '${server.pin}|${server.pinRemainingSeconds}|${server.qrToken}|$devices|${server.fileCount}|${server.incoming}';
        if (signature != last && mounted) {
          final added = devices.entries
              .where((device) => announced.add(device.key))
              .toList();
          if (added.isNotEmpty) {
            unawaited(HapticFeedback.lightImpact());
            notify('${added.first.value} connected');
          }
          last = signature;
          setState(() {});
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Could not start Synq. Check local network access and Wi-Fi.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _startClientSession(PeerClient peer) async {
    timer?.cancel();
    setState(() {
      client = peer;
      error = null;
    });
    unawaited(HapticFeedback.lightImpact());
    notify('Connected to ${peer.hostName}');
    var failures = 0;
    timer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final active = client;
      if (active == null || !mounted) return;
      try {
        await active.refresh();
        failures = 0;
        if (mounted) setState(() {});
      } catch (_) {
        failures++;
        if (failures >= 3 && mounted) {
          notify('Connection to ${active.hostName} was lost.');
          await _disconnectClient();
        }
      }
    });
  }

  Future<void> _connectWithQrRaw(String raw) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final peer = await PeerClient.pairWithQr(
        raw,
        deviceName: deviceName,
        trustStore: trustStore,
      );
      if (!mounted) {
        await peer.close();
        return;
      }
      await _startClientSession(peer);
    } catch (err) {
      if (mounted) {
        setState(() => error = err.toString());
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> scanQr() async {
    if (busy) return;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final scanned = await Navigator.of(context).push<String>(
      PageRouteBuilder<String>(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const QrScannerPage(),
        transitionDuration: reduced
            ? Duration.zero
            : const Duration(milliseconds: 260),
        reverseTransitionDuration: reduced
            ? Duration.zero
            : const Duration(milliseconds: 220),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.08),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
    if (!mounted || scanned == null || scanned.isEmpty) return;
    await _connectWithQrRaw(scanned);
  }

  Future<void> connectPeer(DiscoveredPeer peer) async {
    if (busy) return;
    final trusted = trustStore?.trustedHostFor(peer.id);
    if (trusted != null) {
      setState(() {
        busy = true;
        error = null;
      });
      try {
        final connected = await PeerClient.pairTrusted(
          trusted,
          originOverride: peer.origin,
          fingerprintOverride: peer.fingerprint,
          deviceName: deviceName,
          trustStore: trustStore,
        );
        if (!mounted) {
          await connected.close();
          return;
        }
        await _startClientSession(connected);
        return;
      } catch (_) {
        // Fall through to 6-digit code prompt if trust was revoked on host.
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }
    if (!mounted) return;
    final code = await _promptPinDialog(peer.name);
    if (!mounted || code == null || code.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final connected = await PeerClient.pairWithCode(
        origin: peer.origin,
        code: code,
        fingerprint: peer.fingerprint,
        deviceName: deviceName,
        trustStore: trustStore,
      );
      if (!mounted) {
        await connected.close();
        return;
      }
      await _startClientSession(connected);
    } catch (err) {
      if (mounted) setState(() => error = err.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> _promptPinDialog(String peerName) async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('Pair with $peerName'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          maxLength: 7,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '6-digit code',
            hintText: '123 456',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              controller.text.replaceAll(RegExp(r'\s+'), ''),
            ),
            child: const Text('Connect'),
          ),
        ],
      ),
    );
  }

  Future<void> manualConnect() async {
    if (busy) return;
    final addressCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final result = await showDialog<({String address, String code})>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Code or link'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: addressCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Host URL or invitation link',
                hintText: 'http://192.168.1.10:54321',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: codeCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '6-digit code',
                helperText: 'Skip this for an invitation link.',
                helperMaxLines: 3,
                hintText: '123 456',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, (
              address: addressCtrl.text.trim(),
              code: codeCtrl.text.replaceAll(RegExp(r'\s+'), ''),
            )),
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    if (!mounted || result == null || result.address.isEmpty) return;
    final parsed = ParsedPairingLink.parse(result.address);
    if (parsed != null && parsed.code != null) {
      await _connectWithQrRaw(result.address);
      return;
    }
    if (parsed == null || result.code.isEmpty) {
      setState(() => error = 'Enter a valid host address and 6-digit code.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final connected = await PeerClient.pairWithCode(
        origin: parsed.origin,
        code: result.code,
        fingerprint: parsed.fingerprint,
        deviceName: deviceName,
        trustStore: trustStore,
      );
      if (!mounted) {
        await connected.close();
        return;
      }
      await _startClientSession(connected);
    } catch (err) {
      if (mounted) setState(() => error = err.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> _editLabel(BuildContext context, Map<String, dynamic> item) {
    var label = item['label'] as String? ?? '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Device label'),
        content: TextFormField(
          initialValue: label,
          autofocus: true,
          maxLength: 40,
          decoration: InputDecoration(
            hintText: item['name'] as String,
            helperText: 'Only shown in this list',
          ),
          onChanged: (value) => label = value,
          onFieldSubmitted: (value) => Navigator.pop(ctx, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, label),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> openTrusted() async {
    final store = trustStore;
    if (store == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final hosts = store.listTrustedHosts();
          final clients = store.listClients();
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                const Text('Trusted devices', style: title),
                const SizedBox(height: 6),
                const Text(
                  'Previously paired devices reconnect without a code or QR.',
                  style: body,
                ),
                const SizedBox(height: 16),
                if (hosts.isEmpty && clients.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('No trusted devices saved yet.', style: body),
                  ),
                if (hosts.isNotEmpty) ...[
                  const Text(
                    'Hosts you connect to',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  for (final item in hosts)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.verified_user_outlined,
                        color: blue,
                      ),
                      title: Text(item.hostName),
                      subtitle: Text(
                        item.origin.replaceFirst(RegExp(r'^https?://'), ''),
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () {
                          store.removeTrustedHost(item.hostId);
                          setSheetState(() {});
                          if (mounted) setState(() {});
                        },
                      ),
                      onTap: host != null || client != null
                          ? null
                          : () async {
                              Navigator.pop(ctx);
                              setState(() {
                                busy = true;
                                error = null;
                              });
                              try {
                                final connected = await PeerClient.pairTrusted(
                                  item,
                                  deviceName: deviceName,
                                  trustStore: store,
                                );
                                if (mounted) {
                                  await _startClientSession(connected);
                                }
                              } catch (err) {
                                if (mounted) {
                                  setState(() => error = err.toString());
                                }
                              } finally {
                                if (mounted) setState(() => busy = false);
                              }
                            },
                    ),
                ],
                if (clients.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Trusted on this phone · Tap to label',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  for (final item in clients)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        RegExp(
                              'phone|android|pixel|galaxy|nothing',
                              caseSensitive: false,
                            ).hasMatch(item['name'] as String)
                            ? Icons.smartphone
                            : (item['name'] as String).contains('iPad')
                            ? Icons.tablet_mac
                            : Icons.devices_rounded,
                        color: blue,
                      ),
                      title: Text((item['label'] ?? item['name']) as String),
                      onTap: () async {
                        final label = await _editLabel(ctx, item);
                        if (label == null || !ctx.mounted) return;
                        store.labelClient(item['id'] as String, label);
                        setSheetState(() {});
                      },
                      subtitle: Text(_lastSeen(ctx, item['lastSeen'] as num?)),
                      trailing: IconButton(
                        tooltip: 'Revoke',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () {
                          store.revokeClient(item['id'] as String);
                          setSheetState(() {});
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  String _lastSeen(BuildContext context, num? seconds) {
    if (seconds == null || seconds <= 0) return 'Trusted device';
    final time = DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round());
    final local = MaterialLocalizations.of(context);
    return 'Last seen ${local.formatShortDate(time)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
  }

  Future<void> _disconnectClient() async {
    final active = client;
    if (active == null) return;
    cancelled = true;
    pause.resume();
    timer?.cancel();
    setState(() {
      client = null;
      previews = FilePreviews();
      busy = true;
    });
    try {
      await active.close();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> stop() async {
    if (client != null) {
      await _disconnectClient();
      return;
    }
    final server = host;
    if (server == null || busy) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('End this session?'),
        content: const Text(
          'Connected devices will disconnect and temporary files will be removed. Save any files you need first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Keep open'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('End session'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    timer?.cancel();
    discovery?.setAdvertising(origin: null);
    setState(() {
      host = null;
      previews = FilePreviews();
      busy = true;
    });
    try {
      await server.close();
    } catch (_) {
      notify('Could not finish cleaning temporary files.');
    } finally {
      await _clearPickerTempFiles();
      await _stopBackgroundSharing();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _refreshNearby() async {
    final lan = discovery;
    if (lan == null) return;
    if (!lan.isRunning) await lan.start();
    // Collect one round of announcements from active hosts.
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => discoveredPeers = lan.peers);
  }

  Future<void> send() async {
    final server = host;
    final peer = client;
    if ((server == null && peer == null) || busy) return;
    setState(() {
      busy = true;
      cancelled = false;
    });
    try {
      final picked = await FilePicker.pickFiles();
      if (!mounted || picked.isEmpty) return;
      final batch = picked.length == 1
          ? picked
          : await reviewQueue(context, picked);
      if (!mounted || batch == null || batch.isEmpty) return;
      setState(() {
        queue = [for (final file in batch) file.name];
        current = 0;
        progress = 0;
        sendBytesPerSec = 0;
        sendRemainingSeconds = null;
      });
      final failed = <String>[];
      String? firstError;
      int sent = 0;
      for (final (index, item) in batch.indexed) {
        if (!mounted || cancelled) break;
        setState(() {
          current = index;
          sendingImage = item.path == null
              ? null
              : previews.prepareImage(File(item.path!), item.name);
          preparing = true;
          progress = 0;
          sendBytesPerSec = 0;
          sendRemainingSeconds = null;
        });
        if (server != null && server.devices.isEmpty) {
          notify('Device disconnected. $sent of ${batch.length} shared.');
          return;
        }
        try {
          final path = item.path;
          if (path == null) throw StateError('File unavailable');
          final file = File(path);
          final size = await file.length();
          final clock = Stopwatch()..start();
          final totalClock = sendClock..reset();
          if (!pause.paused) totalClock.start();
          void onProgress(int copied, {bool hashing = true}) {
            if (!mounted || size == 0) return;
            if (preparing == hashing &&
                clock.elapsedMilliseconds < 120 &&
                copied < size) {
              return;
            }
            clock.reset();
            final elapsedSec = totalClock.elapsedMilliseconds / 1000.0;
            final speed = elapsedSec > 0.05 ? copied / elapsedSec : 0.0;
            final eta = speed > 0 && copied < size
                ? ((size - copied) / speed).ceil()
                : null;
            setState(() {
              preparing = hashing;
              progress = (copied / size).clamp(0, 1).toDouble();
              sendBytesPerSec = speed;
              sendRemainingSeconds = eta;
            });
            if (hashing && copied == size) totalClock.reset();
          }

          if (server != null) {
            await server.share(
              file,
              item.name,
              onProgress,
              pause: pause,
              cancelled: () => cancelled || !mounted,
            );
          } else if (peer != null) {
            final digest = await peer.upload(
              file,
              item.name,
              (bytes) => onProgress(bytes, hashing: false),
              onPreparing: onProgress,
              pause: pause,
              cancelled: () => cancelled || !mounted,
            );
            if (mounted && peer == client) {
              await previews.remember(
                file,
                item.name,
                digest,
                prepared: sendingImage,
              );
              await peer.refresh();
            }
          }
          sent++;
          if (mounted) {
            setState(() {
              progress = 1;
              sendRemainingSeconds = 0;
            });
          }
        } catch (err) {
          if (!cancelled) {
            failed.add(item.name);
            firstError ??= _describeShareError(err);
          }
        }
      }
      if (!mounted) return;
      if (cancelled) {
        notify('Cancelled. $sent of ${batch.length} shared.');
      } else if (failed.isNotEmpty) {
        final summary = sent == 0 && batch.length == 1 && firstError != null
            ? firstError
            : '$sent of ${batch.length} shared. Failed: ${failed.first}${failed.length > 1 ? ' and ${failed.length - 1} more' : ''}${firstError != null ? ' — $firstError' : ''}';
        notify(summary);
      } else {
        unawaited(HapticFeedback.lightImpact());
        if (!MediaQuery.disableAnimationsOf(context)) {
          await Future<void>.delayed(const Duration(milliseconds: 420));
        }
        notify(
          sent == 1
              ? 'File ready to download.'
              : '$sent files ready to download.',
        );
      }
    } catch (err) {
      notify(_describeShareError(err));
    } finally {
      pause.resume();
      sendClock.stop();
      // Keep picked cache files alive while this phone is hosting, since
      // PhoneHost.share() streams directly from them without duplicating.
      if (host == null) {
        await _clearPickerTempFiles();
      }
      if (mounted) {
        setState(() {
          busy = false;
          progress = 0;
          sendBytesPerSec = 0;
          sendRemainingSeconds = null;
          sendingImage = null;
          queue = [];
        });
      }
    }
  }

  Future<void> _saveFile(Map<String, dynamic> file) async {
    final server = host;
    final peer = client;
    if (savingAll ||
        file['isOwn'] == true ||
        (server == null && peer == null)) {
      return;
    }
    final id = file['id'] as String;
    final name = file['name'] as String;
    setState(() => savingAll = true);
    File? temp;
    try {
      final source = server != null
          ? server.fileFor(id)
          : (temp = await peer!.downloadToTemp(id, name));
      if (!mounted) return;
      final path = await FlutterFileDialog.saveFile(
        params: SaveFileDialogParams(
          sourceFilePath: source.path,
          fileName: name,
          localOnly: true,
        ),
      );
      if (mounted && path != null) {
        unawaited(HapticFeedback.lightImpact());
        notify('File saved.');
      }
    } finally {
      if (temp != null) {
        try {
          await temp.parent.delete(recursive: true);
        } catch (_) {}
      }
      if (mounted) setState(() => savingAll = false);
    }
  }

  void open(Map<String, dynamic> file) {
    final server = host;
    if (server == null && client == null) return;
    final id = file['id'] as String;
    showSmartTransfer(
      context,
      file: file,
      stats: server?.stats(id) ?? Future.value(null),
      preview: previews.build(file, server?.fileFor, client),
      isClient: client != null,
      updates: file.containsKey('verifiedBytes')
          ? server?.watchUpload(id)
          : null,
      save: file['isOwn'] == true || file['failed'] == true
          ? null
          : () => _saveFile(file),
    );
  }

  Future<void> saveAll([Set<String>? ids]) async {
    final server = host;
    final peer = client;
    if ((server == null && peer == null) || savingAll) return;
    final allFiles = server != null ? server.files : [...?peer?.files];
    final receivable = [
      for (final file in allFiles)
        if ((ids == null || ids.contains(file['id'])) &&
            file['isOwn'] != true &&
            !file.containsKey('verifiedBytes') &&
            file['failed'] != true)
          file,
    ];
    if (receivable.isEmpty) return;

    setState(() => savingAll = true);
    int saved = 0;
    try {
      DirectoryLocation? folder;
      bool canPickFolder = false;
      try {
        canPickFolder = await FlutterFileDialog.isPickDirectorySupported();
      } catch (_) {
        canPickFolder = false;
      }
      if (canPickFolder) {
        folder = await FlutterFileDialog.pickDirectory();
        if (folder == null || !mounted) return;
      }

      const maxInMemoryBytes = 64 * 1024 * 1024;
      for (final file in receivable) {
        if (!mounted) break;
        final id = file['id'] as String;
        final name = file['name'] as String;
        File? tempToDelete;
        try {
          File source;
          if (server != null) {
            source = server.fileFor(id);
          } else {
            source = await peer!.downloadToTemp(id, name);
            tempToDelete = source;
          }
          final size = await source.length();
          if (folder != null && size <= maxInMemoryBytes) {
            final bytes = await source.readAsBytes();
            final savedPath = await FlutterFileDialog.saveFileToDirectory(
              directory: folder,
              data: bytes,
              fileName: name,
              mimeType: _mimeTypeFor(name),
              replace: false,
            );
            if (savedPath != null) saved++;
          } else {
            final savedPath = await FlutterFileDialog.saveFile(
              params: SaveFileDialogParams(
                sourceFilePath: source.path,
                fileName: name,
                localOnly: true,
              ),
            );
            if (savedPath != null) saved++;
          }
        } catch (_) {
          // Continue saving remaining files in the batch.
        } finally {
          if (tempToDelete != null) {
            try {
              await tempToDelete.parent.delete(recursive: true);
            } catch (_) {}
          }
        }
      }
      if (!mounted) return;
      if (saved == receivable.length) {
        unawaited(HapticFeedback.lightImpact());
        notify(saved == 1 ? 'Saved 1 file.' : 'Saved all $saved files.');
      } else if (saved > 0) {
        notify('Saved $saved of ${receivable.length} files.');
      } else {
        notify('Could not save files. Check free storage on this phone.');
      }
    } catch (err) {
      if (mounted) notify(_describeShareError(err));
    } finally {
      if (mounted) setState(() => savingAll = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final server = host;
    final peer = client;
    final trustedIds = {
      for (final item in trustStore?.listTrustedHosts() ?? <TrustedHost>[])
        item.hostId,
    };
    return PopScope(
      canPop: server == null && peer == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) stop();
      },
      child: Dashboard(
        changeTheme: widget.changeTheme,
        address: server?.origin ?? peer?.origin,
        pin: server?.pin ?? '',
        pinRemainingSeconds: server?.pinRemainingSeconds ?? 0,
        qrUrl: server?.qrUrl,
        renewQr: server == null ? null : () => setState(() => server.renewQr()),
        isClient: peer != null,
        peerTitle: peer?.hostName,
        localName: server?.hostName ?? peer?.localName,
        connectedDevices:
            server?.connectedGuests ?? peer?.connectedDevices ?? const {},
        devices: server?.devices ?? peer?.devices ?? [],
        files: server != null
            ? [...server.incoming, ...server.files.reversed]
            : [...?peer?.files],
        busy: busy,
        fingerprint: server?.fingerprint,
        discoveredPeers: discoveredPeers,
        trustedHostIds: trustedIds,
        onConnectPeer: connectPeer,
        scanQr: scanQr,
        manualConnect: manualConnect,
        openTrusted: trustStore == null ? null : openTrusted,
        updateVersion: _update?.version,
        openUpdate: _update == null
            ? null
            : () => _openUpdate(_update!.download),
        sending: queue.isEmpty
            ? null
            : SendProgress(
                names: queue,
                thumbnail: previews.sendingThumbnail(sendingImage),
                index: current,
                fraction: progress,
                preparing: preparing,
                bytesPerSec: sendBytesPerSec,
                remainingSeconds: sendRemainingSeconds,
                paused: pause.paused,
                togglePause: () => setState(() {
                  if (pause.paused) {
                    pause.resume();
                    sendClock.start();
                  } else {
                    pause.pause();
                    sendClock.stop();
                  }
                }),
                cancel: () => setState(() {
                  cancelled = true;
                  pause.resume();
                }),
              ),
        refresh: _refreshNearby,
        saveFile: (file) async {
          try {
            await _saveFile(file);
          } catch (_) {
            if (mounted) {
              notify(
                'Could not save the file. Check the connection and free space.',
              );
            }
          }
        },
        savingAll: savingAll,
        saveAll: saveAll,
        saveSelection: saveAll,
        thumbnail: (file) => previews.thumbnail(file, server?.fileFor, peer),
        error: error,
        start: start,
        stop: stop,
        send: send,
        open: open,
        renew: () => setState(() => server?.renewPin()),
      ),
    );
  }
}
