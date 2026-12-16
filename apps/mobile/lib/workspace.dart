part of 'dashboard.dart';

const _label = TextStyle(
  fontSize: 16,
  fontWeight: FontWeight.w600,
  color: ink,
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
  int filter = 0;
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
    if (pairing.value != null) {
      final joined = data.devices.length > oldWidget.data.devices.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && pairing.value != null) {
          pairing.value = joined ? null : data;
        }
      });
    }
    if (data.sending != null && oldWidget.data.sending == null) {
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

  Future<void> _chooseSender() async {
    final result = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Devices', style: title),
              const SizedBox(height: 8),
              const Text(
                'Filter the list by sender. Files you send are shared with everyone in the session.',
                style: body,
              ),
              for (final entry in {
                '': 'All devices',
                ...data.connectedDevices,
              }.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.value),
                  trailing: (sender ?? '') == entry.key
                      ? const Icon(Icons.check, color: blue)
                      : null,
                  onTap: () => Navigator.pop(sheet, entry.key),
                ),
              if (data.localName != null)
                Text('This device · ${data.localName}', style: body),
            ],
          ),
        ),
      ),
    );
    if (mounted && result != null) {
      setState(() {
        sender = result.isEmpty ? null : result;
        filter = sender == null ? 0 : 2;
      });
    }
  }

  void _select(int index) {
    if (index < 0 || index > 2) return;
    setState(() {
      filter = index;
      sender = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final waiting = !d.isClient && d.devices.isEmpty;
    final showPair = waiting && d.files.isEmpty && d.sending == null;
    final names = d.devices;
    final connectedName = d.isClient && names.length <= 1
        ? d.peerTitle ?? 'Host'
        : names.length == 1
        ? names.first
        : '${names.length} devices';
    final selected = sender != null && d.connectedDevices.containsKey(sender)
        ? sender
        : null;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showPair)
                  _FadeSlideIn(child: _Pairing(data: d))
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: d.connectedDevices.isEmpty
                              ? null
                              : _chooseSender,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                if (!waiting) ...[
                                  TweenAnimationBuilder<double>(
                                    key: ValueKey(names.length),
                                    tween: Tween(begin: 0, end: 1),
                                    duration: _motion(context),
                                    curve: Curves.easeOutBack,
                                    builder: (_, v, child) =>
                                        Transform.scale(scale: v, child: child),
                                    child: const Icon(
                                      Icons.check_circle_outline_rounded,
                                      size: 21,
                                      color: Color(0xff087458),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                Expanded(
                                  child: Text(
                                    waiting
                                        ? 'Waiting for a device…'
                                        : connectedName,
                                    style: _label,
                                  ),
                                ),
                                if (d.connectedDevices.isNotEmpty)
                                  const Icon(Icons.expand_more, color: muted),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (!d.isClient)
                        IconButton(
                          onPressed: _invite,
                          tooltip: 'Pair another device',
                          icon: const Icon(
                            Icons.person_add_alt_1_outlined,
                            color: blue,
                          ),
                        ),
                    ],
                  ),
                  const Divider(height: 28),
                  _Transfers(
                    data: d,
                    filter: filter,
                    select: _select,
                    sender: selected,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!showPair)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!waiting && d.devices.length > 1)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Text(
                        'Shared with everyone in this session',
                        style: TextStyle(fontSize: 13, color: muted),
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    child: _PressFeedback(
                      enabled: !d.busy,
                      child: FilledButton.icon(
                        onPressed: d.busy
                            ? null
                            : waiting
                            ? _invite
                            : d.send,
                        icon: Icon(waiting ? Icons.qr_code : Icons.add),
                        label: Text(
                          waiting
                              ? 'Pair a device'
                              : d.busy
                              ? (d.sending == null
                                    ? 'Selecting files…'
                                    : 'Sharing…')
                              : 'Send files',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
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
