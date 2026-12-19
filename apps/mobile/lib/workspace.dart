part of 'dashboard.dart';

const _label = TextStyle(
  fontSize: 16,
  fontWeight: FontWeight.w600,
  letterSpacing: -.25,
);
Duration _motion(BuildContext context) =>
    Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 220);

class _Workspace extends StatefulWidget {
  const _Workspace({required super.key, required this.data});
  final Dashboard data;
  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  Dashboard get data => widget.data;
  int filter = 0, tab = 0;
  bool? useGrid;
  String? category;
  void chooseCategory(String? type) {
    HapticFeedback.selectionClick();
    setState(() {
      category = type;
      selected.clear();
    });
  }

  final selected = <String>{};
  bool get waiting => !data.isClient && data.devices.isEmpty;
  bool get pairingOnly => waiting && data.files.isEmpty && data.sending == null;
  void _changeTab(int value) {
    if (value == tab) return;
    HapticFeedback.selectionClick();
    setState(() => tab = value);
  }

  void _toggle(String id) {
    HapticFeedback.lightImpact();
    setState(() {
      if (!selected.add(id)) selected.remove(id);
    });
  }

  void _clear() => setState(selected.clear);
  String? sender;
  final scroll = ScrollController();
  final pairing = ValueNotifier<Dashboard?>(null);

