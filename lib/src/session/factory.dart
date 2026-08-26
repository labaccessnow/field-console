/// Turns a saved [Connection] into a live [Session], resolving jump-host
/// chains from the store and secrets from the vault.
library;
import '../model/connection.dart';
import '../store/store.dart';
import '../store/vault.dart';
import 'raw.dart';
import 'serial.dart';
import 'session.dart';
import 'ssh.dart';
import 'telnet.dart';

class SessionOpenError implements Exception {
  final String message;
  SessionOpenError(this.message);
  @override
  String toString() => message;
}

Future<SshHop> _hop(Connection c, CredentialVault vault) async {
  return SshHop(
    c.host,
    c.port,
    c.username,
    SshCreds(
      password: await vault.password(c.id),
      privateKeyPem: await vault.keyPem(c.id),
      passphrase: await vault.passphrase(c.id),
    ),
    c.legacyCrypto,
  );
}

Future<Session> openSession(
  Connection c,
  ConnectionStore store,
  CredentialVault vault,
) async {
  switch (c.protocol) {
    case Protocol.ssh:
      final jumps = <SshHop>[];
      for (final id in c.jumpChain) {
        final j = store.byId(id);
        if (j == null) {
          throw SessionOpenError('Jump host "$id" no longer exists.');
        }
        jumps.add(await _hop(j, vault));
      }
      final s = SshSession(await _hop(c, vault),
          jumps: jumps, terminalType: c.terminalType);
      await s.connect();
      return s;

    case Protocol.telnet:
      final s = TelnetSession(terminalType: c.terminalType);
      await s.connect(c.host, c.port == 0 ? 23 : c.port);
      return s;

    case Protocol.raw:
      final s = RawSession();
      await s.connect(c.host, c.port);
      return s;

    case Protocol.serial:
      final s = SerialSession(c.serialPort, c.serial);
      await s.connect();
      return s;
  }
}
