import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'model/connection.dart';
import 'session/factory.dart';
import 'session/logger.dart';
import 'store/store.dart';
import 'store/vault.dart';
import 'theme.dart';
import 'ui/edit_connection.dart';
import 'ui/terminal_tab.dart';

const appVersion = '1.0.0';

class Shell extends StatefulWidget {
  final ConnectionStore store;
  final CredentialVault vault;
  const Shell({super.key, required this.store, required this.vault});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final List<SessionController> _tabs = [];
  int _active = 0;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onStore);
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStore);
    for (final t in _tabs) {
      t.dispose();
    }
    super.dispose();
  }

  void _onStore() => setState(() {});

  Future<void> _open(Connection c) async {
    SessionLogger? logger;
    try {
      if (c.logOnConnect) {
        logger = SessionLogger();
        final docs = await getApplicationDocumentsDirectory();
        await logger.open('${docs.path}/FieldConsole/logs', c.name,
            DateTime.now());
      }
      final session = await openSession(c, widget.store, widget.vault);
      final ctrl = SessionController(c, session, logger: logger);
      ctrl.onFingerprint = (fp) async {
        // pin on first use
        c.knownFingerprint = fp;
        await widget.store.upsert(c);
      };
      setState(() {
        _tabs.add(ctrl);
        _active = _tabs.length - 1;
      });
    } catch (e) {
      await logger?.close();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not open ${c.name}: $e'), backgroundColor: bad));
      }
    }
  }

  void _closeTab(int i) {
    final t = _tabs[i];
    t.dispose();
    setState(() {
      _tabs.removeAt(i);
      if (_active >= _tabs.length) _active = _tabs.length - 1;
      if (_active < 0) _active = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _sidebar(),
        const VerticalDivider(width: 1),
        Expanded(child: _sessionArea()),
      ]),
    );
  }

  Widget _sidebar() {
    final q = _search.text.trim().toLowerCase();
    final items = widget.store.items.where((c) {
      if (q.isEmpty) return true;
      return c.name.toLowerCase().contains(q) ||
          c.host.toLowerCase().contains(q) ||
          c.folder.toLowerCase().contains(q) ||
          c.tags.any((t) => t.toLowerCase().contains(q));
    }).toList()
      ..sort((a, b) {
        final f = a.folder.compareTo(b.folder);
        return f != 0 ? f : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    // group by folder
    final byFolder = <String, List<Connection>>{};
    for (final c in items) {
      byFolder.putIfAbsent(c.folder, () => []).add(c);
    }

    return SizedBox(
      width: 262,
      child: Container(
        color: const Color(0xFF081020),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 12, 8),
            child: Row(children: [
              const Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: 'Field '),
                    TextSpan(text: 'Console', style: TextStyle(color: accent)),
                  ]),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'New connection',
                icon: const Icon(Icons.add, color: accent),
                onPressed: () => showEditConnection(context, widget.store, widget.vault),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 13),
              decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search, size: 18, color: mut)),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: widget.store.items.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('No connections yet.\nClick + to add your first host, serial port or console-server session.',
                        style: TextStyle(color: mut, fontSize: 13, height: 1.5)))
                : ListView(children: [
                    for (final folder in byFolder.keys)
                      _folderGroup(folder, byFolder[folder]!),
                  ]),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Text('v$appVersion · SSH · Telnet · Serial · free & open source',
                style: const TextStyle(color: mut, fontSize: 10.5)),
          ),
        ]),
      ),
    );
  }

  Widget _folderGroup(String folder, List<Connection> conns) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Text(folder == '/' ? 'GENERAL' : folder.toUpperCase(),
            style: const TextStyle(color: mut, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1)),
      ),
      for (final c in conns) _connRow(c),
    ]);
  }

  Widget _connRow(Connection c) {
    final icon = switch (c.protocol) {
      Protocol.ssh => Icons.terminal,
      Protocol.telnet => Icons.lan_outlined,
      Protocol.serial => Icons.cable,
      Protocol.raw => Icons.settings_ethernet,
    };
    return InkWell(
      onTap: () => _open(c),
      onSecondaryTap: () => showEditConnection(context, widget.store, widget.vault, existing: c),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        child: Row(children: [
          Icon(icon, size: 15, color: mut),
          const SizedBox(width: 10),
          Expanded(child: Text(c.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5))),
          if (c.legacyCrypto) const Tooltip(message: 'Legacy crypto enabled', child: Icon(Icons.lock_open, size: 12, color: amber)),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            icon: const Icon(Icons.edit, size: 13, color: mut),
            onPressed: () => showEditConnection(context, widget.store, widget.vault, existing: c),
          ),
        ]),
      ),
    );
  }

  Widget _sessionArea() {
    if (_tabs.isEmpty) {
      return const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.terminal, size: 48, color: line),
          SizedBox(height: 12),
          Text('Open a connection to start a session', style: TextStyle(color: mut)),
        ]),
      );
    }
    return Column(children: [
      _tabBar(),
      const Divider(height: 1),
      Expanded(
        child: IndexedStack(
          index: _active,
          children: [for (final t in _tabs) TerminalTab(key: ValueKey(t), controller: t)],
        ),
      ),
    ]);
  }

  Widget _tabBar() {
    return Container(
      height: 38,
      color: surface,
      child: Row(children: [
        Expanded(
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (var i = 0; i < _tabs.length; i++) _tab(i),
          ]),
        ),
      ]),
    );
  }

  Widget _tab(int i) {
    final sel = i == _active;
    return InkWell(
      onTap: () => setState(() => _active = i),
      child: Container(
        constraints: const BoxConstraints(minWidth: 120, maxWidth: 220),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: sel ? bg : surface,
          border: Border(bottom: BorderSide(color: sel ? accent : Colors.transparent, width: 2)),
        ),
        child: Row(children: [
          Expanded(child: Text(_tabs[i].connection.name, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: sel ? ink : mut))),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            icon: const Icon(Icons.close, size: 14, color: mut),
            onPressed: () => _closeTab(i),
          ),
        ]),
      ),
    );
  }
}
