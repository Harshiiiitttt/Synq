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

// Keep file scans off the isolate serving TLS, including during simultaneous
// local sharing and remote uploads. A single reusable buffer bounds memory.
String _scan(String path, SendPort? progress) {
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

void _prepare((String, SendPort) job) {
  final (path, port) = job;
  try {
    port.send(_scan(path, port));
  } catch (error) {
    port.send(FileSystemException(error.toString(), path));
  }
}

Future<String> prepareDigest(String path, void Function(int) progress) async {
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
