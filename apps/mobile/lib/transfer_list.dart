part of 'dashboard.dart';

typedef _File = Map<String, dynamic>;
bool _receivable(_File f) =>
    f['isOwn'] != true &&
    !f.containsKey('verifiedBytes') &&
    f['failed'] != true;

class _Transfers extends StatelessWidget {
  const _Transfers({super.key, required this.state, required this.grid});
  final _WorkspaceState state;
  final bool grid;
  @override
  Widget build(BuildContext context) {
    final data = state.data;
    final filter = state.filter;
    final sender = state.sender;
    final groups = <String, List<_File>>{};
    final incoming = <_File>[];
    for (final f in data.files) {
      final own = f['isOwn'] == true;
      if (filter == 1 && !own || filter == 2 && own) continue;
      final id =
          f['senderId'] ??
          data.connectedDevices.entries
              .where((e) => e.value == f['sender'])
              .firstOrNull
              ?.key;
      if (sender != null && sender != id) continue;
      if (f.containsKey('verifiedBytes') || f['failed'] == true) {
        incoming.add(f);
        continue;
      }
      final key = own ? 'self' : 'peer:${id ?? f['sender']}';
      (groups[key] ??= []).add(f);
    }
    final c = context.colors;
    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    final wide = MediaQuery.sizeOf(context).width >= 600;
    Widget card(_File f) {
      final id = f['id'] as String?;
      final save = _receivable(f) && data.saveFile != null;
      final toggle = _receivable(f) && id != null && data.saveSelection != null;
      return _FileCard(
        key: ValueKey(id ?? f),
        file: f,
        grid: grid,
        wide: wide,
        thumbnail: data.thumbnail?.call(f),
        checked: state.selected.contains(id),
        open: () => data.open(f),
        toggle: toggle ? () => state._toggle(id) : null,
        save: save && !data.savingAll ? () => data.saveFile!(f) : null,
      );
    }

    return CustomScrollView(
      controller: state.scroll,
      slivers: [
        if (sender != null)
          SliverToBoxAdapter(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 16, bottom: 8),
                child: InputChip(
                  label: Text(data.connectedDevices[sender] ?? 'Device'),
                  onDeleted: () => state._select(2),
                ),
              ),
            ),
          ),
        if (data.sending != null) SliverToBoxAdapter(child: data.sending),
        for (final file in incoming)
          SliverToBoxAdapter(child: _Incoming(file, () => data.open(file))),
        if (groups.isEmpty && incoming.isEmpty && data.sending == null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 48, 16, 0),
              child: Column(
                spacing: 12,
                children: [
                  Icon(Icons.inbox_outlined, size: 36, color: c.muted),
                  Text(
                    [
                      'No transfers yet',
                      'No files sent yet',
                      'No files received yet',
                    ][filter],
                    style: c.text(15, color: c.muted),
                  ),
                  if (!data.isClient)
                    Tooltip(
                      message: 'Pair another device',
                      child: TextButton.icon(
                        onPressed: state._invite,
                        icon: const Icon(Icons.qr_code),
                        label: const Text('Pair another device'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        for (final group in [
          ...groups.entries.where((g) => g.key != 'self'),
          ...groups.entries.where((g) => g.key == 'self'),
        ]) ...[
          SliverToBoxAdapter(
            child: _GroupHeader(
              data,
              group.value,
              group.key == 'self',
              onSave: () {
                if (data.saveSelection == null) {
                  data.saveAll?.call();
                  return;
                }
                data.saveSelection!(
                  group.value.map((f) => f['id'] as String).toSet(),
                );
                state._clear();
              },
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(grid ? 16 : 0, 0, grid ? 16 : 0, 18),
            sliver: grid
                ? SliverLayoutBuilder(
                    builder: (context, constraints) {
                      // If the second caption would land under the action row
                      // on a short phone, fit both rows above it at scroll zero.
                      final available =
                          constraints.viewportMainAxisExtent -
                          constraints.precedingScrollExtent -
                          MediaQuery.paddingOf(context).bottom -
                          132;
                      final extent =
                          (constraints.crossAxisExtent - 12) / 2 / .84;
                      final fit = (available - 12) / 2;
                      final tighten =
                          scale <= 1.05 &&
                          group.value.length >= 3 &&
                          fit >= extent * .87 &&
                          fit < extent;
                      return SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: .84 / scale.clamp(1, 1.35),
                          mainAxisExtent: tighten ? fit : null,
                        ),
                        itemCount: group.value.length,
                        itemBuilder: (_, i) => card(group.value[i]),
                      );
                    },
                  )
                : SliverList.builder(
                    itemCount: group.value.length,
                    itemBuilder: (_, i) => card(group.value[i]),
                  ),
          ),
        ],
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 168),
        ),
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.data, this.files, this.own, {required this.onSave});
  final Dashboard data;
  final List<_File> files;
  final bool own;
  final VoidCallback onSave;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final n = files.length;
    final sender =
        data.connectedDevices[files.first['senderId']] ??
        files.first['sender'] ??
        'another device';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!own)
                  Text('From ', style: c.text(13.5, weight: FontWeight.w600)),
                Text(
                  own ? 'Sent by you' : sender,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: c.text(13.5, weight: FontWeight.w600),
                ),
                Text(
                  ' · $n file${n == 1 ? '' : 's'}',
                  style: c.text(13, color: c.muted),
                ),
              ],
            ),
          ),
          if (!own && (data.saveAll != null || data.saveSelection != null))
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.only(left: 6),
                textStyle: c.text(13, weight: FontWeight.w600),
                foregroundColor: c.accent,
              ),
              onPressed: data.savingAll ? null : onSave,
              child: Text(data.savingAll ? 'Saving…' : 'Save all'),
            ),
        ],
      ),
    );
  }
}

