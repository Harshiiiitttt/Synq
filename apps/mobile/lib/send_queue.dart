import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'dashboard.dart' show body, title;
import 'synq_theme.dart';
import 'smart_transfer.dart' show SpeedChart;

String fileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
  if (bytes < 1073741824) return '${(bytes / 1048576).toStringAsFixed(1)} MiB';
  return '${(bytes / 1073741824).toStringAsFixed(1)} GiB';
}

String formatSpeed(double bytesPerSec) {
  if (bytesPerSec <= 0) return '';
  if (bytesPerSec < 1024) return '${bytesPerSec.round()} B/s';
  if (bytesPerSec < 1048576) {
    return '${(bytesPerSec / 1024).toStringAsFixed(1)} KiB/s';
  }
  return '${(bytesPerSec / 1048576).toStringAsFixed(1)} MiB/s';
}

String formatEta(int seconds) {
  if (seconds <= 0) return 'Done';
  if (seconds < 60) return '${seconds}s left';
  final mins = seconds ~/ 60;
  final secs = seconds % 60;
  return secs == 0 ? '${mins}m left' : '${mins}m ${secs}s left';
}

class FileGlyph extends StatelessWidget {
  const FileGlyph(this.name, {super.key, this.size = 22});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (name.split('.').last.toLowerCase()) {
      'png' ||
      'jpg' ||
      'jpeg' ||
      'webp' ||
      'gif' ||
      'svg' ||
      'avif' ||
      'heic' => (Icons.image_outlined, const Color(0xff00836e)),
      'mp4' ||
      'mkv' ||
      'mov' ||
      'webm' ||
      'avi' => (Icons.movie_outlined, const Color(0xff7546cc)),
      'mp3' ||
      'wav' ||
      'm4a' ||
      'aac' ||
      'flac' => (Icons.audiotrack_rounded, const Color(0xffc04997)),
      'zip' ||
      '7z' ||
      'tar' ||
      'gz' ||
      'rar' => (Icons.folder_zip_outlined, const Color(0xffa35b06)),
      'pdf' => (Icons.picture_as_pdf_outlined, const Color(0xffc03935)),
      'doc' ||
      'docx' ||
      'txt' ||
      'md' ||
      'rtf' => (Icons.description_outlined, const Color(0xff2362d1)),
      _ => (Icons.insert_drive_file_outlined, cobalt),
    };
    return Icon(
      icon,
      color: context.colors.dark ? Color.lerp(color, Colors.white, .36) : color,
      size: size,
    );
  }
}

