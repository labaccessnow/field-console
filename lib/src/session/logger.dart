/// Session logging: tee raw output to a timestamped file. Filename is derived
/// deterministically so it's testable without touching the clock at write time.
library;
import 'dart:io';
import 'dart:typed_data';

String logFileName(String connectionName, DateTime when) {
  final safe = connectionName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  String two(int n) => n.toString().padLeft(2, '0');
  final ts = '${when.year}${two(when.month)}${two(when.day)}'
      '-${two(when.hour)}${two(when.minute)}${two(when.second)}';
  return '$safe-$ts.log';
}

class SessionLogger {
  IOSink? _sink;

  Future<String> open(String dir, String connectionName, DateTime when) async {
    final path = '$dir/${logFileName(connectionName, when)}';
    await Directory(dir).create(recursive: true);
    _sink = File(path).openWrite(mode: FileMode.append);
    return path;
  }

  void add(Uint8List data) => _sink?.add(data);

  Future<void> close() async {
    await _sink?.flush();
    await _sink?.close();
    _sink = null;
  }
}
