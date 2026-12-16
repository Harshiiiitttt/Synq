import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'synq_theme.dart';

Future<void> showSmartTransfer(
  BuildContext context, {
  required Map<String, dynamic> file,
  required Future<Map<String, dynamic>?> stats,
  required Future<void> Function()? save,
  Widget? preview,
  bool isClient = false,
  Stream<Map<String, dynamic>>? updates,
}) {
  final readings = updates ?? stats.asStream();
  final own = file['isOwn'] == true;
  final size = file['size'] as num;
  final origin = own
      ? 'Shared by you'
      : 'From ${file['sender'] ?? 'another device'}';
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: .35),
    sheetAnimationStyle: AnimationStyle(
      duration: motion(context, 280),
      reverseDuration: motion(context, 200),
      curve: Curves.easeOutCubic,
    ),
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (context) {
      final c = context.colors;
      return Container(
        decoration: BoxDecoration(
          color: c.app,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            10,
            20,
            MediaQuery.paddingOf(context).bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: const BoxDecoration(
                    color: Color(0xffcbd5e1),
                    borderRadius: pill,
                  ),
                ),
              ),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            file['name'],
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: c.text(16, weight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          '${_bytes(size)} · $origin',
                          style: c.text(12.5, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  SizedBox.square(
                    dimension: 32,
                    child: IconButton(
                      tooltip: 'Close',
                      padding: EdgeInsets.zero,
                      style: IconButton.styleFrom(backgroundColor: c.subtle),
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close, size: 16, color: c.muted),
                    ),
                  ),
                ],
              ),
              if (preview != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: AspectRatio(
                    aspectRatio: 16 / 10,
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: c.subtle,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: c.border),
                      ),
                      child: preview,
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              StreamBuilder<Map<String, dynamic>?>(
                stream: readings,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const LinearProgressIndicator(
                      semanticsLabel: 'Loading upload measurements',
                    );
                  }
                  final data = snapshot.data;
                  if (data?['failed'] == true || file['failed'] == true) {
                    return const Text(
                      'The file checksum did not match. Ask the sender to cancel and try again.',
                    );
                  }
                  if (data?['cancelled'] == true) {
                    return const Text('The upload was cancelled.');
                  }
                  final verified = data?['verifiedBytes'] as int?;
                  final complete =
                      verified == null &&
                      (!file.containsKey('verifiedBytes') ||
                          snapshot.hasData && !snapshot.hasError);
                  final hash = file['sha256'];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (verified != null) ...[
                        LinearProgressIndicator(
                          value: size == 0 ? 1 : verified / size,
                          semanticsLabel: 'Verified chunks',
                        ),
                        const SizedBox(height: 8),
                        Text(
                          verified == size
                              ? 'Verifying file…'
                              : '${_bytes(verified)} of ${_bytes(size)} received',
                          style: c.text(13),
                        ),
                        if (data?['waiting'] == true)
                          Text(
                            'Waiting for the next chunk…',
                            style: c.text(12, color: c.muted),
                          )
                        else if (verified > 0 &&
                            verified < size &&
                            data!['activeMs'] > 0)
                          Text(
                            'About ${_duration((size - verified) * data['activeMs'] / verified)} left at this speed',
                            style: c.text(12, color: c.muted),
                          ),
                        const SizedBox(height: 12),
                      ],
                      if (snapshot.hasError)
                        const Text('Could not load upload measurements.'),
                      if (data != null)
                        _Measurements(
                          data,
                          verified ?? size,
                          compact: preview != null,
                        )
                      else if (!snapshot.hasError)
                        Text(
                          own && !isClient
                              ? 'Shared directly from this phone. There was no upload to measure.'
                              : 'No upload measurements are available for this file.',
                          style: c.text(13, color: c.muted),
                        ),
                      if (data != null || complete && hash is String)
                        Container(
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: c.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (data != null)
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    _Spec('Mode', switch (data['mode']) {
                                      'adaptive' => 'Adaptive',
                                      'fixed' => 'Fixed',
                                      _ => 'Unspecified',
                                    }),
                                    _Spec(
                                      'Chunks',
                                      '${data['chunks']} verified',
                                    ),
                                  ],
                                ),
                              if (complete && hash is String) ...[
                                if (data != null) const Divider(height: 24),
                                _Hash(
                                  hash,
                                  verified: !own && !isClient && data != null,
                                  compact: preview != null,
                                ),
                              ],
                            ],
                          ),
                        ),
                      if (complete && !own && save != null)
                        _SaveButton(
                          save,
                          download: isClient || preview != null,
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Spec extends StatelessWidget {
  const _Spec(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Wrap(
      children: [
        Text('$label: ', style: c.text(12.5, color: c.muted)),
        Text(value, style: c.text(12.5, mono: true, weight: FontWeight.w600)),
      ],
    );
  }
}

class _Hash extends StatefulWidget {
  const _Hash(this.value, {required this.verified, required this.compact});
  final bool compact;
  final String value;
  final bool verified;
  @override
  State<_Hash> createState() => _HashState();
}

class _HashState extends State<_Hash> {
  bool copied = false, expanded = false;
  Timer? timer;
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.value));
    } catch (_) {
      if (mounted) setState(() => expanded = true);
      return;
    }
    if (!mounted) return;
    HapticFeedback.lightImpact();
    setState(() => copied = true);
    timer?.cancel();
    timer = Timer(
      const Duration(milliseconds: 1600),
      () => setState(() => copied = false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hash = widget.value;
    final shortened = hash.length > 12
        ? '${hash.substring(0, 6)}…${hash.substring(hash.length - 6)}'
        : hash;
    return Column(
      children: [
        Row(
          spacing: 6,
          children: [
            Icon(
              widget.verified ? Icons.check_rounded : Icons.fingerprint_rounded,
              size: 15,
              color: widget.verified ? emerald : c.muted,
            ),
            Expanded(
              child: InkWell(
                onTap: () => setState(() => expanded = !expanded),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (widget.compact && widget.verified)
                      Text(
                        'SHA-256 verified · $shortened',
                        style: c
                            .text(12, color: c.muted, mono: true)
                            .copyWith(letterSpacing: -.48),
                      )
                    else ...[
                      Text(
                        'SHA-256 checksum',
                        style: c.text(12, color: c.muted),
                      ),
                      Text(
                        '${widget.verified ? ' verified' : ''} · $shortened',
                        style: c.text(12, color: c.muted, mono: true),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            SizedBox.square(
              dimension: 28,
              child: IconButton(
                tooltip: copied ? 'Copied' : 'Copy SHA-256',
                padding: EdgeInsets.zero,
                onPressed: copy,
                icon: AnimatedSwitcher(
                  duration: motion(context, 180),
                  transitionBuilder: (child, a) =>
                      ScaleTransition(scale: a, child: child),
                  child: Icon(
                    copied ? Icons.check_rounded : Icons.copy_rounded,
                    key: ValueKey(copied),
                    color: copied ? emerald : c.muted,
                    size: 16,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (expanded) SelectableText(hash, style: c.text(12, mono: true)),
      ],
    );
  }
}

class _SaveButton extends StatefulWidget {
  const _SaveButton(this.save, {required this.download});
  final bool download;
  final Future<void> Function() save;

  @override
  State<_SaveButton> createState() => _SaveButtonState();
}

class _SaveButtonState extends State<_SaveButton> {
  bool busy = false;
  bool failed = false;

  Future<void> _save() async {
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await widget.save();
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: context.colors.accent,
          textStyle: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape: const StadiumBorder(),
        ),
        onPressed: busy ? null : _save,
        child: Text(
          busy
              ? 'Saving…'
              : failed
              ? 'Retry save'
              : widget.download
              ? 'Download file'
              : 'Save file',
        ),
      ),
    );
  }
}

String _bytes(num value) {
  const units = ['B', 'KiB', 'MiB', 'GiB'];
  int unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}

String _duration(num ms) {
  if (ms > 0 && ms < 1) return '<1 ms';
  if (ms < 1000) return '${ms.round()} ms';
  if (ms < 60000) return '${(ms / 1000).toStringAsFixed(1)} s';
  final seconds = (ms / 1000).round();
  return '${seconds ~/ 60} min ${seconds % 60} s';
}

class _Measurements extends StatelessWidget {
  const _Measurements(this.stats, this.size, {required this.compact});
  final Map<String, dynamic> stats;
  final num size;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ms = stats['activeMs'] as num;
    final samples = (stats['samples'] as List).cast<num>();
    final speed = ms > 0 && size > 0;
    final metrics = Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        _Spec('Active time', _duration(ms)),
        if (stats['chunks'] > 0)
          _Spec('Last chunk', _bytes(stats['lastChunkBytes'])),
        _Spec('Resumes', stats['resumes'].toString()),
        if (samples.length > 1)
          Text(
            'Speed over the last ${samples.length} chunks',
            style: c.text(12, color: c.muted),
          ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.speed,
        border: Border.all(color: c.speedBorder),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (speed)
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              spacing: 8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Average speed', style: c.text(12, color: c.muted)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${_bytes(size * 1000 / ms)}/s',
                          style: c.text(
                            19,
                            weight: FontWeight.w700,
                            mono: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (samples.length > 1)
                  SizedBox(
                    width: MediaQuery.sizeOf(context).width < 380 ? 108 : 136,
                    height: 40,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: motion(context, 380),
                      curve: Curves.easeOutCubic,
                      builder: (context, t, _) => CustomPaint(
                        painter: _SpeedChart(samples, t, c.accent),
                      ),
                    ),
                  ),
              ],
            ),
          if (compact)
            Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                minTileHeight: 32,
                childrenPadding: EdgeInsets.zero,
                iconColor: c.muted,
                collapsedIconColor: c.muted,
                expansionAnimationStyle: AnimationStyle(
                  duration: motion(context, 180),
                ),
                title: Text(
                  'Smart Transfer',
                  style: c.text(12, color: c.muted),
                ),
                children: [metrics],
              ),
            )
          else ...[
            const SizedBox(height: 8),
            Text('Smart Transfer', style: c.text(13, weight: FontWeight.w600)),
            metrics,
          ],
        ],
      ),
    );
  }
}

class _SpeedChart extends CustomPainter {
  const _SpeedChart(this.speeds, this.reveal, this.color);
  final List<num> speeds;
  final double reveal;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * reveal, size.height));
    final peak = speeds.fold<num>(1, (a, b) => a > b ? a : b);
    final dx = size.width / (speeds.length - 1);
    double y(num v) => size.height - 2 - v / peak * (size.height - 4);
    final path = Path()..moveTo(0, y(speeds.first));
    for (int i = 1; i < speeds.length; i++) {
      final mid = (i - .5) * dx;
      path.cubicTo(
        mid,
        y(speeds[i - 1]),
        mid,
        y(speeds[i]),
        i * dx,
        y(speeds[i]),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color,
    );
    path
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .16), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SpeedChart oldDelegate) =>
      oldDelegate.speeds != speeds ||
      oldDelegate.reveal != reveal ||
      oldDelegate.color != color;
}
