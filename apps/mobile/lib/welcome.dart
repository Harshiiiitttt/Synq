part of 'dashboard.dart';

class _Welcome extends StatefulWidget {
  const _Welcome({required this.data});
  final Dashboard data;
  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome>
    with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!MediaQuery.disableAnimationsOf(context)) _spin.repeat();
    try {
      await widget.data.refresh?.call();
    } finally {
      if (mounted) _spin.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final peers = d.discoveredPeers;
    return LayoutBuilder(
      builder: (context, bounds) {
        final large = MediaQuery.textScalerOf(context).scale(15) > 18;
        final actions = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _PressFeedback(
              enabled: !d.busy,
              child: FilledButton(
                onPressed: d.busy ? null : d.start,
                child: Text(d.busy ? 'Connecting…' : 'Start sharing'),
              ),
            ),
            if (d.scanQr != null || d.manualConnect != null) ...[
              const SizedBox(height: 10),
              Flex(
                direction: large ? Axis.vertical : Axis.horizontal,
                spacing: 10,
                crossAxisAlignment: large
                    ? CrossAxisAlignment.stretch
                    : CrossAxisAlignment.center,
                children: [
                  for (final item in [
                    if (d.scanQr != null)
                      (Icons.qr_code_scanner_rounded, 'Scan QR', d.scanQr),
                    if (d.manualConnect != null)
                      (Icons.dialpad_rounded, 'Code or link', d.manualConnect),
                  ])
                    Flexible(
                      fit: large ? FlexFit.loose : FlexFit.tight,
                      flex: large ? 0 : 1,
                      child: _PressFeedback(
                        enabled: !d.busy,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 50),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            side: BorderSide(color: context.colors.border),
                            foregroundColor: context.colors.ink,
                          ),
                          onPressed: d.busy ? null : item.$3,
                          icon: Icon(item.$1, size: 18),
                          label: Text(item.$2),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        );
        final docked = bounds.maxHeight > (large ? 520 : 370);
        return Column(
          children: [
            Expanded(
              child: RefreshIndicator.noSpinner(
                onRefresh: _refresh,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                      sliver: SliverList.list(
                        children: [
                          const Text('Share files', style: title),
                          const SizedBox(height: 6),
                          const Text(
                            'Use the same local network on both devices.',
                            style: body,
                          ),
                          if (d.error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: Text(
                                d.error!,
                                style: const TextStyle(color: Colors.red),
                              ),
                            ),
                          if (!docked) ...[const SizedBox(height: 16), actions],
                          const SizedBox(height: 30),
                          Row(
                            children: [
                              const Expanded(
                                child: Text('Nearby sessions', style: _label),
                              ),
                              AnimatedBuilder(
                                animation: _spin,
                                builder: (context, child) => _spin.isAnimating
                                    ? RotationTransition(
                                        turns: _spin,
                                        child: child,
                                      )
                                    : const SizedBox.shrink(),
                                child: SvgPicture.asset(
                                  'assets/mark.svg',
                                  colorFilter: ColorFilter.mode(
                                    context.colors.ink,
                                    BlendMode.srcIn,
                                  ),
                                  width: 20,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          for (final peer in peers)
                            _FadeSlideIn(
                              key: ValueKey(peer.id),
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(switch (peer.platform) {
                                  'android' ||
                                  'ios' ||
                                  'mobile' => Icons.smartphone_rounded,
                                  _ => Icons.laptop_mac_rounded,
                                }, color: context.colors.ink),
                                title: Text(peer.name, style: _label),
                                subtitle: Text(
                                  d.trustedHostIds.contains(peer.id)
                                      ? 'Trusted · Tap to reconnect'
                                      : '${peer.platform} · Tap to pair',
                                  style: body,
                                ),
                                trailing: Icon(
                                  Icons.chevron_right,
                                  color: context.colors.muted,
                                ),
                                onTap: d.busy || d.onConnectPeer == null
                                    ? null
                                    : () => d.onConnectPeer!(peer),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (peers.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 24, 24, 48),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 190,
                                height: 84,
                                child: _FlightArt(busy: d.busy),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'No sessions nearby',
                                style: _label,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Start sharing here or open Synq on another device.',
                                style: body,
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (docked)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                child: actions,
              ),
          ],
        );
      },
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
      onPointerDown: (_) => change(true),
      onPointerCancel: (_) => change(false),
      onPointerUp: (_) => change(false),
      child: AnimatedScale(
        scale: pressed ? .97 : 1,
        curve: pressed ? Curves.easeOut : Curves.easeOutBack,
        duration: motion(context, pressed ? 85 : 230),
        child: widget.child,
      ),
    );
  }
}

class _FlightArt extends StatelessWidget {
  const _FlightArt({required this.busy});
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: busy ? 2 : 1),
      duration: Duration(
        milliseconds: reduced
            ? 0
            : busy
            ? 440
            : 900,
      ),
      curve: busy ? Curves.easeInCubic : Curves.easeOutCubic,
      child: SvgPicture.asset('web_client/plane.svg', fit: BoxFit.contain),
      builder: (context, t, plane) => LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth, height = box.maxHeight;
          final path = Path()
            ..moveTo(-5, height * .76)
            ..cubicTo(
              width * .26,
              height * .93,
              width * .43,
              height * .08,
              width * .26,
              height * .3,
            )
            ..cubicTo(
              width * .12,
              height * .5,
              width * .31,
              height * .97,
              width * .61,
              height * .62,
            );
          final route = path.computeMetrics().first;
          final point = route
              .getTangentForOffset(route.length * t.clamp(0, 1))!
              .position;
          final size = (height * .92).clamp(0.0, width * .4);
          final launch = (t - 1).clamp(0.0, 1.0);
          return CustomPaint(
            painter: _Trail(route, t),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: point.dx - size * .18 + width * .55 * launch,
                  top: point.dy - size * .58 - height * .54 * launch,
                  width: size,
                  height: size * .8,
                  child: Transform.rotate(angle: -.12 * (1 - t), child: plane),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Trail extends CustomPainter {
  const _Trail(this.route, this.value);
  final PathMetric route;
  final double value;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = const Color(0xff6094ed)
      ..strokeWidth = 1.7
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final end = route.length * value.clamp(0, 1);
    for (double x = 0; x < end; x += 11) {
      canvas.drawPath(route.extractPath(x, (x + 4.5).clamp(x, end)), pen);
    }
  }

  @override
  bool shouldRepaint(_Trail old) =>
      old.value != value || old.route.length != route.length;
}
