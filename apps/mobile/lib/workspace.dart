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
      filter = i;
      sender = null;
      selected.clear();
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Widget _settings(bool devices) {
    final c = context.colors;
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
                leading: Icon(Icons.devices_rounded, color: c.accent),
                title: Text(entry.value),
                trailing: const _Dot(),
                onTap: () {
                  _changeTab(0);
                  setState(() {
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
          if (d.openTrusted != null)
            ListTile(
              leading: const Icon(Icons.devices),
              title: const Text('Trusted devices'),
              onTap: d.openTrusted,
            ),
          if (d.fingerprint != null)
            ListTile(
              leading: const Icon(Icons.lock_outline),
              title: const Text('Verify connection'),
              onTap: () => d._verify(context),
            ),
          if (d.openUpdate != null)
            ListTile(
              leading: const Icon(Icons.system_update_alt),
              title: Text('Update available · ${d.updateVersion}'),
              onTap: d.openUpdate,
            ),
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text('Help'),
            onTap: () => d._help(context),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.power_settings_new),
            title: Text(d.isClient ? 'Disconnect' : 'End session'),
            onTap: d.busy ? null : d.stop,
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final bottom = MediaQuery.paddingOf(context).bottom;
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
                child: tab != 0
                    ? _settings(tab == 1)
                    : pairingOnly
                    ? SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20, 12, 20, bottom + 96),
                        child: _FadeSlideIn(child: _Pairing(data: d)),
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
                          key: ValueKey(grid),
                          state: this,
                          grid: grid,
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
              height: bottom + 12,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        context.colors.app.withValues(alpha: 0),
                        context.colors.app,
                        context.colors.app,
                      ],
                      stops: const [0, .5, 1],
                    ),
                  ),
                ),
              ),
            ),
          if (transfers)
            Positioned(
              left: 16,
              right: 16,
              bottom: bottom + 84,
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
            left: 16,
            right: 16,
            bottom: bottom + 12,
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
    return Column(
      children: [
        Text(
          d.devices.isEmpty ? 'Pair a device' : 'Pair another device',
          style: title,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        if (_problem != null)
          Semantics(liveRegion: true, child: Text(_problem!)),
        if (d.devices.isEmpty) const Text('Waiting for a device…', style: body),
        if (d.fingerprint != null) ...[
          const SizedBox(height: 16),
          const Text(
            'Before you open the link',
            style: _label,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          const Text(
            'A browser may say “Not private” for this temporary link. Open Advanced and proceed only if the address and fingerprint match.',
            style: body,
            textAlign: TextAlign.center,
          ),
          TextButton.icon(
            onPressed: () => d._verify(context),
            icon: const Icon(Icons.lock_outline, size: 17),
            label: const Text('Verify fingerprint'),
          ),
        ],
        if (hasQr) ...[
          const SizedBox(height: 8),
          QrImageView(
            data: qr,
            size: 196,
            padding: const EdgeInsets.all(12),
            backgroundColor: Colors.white,
            semanticsLabel: 'Single-use Synq invitation',
          ),
          const Text(
            'Scan with Synq or your camera',
            style: body,
            textAlign: TextAlign.center,
          ),
        ],
        if (d.renewQr != null)
          TextButton.icon(
            onPressed: d.renewQr,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('New QR code'),
          ),
        const Divider(height: 30),
        const Text(
          'Or open this address and enter the code',
          style: body,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SelectableText(
              d.address!,
              style: _label,
              textAlign: TextAlign.center,
            ),
            TextButton.icon(
              onPressed: () => _copy(d.address!),
              icon: Icon(
                _copied == d.address!
                    ? Icons.check_rounded
                    : Icons.copy_outlined,
                size: 18,
              ),
              label: _copyLabel(d.address!, 'Copy address'),
            ),
          ],
        ),
        if (d.pin.length == 6) ...[
          const SizedBox(height: 14),
          SelectableText(
            '${d.pin.substring(0, 3)} ${d.pin.substring(3)}',
            style: const TextStyle(
              fontSize: 32,
              letterSpacing: 3,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              const Text('Expires in ', style: body),
              Text(_formatCountdown(d.pinRemainingSeconds), style: body),
            ],
          ),
        ] else
          TextButton(onPressed: d.renew, child: const Text('Get a new code')),
        if (hasQr) ...[
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () => _copy(qr),
                icon: Icon(
                  _copied == qr ? Icons.check_rounded : Icons.copy_outlined,
                  size: 18,
                ),
                label: _copyLabel(qr, 'Copy invite link'),
              ),
              if (Platform.isIOS || Platform.isAndroid)
                FilledButton.icon(
                  onPressed: () => _share(context, qr),
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: const Text('Share'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
