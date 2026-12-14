part of 'dashboard.dart';

class _WelcomeActions extends StatelessWidget {
  const _WelcomeActions({
    required this.busy,
    required this.start,
    this.scan,
    this.manual,
  });
  final bool busy;
  final VoidCallback start;
  final VoidCallback? scan, manual;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 700;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xffc5e3ff), Color(0xffe7f2ff), Color(0xfff3f7ff)],
              stops: [0, .54, 1],
            ),
            border: Border.all(color: const Color(0xffd4e6fc)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(26),
                ),
                child: SizedBox(
                  height: compact ? 96 : 150,
                  child: _FlightArt(busy: busy),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, compact ? 16 : 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Share files',
                      style: title.copyWith(fontSize: 30, letterSpacing: -1.1),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Start a session on this phone, then invite a computer or another phone.',
                      style: body,
                    ),
                    SizedBox(height: compact ? 14 : 20),
                    _PressFeedback(
                      enabled: !busy,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: blue,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: const Color(0xff305ec5),
                          disabledForegroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 15,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: busy ? null : start,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                busy ? 'Connecting…' : 'Start sharing',
                                style: Theme.of(context).textTheme.titleMedium!
                                    .copyWith(
                                      color: Colors.white,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            AnimatedSwitcher(
                              duration: Duration(
                                milliseconds: reduced ? 0 : 180,
                              ),
                              child: busy
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 23,
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (scan != null || manual != null) ...[
          SizedBox(height: compact ? 18 : 26),
          Text(
            'Join a session',
            style: title.copyWith(fontSize: 19, letterSpacing: -.4),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              final stacked =
                  box.maxWidth < 300 ||
                  MediaQuery.textScalerOf(context).scale(15) > 17;
              Widget action(
                String label,
                IconData icon,
                VoidCallback? callback,
                Color color,
              ) {
                final caption = Text(
                  label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                );
                final content = [
                  Icon(icon, size: 27, color: color),
                  const SizedBox(width: 10, height: 10),
                  if (stacked) Expanded(child: caption) else caption,
                ];
                return _PressFeedback(
                  enabled: !busy,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      foregroundColor: blue,
                      side: const BorderSide(color: Color(0xffd6e0ee)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(17),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 16,
                      ),
                    ),
                    onPressed: busy ? null : callback,
                    child: stacked
                        ? Row(children: content)
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: content,
                          ),
                  ),
                );
              }

              final actions = [
                if (scan != null)
                  action('Scan QR', Icons.qr_code_scanner_rounded, scan, blue),
                if (manual != null)
                  action(
                    'Enter code / IP',
                    Icons.dialpad_rounded,
                    manual,
                    const Color(0xff5946ba),
                  ),
              ];
              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: actions,
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    for (final action in actions) Expanded(child: action),
                  ],
                ),
              );
            },
          ),
        ],
      ],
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
        scale: pressed ? .955 : 1,
        curve: pressed ? Curves.easeOut : Curves.easeOutBack,
        duration: Duration(milliseconds: pressed ? 85 : 230),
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
    final dots = Paint()..color = const Color(0x30739cd1);
    for (double x = 12; x < size.width; x += 16) {
      for (double y = 12; y < size.height * .9; y += 16) {
        canvas.drawCircle(Offset(x, y), .8, dots);
      }
    }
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
