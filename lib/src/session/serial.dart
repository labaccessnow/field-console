/// Serial transport over flutter_libserialport.
library;
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_libserialport/flutter_libserialport.dart';

import '../model/connection.dart';
import 'session.dart';

/// Available serial ports on this machine.
List<String> availableSerialPorts() => SerialPort.availablePorts;

int _parityConst(String p) => switch (p) {
      'odd' => SerialPortParity.odd,
      'even' => SerialPortParity.even,
      _ => SerialPortParity.none,
    };

class SerialSession implements Session {
  final _out = StreamController<Uint8List>.broadcast();
  final _state = StreamController<SessionState>.broadcast();
  final _done = Completer<void>();
  final String portName;
  final SerialConfig cfg;
  SerialPort? _port;
  SerialPortReader? _reader;
  StreamSubscription? _sub;

  SerialSession(this.portName, this.cfg);

  @override
  Stream<Uint8List> get output => _out.stream;
  @override
  Stream<SessionState> get state => _state.stream;
  @override
  Future<void> get done => _done.future;
  @override
  String? get fingerprint => null;

  Future<void> connect() async {
    _state.add(SessionState.connecting);
    try {
      final port = SerialPort(portName);
      if (!port.openReadWrite()) {
        throw SerialPortError('could not open $portName');
      }
      final c = SerialPortConfig()
        ..baudRate = cfg.baud
        ..bits = cfg.dataBits
        ..parity = _parityConst(cfg.parity)
        ..stopBits = cfg.stopBits
        ..setFlowControl(cfg.flow == 'rtscts'
            ? SerialPortFlowControl.rtsCts
            : cfg.flow == 'xonxoff'
                ? SerialPortFlowControl.xonXoff
                : SerialPortFlowControl.none);
      port.config = c;
      _port = port;
      _reader = SerialPortReader(port);
      _sub = _reader!.stream.listen(
        (data) => _out.add(Uint8List.fromList(data)),
        onError: (_) {
          _state.add(SessionState.error);
          _finish();
        },
        onDone: _finish,
      );
      _state.add(SessionState.connected);
    } catch (e) {
      _state.add(SessionState.error);
      _out.add(Uint8List.fromList('\r\n[serial open failed: $e]\r\n'.codeUnits));
      _finish();
    }
  }

  @override
  void write(Uint8List data) => _port?.write(data);
  @override
  void resize(int cols, int rows) {}

  void _finish() {
    _state.add(SessionState.closed);
    if (!_done.isCompleted) _done.complete();
  }

  @override
  void close() {
    _sub?.cancel();
    _reader?.close();
    _port?.close();
    _port?.dispose();
    _finish();
  }
}
