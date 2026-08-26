/// The transport abstraction: everything the terminal needs, nothing about how
/// the bytes travel. SSH, Telnet, Serial and raw-TCP all implement this.
library;
import 'dart:async';
import 'dart:typed_data';

enum SessionState { connecting, connected, closed, error }

abstract class Session {
  /// Bytes arriving from the far end, to be written into the terminal.
  Stream<Uint8List> get output;

  /// Connection-state transitions (drives the tab status dot).
  Stream<SessionState> get state;

  /// Send user keystrokes to the far end.
  void write(Uint8List data);

  /// Terminal was resized (cols × rows). No-op for transports that don't care.
  void resize(int cols, int rows);

  /// Completes when the session ends (clean or error).
  Future<void> get done;

  /// The far-end host key fingerprint, once known (SSH only; null otherwise).
  String? get fingerprint;

  void close();
}
