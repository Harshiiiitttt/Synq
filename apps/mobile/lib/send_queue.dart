import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'dashboard.dart' show blue, ink, muted, body, title;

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
  const FileGlyph(this.name, {super.key});
  final String name;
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
      _ => (Icons.insert_drive_file_outlined, blue),
    };
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: 22),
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
    backgroundColor: Colors.white,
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
                          color: Colors.white,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                ReorderableDragStartListener(
                                  index: index,
                                  child: const SizedBox.square(
                                    dimension: 44,
                                    child: Icon(
                                      Icons.drag_handle_rounded,
                                      color: muted,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${index + 1}. ${file.name}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: ink,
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
                                  icon: const Icon(
                                    Icons.remove_circle_outline,
                                    color: muted,
                                  ),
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
    required this.index,
    required this.fraction,
    required this.cancel,
    this.bytesPerSec = 0,
    this.remainingSeconds,
  });
  final List<String> names;
  final int index;
  final double fraction;
  final VoidCallback cancel;
  final double bytesPerSec;
  final int? remainingSeconds;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final remaining = names.length - index - 1;
    final overall = ((index + fraction) / names.length).clamp(0.0, 1.0);
    final pct = (overall * 100).round();
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xfff1f6ff), Color(0xffe2edff)],
        ),
        border: Border.all(color: const Color(0xffc9ddff)),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x121d56d8),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: blue.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.north_east_rounded,
                  size: 16,
                  color: blue,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Sharing ${index + 1} of ${names.length}',
                  style: const TextStyle(
                    color: blue,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .85),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$pct%',
                  style: const TextStyle(
                    color: blue,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Cancel remaining files',
                onPressed: cancel,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          AnimatedSwitcher(
            duration: Duration(milliseconds: reduced ? 0 : 220),
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.15),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            ),
            child: Align(
              key: ValueKey(index),
              alignment: Alignment.centerLeft,
              child: Text(
                names[index],
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          if (bytesPerSec > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                remainingSeconds != null && remainingSeconds! > 0
                    ? '${formatSpeed(bytesPerSec)} · ${formatEta(remainingSeconds!)}'
                    : formatSpeed(bytesPerSec),
                style: const TextStyle(
                  color: blue,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: overall),
            duration: Duration(milliseconds: reduced ? 0 : 280),
            curve: Curves.easeOutCubic,
            child: SvgPicture.asset('web_client/plane.svg', width: 38),
            builder: (context, value, plane) => Column(
              children: [
                SizedBox(
                  height: 44,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        height: 2,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              blue.withValues(alpha: .15),
                              blue.withValues(alpha: .55),
                              Colors.transparent,
                            ],
                            stops: [0, value.clamp(0.05, 1.0), 1],
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment(value * 2 - 1, -0.15),
                        child: Transform.rotate(
                          angle: (1 - value) * -0.08,
                          child: plane,
                        ),
                      ),
                    ],
                  ),
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: value,
                    semanticsLabel: 'Batch progress',
                    minHeight: 7,
                    backgroundColor: const Color(0xffd2e2ff),
                    color: blue,
                  ),
                ),
              ],
            ),
          ),
          if (remaining > 0)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Next · ${names[index + 1]}',
                style: body,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }
}
