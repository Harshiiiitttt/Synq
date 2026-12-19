part of 'main.dart';

extension _Preferences on _PhoneSessionState {
  Future<void> _loadPreferences(Directory dir) async {
    final file = File('${dir.path}/synq_preferences.json');
    _settingsFile = file;
    try {
      if (!await file.exists()) return;
      final settings = jsonDecode(await file.readAsString()) as Map;
      _review = settings['review'] != false;
      _remember = settings['remember'] == true;
      final savedInstallId = settings['installId'];
      if (savedInstallId is String &&
          RegExp(r'^[a-fA-F0-9-]{16,64}$').hasMatch(savedInstallId)) {
        _installId = savedInstallId;
      }
      _telemetry.installId = _installId;
      if (_remember) {
        _history = (settings['history'] as List)
            .whereType<Map<String, dynamic>>()
            .take(200)
            .toList();
      }
    } catch (_) {
      if (mounted) notify('Could not load transfer preferences.');
    }
  }

  void _persist() {
    final file = _settingsFile;
    if (file == null) return;
    final data = jsonEncode({
      'review': _review,
      'remember': _remember,
      'installId': _installId,
      'history': _history,
    });
    _saving = _saving.then((_) async {
      try {
        final pending = File('${file.path}.tmp');
        await pending.writeAsString(data, flush: true);
        await pending.rename(file.path);
      } on FileSystemException {
        if (mounted) notify('Could not save transfer preferences.');
      }
    });
  }

  void _record(List<Map<String, dynamic>> files, Iterable<String> devices) {
    if (!_remember) return;
    final now = DateTime.now().toIso8601String();
    final added = <Map<String, dynamic>>[];
    for (final file in files) {
      final id = file['id'];
      if (id is! String || !_logged.add(id)) continue;
      final own = file['isOwn'] == true;
      added.add({
        'name': file['name'],
        'size': file['size'],
        'own': own,
        'time': now,
        'device': own
            ? (devices.isEmpty ? 'Shared session' : devices.join(', '))
            : file['sender'] ?? 'Nearby device',
      });
    }
    if (added.isEmpty) return;
    _history = [...added, ..._history].take(200).toList();
    _persist();
  }

  void _showPreferences() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Appearance & transfers', style: title),
                SwitchListTile(
                  title: const Text('Dark mode'),
                  value: ctx.colors.dark,
                  onChanged: (v) => widget.changeTheme?.call(
                    v ? ThemeMode.dark : ThemeMode.light,
                  ),
                ),
                SwitchListTile(
                  title: const Text('Review multiple files'),
                  subtitle: const Text('Reorder the queue before sharing.'),
                  value: _review,
                  onChanged: (v) {
                    update(() => _review = v);
                    _persist();
                  },
                ),
                const Divider(),
                SwitchListTile(
                  title: const Text('Keep transfer history'),
                  subtitle: const Text(
                    'Store the last 200 file names, sizes, devices and dates on this phone. Turning this off clears history.',
                  ),
                  value: _remember,
                  onChanged: (v) {
                    update(() {
                      _remember = v;
                      if (!v) _history.clear();
                      _logged.addAll(
                        (host?.files ?? client?.files ?? [])
                            .map((f) => f['id'])
                            .whereType<String>(),
                      );
                    });
                    _persist();
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.storage_outlined),
                  title: const Text('Session storage'),
                  subtitle: Text(
                    '${fileSize((host?.files ?? []).fold<int>(0, (n, f) => n + (f['size'] as int? ?? 0)))} hosted here · Temporary files clear when sharing ends.',
                  ),
                ),
                if (_history.isNotEmpty)
                  TextButton.icon(
                    icon: const Icon(Icons.delete_outline),
                    label: Text('Clear history (${_history.length})'),
                    onPressed: () {
                      update(_history.clear);
                      _persist();
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showHistory() {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final item in _history) {
      final day = MaterialLocalizations.of(
        context,
      ).formatMediumDate(DateTime.parse(item['time']));
      (groups['$day · ${item['device']}'] ??= []).add(item);
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            const Text('Transfer history', style: title),
            if (groups.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  _remember
                      ? 'No completed transfers yet.'
                      : 'Enable history in Appearance & transfers to keep a local record.',
                ),
              ),
            for (final group in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 18, bottom: 6),
                child: Text(
                  group.key,
                  style: ctx.colors.text(
                    14,
                    weight: FontWeight.w600,
                    color: ctx.colors.accent,
                  ),
                ),
              ),
              for (final item in group.value)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    item['own'] ? Icons.north_east : Icons.south_west,
                  ),
                  title: Text(
                    item['name'],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(fileSize(item['size'] ?? 0)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
