/// Telnet transport with a pure, unit-testable option negotiator.
///
/// The [TelnetNegotiator] takes the raw byte stream, strips IAC command
/// sequences, answers option negotiation the way a terminal client should,
/// and hands back only the application data. It has no I/O, so the whole
/// protocol dance is tested without a socket.
library;
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'session.dart';

// Telnet commands (RFC 854) and options.
const _iac = 255;
const _dont = 254, _doo = 253, _wont = 252, _will = 251;
const _sb = 250, _se = 240;
const _optEcho = 1, _optSga = 3, _optTtype = 24, _optNaws = 31;

enum _S { data, iac, willS, wontS, doS, dontS, sb, sbIac }

class TelnetNegotiator {
  final String terminalType;
  int _cols = 80, _rows = 24;
  _S _s = _S.data;
  int _sbOpt = 0;
  final _sbBuf = <int>[];
  final _response = <int>[];

  TelnetNegotiator({this.terminalType = 'xterm-256color'});

  /// Feed raw bytes; returns the application data with all telnet commands
  /// removed. Call [takeResponse] afterwards for bytes to send back.
  List<int> feed(List<int> bytes) {
    final data = <int>[];
    for (final b in bytes) {
      switch (_s) {
        case _S.data:
          if (b == _iac) {
            _s = _S.iac;
          } else {
            data.add(b);
          }
        case _S.iac:
          switch (b) {
            case _iac:
              data.add(_iac); // escaped 0xFF
              _s = _S.data;
            case _will:
              _s = _S.willS;
            case _wont:
              _s = _S.wontS;
            case _doo:
              _s = _S.doS;
            case _dont:
              _s = _S.dontS;
            case _sb:
              _s = _S.sb;
              _sbBuf.clear();
            default:
              _s = _S.data; // ignore other 2-byte commands (GA, NOP, …)
          }
        case _S.willS:
          _onWill(b);
          _s = _S.data;
        case _S.wontS:
          // server won't do it; nothing required from us
          _s = _S.data;
        case _S.doS:
          _onDo(b);
          _s = _S.data;
        case _S.dontS:
          _reply(_wont, b); // acknowledge a DONT with WONT
          _s = _S.data;
        case _S.sb:
          if (b == _iac) {
            _s = _S.sbIac;
          } else {
            if (_sbBuf.isEmpty) _sbOpt = b;
            _sbBuf.add(b);
          }
        case _S.sbIac:
          if (b == _se) {
            _handleSubneg();
            _s = _S.data;
          } else {
            _sbBuf.add(b);
            _s = _S.sb;
          }
      }
    }
    return data;
  }

  void _onWill(int opt) {
    // Accept the server echoing and suppressing go-ahead; refuse the rest.
    if (opt == _optEcho || opt == _optSga) {
      _reply(_doo, opt);
    } else {
      _reply(_dont, opt);
    }
  }

  void _onDo(int opt) {
    // We agree to advertise terminal type, window size and go-ahead
    // suppression; decline anything else.
    if (opt == _optTtype || opt == _optNaws || opt == _optSga) {
      _reply(_will, opt);
      if (opt == _optNaws) _sendNaws();
    } else {
      _reply(_wont, opt);
    }
  }

  void _handleSubneg() {
    // TERMINAL-TYPE SEND (1) -> IS (0) <name>
    if (_sbOpt == _optTtype && _sbBuf.length >= 2 && _sbBuf[1] == 1) {
      _response.addAll([_iac, _sb, _optTtype, 0]);
      _response.addAll(terminalType.codeUnits);
      _response.addAll([_iac, _se]);
    }
  }

  void _sendNaws() {
    _response.addAll([
      _iac, _sb, _optNaws,
      (_cols >> 8) & 0xff, _cols & 0xff,
      (_rows >> 8) & 0xff, _rows & 0xff,
      _iac, _se,
    ]);
  }

  void _reply(int verb, int opt) => _response.addAll([_iac, verb, opt]);

  /// Update the advertised window size and, if the peer negotiated NAWS,
  /// emit an update. (We always emit; a peer that didn't ask ignores it.)
  void setWindowSize(int cols, int rows) {
    _cols = cols;
    _rows = rows;
    _sendNaws();
  }

  /// Escape user input: a literal 0xFF byte must be doubled.
  static List<int> escape(List<int> data) {
    if (!data.contains(_iac)) return data;
    final out = <int>[];
    for (final b in data) {
      out.add(b);
      if (b == _iac) out.add(_iac);
    }
    return out;
  }

  /// Bytes queued to send back to the peer; clears the queue.
  List<int> takeResponse() {
    if (_response.isEmpty) return const [];
    final r = List<int>.from(_response);
    _response.clear();
    return r;
  }
}

/// Live telnet transport. [connect] may be given an already-open socket
/// (for jump-host tunnelling); otherwise it dials host:port itself.
class TelnetSession implements Session {
  final _out = StreamController<Uint8List>.broadcast();
  final _state = StreamController<SessionState>.broadcast();
  final _done = Completer<void>();
  final TelnetNegotiator _neg;
  Socket? _socket;

  TelnetSession({String terminalType = 'xterm-256color'})
      : _neg = TelnetNegotiator(terminalType: terminalType);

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
      _socket = over ?? await Socket.connect(host, port,
          timeout: const Duration(seconds: 12));
      _state.add(SessionState.connected);
      _socket!.listen(
        (data) {
          final appData = _neg.feed(data);
          final resp = _neg.takeResponse();
          if (resp.isNotEmpty) _socket!.add(resp);
          if (appData.isNotEmpty) _out.add(Uint8List.fromList(appData));
        },
        onError: (e) => _fail(e),
        onDone: _finish,
        cancelOnError: true,
      );
    } catch (e) {
      _fail(e);
    }
  }

  @override
  void write(Uint8List data) => _socket?.add(TelnetNegotiator.escape(data));

  @override
  void resize(int cols, int rows) {
    _neg.setWindowSize(cols, rows);
    final r = _neg.takeResponse();
    if (r.isNotEmpty) _socket?.add(r);
  }

  void _fail(Object e) {
    _state.add(SessionState.error);
    _finish();
  }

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
