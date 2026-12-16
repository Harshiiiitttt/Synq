import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'peer_client.dart';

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

  Future<void> remember(File file, String name, String digest) async {
    final preview = await _read(file, name);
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

  Widget? build(
    Map<String, dynamic> file,
    File Function(String)? local,
    PeerClient? peer,
  ) {
    if (_kind(file['name'] as String) == null ||
        file.containsKey('verifiedBytes') ||
        file['failed'] == true) {
      return null;
    }
    return FutureBuilder<Object?>(
      future: _load(file, local, peer).catchError((Object _) => null),
      builder: (context, snapshot) {
        final data = snapshot.data;
        return AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: switch (data) {
            Uint8List bytes => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  bytes,
                  height: 176,
                  fit: BoxFit.contain,
                  semanticLabel: 'File preview',
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
            String text when text.isNotEmpty => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(text, maxLines: 5, overflow: TextOverflow.ellipsis),
            ),
            _ => const SizedBox.shrink(),
          },
        );
      },
    );
  }
}
