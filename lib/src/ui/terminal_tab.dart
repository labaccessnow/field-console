import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';

import '../model/connection.dart';
import '../session/logger.dart';
import '../session/session.dart';
import '../theme.dart';

/// One open session: an xterm Terminal bound to a transport Session, plus the
/// connect/disconnect lifecycle, optional logging, and send-on-connect macro.
class SessionController {
  final Connection connection;
  final Terminal terminal;
  final Session session;
  final SessionLogger? logger;
  SessionState status = SessionState.connecting;
  final _statusListeners = <VoidCallback>[];
  late final StreamSubscription _outSub;
  late final StreamSubscription _stateSub;

  /// Fired when the far-end host-key fingerprint doesn't match the pinned one
  /// (possible MITM) — the shell persists the new pin only on user confirmation.
  void Function(String fingerprint)? onFingerprint;

  SessionController(this.connection, this.session, {this.logger})
      : terminal = Terminal(maxLines: 10000) {
    terminal.onOutput = (data) {
      List<int> bytes = utf8.encode(data);
      // Old network gear often expects Ctrl-H (0x08) for backspace, not DEL.
      if (connection.backspaceMode == 'ctrlh') {
        bytes = bytes.map((b) => b == 0x7f ? 0x08 : b).toList();
      } else if (connection.backspaceMode == 'del') {
        bytes = bytes.map((b) => b == 0x08 ? 0x7f : b).toList();
      }
      session.write(Uint8List.fromList(bytes));
    };
    terminal.onResize = (w, h, pw, ph) => session.resize(w, h);

    _outSub = session.output.listen((bytes) {
      terminal.write(utf8.decode(bytes, allowMalformed: true));
      logger?.add(bytes);
    });
    _stateSub = session.state.listen((s) {
      status = s;
      if (s == SessionState.connected) {
        _checkFingerprint();
        if (connection.sendOnConnect.isNotEmpty) {
          final macro = connection.sendOnConnect.replaceAll(r'\n', '\n');
          session.write(Uint8List.fromList(utf8.encode(macro)));
        }
      }
      for (final l in _statusListeners) {
        l();
      }
    });
  }

  void _checkFingerprint() {
    final fp = session.fingerprint;
    if (fp == null) return; // non-SSH transports have none
    final pinned = connection.knownFingerprint;
    if (pinned == null) {
      terminal.write('\r\n\x1b[90m[host key $fp — pinned on first use]\x1b[0m\r\n');
      onFingerprint?.call(fp);
    } else if (pinned != fp) {
      terminal.write(
          '\r\n\x1b[1;31m[WARNING] host key CHANGED.\x1b[0m\r\n'
          '  expected: \x1b[90m$pinned\x1b[0m\r\n'
          '  got:      \x1b[1;33m$fp\x1b[0m\r\n'
          '  If you did not rebuild this host, someone may be intercepting the '
          'connection. Verify before trusting.\r\n');
      // Do NOT auto-repin; the user re-pins deliberately from the edit dialog.
    }
  }

  void onStatus(VoidCallback l) => _statusListeners.add(l);
  void removeStatus(VoidCallback l) => _statusListeners.remove(l);

  Future<void> dispose() async {
    await _outSub.cancel();
    await _stateSub.cancel();
    session.close();
    await logger?.close();
  }
}

class TerminalTab extends StatefulWidget {
  final SessionController controller;
  const TerminalTab({super.key, required this.controller});
  @override
  State<TerminalTab> createState() => _TerminalTabState();
}

class _TerminalTabState extends State<TerminalTab> {
  double _fontSize = 13;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _toolbar(),
      Expanded(
        child: TerminalView(
          widget.controller.terminal,
          theme: _termTheme,
          textStyle: TerminalStyle(
              fontSize: _fontSize,
              fontFamilyFallback: const ['Consolas', 'Menlo', 'DejaVu Sans Mono', 'monospace']),
          padding: const EdgeInsets.all(8),
          autofocus: true,
        ),
      ),
    ]);
  }

  Widget _toolbar() {
    final c = widget.controller;
    return Container(
      height: 34,
      color: surface,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(children: [
        _StatusDot(controller: c),
        const SizedBox(width: 8),
        Text(c.connection.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        const SizedBox(width: 8),
        Text(_subtitle(c.connection), style: const TextStyle(color: mut, fontSize: 12)),
        const Spacer(),
        if (c.logger != null)
          const Tooltip(message: 'Logging to file', child: Icon(Icons.fiber_manual_record, size: 12, color: amber)),
        IconButton(
          tooltip: 'Smaller font',
          icon: const Icon(Icons.text_decrease, size: 18, color: mut),
          onPressed: () => setState(() => _fontSize = (_fontSize - 1).clamp(8, 28)),
        ),
        IconButton(
          tooltip: 'Larger font',
          icon: const Icon(Icons.text_increase, size: 18, color: mut),
          onPressed: () => setState(() => _fontSize = (_fontSize + 1).clamp(8, 28)),
        ),
      ]),
    );
  }

  String _subtitle(Connection c) => switch (c.protocol) {
        Protocol.serial => '${c.serialPort}  ${c.serial.summary}',
        Protocol.ssh => 'ssh ${c.username}@${c.host}:${c.port}'
            '${c.jumpChain.isEmpty ? '' : ' via ${c.jumpChain.length} jump'}'
            '${c.legacyCrypto ? '  [legacy crypto]' : ''}',
        Protocol.telnet => 'telnet ${c.host}:${c.port}',
        Protocol.raw => 'raw ${c.host}:${c.port}',
      };

  static const _termTheme = TerminalTheme(
    cursor: accent,
    selection: Color(0x4034D399),
    foreground: ink,
    background: bg,
    black: Color(0xFF0B1320),
    white: Color(0xFFEAF1F8),
    red: Color(0xFFEF4444),
    green: accent,
    yellow: amber,
    blue: Color(0xFF60A5FA),
    magenta: Color(0xFFC084FC),
    cyan: Color(0xFF22D3EE),
    brightBlack: Color(0xFF5B6B82),
    brightRed: Color(0xFFF87171),
    brightGreen: Color(0xFF6EE7B7),
    brightYellow: Color(0xFFFBBF24),
    brightBlue: Color(0xFF93C5FD),
    brightMagenta: Color(0xFFD8B4FE),
    brightCyan: Color(0xFF67E8F9),
    brightWhite: Color(0xFFFFFFFF),
    searchHitBackground: amber,
    searchHitBackgroundCurrent: accent,
    searchHitForeground: bg,
  );
}

class _StatusDot extends StatefulWidget {
  final SessionController controller;
  const _StatusDot({required this.controller});
  @override
  State<_StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<_StatusDot> {
  late final VoidCallback _l;
  @override
  void initState() {
    super.initState();
    _l = () => setState(() {});
    widget.controller.onStatus(_l);
  }

  @override
  void dispose() {
    widget.controller.removeStatus(_l);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = switch (widget.controller.status) {
      SessionState.connected => ok,
      SessionState.connecting => amber,
      SessionState.error => bad,
      SessionState.closed => mut,
    };
    return Icon(Icons.circle, size: 10, color: color);
  }
}
