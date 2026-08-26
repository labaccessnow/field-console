import 'package:flutter/material.dart';

import '../model/connection.dart';
import '../session/serial.dart';
import '../store/store.dart';
import '../store/vault.dart';
import '../theme.dart';

/// Create/edit a connection + its secrets. Returns true if saved.
Future<bool> showEditConnection(
  BuildContext context,
  ConnectionStore store,
  CredentialVault vault, {
  Connection? existing,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _EditDialog(store: store, vault: vault, existing: existing),
  );
  return result ?? false;
}

class _EditDialog extends StatefulWidget {
  final ConnectionStore store;
  final CredentialVault vault;
  final Connection? existing;
  const _EditDialog({required this.store, required this.vault, this.existing});
  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late Connection c;
  final _name = TextEditingController();
  final _folder = TextEditingController();
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _sendOnConnect = TextEditingController();
  final _serialPort = TextEditingController();
  final _termType = TextEditingController();
  bool _secretLoaded = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    c = e == null
        ? Connection(id: _newId(), name: '', port: 22)
        : Connection.fromJson(e.toJson());
    _name.text = c.name;
    _folder.text = c.folder;
    _host.text = c.host;
    _port.text = '${c.port}';
    _user.text = c.username;
    _serialPort.text = c.serialPort;
    _sendOnConnect.text = c.sendOnConnect;
    _termType.text = c.terminalType;
    if (e != null) {
      widget.vault.password(e.id).then((v) => setState(() {
            _password.text = v ?? '';
            _secretLoaded = true;
          }));
    } else {
      _secretLoaded = true;
    }
  }

  String _newId() =>
      'c${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  Future<void> _save() async {
    c
      ..name = _name.text.trim().isEmpty ? _host.text.trim() : _name.text.trim()
      ..folder = _folder.text.trim().isEmpty ? '/' : _folder.text.trim()
      ..host = _host.text.trim()
      ..port = int.tryParse(_port.text.trim()) ?? c.defaultPort
      ..username = _user.text.trim()
      ..serialPort = _serialPort.text.trim()
      ..sendOnConnect = _sendOnConnect.text
      ..terminalType = _termType.text.trim().isEmpty ? 'xterm-256color' : _termType.text.trim();
    await widget.store.upsert(c);
    await widget.vault.setPassword(c.id, _password.text.isEmpty ? null : _password.text);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final isSerial = c.protocol == Protocol.serial;
    final isSsh = c.protocol == Protocol.ssh;
    final ports = availableSerialPorts();
    return Dialog(
      backgroundColor: surface2,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.existing == null ? 'New connection' : 'Edit connection',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            Expanded(
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _row('Protocol', DropdownButton<Protocol>(
                    value: c.protocol,
                    dropdownColor: surface2,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final p in Protocol.values)
                        DropdownMenuItem(value: p, child: Text(p.name.toUpperCase())),
                    ],
                    onChanged: (p) => setState(() {
                      c.protocol = p!;
                      if (_port.text.isEmpty || _port.text == '22' || _port.text == '23') {
                        _port.text = '${c.defaultPort}';
                      }
                    }),
                  )),
                  _field('Name', _name, hint: 'core-sw01'),
                  _field('Folder', _folder, hint: '/lab/switches'),
                  if (!isSerial) ...[
                    _field('Host', _host, hint: '192.0.2.10'),
                    _field('Port', _port, hint: '${c.defaultPort}', width: 120),
                  ],
                  if (isSsh || c.protocol == Protocol.telnet)
                    _field('Username', _user, hint: 'admin'),
                  if (isSsh || c.protocol == Protocol.telnet)
                    _field('Password', _password, obscure: true,
                        hint: _secretLoaded ? '' : 'loading…'),
                  if (isSerial) ...[
                    _row('Serial port', Row(children: [
                      Expanded(child: TextField(controller: _serialPort, style: const TextStyle(fontFamily: 'monospace'), decoration: const InputDecoration(hintText: '/dev/ttyUSB0  ·  COM3'))),
                      if (ports.isNotEmpty)
                        PopupMenuButton<String>(
                          icon: const Icon(Icons.arrow_drop_down, color: mut),
                          color: surface2,
                          itemBuilder: (_) => [for (final p in ports) PopupMenuItem(value: p, child: Text(p))],
                          onSelected: (v) => setState(() => _serialPort.text = v),
                        ),
                    ])),
                    _row('Preset', Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final p in serialPresets)
                        ActionChip(
                          label: Text(p.label, style: const TextStyle(fontSize: 11)),
                          backgroundColor: surface,
                          side: const BorderSide(color: line),
                          onPressed: () => setState(() => c.serial = p.config),
                        ),
                    ])),
                    _row('Line', Text(c.serial.summary, style: const TextStyle(fontFamily: 'monospace', color: accent))),
                  ],
                  if (isSsh) ...[
                    const Divider(height: 26),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      activeThumbColor: amber,
                      value: c.legacyCrypto,
                      onChanged: (v) => setState(() => c.legacyCrypto = v),
                      title: const Text('Allow weak/legacy encryption', style: TextStyle(fontSize: 14)),
                      subtitle: const Text(
                          'Enable for old Cisco, Digi console servers and similar gear that only offer '
                          'ssh-rsa host keys, diffie-hellman-group1-sha1 and CBC ciphers. Off = modern only.',
                          style: TextStyle(fontSize: 11.5, color: mut)),
                    ),
                    _row('Jump hosts', _jumpEditor()),
                    _row('Backspace', DropdownButton<String>(
                      value: c.backspaceMode,
                      dropdownColor: surface2,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 'auto', child: Text('Auto (DEL)')),
                        DropdownMenuItem(value: 'ctrlh', child: Text('Ctrl-H (old gear)')),
                        DropdownMenuItem(value: 'del', child: Text('Force DEL')),
                      ],
                      onChanged: (v) => setState(() => c.backspaceMode = v!),
                    )),
                  ],
                  const Divider(height: 26),
                  _field('Terminal type', _termType, hint: 'xterm-256color', width: 220),
                  _field('Send on connect', _sendOnConnect, hint: r'admin\n(password)\n', width: 320),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    activeThumbColor: accent,
                    value: c.logOnConnect,
                    onChanged: (v) => setState(() => c.logOnConnect = v),
                    title: const Text('Log this session to a file', style: TextStyle(fontSize: 14)),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              if (widget.existing != null)
                TextButton(
                  onPressed: () async {
                    await widget.store.remove(c.id);
                    await widget.vault.purge(c.id);
                    if (context.mounted) Navigator.pop(context, true);
                  },
                  child: const Text('Delete', style: TextStyle(color: bad)),
                ),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel', style: TextStyle(color: mut))),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: bg),
                onPressed: _save,
                child: const Text('Save'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _jumpEditor() {
    final all = widget.store.items.where((x) => x.protocol == Protocol.ssh && x.id != c.id).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < c.jumpChain.length; i++)
        Row(children: [
          Text('${i + 1}.', style: const TextStyle(color: mut)),
          const SizedBox(width: 6),
          Expanded(child: Text(widget.store.byId(c.jumpChain[i])?.name ?? '(missing)', style: const TextStyle(fontSize: 13))),
          IconButton(icon: const Icon(Icons.close, size: 16, color: mut), onPressed: () => setState(() => c.jumpChain.removeAt(i))),
        ]),
      if (all.isNotEmpty)
        PopupMenuButton<String>(
          color: surface2,
          child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add, size: 16, color: accent), Text(' add jump host', style: TextStyle(color: accent, fontSize: 13))]),
          itemBuilder: (_) => [for (final j in all) PopupMenuItem(value: j.id, child: Text(j.name))],
          onSelected: (id) => setState(() => c.jumpChain.add(id)),
        )
      else
        const Text('(create SSH connections first to chain through them)', style: TextStyle(color: mut, fontSize: 11.5)),
    ]);
  }

  Widget _row(String label, Widget child) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 120, child: Padding(padding: const EdgeInsets.only(top: 6), child: Text(label, style: const TextStyle(color: mut, fontSize: 13)))),
          Expanded(child: child),
        ]),
      );

  Widget _field(String label, TextEditingController ctrl, {String hint = '', bool obscure = false, double? width}) =>
      _row(label, SizedBox(
        width: width,
        child: TextField(
          controller: ctrl,
          obscureText: obscure,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          decoration: InputDecoration(hintText: hint),
        ),
      ));
}
