part of 'dashboard.dart';

class _Welcome extends StatefulWidget {
  const _Welcome({required this.data});
  final Dashboard data;
  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> with TickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  late final bob = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );
  late final spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );
  Dashboard get d => widget.data;
  bool refreshing = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    updateMotion();
  }

  @override
  void didUpdateWidget(_Welcome oldWidget) {
    super.didUpdateWidget(oldWidget);
    updateMotion();
  }

  void updateMotion() {
    final animate = !MediaQuery.disableAnimationsOf(context);
    for (final (a, run) in [
      (pulse, true),
      (bob, d.discoveredPeers.isNotEmpty),
      (spin, refreshing),
    ]) {
      if (animate && run) {
        if (!a.isAnimating) a.repeat();
      } else if (a.isAnimating) {
        a.reset();
      }
    }
  }

  @override
  void dispose() {
    pulse.dispose();
    bob.dispose();
    spin.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (refreshing || d.busy) return;
    refreshing = true;
    updateMotion();
    try {
      await d.refresh?.call();
    } finally {
      refreshing = false;
      if (mounted) spin.reset();
    }
  }

  void _showPeers() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      sheetAnimationStyle: AnimationStyle(
        duration: motion(context, 260),
        reverseDuration: motion(context, 180),
      ),
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Text('Nearby devices', style: title),
            ),
            for (final peer in d.discoveredPeers)
              ListTile(
                leading: Icon(_deviceIcon(peer)),
                title: Text(
                  peer.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  !peer.isHosting
                      ? 'Available · Tap to invite'
                      : d.trustedHostIds.contains(peer.id)
                      ? 'Trusted · Tap to reconnect'
                      : peer.origin,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.colors.text(
                    12,
                    mono: true,
                    color: context.colors.muted,
                  ),
                ),
                onTap: () {
                  Navigator.pop(sheet);
                  if (mounted && !d.busy) d.onConnectPeer?.call(peer);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final peers = d.discoveredPeers;
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          _Header(data: d),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (d.updateVersion != null && d.openUpdate != null)
                    SliverToBoxAdapter(
                      child: Center(
                        child: TextButton.icon(
                          style: TextButton.styleFrom(backgroundColor: c.chip),
                          onPressed: d.openUpdate,
                          icon: const Icon(Icons.system_update_alt, size: 16),
                          label: Text('Update available · ${d.updateVersion}'),
                        ),
                      ),
                    ),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Column(
                      children: [
                        Expanded(
                          child: ClipRect(
                            child: Stack(
                              children: [
                                SizedBox(
                                  height: peers.isEmpty ? 210 : 316,
                                  width: double.infinity,
                                ),
                                Positioned.fill(
                                  bottom: 42,
                                  child: LayoutBuilder(
                                    builder: (context, bounds) {
                                      final center = Offset(
                                        bounds.maxWidth / 2,
                                        bounds.maxHeight / 2,
                                      );
                                      final dx = math.min(
                                        125.0,
                                        math.max(0.0, center.dx - 89),
                                      );
                                      final dy = math.min(
                                        132.0,
                                        center.dy * .66,
                                      );
                                      final points = [
                                        Offset(-dx, -dy),
                                        Offset(dx, dy),
                                        Offset(dx, -dy),
                                        Offset(-dx, dy),
                                      ];
                                      final shown = peers
                                          .take(bounds.maxWidth >= 342 ? 4 : 2)
                                          .toList();
                                      return Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          Positioned.fill(
                                            child: CustomPaint(
                                              painter: _Radar(
                                                c,
                                                points
                                                    .take(shown.length)
                                                    .toList(),
                                                pulse,
                                              ),
                                            ),
                                          ),
                                          _PressFeedback(
                                            enabled: !d.busy,
                                            child: SizedBox.square(
                                              dimension: 64,
                                              child: IconButton(
                                                tooltip: 'Start a session',
                                                onPressed: d.busy
                                                    ? null
                                                    : d.start,
                                                style: IconButton.styleFrom(
                                                  backgroundColor: cobalt,
                                                  foregroundColor: Colors.white,
                                                  disabledBackgroundColor:
                                                      c.subtle,
                                                ),
                                                icon: AnimatedRotation(
                                                  turns: d.busy ? .125 : 0,
                                                  duration: motion(
                                                    context,
                                                    220,
                                                  ),
                                                  curve: Curves.easeOutCubic,
                                                  child: const Icon(
                                                    Icons.near_me_rounded,
                                                    size: 30,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          for (final (i, p) in shown.indexed)
                                            Positioned(
                                              key: ValueKey(p.id),
                                              left:
                                                  center.dx +
                                                  points[i].dx -
                                                  math.min(78.0, center.dx - 6),
                                              top:
                                                  center.dy + points[i].dy - 26,
                                              width: math.min(
                                                156.0,
                                                bounds.maxWidth - 12,
                                              ),
                                              height: 52,
                                              child: _PeerChip(
                                                peer: p,
                                                bob: bob,
                                                reverse: i.isOdd,
                                                trusted: d.trustedHostIds
                                                    .contains(p.id),
                                                tap:
                                                    d.busy ||
                                                        d.onConnectPeer == null
                                                    ? null
                                                    : () => d.onConnectPeer!(p),
                                              ),
                                            ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                                Positioned(
                                  bottom: 14,
                                  left: 12,
                                  right: 12,
                                  child: Center(
                                    child: AnimatedSwitcher(
                                      duration: motion(context, 200),
                                      child: _status(c, peers.length),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        _WelcomeSheet(data: d),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _status(SynqColors c, int n) {
    return DecoratedBox(
      key: ValueKey(n),
      decoration: _floating(c, pill),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: pill,
          onTap: n == 0 ? _refresh : _showPeers,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 7,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: n == 0 ? cobalt : emerald,
                    ),
                  ),
                  Text(
                    n == 0
                        ? 'Listening on Wi-Fi · No nearby devices found'
                        : '$n nearby on Wi-Fi · Tap to connect',
                    style: c.text(11.5, color: c.muted),
                  ),
                  if (n == 0)
                    RotationTransition(
                      turns: spin,
                      child: Icon(
                        Icons.refresh_rounded,
                        size: 14,
                        color: c.muted,
                        semanticLabel: 'Refresh',
                      ),
                    )
                  else
                    Icon(Icons.expand_more, size: 14, color: c.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

BoxDecoration _floating(SynqColors c, BorderRadius radius) => BoxDecoration(
  color: c.chip,
  borderRadius: radius,
  border: Border.all(color: c.chipBorder),
  boxShadow: const [
    BoxShadow(color: Color(0x0f0f2348), blurRadius: 12, offset: Offset(0, 4)),
  ],
);

class _Radar extends CustomPainter {
  _Radar(this.c, this.points, this.pulse) : super(repaint: pulse);
  final SynqColors c;
  final List<Offset> points;
  final Animation<double> pulse;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..color = c.ring
      ..strokeWidth = 1;
    final step = math.max(54.0, math.min(size.width, size.height) / 7);
    final field = Rect.fromCircle(center: Offset.zero, radius: step * 3.5);
    canvas.drawCircle(
      Offset.zero,
      field.width / 2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            c.accent.withValues(alpha: .14),
            c.accent.withValues(alpha: 0),
          ],
        ).createShader(field),
    );
    for (int i = 1; i <= 4; i++) {
      canvas.drawCircle(Offset.zero, step * i, paint);
    }
    // Compass divisions stay fixed as a single discovery wave travels out.
    paint.color = c.accent.withValues(alpha: .32);
    for (int i = 0; i < 60; i++) {
      final angle = math.pi * i / 30;
      final axis = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        axis * (2 * step - (i % 5 == 0 ? 8 : 4)),
        axis * (2 * step - 2),
        paint,
      );
    }
    if (pulse.isAnimating) {
      final phase = pulse.value;
      paint.color = c.accent.withValues(alpha: .38 * math.sin(math.pi * phase));
      canvas.drawCircle(Offset.zero, 32 + step * 2.9 * phase, paint);
    }
    canvas.drawCircle(Offset.zero, 38, Paint()..color = c.chip);
    canvas.drawCircle(Offset.zero, 38, paint..color = c.ring);
    paint.color = c.muted.withValues(alpha: .47);
    for (final p in points) {
      final unit = p / p.distance;
      for (double n = 36; n < p.distance; n += 7) {
        canvas.drawLine(unit * n, unit * (n + 3), paint);
      }
    }
    paint.strokeWidth = 1.2;
    paint.color = c.accent.withValues(alpha: .35);
    canvas.drawCircle(Offset.zero, 44, paint);
  }

  @override
  bool shouldRepaint(_Radar old) =>
      old.c.dark != c.dark ||
      old.points.length != points.length ||
      points.asMap().entries.any((e) => old.points[e.key] != e.value);
}

IconData _deviceIcon(DiscoveredPeer p) => switch (p.platform) {
  'android' || 'ios' || 'mobile' => Icons.smartphone_rounded,
  _ => Icons.laptop_mac_rounded,
};

class _PeerChip extends StatefulWidget {
  const _PeerChip({
    required this.peer,
    required this.bob,
    required this.reverse,
    required this.trusted,
    required this.tap,
  });
  final DiscoveredPeer peer;
  final Animation<double> bob;
  final bool reverse, trusted;
  final VoidCallback? tap;
  @override
  State<_PeerChip> createState() => _PeerChipState();
}

class _PeerChipState extends State<_PeerChip>
    with SingleTickerProviderStateMixin {
  late final entry = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      entry.value = 1;
    } else if (entry.isDismissed) {
      entry.forward();
    }
  }

  @override
  void dispose() {
    entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.peer;
    final c = context.colors;
    final host = p.isHosting
        ? Uri.tryParse(p.origin)?.host ?? p.origin
        : 'Available to pair';
    final radius = BorderRadius.circular(12);
    return AnimatedBuilder(
      animation: widget.bob,
      builder: (_, child) => Transform.translate(
        offset: Offset(
          0,
          3 *
              math.sin(widget.bob.value * 2 * math.pi) *
              (widget.reverse ? -1 : 1),
        ),
        child: child,
      ),
      child: FadeTransition(
        opacity: entry.drive(CurveTween(curve: const Interval(0, 200 / 260))),
        child: ScaleTransition(
          scale: Tween(
            begin: .82,
            end: 1.0,
          ).chain(CurveTween(curve: Curves.easeOutBack)).animate(entry),
          child: _PressFeedback(
            enabled: widget.tap != null,
            child: DecoratedBox(
              decoration: _floating(c, radius),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: radius,
                  onTap: widget.tap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      spacing: 8,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Icon(_deviceIcon(p), size: 18, color: c.ink),
                            const Positioned(left: -3, top: -3, child: _Dot()),
                          ],
                        ),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 108,
                                  ),
                                  child: Text(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: c.text(13, weight: FontWeight.w600),
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      host,
                                      style: c.text(
                                        11,
                                        mono: true,
                                        color: c.muted,
                                      ),
                                    ),
                                    if (widget.trusted && p.isHosting)
                                      Icon(
                                        Icons.verified_outlined,
                                        size: 13,
                                        color: c.accent,
                                        semanticLabel:
                                            'Trusted · Tap to reconnect',
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomeSheet extends StatelessWidget {
  const _WelcomeSheet({required this.data});
  final Dashboard data;
  @override
  Widget build(BuildContext context) {
    final d = data;
    final c = context.colors;
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    final options = [
      for (final (icon, label, tap) in [
        if (d.scanQr != null)
          (Icons.qr_code_scanner_rounded, 'Scan QR', d.scanQr),
        if (d.manualConnect != null)
          (Icons.dialpad_rounded, 'Enter code', d.manualConnect),
      ])
        _PressFeedback(
          enabled: !d.busy,
          child: OutlinedButton(
            onPressed: d.busy ? null : tap,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              backgroundColor: c.secondary,
              foregroundColor: c.ink,
              side: BorderSide(color: c.secondaryBorder),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 7,
                children: [
                  Icon(icon, size: 18),
                  Text(label, style: c.text(13.5, weight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
    ];
    return TweenAnimationBuilder<double>(
      duration: motion(context, 300),
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0, end: 1),
      builder: (_, v, child) => Transform.translate(
        offset: Offset(0, 24 * (1 - v)),
        child: Opacity(opacity: v, child: child),
      ),
      child: Container(
        padding: EdgeInsets.fromLTRB(
          20,
          10,
          20,
          MediaQuery.paddingOf(context).bottom + 16,
        ),
        decoration: BoxDecoration(
          color: c.sheet,
          border: Border(top: BorderSide(color: c.border)),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x090f2348),
              blurRadius: 22,
              offset: Offset(0, -6),
            ),
          ],
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      borderRadius: pill,
                      color: c.dark
                          ? const Color(0xff334155)
                          : const Color(0xffcbd5e1),
                    ),
                  ),
                ),
                Text.rich(
                  TextSpan(
                    text: 'Drop files across\nyour ',
                    children: [
                      TextSpan(
                        text: 'local Wi-Fi.',
                        style: TextStyle(color: c.accent),
                      ),
                    ],
                  ),
                  style: c
                      .text(large ? 26 : 28, weight: FontWeight.w700)
                      .copyWith(height: 1.15, letterSpacing: -.6),
                ),
                const SizedBox(height: 6),
                Text(
                  d.discoveredPeers.isEmpty
                      ? 'Host from this phone for any browser · TLS encrypted'
                      : 'Direct peer-to-peer · Up to 8 GiB · TLS encrypted',
                  style: c.text(12.5, color: c.muted, weight: FontWeight.w400),
                ),
                if (d.error != null)
                  Text(
                    d.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: 18),
                _PressFeedback(
                  enabled: !d.busy,
                  child: FilledButton(
                    onPressed: d.busy ? null : d.start,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: cobalt,
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: AnimatedSwitcher(
                      duration: motion(context, 160),
                      child: Row(
                        key: ValueKey(d.busy),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              d.busy ? 'Connecting…' : 'Start sharing',
                            ),
                          ),
                          const SizedBox(width: 10),
                          if (d.busy &&
                              !MediaQuery.disableAnimationsOf(context))
                            const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else
                            Icon(
                              d.busy
                                  ? Icons.wifi_find_rounded
                                  : Icons.arrow_forward_rounded,
                              size: 19,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (options.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  if (large)
                    Column(
                      spacing: 10,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: options,
                    )
                  else
                    Row(
                      spacing: 10,
                      children: [
                        for (final button in options) Expanded(child: button),
                      ],
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PressFeedback extends StatefulWidget {
  const _PressFeedback({required this.child, required this.enabled});
  final Widget child;
  final bool enabled;
  @override
  State<_PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<_PressFeedback> {
  bool down = false;
  void change(bool value) {
    if (down != value) setState(() => down = value);
  }

  @override
  Widget build(BuildContext context) {
    final pressed =
        down && widget.enabled && !MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: (_) {
        if (widget.enabled) {
          HapticFeedback.lightImpact();
          change(true);
        }
      },
      onPointerCancel: (_) => change(false),
      onPointerUp: (_) => change(false),
      child: AnimatedScale(
        scale: pressed ? .97 : 1,
        curve: pressed ? Curves.easeOutCubic : Curves.easeOutBack,
        duration: motion(context, pressed ? 90 : 230),
        child: widget.child,
      ),
    );
  }
}
