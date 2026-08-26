/// A saved connection. Definitions are stored as JSON; secrets never live
/// here — they go in the OS keychain keyed by [id] (see CredentialVault).
library;

enum Protocol { ssh, telnet, serial, raw }

enum AuthMethod { password, key, agent }

/// Serial line settings, with the presets a network engineer actually uses.
class SerialConfig {
  final int baud;
  final int dataBits; // 5..8
  final String parity; // none | odd | even
  final int stopBits; // 1 | 2
  final String flow; // none | rtscts | xonxoff
  const SerialConfig({
    this.baud = 9600,
    this.dataBits = 8,
    this.parity = 'none',
    this.stopBits = 1,
    this.flow = 'none',
  });

  String get summary =>
      '$baud $dataBits${parity[0].toUpperCase()}$stopBits'
      '${flow == 'none' ? '' : ' $flow'}';

  Map<String, dynamic> toJson() => {
        'baud': baud,
        'dataBits': dataBits,
        'parity': parity,
        'stopBits': stopBits,
        'flow': flow,
      };

  factory SerialConfig.fromJson(Map<String, dynamic> j) => SerialConfig(
        baud: j['baud'] as int? ?? 9600,
        dataBits: j['dataBits'] as int? ?? 8,
        parity: j['parity'] as String? ?? 'none',
        stopBits: j['stopBits'] as int? ?? 1,
        flow: j['flow'] as String? ?? 'none',
      );
}

class SerialPreset {
  final String label;
  final SerialConfig config;
  const SerialPreset(this.label, this.config);
}

const serialPresets = <SerialPreset>[
  SerialPreset('Cisco / Juniper console — 9600 8N1', SerialConfig(baud: 9600)),
  SerialPreset('115200 8N1 (modern console)', SerialConfig(baud: 115200)),
  SerialPreset('EdgeRouter-X family — 57600 8N1', SerialConfig(baud: 57600)),
  SerialPreset('MikroTik — 115200 8N1', SerialConfig(baud: 115200)),
  SerialPreset('Legacy gear — 9600 7E1',
      SerialConfig(baud: 9600, dataBits: 7, parity: 'even')),
];

class Connection {
  String id;
  String name;
  String folder; // '/', '/lab', '/lab/switches' — path-style
  List<String> tags;
  Protocol protocol;

  // network transports
  String host;
  int port;

  // serial
  String serialPort; // e.g. /dev/ttyUSB0, COM3
  SerialConfig serial;

  // auth
  String username;
  AuthMethod auth;

  // ssh options
  List<String> jumpChain; // ordered ids of other ssh Connections
  bool legacyCrypto; // enable dh-group1-sha1 + CBC + ssh-rsa host keys

  // session behaviour
  String terminalType;
  String sendOnConnect; // optional login macro (\n understood)
  bool logOnConnect;
  String backspaceMode; // auto | del | ctrlh  (old gear often wants ctrl-h)
  String? knownFingerprint; // pinned on first connect; mismatch = warn (MITM)

  Connection({
    required this.id,
    required this.name,
    this.folder = '/',
    List<String>? tags,
    this.protocol = Protocol.ssh,
    this.host = '',
    this.port = 22,
    this.serialPort = '',
    this.serial = const SerialConfig(),
    this.username = '',
    this.auth = AuthMethod.password,
    List<String>? jumpChain,
    this.legacyCrypto = false,
    this.terminalType = 'xterm-256color',
    this.sendOnConnect = '',
    this.logOnConnect = false,
    this.backspaceMode = 'auto',
    this.knownFingerprint,
  })  : tags = tags ?? [],
        jumpChain = jumpChain ?? [];

  int get defaultPort => switch (protocol) {
        Protocol.ssh => 22,
        Protocol.telnet => 23,
        _ => port,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'folder': folder,
        'tags': tags,
        'protocol': protocol.name,
        'host': host,
        'port': port,
        'serialPort': serialPort,
        'serial': serial.toJson(),
        'username': username,
        'auth': auth.name,
        'jumpChain': jumpChain,
        'legacyCrypto': legacyCrypto,
        'terminalType': terminalType,
        'sendOnConnect': sendOnConnect,
        'logOnConnect': logOnConnect,
        'backspaceMode': backspaceMode,
        'knownFingerprint': knownFingerprint,
      };

  factory Connection.fromJson(Map<String, dynamic> j) => Connection(
        id: j['id'] as String,
        name: j['name'] as String,
        folder: j['folder'] as String? ?? '/',
        tags: (j['tags'] as List?)?.cast<String>() ?? [],
        protocol: Protocol.values.byName(j['protocol'] as String? ?? 'ssh'),
        host: j['host'] as String? ?? '',
        port: j['port'] as int? ?? 22,
        serialPort: j['serialPort'] as String? ?? '',
        serial: j['serial'] == null
            ? const SerialConfig()
            : SerialConfig.fromJson((j['serial'] as Map).cast<String, dynamic>()),
        username: j['username'] as String? ?? '',
        auth: AuthMethod.values.byName(j['auth'] as String? ?? 'password'),
        jumpChain: (j['jumpChain'] as List?)?.cast<String>() ?? [],
        legacyCrypto: j['legacyCrypto'] as bool? ?? false,
        terminalType: j['terminalType'] as String? ?? 'xterm-256color',
        sendOnConnect: j['sendOnConnect'] as String? ?? '',
        logOnConnect: j['logOnConnect'] as bool? ?? false,
        backspaceMode: j['backspaceMode'] as String? ?? 'auto',
        knownFingerprint: j['knownFingerprint'] as String?,
      );
}
