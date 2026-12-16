import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

Future<Uint8List> Function(Uint8List)? nativeDigest;

Future<String> chunkDigest(Uint8List bytes) async {
  final native = nativeDigest;
  if (native != null) return Digest(await native(bytes)).toString();
  if (bytes.length < 256 * 1024) return sha256.convert(bytes).toString();
  return Isolate.run(() => sha256.convert(bytes).toString());
}

/// Gate file preparation and network writes without dropping the current offset.
class TransferPause {
  Completer<void>? _gate;
  bool get paused => _gate != null;
  void pause() => _gate ??= Completer<void>();
  Future<void> wait() async {
    while (_gate != null) {
      await _gate!.future;
    }
  }

  void resume() {
    _gate?.complete();
    _gate = null;
  }
}

// Scan off the TLS isolate using a single bounded buffer.
Future<String> _scan(String path, SendPort? progress) async {
  final file = File(path).openSync();
  try {
    final buffer = Uint8List(512 * 1024);
    final output = _Result();
    final sink = sha256.startChunkedConversion(output);
    var total = 0;
    while (true) {
      final n = file.readIntoSync(buffer);
      if (n == 0) break;
      sink.addSlice(buffer, 0, n, false);
      total += n;
      progress?.send(total);
      // Yield to isolate control messages every 4 MiB during preparation.
      if (progress != null && total % (4 * 1024 * 1024) == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    sink.close();
    return output.value.toString();
  } finally {
    file.closeSync();
  }
}

class _Result implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest result) => value = result;
  @override
  void close() {}
}

Future<String> fileDigest(String path) => Isolate.run(() => _scan(path, null));

void _prepare((String, SendPort) job) async {
  final (path, port) = job;
  try {
    port.send(await _scan(path, port));
  } catch (error) {
    port.send(FileSystemException(error.toString(), path));
  }
}

Future<String> prepareDigest(
  String path,
  void Function(int) progress, {
  TransferPause? pause,
}) async {
  final events = ReceivePort();
  Isolate? worker;
  try {
    worker = await Isolate.spawn(
      _prepare,
      (path, events.sendPort),
      onExit: events.sendPort,
      onError: events.sendPort,
    );
    await for (final event in events) {
      if (pause != null && pause.paused) {
        final capability = worker.pause();
        try {
          await pause.wait();
        } finally {
          worker.resume(capability);
        }
      }
      if (event is int) {
        progress(event);
      } else if (event is String) {
        return event;
      } else {
        throw FileSystemException('Could not read file.', path);
      }
    }
    throw FileSystemException('File check interrupted.', path);
  } finally {
    events.close();
    worker?.kill(priority: Isolate.immediate);
  }
}