class _FileCard extends StatefulWidget {
  const _FileCard({
    super.key,
    required this.file,
    required this.grid,
    required this.wide,
    required this.checked,
    required this.toggle,
    required this.open,
    required this.save,
    this.thumbnail,
  });
  final _File file;
  final bool grid, wide, checked;
  final VoidCallback? toggle, save;
  final VoidCallback open;
  final Widget? thumbnail;
  @override
  State<_FileCard> createState() => _FileCardState();
}

class _FileCardState extends State<_FileCard> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final w = widget;
    final f = w.file;
    final name = f['name'] as String;
    final checked = w.checked;
    final caption = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: c.text(13, weight: FontWeight.w600),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (f['size'] case final int size)
          Text(
            fileSize(size),
            style: c.text(11.5, color: c.muted, mono: true),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
    final media = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: ColoredBox(
        color: c.subtle,
        child:
            w.thumbnail ??
            Center(child: FileGlyph(name, size: w.grid ? 32 : 22)),
      ),
    );
    final save = IconButton(
      tooltip: 'Save $name',
      icon: Icon(Icons.download_outlined, size: 20, color: c.accent),
      onPressed: w.save,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      padding: EdgeInsets.zero,
    );
    final sent = const Icon(
      Icons.check_rounded,
      semanticLabel: 'Sent',
      size: 18,
      color: emerald,
    );
    final content = !w.grid
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              spacing: 10,
              children: [
                SizedBox.square(dimension: 40, child: media),
                Expanded(child: caption),
                if (w.toggle != null)
                  SizedBox.square(
                    dimension: 32,
                    child: Checkbox(
                      value: checked,
                      onChanged: (_) => w.toggle!(),
                    ),
                  ),
                if (f['isOwn'] == true) sent else if (w.save != null) save,
              ],
            ),
          )
        : AnimatedContainer(
            duration: motion(context, 160),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
            decoration: BoxDecoration(
              color: c.app,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                width: checked ? 2 : 1.5,
                color: checked ? c.accent : c.border,
              ),
              boxShadow: checked
                  ? [
                      BoxShadow(
                        color: c.accent.withValues(alpha: .14),
                        blurRadius: 8,
                        spreadRadius: 1,
                      ),
                    ]
                  : [],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      media,
                      if (w.toggle != null)
                        Positioned(
                          top: 0,
                          right: 0,
                          child: Semantics(
                            checked: checked,
                            label: 'Select $name',
                            button: true,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: w.toggle,
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Container(
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: checked
                                        ? c.accent
                                        : Colors.black.withValues(alpha: .25),
                                    border: checked
                                        ? null
                                        : Border.all(
                                            color: Colors.white,
                                            width: 1.5,
                                          ),
                                  ),
                                  child: AnimatedScale(
                                    scale: checked ? 1 : .7,
                                    duration: motion(context, 190),
                                    curve: Curves.easeOutBack,
                                    child: Icon(
                                      Icons.check,
                                      size: 13,
                                      color: checked
                                          ? Colors.white
                                          : Colors.transparent,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (w.wide && w.save != null)
                        Positioned(
                          left: 4,
                          bottom: 4,
                          child: Material(
                            shape: const CircleBorder(),
                            color: c.app,
                            child: save,
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
                  child: Row(
                    children: [
                      Expanded(child: caption),
                      if (f['isOwn'] == true) sent,
                    ],
                  ),
                ),
              ],
            ),
          );
    return AnimatedScale(
      scale: pressed ? 0.98 : 1,
      duration: motion(context, 90),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => pressed = true),
        onTapCancel: () => setState(() => pressed = false),
        onTapUp: (_) => setState(() => pressed = false),
        onTap: w.open,
        onLongPress: w.toggle,
        child: content,
      ),
    );
  }
}

class _Incoming extends StatelessWidget {
  const _Incoming(this.file, this.open);
  final _File file;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bytes = file['verifiedBytes'] as int? ?? 0;
    final size = file['size'] as int? ?? 0;
    final speed = (file['bytesPerSec'] as num?)?.toDouble() ?? 0;
    final waiting = file['waiting'] == true;
    final failed = file['failed'] == true;
    final progress = size == 0 ? 1.0 : (bytes / size).clamp(0.0, 1.0);
    return GestureDetector(
      onTap: open,
      child: TransferCard(
        name: file['name'],
        progress: progress,
        info: Wrap(
          spacing: 8,
          children: [
            Text(
              failed
                  ? 'Verification failed'
                  : bytes == size
                  ? 'Verifying file…'
                  : '${(progress * 100).floor()}% received${waiting ? ' · Waiting' : ''}',
              style: c.text(
                12,
                color: failed ? Theme.of(context).colorScheme.error : c.muted,
                mono: true,
              ),
            ),
            if (!failed && !waiting && speed > 0 && bytes < size)
              Text(
                '${formatSpeed(speed)} · ${formatEta(((size - bytes) / speed).ceil())}',
                style: c.text(12, color: c.muted, mono: true),
              ),
          ],
        ),
      ),
    );
  }
}
