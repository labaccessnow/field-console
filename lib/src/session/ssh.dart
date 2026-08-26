/// SSH transport over dartssh2, with the legacy-crypto path that lets it reach
/// old console servers (Digi CM, ancient Cisco) which only offer
/// diffie-hellman-group1-sha1 + CBC + ssh-rsa — algorithms modern clients drop.
library;
import 'dart:async';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import 'session.dart';

/// Credentials handed in at connect time (never stored in the model).
class SshCreds {
  final String? password;
  final String? privateKeyPem;
  final String? passphrase;
  const SshCreds({this.password, this.privateKeyPem, this.passphrase});
}

/// Modern default = dartssh2's own secure set (pass no algorithms).
/// Legacy = widen to include the weak-but-necessary options, ordered so modern
/// peers still pick strong ones and only genuinely old peers fall back.
SSHAlgorithms? algorithmsFor({required bool legacy}) {
  if (!legacy) return null;
  return const SSHAlgorithms(
    kex: [
      SSHKexType.x25519,
      SSHKexType.nistp256,
      SSHKexType.dhGexSha256,
      SSHKexType.dh14Sha256,
      SSHKexType.dh14Sha1,
      SSHKexType.dhGexSha1,
      SSHKexType.dh1Sha1, // the one the Digi CM needs
    ],
    cipher: [
      SSHCipherType.aes256ctr,
      SSHCipherType.aes128ctr,
      SSHCipherType.aes256cbc,
      SSHCipherType.aes128cbc, // old gear
    ],
    // Modern OpenSSH disabled ssh-rsa (SHA-1) host keys by default, which is
    // the "no matching host key type" failure against old Cisco / Digi that
    // still present exactly that. Append it so those negotiate.
    hostkey: [
      SSHHostkeyType.ed25519,
      SSHHostkeyType.rsaSha256,
      SSHHostkeyType.rsaSha1, // ssh-rsa
    ],
  );
}

/// Opens the SSH client for [host]:[port], tunnelling through [jumps] in order
/// (each a fully-specified hop). Returns the connected client.
class SshHop {
  final String host;
  final int port;
  final String username;
  final SshCreds creds;
  final bool legacy;
  const SshHop(this.host, this.port, this.username, this.creds, this.legacy);
}

Future<SSHClient> buildSshClient(
  SshHop target, {
  List<SshHop> jumps = const [],
  void Function(String fingerprint)? onFingerprint,
}) async {
  SSHClient client({required dynamic socket, required SshHop hop}) {
    return SSHClient(
      socket,
      username: hop.username,
      algorithms: algorithmsFor(legacy: hop.legacy) ?? const SSHAlgorithms(),
      identities: hop.creds.privateKeyPem == null
          ? null
          : SSHKeyPair.fromPem(hop.creds.privateKeyPem!, hop.creds.passphrase),
      onPasswordRequest:
          hop.creds.password == null ? null : () => hop.creds.password!,
      onVerifyHostKey: (type, fingerprint) {
        // fingerprint is UTF-8 "SHA256:<base64>"; surface it for display.
        onFingerprint?.call('$type ${String.fromCharCodes(fingerprint)}');
        return true; // TOFU-accept; known-hosts pinning is a later hardening
      },
    );
  }

  // Chain the jump hosts: each hop opens a forwarded channel to the next.
  dynamic socket = await SSHSocket.connect(
      jumps.isEmpty ? target.host : jumps.first.host,
      jumps.isEmpty ? target.port : jumps.first.port);

  for (var i = 0; i < jumps.length; i++) {
    final hop = jumps[i];
    final jc = client(socket: socket, hop: hop);
    final next = i + 1 < jumps.length ? jumps[i + 1] : target;
    socket = await jc.forwardLocal(next.host, next.port);
  }
  return client(socket: socket, hop: target);
}

class SshSession implements Session {
  final _out = StreamController<Uint8List>.broadcast();
  final _state = StreamController<SessionState>.broadcast();
  final _done = Completer<void>();
  final SshHop target;
  final List<SshHop> jumps;
  final String terminalType;
  SSHClient? _client;
  SSHSession? _shell;
  String? _fp;

  SshSession(this.target,
      {this.jumps = const [], this.terminalType = 'xterm-256color'});

  @override
  Stream<Uint8List> get output => _out.stream;
  @override
  Stream<SessionState> get state => _state.stream;
  @override
  Future<void> get done => _done.future;
  @override
  String? get fingerprint => _fp;

  Future<void> connect() async {
    _state.add(SessionState.connecting);
    try {
      _client = await buildSshClient(target,
          jumps: jumps, onFingerprint: (f) => _fp = f);
      _shell = await _client!.shell(
        pty: SSHPtyConfig(type: terminalType, width: 80, height: 24),
      );
      _state.add(SessionState.connected);
      _shell!.stdout.listen(_out.add, onError: (_) {}, onDone: _finish);
      _shell!.stderr.listen(_out.add, onError: (_) {});
    } catch (e) {
      _state.add(SessionState.error);
      _out.add(Uint8List.fromList('\r\n[connection failed: $e]\r\n'.codeUnits));
      _finish();
    }
  }

  @override
  void write(Uint8List data) => _shell?.write(data);

  @override
  void resize(int cols, int rows) => _shell?.resizeTerminal(cols, rows);

  void _finish() {
    _state.add(SessionState.closed);
    if (!_done.isCompleted) _done.complete();
  }

  @override
  void close() {
    _shell?.close();
    _client?.close();
    _finish();
  }
}
