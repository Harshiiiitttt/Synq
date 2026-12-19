part of 'dashboard.dart';

typedef _File = Map<String, dynamic>;
bool _receivable(_File f) =>
    f['isOwn'] != true &&
    !f.containsKey('verifiedBytes') &&
    f['failed'] != true;

String _category(String name) {
  final extension = name.split('.').last.toLowerCase();
  if (const {
    'png',
    'jpg',
    'jpeg',
    'webp',
    'heic',
    'heif',
    'gif',
    'avif',
    'bmp',
  }.contains(extension)) {
    return 'Photos';
  }
  if (const {'mp4', 'mkv', 'webm', 'mov', 'avi', 'm4v'}.contains(extension)) {
    return 'Videos';
  }
  if (const {'mp3', 'wav', 'm4a', 'flac', 'ogg'}.contains(extension)) {
    return 'Audio';
  }
  if (const {
    'pdf',
    'doc',
    'docx',
    'pptx',
    'xlsx',
    'txt',
    'csv',
    'md',
  }.contains(extension)) {
    return 'Documents';
  }
  return 'Other';
}

class _Transfers extends StatelessWidget {
  const _Transfers({super.key, required this.state, required this.grid});
  final _WorkspaceState state;
  final bool grid;
  @override
  Widget build(BuildContext context) {
    final data = state.data;
    final filter = state.filter;
    final sender = state.sender;
    final types = <String>{};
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
      final type = _category(f['name']);
      types.add(type);
      if (state.category != null && state.category != type) continue;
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
        if (types.length > 1 || state.category != null)
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Row(
                spacing: 6,
                children: [
                  for (final type in <String?>[null, ...types])
                    Semantics(
                      selected: state.category == type,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: state.category == type
                              ? c.activeBorder
                              : c.subtle,
                          foregroundColor: state.category == type
                              ? c.accent
                              : c.muted,
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 13),
                        ),
                        onPressed: () => state.chooseCategory(type),
                        child: Text(
                          type ?? 'All types',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (groups.isEmpty && incoming.isEmpty && data.sending == null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 48, 16, 0),
              child: Column(
                spacing: 12,
                children: [
                  _FadeSlideIn(
                    child: SizedBox(
                      width: 98,
                      height: 80,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          for (final direction in [-1, 1])
                            Transform.translate(
                              offset: Offset(direction * 14, 0),
                              child: Transform.rotate(
                                angle: direction * .22,
                                child: Container(
                                  width: 46,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: c.activeBorder,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ),
                          Container(
                            width: 48,
                            height: 58,
                            decoration: BoxDecoration(
                              color: c.chip,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(color: c.ring),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x20134180),
                                  blurRadius: 10,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Icon(
                              [
                                Icons.swap_vert_rounded,
                                Icons.north_east_rounded,
                                Icons.south_west_rounded,
                              ][filter],
                              color: c.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Text(
                    [
                      'No transfers yet',
                      'No files sent yet',
                      'No files received yet',
                    ][filter],
                    style: c.text(18, weight: FontWeight.w700),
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
                Text(
                  own ? 'Sent by you' : sender,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: c.text(17, weight: FontWeight.w700),
                ),
                Text(
                  ' · $n file${n == 1 ? '' : 's'}',
                  style: c.text(13, color: c.muted),
                ),
              ],
            ),
          ),
          if (!own && (data.saveAll != null || data.saveSelection != null))
            TextButton.icon(
              icon: const Icon(Icons.download_rounded, size: 17),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.only(left: 6),
                textStyle: c
                    .text(13, weight: FontWeight.w600)
                    .copyWith(
                      fontFamily: Theme.of(
                        context,
                      ).textTheme.labelLarge?.fontFamily,
                    ),
                foregroundColor: c.accent,
              ),
              onPressed: data.savingAll ? null : onSave,
              label: Text(data.savingAll ? 'Saving…' : 'Save all'),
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
    final tone = switch (name.split('.').last.toLowerCase()) {
      'pdf' => const Color(0xffdf454b),
      'zip' || 'rar' || '7z' || 'tar' => const Color(0xffdf8b12),
      _ => switch (_category(name)) {
        'Videos' => const Color(0xff7951db),
        'Audio' => const Color(0xffc6498f),
        'Photos' => const Color(0xff099e89),
        _ => c.accent,
      },
    };
    final media = ClipRRect(
      borderRadius: BorderRadius.circular(w.grid ? 14 : 9),
      child: ColoredBox(
        color: Color.alphaBlend(
          tone.withValues(alpha: c.dark ? .16 : .09),
          c.app,
        ),
        child:
            w.thumbnail ??
            Center(
              child: w.grid
                  ? _DocumentCover(name, tone)
                  : FileGlyph(name, size: 22),
            ),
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
            padding: const EdgeInsets.fromLTRB(3, 3, 3, 6),
            decoration: BoxDecoration(
              color: checked ? c.active : c.app,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                width: 1.5,
                color: checked ? c.accent : Colors.transparent,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedScale(
                        duration: motion(context, 180),
                        curve: Curves.easeOutCubic,
                        scale: checked ? .955 : 1,
                        child: media,
                      ),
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
                                        ? cobalt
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

class _DocumentCover extends StatelessWidget {
  const _DocumentCover(this.name, this.tone);
  final Color tone;
  final String name;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final extension = name.split('.').last.toUpperCase();
    return ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
          width: 62,
          height: 76,
          decoration: BoxDecoration(
            color: c.chip,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(6),
              topRight: Radius.circular(17),
              bottomLeft: Radius.circular(6),
              bottomRight: Radius.circular(6),
            ),
            border: Border.all(color: c.border),
            boxShadow: const [
              BoxShadow(
                color: Color(0x15152a55),
                blurRadius: 9,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                switch (_category(name)) {
                  'Videos' => Icons.play_circle_fill_rounded,
                  'Audio' => Icons.graphic_eq_rounded,
                  'Photos' => Icons.landscape_rounded,
                  'Documents' => Icons.subject_rounded,
                  _ =>
                    ['ZIP', 'RAR', '7Z', 'TAR'].contains(extension)
                        ? Icons.folder_zip_rounded
                        : Icons.insert_drive_file_rounded,
                },
                size: 32,
                color: tone,
              ),
              if (name.contains('.') &&
                  RegExp(r'^[A-Z0-9]{1,5}$').hasMatch(extension)) ...[
                const SizedBox(height: 5),
                Text(
                  extension,
                  textScaler: TextScaler.noScaling,
                  style: c
                      .text(
                        11,
                        color: c.dark
                            ? c.ink
                            : Color.lerp(tone, Colors.black, .22),
                        weight: FontWeight.w700,
                      )
                      .copyWith(letterSpacing: .6),
                ),
              ],
            ],
          ),
        ),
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
        speed: waiting || failed ? 0 : speed,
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
