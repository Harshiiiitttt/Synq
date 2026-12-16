import 'package:flutter/material.dart';

const _blue = Color(0xff205bea);
const _ink = Color(0xff131b2c);
const _muted = Color(0xff52617a);
const _line = Color(0xffe0e7f1);

/// Show measurements for one transfer. A phone-originated file has no
/// inbound network leg, so its stats are null even after a browser saves it.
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
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (context) {
      final own = file['isOwn'] == true;
      final size = file['size'] as num;
      final sender = file['sender'] as String?;
      final origin = own
          ? 'Shared by you'
          : 'From ${sender ?? 'another device'}';
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: _ink, fontSize: 15, height: 1.4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: const Text(
                          'Smart Transfer',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                          ),
                        ),
                      ),
                    ),
                    const CloseButton(color: _ink),
                  ],
                ),
                const SizedBox(height: 14),
                ?preview,
                Text(
                  file['name'] as String,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${_bytes(size)} · $origin',
                  style: const TextStyle(color: _muted),
                ),
                StreamBuilder<Map<String, dynamic>?>(
                  stream: readings,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const LinearProgressIndicator(
                        color: _blue,
                        semanticsLabel: 'Loading upload measurements',
                      );
                    }
                    if (snapshot.hasError) {
                      return const Text('Could not load upload measurements.');
                    }
                    final data = snapshot.data;
                    if (data?['cancelled'] == true || data?['failed'] == true) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 18),
                        child: Text(
                          data?['failed'] == true
                              ? 'The file checksum did not match. Ask the sender to cancel and try again.'
                              : 'The upload was cancelled.',
                        ),
                      );
                    }
                    final verified = data?['verifiedBytes'] as int?;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (verified != null) ...[
                          const SizedBox(height: 18),
                          LinearProgressIndicator(
                            value: size == 0 ? 1 : verified / size,
                            semanticsLabel: 'Verified chunks',
                          ),
                          const SizedBox(height: 8),
                          Text(
                            verified == size
                                ? 'Verifying file…'
                                : '${_bytes(verified)} of ${_bytes(size)} received',
                          ),
                          if (data?['waiting'] == true)
                            const Text(
                              'Waiting for the next chunk…',
                              style: TextStyle(color: _muted),
                            )
                          else if (verified > 0 &&
                              verified < size &&
                              data!['activeMs'] > 0)
                            Text(
                              'About ${_duration((size - verified) * data['activeMs'] / verified)} left at this speed',
                              style: const TextStyle(color: _muted),
                            ),
                        ] else if (!own && save != null)
                          _SaveButton(save),
                        const Divider(height: 36, color: _line),
                        if (data != null)
                          _Measurements(data, verified ?? size)
                        else
                          Text(
                            own && !isClient
                                ? 'Shared directly from this phone. There was no upload to measure.'
                                : 'No upload measurements are available for this file.',
                            style: const TextStyle(color: _muted),
                          ),
                        if (verified == null && file['sha256'] is String) ...[
                          const SizedBox(height: 8),
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            shape: const Border(),
                            textColor: _ink,
                            collapsedTextColor: _ink,
                            iconColor: _blue,
                            collapsedIconColor: _muted,
                            title: const Text('SHA-256 checksum'),
                            children: [
                              SelectableText(
                                file['sha256'] as String,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 14,
                                  color: _muted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _SaveButton extends StatefulWidget {
  const _SaveButton(this.save);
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
      padding: const EdgeInsets.only(top: 16),
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: _blue,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: busy ? null : _save,
        child: Text(
          busy
              ? 'Saving…'
              : failed
              ? 'Retry save'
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
  const _Measurements(this.stats, this.size);
  final Map<String, dynamic> stats;
  final num size;

  @override
  Widget build(BuildContext context) {
    final activeMs = stats['activeMs'] as num;
    final samples = (stats['samples'] as List).cast<num>();
    final mode = switch (stats['mode']) {
      'adaptive' => 'Adaptive',
      'fixed' => 'Fixed',
      _ => 'Unspecified',
    };
    final metrics = {
      'Transfer mode': mode,
      'Active time': _duration(activeMs),
      'Verified chunks': stats['chunks'].toString(),
      if (stats['chunks'] > 0) 'Last chunk': _bytes(stats['lastChunkBytes']),
      'Resumes': stats['resumes'].toString(),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (size > 0 && activeMs > 0) ...[
          const Text('Average upload speed', style: TextStyle(color: _muted)),
          Text(
            '${_bytes(size * 1000 / activeMs)}/s',
            style: const TextStyle(
              color: _blue,
              fontSize: 25,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
          if (samples.length > 1) ...[
            const SizedBox(height: 10),
            Semantics(
              label: 'Upload speeds in order',
              value: samples.map((v) => '${_bytes(v)}/s').join(', '),
              child: CustomPaint(
                painter: _SpeedChart(samples),
                size: const Size.fromHeight(64),
              ),
            ),
            Text(
              'Speed over the last ${samples.length} chunks',
              style: const TextStyle(fontSize: 13, color: _muted),
            ),
          ],
          const SizedBox(height: 12),
        ],
        for (final entry in metrics.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(entry.key, style: const TextStyle(color: _muted)),
                Text(
                  entry.value,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        if (stats['mode'] == 'adaptive' || stats['mode'] == 'fixed')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              stats['mode'] == 'adaptive'
                  ? 'Synq adjusts chunks between 256 KiB and 4 MiB based on how quickly this phone confirms each one.'
                  : 'Synq sends 1 MiB chunks. The final chunk can be smaller.',
              style: const TextStyle(fontSize: 13, color: _muted),
            ),
          ),
      ],
    );
  }
}

class _SpeedChart extends CustomPainter {
  const _SpeedChart(this.speeds);
  final List<num> speeds;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Path();
    final peak = speeds.fold<num>(1, (a, b) => a > b ? a : b);
    for (var i = 0; i < speeds.length; i++) {
      final x = i * size.width / (speeds.length - 1);
      final y = size.height - speeds[i] / peak * (size.height - 3);
      if (i == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = _blue,
    );
    line
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(line, Paint()..color = const Color(0x14205bea));
  }

  @override
  bool shouldRepaint(_SpeedChart oldDelegate) => speeds != oldDelegate.speeds;
}
