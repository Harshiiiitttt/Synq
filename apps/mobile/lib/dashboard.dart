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

const blue = Color(0xff205bea);
const ink = Color(0xff131b2c);
const line = Color(0xffe0e7f1);
const muted = Color(0xff52617a);
const title = TextStyle(
  fontSize: 22,
  height: 1.25,
  fontWeight: FontWeight.w700,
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
        toolbarHeight: 66,
        title: SvgPicture.asset(
          'assets/brand.svg',
          width: 74,
          semanticsLabel: 'Synq',
        ),
        centerTitle: false,
        actions: [
          if (openTrusted != null)
            IconButton(
              tooltip: 'Trusted devices',
              onPressed: openTrusted,
              icon: const Icon(Icons.verified_user_outlined, color: muted),
            ),
          if (online && fingerprint != null && !isClient)
            IconButton(
              tooltip: 'Verify connection',
              onPressed: () => _verify(context),
              icon: const Icon(Icons.lock_outline_rounded, color: blue),
            ),
          if (online)
            IconButton(
              tooltip: isClient ? 'Disconnect' : 'End session',
              icon: const Icon(Icons.power_settings_new_rounded),
              onPressed: busy ? null : stop,
            ),
          const SizedBox(width: 12),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: line),
        ),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, bounds) {
            final split =
                bounds.maxWidth >= 720 &&
                MediaQuery.textScalerOf(context).scale(16) <= 22;
            final connection = isClient
                ? _clientConnection(context)
                : _connection(context);
            final transfers = _transfers(context);
            final disableMotion = MediaQuery.disableAnimationsOf(context);
            final viewKey = !online
                ? 'welcome'
                : isClient
                ? 'client'
                : 'host';
            return SingleChildScrollView(
              padding: EdgeInsets.all(bounds.maxWidth < 360 ? 14 : 22),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: split && online ? 1100 : 540,
                  ),
                  child: AnimatedSwitcher(
                    duration: Duration(milliseconds: disableMotion ? 0 : 360),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: (currentChild, previousChildren) => Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        ...previousChildren,
                        ?currentChild,
                      ],
                    ),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(
                          begin: 0.96,
                          end: 1.0,
                        ).animate(animation),
                        alignment: Alignment.topCenter,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.035),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey(viewKey),
                      child: !online
                          ? _welcome(context)
                          : split
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 4, child: connection),
                                const SizedBox(width: 30),
                                Expanded(flex: 5, child: transfers),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                connection,
                                const SizedBox(height: 26),
                                transfers,
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _welcome(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (updateVersion != null && openUpdate != null) ...[
          OutlinedButton.icon(
            onPressed: openUpdate,
            icon: const Icon(Icons.system_update_alt_rounded),
            label: Text(
              'Update available · $updateVersion',
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 12),
        ],
        _WelcomeActions(
          busy: busy,
          start: start,
          scan: scanQr,
          manual: manualConnect,
        ),
        if (discoveredPeers.isNotEmpty) ...[
          const SizedBox(height: 18),
          _FadeSlideIn(
            offset: const Offset(0, 10),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xfff6f9ff),
                border: Border.all(color: const Color(0xffd6e4fc)),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      _RadarPulse(
                        size: 30,
                        icon: Icons.wifi_rounded,
                        iconSize: 16,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Nearby on Wi-Fi',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final peer in discoveredPeers) ...[
                    _TapScale(
                      onTap: busy || onConnectPeer == null
                          ? () {}
                          : () {
                              unawaited(HapticFeedback.selectionClick());
                              onConnectPeer!(peer);
                            },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: trustedHostIds.contains(peer.id)
                                ? const Color(0xffbce8d8)
                                : line,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x0a143c96),
                              blurRadius: 10,
                              offset: Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: trustedHostIds.contains(peer.id)
                                    ? const Color(0xffe7f9f2)
                                    : const Color(0xffeef4ff),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                peer.platform == 'android' ||
                                        peer.platform == 'ios'
                                    ? Icons.smartphone_rounded
                                    : Icons.laptop_mac_rounded,
                                color: trustedHostIds.contains(peer.id)
                                    ? const Color(0xff087458)
                                    : blue,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    peer.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    trustedHostIds.contains(peer.id)
                                        ? 'Trusted · Tap to reconnect'
                                        : '${peer.platform} · Tap to pair',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: trustedHostIds.contains(peer.id)
                                          ? const Color(0xff087458)
                                          : muted,
                                      fontWeight:
                                          trustedHostIds.contains(peer.id)
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: trustedHostIds.contains(peer.id)
                                    ? const Color(0xffe3f8f0)
                                    : const Color(0xffedf4ff),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                trustedHostIds.contains(peer.id)
                                    ? 'Connect'
                                    : 'Pair',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: trustedHostIds.contains(peer.id)
                                      ? const Color(0xff087458)
                                      : blue,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (peer != discoveredPeers.last) const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
        ],
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text(error!, style: const TextStyle(color: Colors.red)),
          ),
        const SizedBox(height: 20),
        const _Hint(
          Icons.wifi_rounded,
          'Connect both devices to the same network.',
        ),
        const SizedBox(height: 12),
        _Hint(
          Icons.phone_android_rounded,
          Platform.isAndroid
              ? 'Sharing stays active with the screen off.'
              : 'Keep Synq open while sharing.',
        ),
      ],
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
              'In the browser’s certificate viewer, compare the certificate SHA-256 fingerprint with this one. Continue only if every digit matches.',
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

  Widget _clientConnection(BuildContext context) {
    final hostLabel = peerTitle ?? 'Connected host';
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xfff3f8ff), Color(0xffe5efff)],
        ),
        border: Border.all(color: const Color(0xffcfe0ff)),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x121d56d8),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ConnectionStatusPill(
            connected: true,
            label: 'Connected to $hostLabel · Local Wi-Fi',
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xffd7e5ff)),
                ),
                child: const Icon(Icons.devices_rounded, color: blue, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hostLabel,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    Text(
                      devices.isEmpty
                          ? 'Connected'
                          : 'In session · ${devices.join(', ')}',
                      style: const TextStyle(
                        color: Color(0xff087458),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: busy ? null : send,
            icon: const Icon(Icons.add_rounded),
            label: Text(
              busy
                  ? (sending == null ? 'Selecting files…' : 'Sending…')
                  : 'Choose files',
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Files are transferred directly over your local Wi-Fi.',
            style: body,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _connection(BuildContext context) {
    final hasQr = qrUrl != null && qrUrl!.isNotEmpty;
    final disableMotion = MediaQuery.disableAnimationsOf(context);
    final peerSummary = devices.length == 1
        ? 'Connected to ${devices.first} · Local Wi-Fi'
        : 'Connected to ${devices.length} devices · Local Wi-Fi';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSwitcher(
          duration: Duration(milliseconds: disableMotion ? 0 : 280),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
              child: child,
            ),
          ),
          child: devices.isEmpty
              ? Container(
                  key: const ValueKey('waiting-radar'),
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xfff4f8ff), Color(0xffe9f1ff)],
                    ),
                    border: Border.all(color: const Color(0xffd2e2ff)),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    children: [
                      _RadarPulse(
                        size: 46,
                        icon: Icons.devices_rounded,
                        iconSize: 22,
                      ),
                      SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Waiting for a device…',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Local Wi-Fi · Scan QR or enter code below',
                              style: TextStyle(fontSize: 13, color: muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : Padding(
                  key: ValueKey('connected-pill-${devices.length}'),
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _ConnectionStatusPill(
                    connected: true,
                    label: peerSummary,
                  ),
                ),
        ),
        if (devices.isNotEmpty) ...[
          _FadeSlideIn(
            key: ValueKey('connected-${devices.length}'),
            child: Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xfff3f8ff), Color(0xffe5efff)],
                ),
                border: Border.all(color: const Color(0xffcfe0ff)),
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x121d56d8),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final name in devices)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xffd7e5ff),
                              ),
                            ),
                            child: Icon(
                              name.toLowerCase().contains('phone') ||
                                      name.toLowerCase().contains('android')
                                  ? Icons.smartphone_rounded
                                  : Icons.laptop_mac_rounded,
                              color: blue,
                              size: 26,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: ink,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xffe3f8f0),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.circle,
                                        size: 7,
                                        color: Color(0xff10b77f),
                                      ),
                                      SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          'Connected',
                                          style: TextStyle(
                                            color: Color(0xff087458),
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: busy ? null : send,
                    icon: const Icon(Icons.add_rounded),
                    label: Text(
                      busy
                          ? (sending == null ? 'Selecting files…' : 'Sharing…')
                          : 'Choose files',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Shared over local Wi-Fi · Up to 8 GiB per file',
                    style: body,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        _CollapsiblePairing(
          deviceCount: devices.length,
          hasPin: pin.isNotEmpty,
          hasQr: hasQr,
          onRenewPin: renew,
          onRenewQr: renewQr,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xfff1f6ff),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      devices.isEmpty
                          ? 'Pair a phone or computer'
                          : 'Pair another device',
                      style: title,
                    ),
                    if (fingerprint != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(top: 12, bottom: 6),
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: line),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.info_outline, color: blue, size: 19),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Before you open the link',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Your browser may say “Not private” because it can’t verify this phone’s temporary certificate. Synq shares files over your local network without cloud storage.',
                              style: body,
                            ),
                            const SizedBox(height: 10),
                            for (final step in const [
                              (
                                '1',
                                'Open Advanced and check the address and certificate fingerprint against this phone.',
                              ),
                              (
                                '2',
                                'Choose Proceed only if both match. If you can’t check, use the Synq app to scan instead.',
                              ),
                            ])
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    CircleAvatar(
                                      radius: 11,
                                      backgroundColor: const Color(0xffedf3ff),
                                      foregroundColor: blue,
                                      child: Text(
                                        step.$1,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(child: Text(step.$2, style: body)),
                                  ],
                                ),
                              ),
                            TextButton.icon(
                              onPressed: () => _verify(context),
                              icon: const Icon(Icons.lock_outline, size: 18),
                              label: const Text('Verify fingerprint'),
                            ),
                          ],
                        ),
                      ),
                    if (hasQr) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Scan QR with Synq or camera — opens the app or website directly without a code.',
                        style: body,
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: line),
                          ),
                          child: QrImageView(
                            data: qrUrl!,
                            version: QrVersions.auto,
                            size: 180,
                            backgroundColor: Colors.white,
                          ),
                        ),
                      ),
                      if (renewQr != null)
                        Center(
                          child: TextButton.icon(
                            onPressed: renewQr,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('New QR code'),
                          ),
                        ),
                      const Divider(height: 24, color: line),
                    ],
                    const SizedBox(height: 6),
                    const Text('Or open this link in a browser', style: body),
                    Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            address ?? '',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy address',
                          icon: const Icon(Icons.copy_rounded, size: 20),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: address!),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Address copied')),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                    if (pin.isNotEmpty) ...[
                      const Divider(height: 24, color: line),
                      const Text(
                        'Enter this one-time code (for links)',
                        style: body,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SelectableText(
                              '${pin.substring(0, 3)} ${pin.substring(3)}',
                              semanticsLabel: pin.split('').join(' '),
                              style: const TextStyle(
                                fontSize: 34,
                                color: blue,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 3,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xffe2edff),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.timer_outlined,
                                  size: 16,
                                  color: blue,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _formatCountdown(pinRemainingSeconds),
                                  semanticsLabel:
                                      'Expires in ${_formatCountdown(pinRemainingSeconds)}',
                                  style: const TextStyle(
                                    color: blue,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (pin.isEmpty)
                TextButton(
                  onPressed: renew,
                  child: const Text('Get a new code'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _transfers(BuildContext context) {
    final disableMotion = MediaQuery.disableAnimationsOf(context);
    final labels = {
      for (final entry in connectedDevices.entries)
        'peer:${entry.key}': entry.value,
    };
    final groups = <String, List<Map<String, dynamic>>>{
      'self': [],
      for (final key in labels.keys) key: [],
    };
    for (final file in files) {
      final id =
          file['senderId'] ??
          connectedDevices.entries
              .where((e) => e.value == file['sender'])
              .firstOrNull
              ?.key;
      final key = file['isOwn'] == true
          ? 'self'
          : id == null
          ? 'legacy:${file['sender']}'
          : 'peer:$id';
      groups.putIfAbsent(key, () => []).add(file);
    }
    if (connectedDevices.length < 2) {
      groups.removeWhere((_, group) => group.isEmpty);
    }
    final receivableCount = files
        .where(
          (f) =>
              f['isOwn'] != true &&
              !f.containsKey('verifiedBytes') &&
              f['failed'] != true,
        )
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Transfers', style: title)),
            if (receivableCount >= 2 && saveAll != null) ...[
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  backgroundColor: const Color(0xffeaf2ff),
                  foregroundColor: blue,
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                onPressed: savingAll ? null : saveAll,
                icon: savingAll
                    ? const SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: blue,
                        ),
                      )
                    : const Icon(Icons.download_rounded, size: 17),
                label: Text(savingAll ? 'Saving…' : 'Save all'),
              ),
              const SizedBox(width: 8),
            ],
            if (files.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xffedf4ff),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${files.length}',
                  style: const TextStyle(
                    color: blue,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
          ],
        ),
        if (localName != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('This device · $localName', style: body),
          ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: Duration(milliseconds: disableMotion ? 0 : 280),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SizeTransition(
              sizeFactor: anim,
              axisAlignment: -1,
              child: child,
            ),
          ),
          child: sending ?? const SizedBox.shrink(),
        ),
        if (groups.isEmpty && sending == null)
          _FadeSlideIn(
            offset: const Offset(0, 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
              decoration: BoxDecoration(
                color: const Color(0xfff9fbff),
                border: Border.all(color: line),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                children: [
                  SvgPicture.asset('web_client/inbox.svg', height: 64),
                  const SizedBox(height: 12),
                  const Text(
                    'Ready to share',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Files you send and receive will appear here.',
                    style: body,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        if (files.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Tap a file for Smart Transfer details.', style: body),
          ),
        for (final group in groups.entries) ...[
          Container(
            decoration: BoxDecoration(
              color: const Color(0xfff1f5fc),
              borderRadius: BorderRadius.circular(12),
            ),
            margin: const EdgeInsets.symmetric(vertical: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Icon(
                  group.key == 'self' ? Icons.north_east : Icons.south_west,
                  size: 18,
                  color: group.key == 'self' ? blue : const Color(0xff087458),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    group.key == 'self'
                        ? 'Sent by you'
                        : 'From ${labels[group.key] ?? group.value.firstOrNull?['sender'] ?? 'another device'}',
                    style: const TextStyle(
                      fontSize: 15,
                      color: ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text('${group.value.length}', style: body),
              ],
            ),
          ),
          if (group.value.isEmpty)
            Text(
              group.key == 'self'
                  ? 'No files sent yet'
                  : 'No files received yet',
              style: body,
            ),
          for (final file in group.value)
            _FadeSlideIn(
              key: ValueKey('file-${file['id'] ?? file['name']}'),
              offset: const Offset(0, 10),
              duration: const Duration(milliseconds: 240),
              child: AnimatedContainer(
                duration: Duration(milliseconds: disableMotion ? 0 : 240),
                curve: Curves.easeOutCubic,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: file.containsKey('verifiedBytes')
                      ? const Color(0xfff2f7ff)
                      : Colors.white,
                  border: Border.all(
                    color: file.containsKey('verifiedBytes')
                        ? const Color(0xffc8dcff)
                        : line,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: _TapScale(
                  onTap: () => open(file),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        FileGlyph(file['name'] as String),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                file['name'] as String,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              if (file['failed'] == true)
                                const Text(
                                  'Verification failed',
                                  style: TextStyle(color: Colors.red),
                                )
                              else if (file['verifiedBytes']
                                  case final int bytes)
                                _Incoming(
                                  bytes,
                                  file['size'] as int,
                                  file['waiting'] == true,
                                  bytesPerSec:
                                      (file['bytesPerSec'] as num?)?.toDouble(),
                                )
                              else if (file['size'] case final int bytes)
                                Text(fileSize(bytes), style: body),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        AnimatedSwitcher(
                          duration: Duration(
                            milliseconds: disableMotion ? 0 : 220,
                          ),
                          child: file.containsKey('verifiedBytes')
                              ? const Icon(
                                  Icons.south_west_rounded,
                                  key: ValueKey('receiving'),
                                  color: blue,
                                  size: 20,
                                )
                              : file['isOwn'] == true
                              ? const Icon(
                                  Icons.check_circle_rounded,
                                  key: ValueKey('sent'),
                                  color: Color(0xff087458),
                                  size: 20,
                                )
                              : const Icon(
                                  Icons.chevron_right,
                                  key: ValueKey('open'),
                                  color: muted,
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
        if (files.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('Save files before ending this session.', style: body),
          ),
      ],
    );
  }
}

class _Incoming extends StatelessWidget {
  const _Incoming(this.bytes, this.size, this.waiting, {this.bytesPerSec});
  final int bytes, size;
  final bool waiting;
  final double? bytesPerSec;

  @override
  Widget build(BuildContext context) {
    final progress = (size == 0 ? 1.0 : bytes / size).clamp(0.0, 1.0);
    final disableMotion = MediaQuery.disableAnimationsOf(context);
    final speed = bytesPerSec ?? 0;
    final showSpeed = !waiting && bytes < size && speed > 0;
    final etaSeconds = showSpeed ? ((size - bytes) / speed).ceil() : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              bytes == size
                  ? 'Verifying file…'
                  : '${(progress * 100).floor()}% received${waiting ? ' · Waiting' : ''}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: blue,
              ),
            ),
            if (showSpeed)
              Text(
                '${formatSpeed(speed)} · ${formatEta(etaSeconds)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: muted,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(end: progress),
          duration: Duration(milliseconds: disableMotion ? 0 : 260),
          curve: Curves.easeOutCubic,
          child: SvgPicture.asset('web_client/plane.svg', width: 22),
          builder: (context, value, plane) => Column(
            children: [
              SizedBox(
                height: 22,
                child: Align(
                  alignment: Alignment(value * 2 - 1, 0),
                  child: plane,
                ),
              ),
              const SizedBox(height: 3),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: value,
                  minHeight: 6,
                  backgroundColor: const Color(0xffd2e2ff),
                  color: blue,
                  semanticsLabel: 'Verified chunks',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.icon, this.message);
  final IconData icon;
  final String message;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, color: muted, size: 18),
      const SizedBox(width: 10),
      Expanded(child: Text(message, style: body.copyWith(fontSize: 13))),
    ],
  );
}

class _CollapsiblePairing extends StatefulWidget {
  const _CollapsiblePairing({
    required this.deviceCount,
    required this.hasPin,
    required this.hasQr,
    required this.onRenewPin,
    required this.onRenewQr,
    required this.child,
  });

  final int deviceCount;
  final bool hasPin;
  final bool hasQr;
  final VoidCallback onRenewPin;
  final VoidCallback? onRenewQr;
  final Widget child;

  @override
  State<_CollapsiblePairing> createState() => _CollapsiblePairingState();
}

class _CollapsiblePairingState extends State<_CollapsiblePairing> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant _CollapsiblePairing oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Auto-collapse whenever a new device connects.
    if (widget.deviceCount > oldWidget.deviceCount && _expanded) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final connected = widget.deviceCount > 0;
    if (!connected) return widget.child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: () {
            final next = !_expanded;
            if (next) {
              if (!widget.hasPin) widget.onRenewPin();
              if (!widget.hasQr) widget.onRenewQr?.call();
            }
            setState(() => _expanded = next);
          },
          icon: Icon(
            _expanded ? Icons.expand_less_rounded : Icons.qr_code_rounded,
          ),
          label: Text(_expanded ? 'Hide QR & code' : 'Pair another device'),
        ),
        AnimatedSize(
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 220,
          ),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _expanded
              ? Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: widget.child,
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _FadeSlideIn extends StatelessWidget {
  const _FadeSlideIn({
    super.key,
    required this.child,
    this.offset = const Offset(0, 14),
    this.duration = const Duration(milliseconds: 280),
  });

  final Widget child;
  final Offset offset;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final effective = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : duration;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: effective,
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(offset.dx * (1 - t), offset.dy * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

class _TapScale extends StatefulWidget {
  const _TapScale({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  State<_TapScale> createState() => _TapScaleState();
}

class _TapScaleState extends State<_TapScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final disableMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
      scale: _pressed && !disableMotion ? 0.98 : 1.0,
      duration: Duration(milliseconds: disableMotion ? 0 : 120),
      curve: Curves.easeOutCubic,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: widget.onTap,
        onHighlightChanged: (active) {
          if (_pressed != active) setState(() => _pressed = active);
        },
        child: widget.child,
      ),
    );
  }
}

class _ConnectionStatusPill extends StatelessWidget {
  const _ConnectionStatusPill({required this.connected, required this.label});
  final bool connected;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: connected ? const Color(0xffe7f9f2) : const Color(0xffedf4ff),
        border: Border.all(
          color: connected ? const Color(0xffb8ebd7) : const Color(0xffcfe0ff),
        ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: connected ? const Color(0xff10b77f) : blue,
              boxShadow: [
                BoxShadow(
                  color: (connected ? const Color(0xff10b77f) : blue)
                      .withValues(alpha: 0.35),
                  blurRadius: 6,
                  spreadRadius: 2,
                ),
              ],
            ),
          ),
          const SizedBox(width: 9),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: connected ? const Color(0xff07684e) : blue,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Subtle expanding concentric radar rings around an icon.
/// Uses finite pulses re-triggered on a timer so widget tests using
/// `pumpAndSettle()` finish cleanly while live sessions pulse rhythmically.
class _RadarPulse extends StatefulWidget {
  const _RadarPulse({
    required this.size,
    required this.icon,
    required this.iconSize,
  });
  final double size;
  final IconData icon;
  final double iconSize;

  @override
  State<_RadarPulse> createState() => _RadarPulseState();
}

class _RadarPulseState extends State<_RadarPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
  );
  Timer? _timer;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      _timer?.cancel();
      _timer = null;
      _controller.stop();
      _controller.value = 0;
      _started = false;
    } else if (!_started) {
      _started = true;
      unawaited(_controller.forward(from: 0));
      _timer = Timer.periodic(const Duration(milliseconds: 2400), (_) {
        if (mounted) unawaited(_controller.forward(from: 0));
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s,
      height: s,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = _controller.value;
          Widget ring(double phase) {
            final p = (t - phase).clamp(0.0, 1.0);
            if (p <= 0 || p >= 1) return const SizedBox.shrink();
            return Transform.scale(
              scale: 0.65 + p * 0.75,
              child: Opacity(
                opacity: (1 - p) * 0.45,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: blue, width: 1.8),
                  ),
                ),
              ),
            );
          }

          return Stack(
            alignment: Alignment.center,
            children: [ring(0.0), ring(0.28), child!],
          );
        },
        child: Container(
          width: s * 0.72,
          height: s * 0.72,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xffcfe0ff)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x141d56d8),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Icon(widget.icon, color: blue, size: widget.iconSize),
        ),
      ),
    );
  }
}
