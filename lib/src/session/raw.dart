/// Raw-TCP transport: bytes straight through, no protocol. For console-server
/// ports that speak neither SSH nor telnet.
library;
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'session.dart';

class RawSession implements Session {
  final _out = StreamController<Uint8List>.broadcast();
  final _state = StreamController<SessionState>.broadcast();
  final _done = Completer<void>();
  Socket? _socket;

  @override
  Stream<Uint8List> get output => _out.stream;
  @override
  Stream<SessionState> get state => _state.stream;
  @override
  Future<void> get done => _done.future;
  @override
  String? get fingerprint => null;

  Future<void> connect(String host, int port, {Socket? over}) async {
    _state.add(SessionState.connecting);
    try {
      _socket = over ??
          await Socket.connect(host, port, timeout: const Duration(seconds: 12));
      _state.add(SessionState.connected);
      _socket!.listen(
        (data) => _out.add(Uint8List.fromList(data)),
        onError: (_) {
          _state.add(SessionState.error);
          _finish();
        },
        onDone: _finish,
        cancelOnError: true,
      );
    } catch (e) {
      _state.add(SessionState.error);
      _finish();
    }
  }

  @override
  void write(Uint8List data) => _socket?.add(data);
  @override
  void resize(int cols, int rows) {}

  void _finish() {
    _state.add(SessionState.closed);
    if (!_done.isCompleted) _done.complete();
  }

  @override
  void close() {
    _socket?.destroy();
    _finish();
  }
}
