import 'package:flutter/material.dart';

import 'src/shell.dart';
import 'src/store/store.dart';
import 'src/store/vault.dart';
import 'src/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = ConnectionStore();
  await store.load();
  runApp(FieldConsoleApp(store: store, vault: CredentialVault()));
}

class FieldConsoleApp extends StatelessWidget {
  final ConnectionStore store;
  final CredentialVault vault;
  const FieldConsoleApp({super.key, required this.store, required this.vault});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Field Console',
      debugShowCheckedModeBanner: false,
      theme: fieldConsoleTheme(),
      home: Shell(store: store, vault: vault),
    );
  }
}
