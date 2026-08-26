/// Connection definitions persist as one JSON file in the app-support dir.
/// No secrets here (those are in the vault) — safe to back up or sync.
library;
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../model/connection.dart';

class ConnectionStore extends ChangeNotifier {
  final List<Connection> _items = [];
  File? _file;

  List<Connection> get items => List.unmodifiable(_items);

  Connection? byId(String id) {
    for (final c in _items) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Folders present across all connections, always including root.
  List<String> get folders {
    final s = <String>{'/'};
    for (final c in _items) {
      s.add(c.folder);
    }
    final list = s.toList()..sort();
    return list;
  }

  Future<void> load() async {
    final dir = await getApplicationSupportDirectory();
    _file = File('${dir.path}/connections.json');
    if (await _file!.exists()) {
      try {
        final data = jsonDecode(await _file!.readAsString()) as List;
        _items
          ..clear()
          ..addAll(data.map((e) =>
              Connection.fromJson((e as Map).cast<String, dynamic>())));
      } catch (_) {
        // A corrupt file shouldn't brick the app; start empty.
      }
    }
    notifyListeners();
  }

  Future<void> _persist() async {
    if (_file == null) return;
    final tmp = File('${_file!.path}.tmp');
    await tmp.writeAsString(
        const JsonEncoder.withIndent('  ').convert(_items.map((c) => c.toJson()).toList()));
    await tmp.rename(_file!.path); // atomic replace
  }

  Future<void> upsert(Connection c) async {
    final i = _items.indexWhere((x) => x.id == c.id);
    if (i >= 0) {
      _items[i] = c;
    } else {
      _items.add(c);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> remove(String id) async {
    _items.removeWhere((c) => c.id == id);
    notifyListeners();
    await _persist();
  }
}
