import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fieldconsole/src/shell.dart';
import 'package:fieldconsole/src/store/store.dart';
import 'package:fieldconsole/src/store/vault.dart';
import 'package:fieldconsole/src/theme.dart';

void main() {
  testWidgets('shell renders empty state with brand + new-connection affordance',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // A store with no backing file (load() never called) starts empty.
    await tester.pumpWidget(MaterialApp(
      theme: fieldConsoleTheme(),
      home: Shell(store: ConnectionStore(), vault: CredentialVault()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Open a connection to start a session'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget); // new-connection button
  });
}