Future<List<PlatformFile>?> reviewQueue(
  BuildContext context,
  List<PlatformFile> selection,
) {
  final order = List.generate(selection.length, (index) => index);
  return showModalBottomSheet<List<PlatformFile>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.colors.app,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final compact = MediaQuery.sizeOf(context).height < 480;
        return SafeArea(
          child: FractionallySizedBox(
            heightFactor: compact ? 1 : .8,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Send order',
                          style: compact ? body : title,
                        ),
                      ),
                      const CloseButton(),
                    ],
                  ),
                  if (!compact)
                    const Text(
                      'Drag to reorder. Files are shared one at a time.',
                      style: body,
                    ),
                  Expanded(
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      itemCount: order.length,
                      onReorder: (from, to) => update(() {
                        final moved = order.removeAt(from);
                        order.insert(to > from ? to - 1 : to, moved);
                      }),
                      itemBuilder: (context, index) {
                        final file = selection[order[index]];
                        return Material(
                          key: ValueKey(order[index]),
                          color: context.colors.app,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                ReorderableDragStartListener(
                                  index: index,
                                  child: const SizedBox.square(
                                    dimension: 44,
                                    child: Icon(Icons.drag_handle_rounded),
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${index + 1}. ${file.name}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      if (file.lengthSync() case final int size)
                                        Text(fileSize(size), style: body),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove ${file.name}',
                                  onPressed: () {
                                    if (order.length == 1) {
                                      Navigator.pop(context);
                                      return;
                                    }
                                    update(() => order.removeAt(index));
                                  },
                                  icon: const Icon(Icons.remove_circle_outline),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, [
                      for (final i in order) selection[i],
                    ]),
                    child: Text(
                      'Send ${order.length} ${order.length == 1 ? "file" : "files"}',
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class SendProgress extends StatelessWidget {
  const SendProgress({
    super.key,
    required this.names,
    this.thumbnail,
    required this.index,
    required this.fraction,
    this.preparing = false,
    this.paused = false,
    this.togglePause,
    required this.cancel,
    this.bytesPerSec = 0,
    this.remainingSeconds,
  });
  final Widget? thumbnail;
  final List<String> names;
  final int index;
  final double fraction;
  final bool preparing, paused;
  final VoidCallback? togglePause;
  final VoidCallback cancel;
  final double bytesPerSec;
  final int? remainingSeconds;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final info = [
      if (paused) 'Paused' else if (preparing) 'Preparing',
      '${(fraction * 100).floor()}%',
      if (!paused && bytesPerSec > 0) formatSpeed(bytesPerSec),
      if (!paused && (remainingSeconds ?? 0) > 0) formatEta(remainingSeconds!),
    ].join(' · ');
    return TransferCard(
      key: ValueKey((index, preparing)),
      name: names[index],
      speed: paused ? 0 : bytesPerSec,
      thumbnail: thumbnail,
      progress: fraction,
      running: !paused && !preparing && fraction > 0 && fraction < 1,
      info: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(info, style: c.text(12, color: c.muted, mono: true)),
          if (names.length > 1)
            Text(
              '${index + 1} of ${names.length}${index + 1 < names.length ? ' · Next · ${names[index + 1]}' : ''}',
              style: c.text(12, color: c.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
      actions: [
        if (togglePause != null)
          _control(
            c,
            paused ? 'Resume' : 'Pause',
            paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            togglePause!,
          ),
        _control(c, 'Cancel remaining files', Icons.close, cancel),
      ],
    );
  }

  Widget _control(SynqColors c, String hint, IconData icon, VoidCallback tap) =>
      SizedBox.square(
        dimension: 34,
        child: IconButton(
          tooltip: hint,
          onPressed: tap,
          icon: Icon(icon, size: 16),
          style: IconButton.styleFrom(
            padding: EdgeInsets.zero,
            backgroundColor: c.app,
            foregroundColor: c.ink,
            side: BorderSide(color: c.border),
          ),
        ),
      );
}

class TransferCard extends StatelessWidget {
  const TransferCard({
    super.key,
    required this.name,
    required this.progress,
    required this.info,
    this.speed = 0,
    this.thumbnail,
    this.actions = const [],
    this.running = false,
  });
  final String name;
  final double progress;
  final Widget info;
  final double speed;
  final Widget? thumbnail;
  final List<Widget> actions;
  final bool running;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.active,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.activeBorder),
      ),
      child: Row(
        spacing: 12,
        children: [
          SizedBox.square(
            dimension: 40,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CircularProgressIndicator(
                    value: progress.clamp(0, 1),
                    strokeWidth: 3,
                    color: c.accent,
                    backgroundColor: c.activeBorder,
                  ),
                ),
                if (thumbnail != null)
                  ClipOval(
                    child: SizedBox.square(dimension: 32, child: thumbnail),
                  )
                else
                  Icon(
                    actions.isEmpty
                        ? Icons.south_west_rounded
                        : Icons.north_east_rounded,
                    size: 18,
                    color: c.accent,
                  ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: c.text(14, weight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 6),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: progress.clamp(0.0, 1.0)),
                    duration: motion(context, 180),
                    curve: Curves.linear,
                    builder: (context, value, _) => ClipRRect(
                      borderRadius: pill,
                      child: Stack(
                        children: [
                          LinearProgressIndicator(
                            value: value,
                            minHeight: 6,
                            backgroundColor: c.dark
                                ? c.activeBorder
                                : const Color(0xffdce6f9),
                            color: c.accent,
                            stopIndicatorRadius: 0,
                            trackGap: 0,
                            semanticsLabel: 'Transfer progress',
                          ),
                          if (running &&
                              !MediaQuery.disableAnimationsOf(context))
                            Positioned.fill(
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: value,
                                child: const _Shimmer(),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                info,
                _LiveGraph(
                  key: ValueKey(name),
                  speed: speed,
                  progress: progress,
                ),
              ],
            ),
          ),
          if (actions.isNotEmpty) Row(spacing: 6, children: actions),
        ],
      ),
    );
  }
}

class _Shimmer extends StatefulWidget {
  const _Shimmer();
  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedBuilder(
      animation: controller,
      builder: (context, child) => FractionalTranslation(
        translation: Offset(2 * controller.value - 1, 0),
        child: child,
      ),
      child: Transform(
        transform: Matrix4.skewX(-.65),
        child: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.transparent, Colors.white38, Colors.transparent],
              stops: [.24, .5, .76],
            ),
          ),
        ),
      ),
    ),
  );
}

class _LiveGraph extends StatefulWidget {
  const _LiveGraph({super.key, required this.speed, required this.progress});
  final double speed, progress;
  @override
  State<_LiveGraph> createState() => _LiveGraphState();
}

class _LiveGraphState extends State<_LiveGraph> {
  List<double> samples = [];
  @override
  void didUpdateWidget(_LiveGraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.progress < oldWidget.progress) samples = [];
    if (widget.speed > 0 && widget.progress != oldWidget.progress) {
      samples = [...samples.skip(samples.length >= 30 ? 1 : 0), widget.speed];
    }
  }

  @override
  Widget build(BuildContext context) => samples.length < 2
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: CustomPaint(
            size: const Size(double.infinity, 30),
            painter: SpeedChart(samples, 1, context.colors.accent),
          ),
        );
}
