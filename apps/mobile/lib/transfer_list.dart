part of 'dashboard.dart';

class _Transfers extends StatelessWidget {
  const _Transfers({
    required this.data,
    required this.filter,
    required this.select,
    required this.sender,
  });
  final Dashboard data;
  final int filter;
  final ValueChanged<int> select;
  final String? sender;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Map<String, dynamic>>>{};
    var count = 0;
    for (final file in data.files) {
      final own = file['isOwn'] == true;
      if ((filter == 1 && !own) || (filter == 2 && own)) continue;
      final id =
          file['senderId'] ??
          data.connectedDevices.entries
              .where((e) => e.value == file['sender'])
              .firstOrNull
              ?.key;
      if (sender != null && id != sender) continue;
      final key = own ? 'self' : 'peer:${id ?? file['sender']}';
      groups.putIfAbsent(key, () => []).add(file);
      if (!own &&
          !file.containsKey('verifiedBytes') &&
          file['failed'] != true) {
        count++;
      }
    }
    final duration = _motion(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (details) {
        final speed = details.primaryVelocity ?? 0;
        if (speed.abs() > 110) select(filter + (speed < 0 ? 1 : -1));
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Transfers', style: title),
              if (count >= 2 && data.saveAll != null && sender == null)
                TextButton(
                  onPressed: data.savingAll ? null : data.saveAll,
                  child: Text(data.savingAll ? 'Saving…' : 'Save all'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 18,
            children: [
              for (final (i, name) in ['All', 'Sent', 'Received'].indexed)
                Semantics(
                  selected: i == filter,
                  button: true,
                  child: InkWell(
                    onTap: () => select(i),
                    child: AnimatedContainer(
                      duration: duration,
                      padding: const EdgeInsets.symmetric(
                        vertical: 13,
                        horizontal: 3,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            width: 2,
                            color: filter == i ? blue : Colors.transparent,
                          ),
                        ),
                      ),
                      child: Text(
                        name,
                        style: _label.copyWith(
                          color: filter == i ? blue : muted,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (sender != null)
            Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                label: Text(data.connectedDevices[sender]!),
                onDeleted: () => select(2),
              ),
            ),
          if (data.sending != null) data.sending!,
          AnimatedSwitcher(
            duration: duration,
            child: Column(
              key: ValueKey((filter, sender)),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (groups.isEmpty && data.sending == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 60),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.inbox_outlined,
                          size: 36,
                          color: muted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          [
                            'No transfers yet',
                            'No files sent yet',
                            'No files received yet',
                          ][filter],
                          style: body,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                for (final group in groups.entries) ...[
                  if (filter == 0 || (filter == 2 && sender == null))
                    Padding(
                      padding: const EdgeInsets.only(top: 24, bottom: 4),
                      child: Text(
                        group.key == 'self'
                            ? 'Sent by you'
                            : 'From ${data.connectedDevices[group.value.first['senderId']] ?? group.value.first['sender'] ?? 'another device'}',
                        style: body.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  for (final file in group.value)
                    _FadeSlideIn(
                      key: ValueKey((group.key, file['id'] ?? file)),
                      child: _FileRow(file: file, data: data),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({required this.file, required this.data});
  final Map<String, dynamic> file;
  final Dashboard data;
  @override
  Widget build(BuildContext context) {
    final name = file['name'] as String;
    final own = file['isOwn'] == true;
    final failed = file['failed'] == true;
    final incoming = file.containsKey('verifiedBytes');
    final size = file['size'] as int?;
    return InkWell(
      onTap: () => data.open(file),
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: line)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            FileGlyph(name),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _label.copyWith(fontSize: 15),
                  ),
                  const SizedBox(height: 4),
                  if (failed)
                    const Text(
                      'Verification failed',
                      style: TextStyle(color: Colors.red),
                    )
                  else if (incoming)
                    _Incoming(
                      file['verifiedBytes'] as int,
                      size ?? 0,
                      file['waiting'] == true,
                      bytesPerSec: (file['bytesPerSec'] as num?)?.toDouble(),
                    )
                  else if (size != null)
                    Text(fileSize(size), style: body.copyWith(fontSize: 13)),
                ],
              ),
            ),
            if (!incoming && !failed)
              if (own)
                const Padding(
                  padding: EdgeInsets.all(10),
                  child: Icon(
                    Icons.check_rounded,
                    semanticLabel: 'Sent',
                    color: Color(0xff087458),
                  ),
                )
              else if (data.saveFile != null)
                IconButton(
                  tooltip: 'Save $name',
                  onPressed: data.savingAll ? null : () => data.saveFile!(file),
                  icon: const Icon(Icons.download_outlined, color: blue),
                )
              else
                const Icon(Icons.chevron_right, color: muted),
          ],
        ),
      ),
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
          builder: (context, value, _) => LinearProgressIndicator(
            value: value,
            minHeight: 4,
            color: blue,
            backgroundColor: line,
            borderRadius: BorderRadius.circular(4),
            semanticsLabel: 'Verified chunks',
          ),
        ),
      ],
    );
  }
}
