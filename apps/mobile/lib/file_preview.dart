import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'peer_client.dart';
import 'synq_theme.dart';

const _remoteLimit = 16 * 1024 * 1024;

String? _kind(String name) => switch (name.split('.').last.toLowerCase()) {
  'jpg' ||
  'jpeg' ||
  'png' ||
  'webp' ||
  'gif' ||
  'bmp' ||
  'avif' ||
  'heic' ||
  'heif' => 'image',
  'mp4' || 'mov' || 'mkv' || 'avi' || 'webm' || 'm4v' => 'video',
  'txt' || 'md' || 'csv' || 'log' => 'text',
  'pdf' => 'pdf',
  'docx' => 'docx',
  _ => null,
};

/// Only thumbnails survive Android picker cleanup. A sender never needs to
/// request their own file from the host.
class FilePreviews {
  final _sent = <String, Object>{};

  Future<Object?>? prepareImage(File file, String name) =>
      _kind(name) == 'image' ? _read(file, name) : null;

  Future<void> remember(
    File file,
    String name,
    String digest, {
    Future<Object?>? prepared,
  }) async {
    final preview = await (prepared ?? _read(file, name));
    if (preview == null ||
        (preview is Uint8List && preview.length > 512 * 1024)) {
      return;
    }
    _sent[digest] = preview;
    if (_sent.length > 12) _sent.remove(_sent.keys.first);
  }

  Future<Object?> _read(File file, String name) async {
    final kind = _kind(name);
    if (kind == null) return null;
    try {
      if (kind == 'text') {
        final reader = await file.open();
        try {
          return utf8
              .decode(await reader.read(1024), allowMalformed: true)
              .trim();
        } finally {
          await reader.close();
        }
      }
      return await const MethodChannel('synq/sharing')
          .invokeMethod<Object>('fileThumbnail', {
            'path': file.path,
            'type': kind,
            'extension': name.split('.').last.toLowerCase(),
          })
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // Unsupported codecs and inaccessible files still have transfer details.
      return null;
    }
  }

  Future<Object?> _load(
    Map<String, dynamic> file,
    File Function(String)? local,
    PeerClient? peer,
  ) async {
    final name = file['name'] as String;
    final id = file['id'] as String;
    if (local != null) return _read(local(id), name);
    if (file['isOwn'] == true) return _sent[file['sha256']];
    if (peer == null || (file['size'] as int) > _remoteLimit) return null;
    final temp = await peer.downloadToTemp(id, name, maxBytes: _remoteLimit);
    try {
      return await _read(temp, name);
    } finally {
      await temp.parent.delete(recursive: true);
    }
  }

  // Share a bounded set of decoded preview requests between the scrolling
  // gallery and the sheet. Serialize reads so a gallery can't flood the host.
  final _cache = <String, Future<Object?>>{};
  Future<void> _tail = Future.value();
  Future<Object?> _preview(
    Map<String, dynamic> file,
    File Function(String)? local,
    PeerClient? peer,
  ) {
    final id = file['id'] as String;
    final previous = _cache.remove(id);
    if (previous != null) return _cache[id] = previous;
    final result = _tail
        .then((_) => _load(file, local, peer))
        .catchError((Object _) => null);
    _tail = result.then((value) {
      if ((value == null && file['isOwn'] == true) ||
          (value is Uint8List && value.length > 512 * 1024)) {
        if (_cache[id] == result) _cache.remove(id);
      }
    });
    if (_cache.length >= 24) _cache.remove(_cache.keys.first);
    return _cache[id] = result;
  }

  Widget? thumbnail(
    Map<String, dynamic> file,
    File Function(String)? local,
    PeerClient? peer,
  ) {
    if (!const {'image', 'pdf', 'video'}.contains(_kind(file['name']))) {
      return null;
    }
    return build(file, local, peer, thumbnail: true);
  }

  Widget? build(
    Map<String, dynamic> file,
    File Function(String)? local,
    PeerClient? peer, {
    bool thumbnail = false,
  }) {
    final kind = _kind(file['name']);
    if (kind == null ||
        file.containsKey('verifiedBytes') ||
        file['failed'] == true) {
      return null;
    }
    return _render(kind, _preview(file, local, peer), thumbnail);
  }

  Widget? sendingThumbnail(Future<Object?>? pending) =>
      pending == null ? null : _render('image', pending, true);

  Widget _render(String kind, Future<Object?> future, bool thumbnail) {
    return FutureBuilder<Object?>(
      key: ObjectKey(future),
      future: future,
      builder: (context, snapshot) {
        final fallback = Center(
          child: Icon(
            switch (kind) {
              'image' => Icons.image_outlined,
              'video' => Icons.movie_outlined,
              'pdf' => Icons.picture_as_pdf_outlined,
              _ => Icons.description_outlined,
            },
            size: thumbnail ? 26 : 36,
            color: context.colors.muted,
          ),
        );
        return switch (snapshot.data) {
          Uint8List bytes => Image.memory(
            bytes,
            fit: thumbnail ? BoxFit.cover : BoxFit.contain,
            semanticLabel: 'File preview',
            errorBuilder: (_, _, _) => fallback,
          ),
          String text when text.isNotEmpty => Padding(
            padding: const EdgeInsets.all(14),
            child: SingleChildScrollView(
              child: Text(text, style: context.colors.text(13)),
            ),
          ),
          _ => fallback,
        };
      },
    );
  }
}
