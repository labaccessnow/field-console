// Live transport tests on the Dart VM (real sockets + the host's sshd).
//
//   flutter test test/live_test.dart
//
// Telnet and raw run against an echo server the test binds itself, so they are
// self-contained and deterministic on any platform. The SSH tests need a
// reachable sshd on 127.0.0.1 and the key written by the test harness
// (~/.field-console-test/id_rsa); they skip cleanly when that isn't present,
// so Windows/macOS CI runs the portable half and the Linux build host proves
// the SSH path — including that the legacy-crypto algorithm set still
// negotiates against a modern server.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:fieldconsole/src/model/connection.dart';
import 'package:fieldconsole/src/session/raw.dart';
import 'package:fieldconsole/src/session/session.dart';
import 'package:fieldconsole/src/session/ssh.dart';
import 'package:fieldconsole/src/session/telnet.dart';
import 'package:fieldconsole/src/ui/terminal_tab.dart';

// Telnet command bytes.
const _iac = 255, _will = 251, _doo = 253, _sga = 3, _naws = 31;

String _accumulate(Session s, StringBuffer buf) {
  s.output.listen((b) => buf.write(utf8.decode(b, allowMalformed: true)));
  return '';
}

Future<void> _until(bool Function() cond, {Duration timeout = const Duration(seconds: 15)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    if (cond()) return;
    await Future.delayed(const Duration(milliseconds: 100));
  }
}

/// Reads the visible + scrollback text out of an xterm Terminal.
String terminalText(dynamic terminal) {
  final buffer = terminal.buffer;
  final sb = StringBuffer();
  final total = buffer.lines.length as int;
  for (var y = 0; y < total; y++) {
    final line = buffer.lines[y];
    final width = terminal.viewWidth as int;
    for (var x = 0; x < width; x++) {
      final cp = line.getCodePoint(x) as int;
      if (cp != 0) sb.writeCharCode(cp);
    }
    sb.write('\n');
  }
  return sb.toString();
}

void main() {
  group('telnet transport', () {
    test('negotiates and round-trips through a real SessionController', () async {
      // A realistic echo server: it sends a negotiation burst once, then echoes
      // only application data — it does NOT echo the client's IAC replies
      // (a real telnet server doesn't, and echoing them would loop).
      final server = await ServerSocket.bind('127.0.0.1', 0);
      server.listen((sock) {
        sock.add([_iac, _will, _sga, _iac, _doo, _naws]); // exercise the negotiator
        var skip = 0; // bytes left to drop from an IAC command (verb + option)
        sock.listen((data) {
          final echo = <int>[];
          for (final b in data) {
            if (skip > 0) {
              skip--;
            } else if (b == _iac) {
              skip = 2; // drop the 2-byte remainder of the IAC command
            } else {
              echo.add(b);
            }
          }
          if (echo.isNotEmpty) sock.add(echo);
        });
      });

      final session = TelnetSession();
      await session.connect('127.0.0.1', server.port);
      final ctrl = SessionController(
          Connection(id: 't', name: 'echo', protocol: Protocol.telnet), session);

      final buf = StringBuffer();
      _accumulate(session, buf);
      session.write(Uint8List.fromList('hello world\n'.codeUnits));

      await _until(() => buf.toString().contains('hello world'));
      expect(buf.toString(), contains('hello world'));
      // and it reached the actual terminal grid, not just the wire
      expect(terminalText(ctrl.terminal), contains('hello world'));

      await ctrl.dispose();
      await server.close();
    });
  });

  group('raw transport', () {
    test('bytes straight through', () async {
      final server = await ServerSocket.bind('127.0.0.1', 0);
      server.listen((sock) => sock.listen(sock.add));

      final session = RawSession();
      await session.connect('127.0.0.1', server.port);
      final buf = StringBuffer();
      _accumulate(session, buf);
      session.write(Uint8List.fromList('PING-42\n'.codeUnits));

      await _until(() => buf.toString().contains('PING-42'));
      expect(buf.toString(), contains('PING-42'));
      session.close();
      await server.close();
    });
  });

  group('ssh transport (needs localhost sshd + test key)', () {
    late String? keyPem;
    setUpAll(() async {
      final home = Platform.environment['HOME'];
      final f = home == null ? null : File('$home/.field-console-test/id_rsa');
      keyPem = (f != null && await f.exists()) ? await f.readAsString() : null;
    });

    Future<String> runShell({required bool legacy}) async {
      final creds = SshCreds(privateKeyPem: keyPem);
      final session =
          SshSession(SshHop('127.0.0.1', 22, 'ubuntu', creds, legacy));
      final buf = StringBuffer();
      _accumulate(session, buf);
      await session.connect();
      await _until(() => session.fingerprint != null);
      session.write(Uint8List.fromList('echo FIELDCONSOLE_OK_\$\$\n'.codeUnits));
      await _until(() => buf.toString().contains('FIELDCONSOLE_OK_'));
      final out = buf.toString();
      session.close();
      return out;
    }

    test('modern algorithms: real shell echoes back', () async {
      if (keyPem == null) {
        markTestSkipped('no test key / sshd — skipping SSH live test');
        return;
      }
      final out = await runShell(legacy: false);
      expect(out, contains('FIELDCONSOLE_OK_'));
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('legacy-crypto set still negotiates against a modern server', () async {
      if (keyPem == null) {
        markTestSkipped('no test key / sshd — skipping SSH legacy test');
        return;
      }
      // Proves enabling the weak-algorithm fallback does not break a normal
      // connection (strong algorithms are offered first). The true legacy
      // target — a dh-group1-only Digi CM — is a documented manual check.
      final out = await runShell(legacy: true);
      expect(out, contains('FIELDCONSOLE_OK_'));
    }, timeout: const Timeout(Duration(seconds: 30)));
  });
}
