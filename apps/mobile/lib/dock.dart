part of 'dashboard.dart';

class _Segments extends StatelessWidget {
  const _Segments(this.index, this.onChanged, {this.deviceCount});
  final int index;
  final int? deviceCount;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dock = deviceCount != null;
    final labels = dock
        ? ['Transfers', 'Devices ($deviceCount)', 'More']
        : ['All', 'Sent', 'Received'];
    final strip = Stack(
      fit: StackFit.expand,
      children: [
        AnimatedAlign(
          duration: motion(context, dock ? 240 : 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment(index - 1.0, 0),
          child: FractionallySizedBox(
            widthFactor: 1 / 3,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: pill,
                color: dock ? c.accent.withValues(alpha: .12) : c.accent,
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
                    final active = index == i;
                    final color = active
                        ? (dock ? c.accent : Colors.white)
                        : c.muted;
                    return Semantics(
                      button: true,
                      selected: active,
                      child: InkWell(
                        borderRadius: pill,
                        onTap: () => onChanged(i),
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
                                    AnimatedScale(
                                      scale: active ? 1 : .92,
                                      duration: motion(context, 180),
                                      child: Icon(
                                        [
                                          Icons.near_me_rounded,
                                          Icons.devices_rounded,
                                          Icons.menu_rounded,
                                        ][i],
                                        color: color,
                                        size: 20,
                                      ),
                                    ),
                                  Text(
                                    label,
                                    style: c.text(
                                      dock ? 11 : 13,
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
        height: 36,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: c.subtle,
          borderRadius: pill,
          border: Border.all(color: c.border),
        ),
        child: strip,
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: pill,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .14),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: .05),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: pill,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: SizedBox(
                height: 62,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.app.withValues(alpha: .78),
                    borderRadius: pill,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: c.dark ? 0.12 : .9),
                    ),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: strip,
                    ),
                  ),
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
              color: send == null ? c.subtle : c.accent,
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
