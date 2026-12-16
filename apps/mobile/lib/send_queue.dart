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
    this.preparing = false,
    required this.cancel,
    this.bytesPerSec = 0,
    this.remainingSeconds,
  });
  final List<String> names;
  final int index;
  final double fraction;
  final bool preparing;
  final VoidCallback cancel;
  final double bytesPerSec;
  final int? remainingSeconds;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final remaining = names.length - index - 1;
    final progress = fraction.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TweenAnimationBuilder<double>(
                key: ValueKey(index),
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: reduced ? 0 : 480),
                curve: Curves.easeOutCubic,
                child: SvgPicture.asset('web_client/plane.svg', width: 28),
                builder: (_, t, plane) => Transform.translate(
                  offset: Offset(-16 * (1 - t), 14 * (1 - t)),
                  child: Opacity(opacity: t, child: plane),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  names[index],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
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
          const SizedBox(height: 6),
          TweenAnimationBuilder<double>(
            key: ValueKey(('progress', index, preparing)),
            tween: Tween(begin: 0, end: progress),
            duration: Duration(milliseconds: reduced ? 0 : 200),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => LinearProgressIndicator(
              value: value,
              semanticsLabel: 'File progress',
              minHeight: 4,
              borderRadius: BorderRadius.circular(4),
              backgroundColor: const Color(0xffe7ebf1),
              color: blue,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                '${preparing ? 'Preparing' : 'Sending'} ${index + 1} of ${names.length} · ${(progress * 100).floor()}%',
                style: body.copyWith(color: blue, fontSize: 13),
              ),
              if (bytesPerSec > 0)
                Text(
                  [
                    formatSpeed(bytesPerSec),
                    if ((remainingSeconds ?? 0) > 0)
                      formatEta(remainingSeconds!),
                  ].join(' · '),
                  style: body.copyWith(fontSize: 13),
                ),
            ],
          ),
          if (remaining > 0)
            Text(
              'Next · ${names[index + 1]}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: body.copyWith(fontSize: 13),
            ),
        ],
      ),
    );
  }
}
