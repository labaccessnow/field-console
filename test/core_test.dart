import 'package:flutter_test/flutter_test.dart';

import 'package:fieldconsole/src/model/connection.dart';
import 'package:fieldconsole/src/session/telnet.dart';
import 'package:fieldconsole/src/session/ssh.dart';
import 'package:dartssh2/dartssh2.dart';

// Telnet command bytes for readable test vectors.
const iac = 255, dont = 254, doo = 253, wont = 252, will = 251, sb = 250, se = 240;
const optEcho = 1, optSga = 3, optTtype = 24, optNaws = 31;

void main() {
  group('telnet negotiator', () {
    test('strips commands, passes data', () {
      final n = TelnetNegotiator();
      final data = n.feed([72, 105, iac, will, optSga, 33]); // "Hi" + IAC + "!"
      expect(String.fromCharCodes(data), 'Hi!');
    });

    test('accepts echo and suppress-go-ahead, refuses unknown WILL', () {
      final n = TelnetNegotiator();
      n.feed([iac, will, optEcho]);
      expect(n.takeResponse(), [iac, doo, optEcho]);
      n.feed([iac, will, optSga]);
      expect(n.takeResponse(), [iac, doo, optSga]);
      n.feed([iac, will, 99]); // unknown option
      expect(n.takeResponse(), [iac, dont, 99]);
    });

    test('agrees to advertise ttype/naws/sga on DO, refuses others', () {
      final n = TelnetNegotiator();
      n.feed([iac, doo, optTtype]);
      expect(n.takeResponse(), [iac, will, optTtype]);
      n.feed([iac, doo, 77]);
      expect(n.takeResponse(), [iac, wont, 77]);
    });

    test('DO NAWS triggers a window-size subnegotiation', () {
      final n = TelnetNegotiator();
      n.setWindowSize(132, 43);
      n.takeResponse(); // discard the proactive one
      n.feed([iac, doo, optNaws]);
      final r = n.takeResponse();
      // WILL NAWS, then SB NAWS 0 132 0 43 SE
      expect(r.sublist(0, 3), [iac, will, optNaws]);
      expect(r.sublist(3), [iac, sb, optNaws, 0, 132, 0, 43, iac, se]);
    });

    test('terminal-type SEND is answered with IS <name>', () {
      final n = TelnetNegotiator(terminalType: 'xterm');
      n.feed([iac, sb, optTtype, 1, iac, se]); // SEND
      final r = n.takeResponse();
      expect(r.sublist(0, 4), [iac, sb, optTtype, 0]); // IS
      expect(String.fromCharCodes(r.sublist(4, r.length - 2)), 'xterm');
      expect(r.sublist(r.length - 2), [iac, se]);
    });

    test('escaped 0xFF in the data stream becomes a single literal byte', () {
      final n = TelnetNegotiator();
      final data = n.feed([65, iac, iac, 66]); // A, IAC IAC (=0xFF), B
      expect(data, [65, 255, 66]);
    });

    test('outbound 0xFF is doubled', () {
      expect(TelnetNegotiator.escape([1, 255, 2]), [1, 255, 255, 2]);
      expect(TelnetNegotiator.escape([1, 2, 3]), [1, 2, 3]); // no-op fast path
    });

    test('command split across two feeds still negotiates', () {
      final n = TelnetNegotiator();
      n.feed([iac]);
      n.feed([will, optEcho]);
      expect(n.takeResponse(), [iac, doo, optEcho]);
    });
  });

  group('connection model', () {
    test('json round trips every field', () {
      final c = Connection(
        id: 'abc',
        name: 'core-sw',
        folder: '/lab/switches',
        tags: ['cisco', 'prod'],
        protocol: Protocol.telnet,
        host: '192.0.2.10',
        port: 2323,
        username: 'admin',
        auth: AuthMethod.key,
        jumpChain: ['jump1', 'jump2'],
        legacyCrypto: true,
        sendOnConnect: 'enable\n',
        logOnConnect: true,
      );
      final back = Connection.fromJson(c.toJson());
      expect(back.name, 'core-sw');
      expect(back.folder, '/lab/switches');
      expect(back.tags, ['cisco', 'prod']);
      expect(back.protocol, Protocol.telnet);
      expect(back.port, 2323);
      expect(back.auth, AuthMethod.key);
      expect(back.jumpChain, ['jump1', 'jump2']);
      expect(back.legacyCrypto, isTrue);
      expect(back.sendOnConnect, 'enable\n');
      expect(back.logOnConnect, isTrue);
    });

    test('serial config summary and round trip', () {
      const s = SerialConfig(baud: 57600);
      expect(s.summary, '57600 8N1');
      expect(SerialConfig.fromJson(s.toJson()).baud, 57600);
      const e = SerialConfig(baud: 9600, dataBits: 7, parity: 'even');
      expect(e.summary, '9600 7E1');
    });

    test('serial presets cover the console staples', () {
      final bauds = serialPresets.map((p) => p.config.baud).toSet();
      expect(bauds, containsAll([9600, 57600, 115200]));
    });

    test('default ports by protocol', () {
      expect(Connection(id: '1', name: 'x', protocol: Protocol.ssh).defaultPort, 22);
      expect(Connection(id: '2', name: 'x', protocol: Protocol.telnet).defaultPort, 23);
    });
  });

  group('ssh algorithm sets', () {
    test('modern path passes no override (secure defaults)', () {
      expect(algorithmsFor(legacy: false), isNull);
    });

    test('legacy path enables the weak KEX/cipher old gear needs', () {
      final a = algorithmsFor(legacy: true)!;
      expect(a.kex, contains(SSHKexType.dh1Sha1));
      expect(a.cipher, contains(SSHCipherType.aes256cbc));
      // strong options still come first so modern peers never pick the weak ones
      expect(a.kex.first, SSHKexType.x25519);
      expect(a.cipher.first, SSHCipherType.aes256ctr);
    });
  });
}
