import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'lan_discovery.dart';
import 'send_queue.dart';
import 'synq_theme.dart';

part 'welcome.dart';
part 'workspace.dart';
part 'dock.dart';
part 'transfer_list.dart';

const blue = cobalt;
const title = TextStyle(
  fontSize: 24,
  height: 1.25,
  fontWeight: FontWeight.w600,
  letterSpacing: -.6,
);
const body = TextStyle(fontSize: 15, height: 1.45, fontFeatures: figures);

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
    this.changeTheme,
    this.preferences,
    this.history,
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
    this.saveSelection,
    this.thumbnail,
  });

  final String? address, error, fingerprint, qrUrl, peerTitle;
  final String? localName;
  final VoidCallback? preferences, history;
  final Map<String, String> connectedDevices;
  final Widget? sending;
  final ValueChanged<ThemeMode>? changeTheme;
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
  final ValueChanged<Set<String>>? saveSelection;
  final Widget? Function(Map<String, dynamic>)? thumbnail;
  final String? updateVersion;
  final VoidCallback? openUpdate;
  final ValueChanged<Map<String, dynamic>> open;
  final List<DiscoveredPeer> discoveredPeers;
  final Set<String> trustedHostIds;
  final ValueChanged<DiscoveredPeer>? onConnectPeer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      extendBody: true,
      backgroundColor: address == null ? c.radar : c.app,
      body: address == null
          ? _Welcome(data: this)
          : SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: _Workspace(key: ValueKey(address), data: this),
                ),
              ),
            ),
    );
  }

  Widget _options(BuildContext context) => IconButton(
    tooltip: 'Settings',
    padding: EdgeInsets.zero,
    style: IconButton.styleFrom(
      backgroundColor: context.colors.subtle,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    icon: Icon(Icons.settings_outlined, size: 20, color: context.colors.ink),
    onPressed: () async {
      final action = await showModalBottomSheet<VoidCallback>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: Duration(milliseconds: 250),
                reverseDuration: Duration(milliseconds: 180),
              ),
        backgroundColor: context.colors.app,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (sheet) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.colors.ring,
                      borderRadius: pill,
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Settings',
                        style: context.colors.text(22, weight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(sheet),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _settingsGroups(context, (fn) => Navigator.pop(sheet, fn)),
              ],
            ),
          ),
        ),
      );
      if (context.mounted) action?.call();
    },
  );

  Widget _settingsGroups(BuildContext context, ValueChanged<VoidCallback> run) {
    final c = context.colors;
    final danger = Theme.of(context).colorScheme.error;
    Widget row(
      IconData icon,
      String label,
      VoidCallback? action, {
      bool destructive = false,
    }) {
      final tint = destructive ? danger : c.accent;
      return InkWell(
        onTap: action == null ? null : () => run(action),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            spacing: 12,
            children: [
              Container(
                height: 34,
                width: 34,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: tint, size: 19),
              ),
              Expanded(
                child: Text(
                  label,
                  style: c.text(
                    14,
                    weight: FontWeight.w600,
                    color: action == null
                        ? c.muted
                        : destructive
                        ? danger
                        : c.ink,
                  ),
                ),
              ),
              if (!destructive)
                Icon(Icons.chevron_right_rounded, size: 19, color: c.muted),
            ],
          ),
        ),
      );
    }

    Widget group(List<Widget> rows) => Material(
      color: c.speed,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.speedBorder),
      ),
      child: Column(
        children: [
          for (final (index, item) in rows.indexed) ...[
            if (index > 0)
              Divider(indent: 58, endIndent: 14, height: 1, color: c.border),
            item,
          ],
        ],
      ),
    );
    final general = [
      if (preferences != null)
        row(Icons.tune_rounded, 'Appearance & transfers', preferences),
      if (address != null && changeTheme != null)
        row(
          c.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          c.dark ? 'Light mode' : 'Dark mode',
          () {
            HapticFeedback.selectionClick();
            changeTheme!(c.dark ? ThemeMode.light : ThemeMode.dark);
          },
        ),
      if (history != null)
        row(Icons.history_rounded, 'Transfer history', history),
    ];
    return Column(
      spacing: 14,
      children: [
        if (general.isNotEmpty) group(general),
        group([
          if (openTrusted != null)
            row(Icons.devices_rounded, 'Trusted devices', openTrusted),
          if (fingerprint != null)
            row(
              Icons.verified_user_outlined,
              'Verify connection',
              () => _verify(context),
            ),
          if (openUpdate != null)
            row(
              Icons.system_update_rounded,
              'Update available · $updateVersion',
              openUpdate,
            ),
          row(Icons.help_outline_rounded, 'Help', () => _help(context)),
        ]),
        if (address != null)
          group([
            row(
              Icons.power_settings_new_rounded,
              isClient ? 'Disconnect' : 'End session',
              busy ? null : stop,
              destructive: true,
            ),
          ]),
      ],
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
                'Tap a nearby phone to invite it. If a host is missing, scan its QR or enter its address and code. Guest Wi-Fi can block discovery.',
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
                fontFeatures: figures,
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
  const _FadeSlideIn({required this.child});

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

class _Header extends StatelessWidget {
  const _Header({required this.data, this.devices});
  final Dashboard data;
  final VoidCallback? devices;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final n = data.devices.length;
    return SizedBox(
      height: devices == null ? 48 : 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: cobalt,
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: SvgPicture.string(
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path fill="white" d="M21 2.1c.7-.3 1.2.3 1 1l-6.3 18c-.3.8-1.3.9-1.7.2l-3.4-7.5 6.8-7.2-8.1 6-7-3c-.8-.4-.7-1.4.1-1.7z"/></svg>',
                width: 16,
                height: 16,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Synq',
                    style: c
                        .text(
                          devices == null ? 18 : 19,
                          weight: FontWeight.w700,
                        )
                        .copyWith(letterSpacing: -.3),
                  ),
                ),
              ),
            ),
            if (devices != null)
              Material(
                color: c.subtle,
                shape: StadiumBorder(side: BorderSide(color: c.border)),
                child: InkWell(
                  onTap: devices,
                  borderRadius: pill,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 146),
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        _Dot(online: n > 0),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$n device${n == 1 ? '' : 's'}',
                              style: c.text(12.5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (data.changeTheme != null)
              SizedBox.square(
                dimension: 36,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: c.dark ? 'Light mode' : 'Dark mode',
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    data.changeTheme!(
                      c.dark ? ThemeMode.light : ThemeMode.dark,
                    );
                  },
                  icon: AnimatedSwitcher(
                    duration: motion(context, 200),
                    transitionBuilder: (child, a) =>
                        ScaleTransition(scale: a, child: child),
                    child: Icon(
                      c.dark
                          ? Icons.light_mode_outlined
                          : Icons.dark_mode_outlined,
                      key: ValueKey(c.dark),
                      color: c.muted,
                      size: 20,
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            SizedBox.square(dimension: 36, child: data._options(context)),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({this.online = true});
  final bool online;
  @override
  Widget build(BuildContext context) => Container(
    width: 7,
    height: 7,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: online ? emerald : context.colors.muted,
    ),
  );
}

class DeviceAvatar extends StatelessWidget {
  const DeviceAvatar(this.name, {super.key});
  final String name;
  @override
  Widget build(BuildContext context) {
    final hue = name.runes.fold<int>(0, (sum, n) => sum + n) % 360;
    final color = HSLColor.fromAHSL(
      1,
      hue.toDouble(),
      .62,
      context.colors.dark ? 0.68 : 0.4,
    ).toColor();
    return CircleAvatar(
      backgroundColor: color.withValues(alpha: .13),
      foregroundColor: color,
      child: Text(
        name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
      ),
    );
  }
}