  @override
  void dispose() {
    pairing.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_Workspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (selected.isNotEmpty) {
      selected.retainAll(
        data.files.where(_receivable).map((f) => f['id']).whereType<String>(),
      );
    }
    if (sender != null && !data.connectedDevices.containsKey(sender)) {
      sender = null;
    }
    if (pairing.value != null) {
      final joined = data.devices.length > oldWidget.data.devices.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && pairing.value != null) {
          pairing.value = joined ? null : data;
        }
      });
    }
    if (data.sending != null && oldWidget.data.sending == null) {
      tab = 0;
      filter = 0;
      sender = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && scroll.hasClients) scroll.jumpTo(0);
      });
    }
  }

  Future<void> _invite() async {
    if (data.pin.isEmpty) data.renew();
    if (data.qrUrl?.isNotEmpty != true) data.renewQr?.call();
    pairing.value = data;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => ValueListenableBuilder<Dashboard?>(
        valueListenable: pairing,
        builder: (context, current, _) {
          if (current == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (sheetContext.mounted &&
                  ModalRoute.of(sheetContext)?.isCurrent == true) {
                Navigator.pop(sheetContext);
              }
            });
            return const SizedBox.shrink();
          }
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
              child: _Pairing(data: current),
            ),
          );
        },
      ),
    );
    if (mounted) pairing.value = null;
  }

  void _select(int i) {
    if (i < 0 || i > 2 || (filter == i && sender == null)) return;
    HapticFeedback.selectionClick();
    setState(() {
      category = null;
      filter = i;
      sender = null;
      selected.clear();
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Widget _settings(bool devices) {
    final d = data;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        MediaQuery.paddingOf(context).bottom + 98,
      ),
      children: [
        Text(devices ? 'Connected devices' : 'More', style: title),
        const SizedBox(height: 14),
        if (devices) ...[
          if (waiting)
            const Text('Waiting for a device…', style: body)
          else ...[
            const Text(
              'Tap a device to see its files. Files you send are shared with everyone in this session.',
              style: body,
            ),
            for (final entry in data.connectedDevices.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: DeviceAvatar(entry.value),
                title: Text(entry.value),
                trailing: const _Dot(),
                onTap: () {
                  _changeTab(0);
                  setState(() {
                    category = null;
                    filter = 2;
                    sender = entry.key;
                    selected.clear();
                  });
                },
              ),
            if (d.connectedDevices.isEmpty)
              for (final name
                  in d.devices.isEmpty ? [d.peerTitle ?? 'Host'] : d.devices)
                ListTile(
                  leading: const Icon(Icons.devices_rounded),
                  title: Text(name),
                  trailing: const _Dot(),
                ),
          ],
          if (d.localName != null)
            Text('This device · ${d.localName}', style: body),
          if (!d.isClient) ...[
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _invite,
              icon: const Icon(Icons.qr_code),
              label: const Text('Pair another device'),
            ),
          ],
        ] else ...[
          d._settingsGroups(context, (action) => action()),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final dockInset = bottom + 4;
    final transfers = tab == 0 && !pairingOnly;
    final compact = MediaQuery.sizeOf(context).height < 480;
    final grid =
        useGrid ??
        (!compact && MediaQuery.textScalerOf(context).scale(13) <= 17);
    final combined =
        compact && transfers && MediaQuery.sizeOf(context).width >= 650;
    final header = _Header(data: d, devices: () => _changeTab(1));
    final controls = Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Row(
        spacing: 10,
        children: [
          Expanded(child: _Segments(filter, _select)),
          _ViewMode(grid, (value) {
            if (value == grid) return;
            HapticFeedback.selectionClick();
            setState(() => useGrid = value);
          }),
        ],
      ),
    );
    return GestureDetector(
      onHorizontalDragEnd: transfers
          ? (details) {
              final speed = details.primaryVelocity ?? 0;
              if (speed.abs() > 110) _select(filter + (speed < 0 ? 1 : -1));
            }
          : null,
      child: Stack(
        children: [
          Column(
            children: [
              if (combined)
                Row(
                  children: [
                    Expanded(child: header),
                    Expanded(child: controls),
                  ],
                )
              else ...[
                header,
                if (transfers) controls,
              ],
              Expanded(
                child: KeyedSubtree(
                  key: ValueKey((tab, pairingOnly)),
                  child: _FadeSlideIn(
                    child: tab != 0
                        ? _settings(tab == 1)
                        : pairingOnly
                        ? SingleChildScrollView(
                            padding: EdgeInsets.fromLTRB(
                              20,
                              12,
                              20,
                              bottom + 96,
                            ),
                            child: _Pairing(data: d),
                          )
                        : AnimatedSwitcher(
                            duration: motion(context, 180),
                            switchInCurve: Curves.easeOutCubic,
                            transitionBuilder: (child, a) => FadeTransition(
                              opacity: a,
                              child: SlideTransition(
                                position: Tween(
                                  begin: const Offset(0, .03),
                                  end: Offset.zero,
                                ).animate(a),
                                child: child,
                              ),
                            ),
                            child: _Transfers(
                              key: ValueKey((grid, filter, category, sender)),
                              state: this,
                              grid: grid,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
          if (bottom > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: dockInset,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: context.colors.app),
                ),
              ),
            ),
          if (transfers)
            Positioned(
              left: 16,
              right: 16,
              bottom: dockInset + 72,
              child: _Actions(
                count: selected.length,
                clear: _clear,
                save: d.savingAll
                    ? null
                    : () {
                        d.saveSelection?.call(Set.of(selected));
                        _clear();
                      },
                send: d.busy
                    ? null
                    : waiting
                    ? _invite
                    : d.send,
                waiting: waiting,
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: dockInset,
            child: _Segments(tab, _changeTab, deviceCount: d.devices.length),
          ),
        ],
      ),
    );
  }
}

class _Pairing extends StatefulWidget {
  const _Pairing({required this.data});
  final Dashboard data;

  @override
  State<_Pairing> createState() => _PairingState();
}

class _PairingState extends State<_Pairing> {
  Dashboard get data => widget.data;
  Timer? _reset;
  String? _copied;
  String? _problem;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  void _feedback({String? copied, String? problem}) {
    if (!mounted) return;
    _reset?.cancel();
    setState(() {
      _copied = copied;
      _problem = problem;
    });
    _reset = Timer(Duration(seconds: problem == null ? 2 : 4), () {
      if (mounted) {
        setState(() {
          _copied = null;
          _problem = null;
        });
      }
    });
  }

  Future<void> _copy(String value) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      _feedback(copied: value);
    } on PlatformException {
      _feedback(problem: 'Could not copy. Try sharing the link.');
    }
  }

  Widget _copyLabel(String value, String label) => Semantics(
    liveRegion: true,
    child: AnimatedSwitcher(
      duration: _motion(context),
      child: Text(
        _copied == value ? 'Copied' : label,
        key: ValueKey(_copied == value),
      ),
    ),
  );

  Future<void> _share(BuildContext context, String url) async {
    try {
      await const MethodChannel(
        'synq/sharing',
      ).invokeMethod<void>('shareLink', url);
    } on PlatformException {
      _feedback(problem: 'Unable to share. Copy the link instead.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final qr = d.qrUrl;
    final hasQr = qr != null && qr.isNotEmpty;
    final c = context.colors;
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    final scan = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.qr_code_scanner_rounded, color: c.accent, size: 24),
        const SizedBox(height: 8),
        Text(
          'Scan with Synq or your camera',
          style: c.text(15, weight: FontWeight.w700),
        ),
        if (d.renewQr != null)
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              alignment: Alignment.centerLeft,
            ),
            onPressed: d.renewQr,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('New QR code', style: TextStyle(fontSize: 12)),
          ),
      ],
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              d.devices.isEmpty ? 'Pair a device' : 'Pair another device',
              style: c
                  .text(26, weight: FontWeight.w700)
                  .copyWith(letterSpacing: -.9),
            ),
            if (d.devices.isEmpty)
              Row(
                children: [
                  const _Dot(),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      'Waiting for a device…',
                      style: c.text(13, color: c.muted),
                    ),
                  ),
                ],
              ),
            if (_problem != null)
              Semantics(liveRegion: true, child: Text(_problem!)),
            if (d.fingerprint != null) ...[
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.shield_outlined, size: 18, color: c.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Before you open the link',
                          style: _label.copyWith(fontSize: 13, color: c.ink),
                        ),
                        Text(
                          'If your browser says “Not private”, only proceed if the address and fingerprint match.',
                          style: c.text(12, color: c.muted),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () => d._verify(context),
                          child: const Text(
                            'Verify fingerprint',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
            if (hasQr)
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 18),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  gradient: LinearGradient(
                    colors: [c.radar, c.activeBorder],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final stacked = large || box.maxWidth < 284;
                    final size = stacked
                        ? math.min(214.0, box.maxWidth)
                        : math.min(204.0, box.maxWidth * .56);
                    final code = AnimatedSwitcher(
                      duration: motion(context, 220),
                      layoutBuilder: (current, previous) =>
                          current ?? const SizedBox.shrink(),
                      child: ClipRRect(
                        key: ValueKey(qr),
                        borderRadius: BorderRadius.circular(14),
                        child: QrImageView(
                          data: qr,
                          size: size,
                          padding: const EdgeInsets.all(14),
                          backgroundColor: Colors.white,
                          semanticsLabel: 'Single-use Synq invitation',
                        ),
                      ),
                    );
                    return stacked
                        ? Column(spacing: 10, children: [code, scan])
                        : Row(
                            spacing: 16,
                            children: [
                              code,
                              Expanded(child: scan),
                            ],
                          );
                  },
                ),
              ),
            if (!hasQr && d.renewQr != null)
              TextButton(
                onPressed: d.renewQr,
                child: const Text('New QR code'),
              ),
            Text(
              hasQr ? 'Or pair in a browser' : 'Pair in a browser',
              style: c.text(17, weight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Open this address and enter the code.',
              style: c.text(13, color: c.muted),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          d.address!,
                          style: c.text(13, mono: true),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy address',
                        onPressed: () => _copy(d.address!),
                        icon: Icon(
                          _copied == d.address!
                              ? Icons.check_rounded
                              : Icons.copy_rounded,
                          size: 18,
                          color: c.accent,
                        ),
                      ),
                    ],
                  ),
                  Divider(color: c.border, height: 12),
                  if (d.pin.length == 6)
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SelectableText(
                          '${d.pin.substring(0, 3)} ${d.pin.substring(3)}',
                          style: c
                              .text(
                                28,
                                color: c.accent,
                                mono: true,
                                weight: FontWeight.w700,
                              )
                              .copyWith(letterSpacing: 2),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 5,
                          children: [
                            Icon(
                              Icons.timer_outlined,
                              size: 15,
                              color: c.muted,
                            ),
                            Text(
                              _formatCountdown(d.pinRemainingSeconds),
                              semanticsLabel:
                                  'Expires in ${_formatCountdown(d.pinRemainingSeconds)}',
                              style: c.text(13, color: c.muted, mono: true),
                            ),
                          ],
                        ),
                      ],
                    )
                  else
                    TextButton(
                      onPressed: d.renew,
                      child: const Text('Get a new code'),
                    ),
                ],
              ),
            ),
            if (hasQr) ...[
              const SizedBox(height: 14),
              Flex(
                direction: large ? Axis.vertical : Axis.horizontal,
                spacing: 10,
                children: [
                  Flexible(
                    flex: large ? 0 : 3,
                    fit: FlexFit.tight,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => _copy(qr),
                      icon: Icon(
                        _copied == qr
                            ? Icons.check_rounded
                            : Icons.link_rounded,
                        size: 18,
                      ),
                      label: _copyLabel(qr, 'Copy invite link'),
                    ),
                  ),
                  if (Platform.isIOS || Platform.isAndroid)
                    Flexible(
                      flex: large ? 0 : 2,
                      fit: FlexFit.tight,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () => _share(context, qr),
                        icon: const Icon(Icons.share_outlined, size: 17),
                        label: const Text('Share'),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
