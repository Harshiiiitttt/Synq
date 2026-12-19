part of 'dashboard.dart';

class _Segments extends StatefulWidget {
  const _Segments(this.index, this.onChanged, {this.deviceCount});
  final int index;
  final int? deviceCount;
  final ValueChanged<int> onChanged;

  @override
  State<_Segments> createState() => _SegmentsState();
}

class _SegmentsState extends State<_Segments> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final deviceCount = widget.deviceCount;
    final position = _drag ?? widget.index.toDouble();
    final dock = deviceCount != null;
    final labels = dock
        ? ['Transfers', 'Devices ($deviceCount)', 'More']
        : ['All', 'Sent', 'Received'];
    final strip = Stack(
      fit: StackFit.expand,
      children: [
        AnimatedAlign(
          duration: _drag != null
              ? Duration.zero
              : motion(context, dock ? 240 : 210),
          curve: Curves.easeOutCubic,
          alignment: Alignment(
            (position - 1) *
                (Directionality.of(context) == TextDirection.rtl ? -1 : 1),
            0,
          ),
          child: FractionallySizedBox(
            widthFactor: 1 / 3,
            heightFactor: 1,
            child: Align(
              alignment: dock
                  ? const Alignment(0, -.62)
                  : Alignment.bottomCenter,
              child: dock
                  ? Container(
                      width: 54,
                      height: 30,
                      decoration: BoxDecoration(
                        color: c.accent.withValues(alpha: c.dark ? .18 : .11),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    )
                  : FractionallySizedBox(
                      widthFactor: .68,
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: c.accent,
                          borderRadius: pill,
                        ),
                      ),
                    ),
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, label) in labels.indexed)
              Expanded(
                child: Builder(
                  builder: (context) {
                    final active = position.round() == i;
                    final color = active ? c.accent : c.muted;
                    return Semantics(
                      button: true,
                      selected: widget.index == i,
                      child: InkWell(
                        borderRadius: pill,
                        onTap: () => widget.onChanged(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 2,
                                children: [
                                  if (dock)
                                    SizedBox(
                                      height: 30,
                                      child: AnimatedScale(
                                        scale: active ? 1 : .92,
                                        curve: active
                                            ? Curves.easeOutBack
                                            : Curves.easeOutCubic,
                                        duration: motion(context, 230),
                                        child: Icon(
                                          [
                                            active
                                                ? Icons.folder_rounded
                                                : Icons.folder_outlined,
                                            Icons.devices_rounded,
                                            active
                                                ? Icons.tune_rounded
                                                : Icons.tune_outlined,
                                          ][i],
                                          color: color,
                                          size: 22,
                                        ),
                                      ),
                                    ),
                                  Text(
                                    label,
                                    style: c.text(
                                      dock ? 11.5 : 14,
                                      color: color,
                                      weight: dock && !active
                                          ? FontWeight.w500
                                          : FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ],
    );
    if (!dock) {
      return Container(
        height: 42,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.border)),
        ),
        child: strip,
      );
    }
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          height: 62,
          decoration: BoxDecoration(
            color: c.app.withValues(alpha: .94),
            border: Border(top: BorderSide(color: c.border)),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    void track(Offset point) {
                      final x = Directionality.of(context) == TextDirection.rtl
                          ? bounds.maxWidth - point.dx
                          : point.dx;
                      setState(
                        () => _drag = (x * 3 / bounds.maxWidth - .5).clamp(
                          0.0,
                          2.0,
                        ),
                      );
                    }

                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onHorizontalDragStart: (event) =>
                          track(event.localPosition),
                      onHorizontalDragUpdate: (event) =>
                          track(event.localPosition),
                      onHorizontalDragCancel: () =>
                          setState(() => _drag = null),
                      onHorizontalDragEnd: (_) {
                        final target = _drag?.round() ?? widget.index;
                        setState(() => _drag = null);
                        widget.onChanged(target);
                      },
                      child: strip,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewMode extends StatelessWidget {
  const _ViewMode(this.grid, this.change);
  final bool grid;
  final ValueChanged<bool> change;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.subtle,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          children: [
            for (final isGrid in [true, false])
              Semantics(
                selected: isGrid == grid,
                child: AnimatedContainer(
                  duration: motion(context, 160),
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: isGrid == grid ? c.app : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                    boxShadow: isGrid == grid
                        ? const [
                            BoxShadow(
                              color: Colors.black12,
                              blurRadius: 3,
                              offset: Offset(0, 1),
                            ),
                          ]
                        : [],
                  ),
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: isGrid ? 'Grid view' : 'List view',
                    icon: Icon(
                      isGrid
                          ? Icons.grid_view_rounded
                          : Icons.view_list_rounded,
                      size: 16,
                      color: isGrid == grid ? c.ink : c.muted,
                    ),
                    onPressed: () => change(isGrid),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.count,
    required this.save,
    required this.clear,
    required this.send,
    required this.waiting,
  });
  final int count;
  final VoidCallback? save, send;
  final VoidCallback clear;
  final bool waiting;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final duration = motion(context, 220);
    const curve = Curves.easeOutCubic;
    final show = count > 0;
    final wide = MediaQuery.sizeOf(context).width >= 600;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: IgnorePointer(
            ignoring: !show,
            child: AnimatedSlide(
              offset: Offset(0, show ? 0 : .35),
              curve: curve,
              duration: duration,
              child: AnimatedOpacity(
                opacity: show ? 1 : 0,
                duration: duration,
                curve: curve,
                child: AnimatedScale(
                  scale: show ? 1 : .94,
                  duration: duration,
                  curve: curve,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      borderRadius: pill,
                      boxShadow: [
                        BoxShadow(
                          blurRadius: 20,
                          offset: Offset(0, 8),
                          color: Colors.black26,
                        ),
                      ],
                    ),
                    child: Material(
                      color: c.batch,
                      borderRadius: pill,
                      child: SizedBox(
                        height: 44,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: InkWell(
                                onTap: save,
                                borderRadius: pill,
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                    left: 14,
                                    right: 6,
                                  ),
                                  child: Center(
                                    widthFactor: 1,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        '$count selected · Save',
                                        style: c.text(
                                          13,
                                          weight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            SizedBox.square(
                              dimension: 28,
                              child: IconButton(
                                padding: EdgeInsets.zero,
                                tooltip: 'Clear selection',
                                onPressed: clear,
                                icon: const Icon(
                                  Icons.close,
                                  size: 16,
                                  color: Color(0xff94a3b8),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 145),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: pill,
              boxShadow: [
                if (send != null)
                  BoxShadow(
                    color: c.accent.withValues(alpha: .32),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
              ],
            ),
            child: Material(
              color: send == null ? c.subtle : cobalt,
              borderRadius: pill,
              child: InkWell(
                borderRadius: pill,
                onTap: send,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        Icon(
                          waiting ? Icons.qr_code : Icons.add,
                          size: 18,
                          color: send == null ? c.muted : Colors.white,
                        ),
                        Text(
                          waiting
                              ? 'Pair'
                              : wide
                              ? 'Send files'
                              : 'Send',
                          style: c.text(
                            14,
                            weight: FontWeight.w600,
                            color: send == null ? c.muted : Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
