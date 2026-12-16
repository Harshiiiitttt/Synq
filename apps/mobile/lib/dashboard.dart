import 'dart:async';
import 'dart:io';
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'lan_discovery.dart';
import 'send_queue.dart';

part 'welcome.dart';
part 'workspace.dart';
part 'transfer_list.dart';

const blue = Color(0xff205bea);
const ink = Color(0xff121317);
const line = Color(0xffe7ebf1);
const muted = Color(0xff52617a);
const title = TextStyle(
  fontSize: 24,
  height: 1.25,
  fontWeight: FontWeight.w600,
  color: ink,
  letterSpacing: -.6,
);
const body = TextStyle(fontSize: 15, height: 1.45, color: muted);

String _formatCountdown(int seconds) {
  final clamped = seconds.clamp(0, 3600);
  final mins = clamped ~/ 60;
  final secs = (clamped % 60).toString().padLeft(2, '0');
  return '$mins:$secs';
}

class Dashboard extends StatelessWidget {
  const Dashboard({
    super.key,
    required this.address,
    required this.pin,
    required this.devices,
    required this.files,
    required this.busy,
    required this.start,
    required this.stop,
    required this.send,
    required this.renew,
    required this.open,
    this.error,
    this.sending,
    this.fingerprint,
    this.pinRemainingSeconds = 300,
    this.qrUrl,
    this.renewQr,
    this.isClient = false,
    this.peerTitle,
    this.localName,
    this.connectedDevices = const {},
    this.scanQr,
    this.manualConnect,
    this.openTrusted,
    this.updateVersion,
    this.openUpdate,
    this.discoveredPeers = const [],
    this.trustedHostIds = const {},
    this.onConnectPeer,
    this.savingAll = false,
    this.refresh,
    this.saveFile,
    this.saveAll,
  });

  final String? address, error, fingerprint, qrUrl, peerTitle;
  final String? localName;
  final Map<String, String> connectedDevices;
  final Widget? sending;
  final String pin;
  final int pinRemainingSeconds;
  final List<String> devices;
  final List<Map<String, dynamic>> files;
  final bool busy;
  final bool isClient;
  final bool savingAll;
  final Future<void> Function()? refresh;
  final ValueChanged<Map<String, dynamic>>? saveFile;
  final VoidCallback start, stop, send, renew;
  final VoidCallback? renewQr, scanQr, manualConnect, openTrusted, saveAll;
  final String? updateVersion;
  final VoidCallback? openUpdate;
  final ValueChanged<Map<String, dynamic>> open;
  final List<DiscoveredPeer> discoveredPeers;
  final Set<String> trustedHostIds;
  final ValueChanged<DiscoveredPeer>? onConnectPeer;

  @override
  Widget build(BuildContext context) {
    final online = address != null;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: SvgPicture.asset(
          'assets/brand.svg',
          width: 76,
          semanticsLabel: 'Synq',
        ),
        centerTitle: false,
        actions: [
          if (openUpdate != null && updateVersion != null && !online)
            IconButton(
              tooltip: 'Update available · $updateVersion',
              onPressed: openUpdate,
              icon: const Icon(Icons.system_update_alt, color: blue),
            ),
          PopupMenuButton<String>(
            tooltip: 'Session options',
            onSelected: (action) {
              switch (action) {
                case 'trusted':
                  openTrusted?.call();
                case 'verify':
                  _verify(context);
                case 'help':
                  _help(context);
                case 'stop':
                  stop();
              }
            },
            itemBuilder: (_) => [
              if (openTrusted != null)
                const PopupMenuItem(
                  value: 'trusted',
                  child: Text('Trusted devices'),
                ),
              if (online && fingerprint != null)
                const PopupMenuItem(
                  value: 'verify',
                  child: Text('Verify connection'),
                ),
              const PopupMenuItem(value: 'help', child: Text('Help')),
              if (online)
                PopupMenuItem(
                  value: 'stop',
                  enabled: !busy,
                  child: Text(isClient ? 'Disconnect' : 'End session'),
                ),
            ],
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: AnimatedSwitcher(
              duration: _motion(context),
              child: online
                  ? _Workspace(key: ValueKey(address), data: this)
                  : _Welcome(data: this),
            ),
          ),
        ),
      ),
    );
  }

  void _help(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sharing with Synq', style: title),
              SizedBox(height: 16),
              Text(
                'Start a session on one device. Connect both devices to the same router. Your PC can use Ethernet.',
                style: body,
              ),
              SizedBox(height: 14),
              Text(
                'Only active Synq hosts appear nearby. If a host is missing, scan its QR or enter its address and code. Guest Wi-Fi can block discovery.',
                style: body,
              ),
              SizedBox(height: 14),
              Text(
                'Everyone in the session can access shared files. Each file can be up to 8 GiB. Tap a file for details and save it before leaving.',
                style: body,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _verify(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Verify connection'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Open Advanced in your browser. Compare the address and SHA-256 certificate fingerprint with this phone. Proceed only if both match.',
              style: body,
            ),
            const SizedBox(height: 16),
            SelectableText(
              RegExp(
                '.{8}',
              ).allMatches(fingerprint!).map((part) => part[0]).join(' '),
              style: const TextStyle(
                fontFamily: 'monospace',
                color: ink,
                fontSize: 15,
                height: 1.55,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _FadeSlideIn extends StatelessWidget {
  const _FadeSlideIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final effective = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 280);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: effective,
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
