import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart'
    show AlertDialog, PrismApp, TextButton, TextField;
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/l10n.dart';
import 'package:taildeck_ui/src/native/storage.dart';
import 'package:taildeck_ui/src/pages/terminal_snippets_sheet.dart';
import 'package:taildeck_ui/src/terminal_snippets.dart';

class _MemoryStorage implements BackendStorage {
  StoredConfig config = const StoredConfig();
  Future<void>? pendingWrite;
  int writes = 0;

  @override
  Future<bool> hasSavedLogin() async => false;

  @override
  Future<StoredConfig> readConfig() async => config;

  @override
  Future<void> writeConfig(StoredConfig config) async {
    writes++;
    await pendingWrite;
    this.config = config;
  }

  @override
  Future<String> stateDir() async => '/tmp/state';

  @override
  Future<String> sshDir() async => '/tmp/ssh';

  @override
  Future<String?> readServicesJson() async => null;

  @override
  Future<void> writeServicesJson(String json) async {}

  @override
  Future<String?> readIdentitiesJson() async => null;

  @override
  Future<void> writeIdentitiesJson(String json) async {}

  @override
  Future<String> sshKeyPath(String name) async => '/tmp/ssh/$name.key';

  @override
  Future<void> writeSshKey(String name, String contents) async {}

  @override
  Future<void> deleteSshKey(String name) async {}
}

Future<void> _openSheet(
  WidgetTester tester,
  TaildeckBackend backend, {
  ValueChanged<TerminalSnippet>? onSend,
}) async {
  await tester.pumpWidget(
    PrismApp(
      locale: const Locale('en'),
      localizationsDelegates: const [AppLocalizations.delegate],
      supportedLocales: const [Locale('en')],
      home: BackendScope(
        backend: backend,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showTerminalSnippetsSheet(
              context,
              backend: backend,
              onSend: onSend,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a snippet is added, saved and written to the config', (
    tester,
  ) async {
    final storage = _MemoryStorage();
    final backend = TaildeckBackend(storage: storage);
    addTearDown(backend.dispose);

    await _openSheet(tester, backend);
    expect(
      find.text(
        'No snippets yet. Save a command and send it from the terminal with one tap.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('New snippet'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Disk');
    await tester.enterText(find.byType(TextField).last, 'df -h');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Disk'), findsOneWidget);
    expect(backend.terminalSnippets, hasLength(1));
    expect(backend.terminalSnippets.single.command, 'df -h');
    expect(backend.terminalSnippets.single.enter, isTrue);
    expect(storage.config.terminalSnippets, hasLength(1));
  });

  testWidgets('a saved snippet is sent with one tap in the terminal', (
    tester,
  ) async {
    final backend = TaildeckBackend(storage: _MemoryStorage());
    addTearDown(backend.dispose);
    await backend.setTerminalSnippets([
      const TerminalSnippet(id: 'uptime', name: 'Uptime', command: 'uptime'),
    ]);
    TerminalSnippet? sent;

    await _openSheet(tester, backend, onSend: (snippet) => sent = snippet);
    await tester.tap(find.text('Uptime'));
    expect(sent?.command, 'uptime');
  });

  testWidgets('failed save keeps the draft and allows a retry', (tester) async {
    final storage = _MemoryStorage();
    final backend = TaildeckBackend(storage: storage);
    addTearDown(backend.dispose);
    await _openSheet(tester, backend);
    await tester.tap(find.text('New snippet'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Disk');
    await tester.enterText(find.byType(TextField).last, 'df -h');
    await tester.pump();

    final write = Completer<void>();
    storage.pendingWrite = write.future;
    final save = find.text('Save');
    await tester.tap(save);
    await tester.tap(save);
    await tester.pump();
    expect(storage.writes, 1);
    final editor = tester.element(find.byType(TextField).first);
    final saveFailed = AppLocalizations.of(editor).settingsSaveFailed;
    await Navigator.of(editor).maybePop();
    await tester.pump();
    expect(ModalRoute.of(editor)!.isCurrent, isTrue);
    expect(find.byType(TextField), findsNWidgets(2));

    write.completeError(StateError('storage unavailable'));
    await tester.pumpAndSettle();
    expect(find.text(saveFailed), findsOneWidget);
    expect(find.text('Disk'), findsOneWidget);
    expect(find.text('df -h'), findsOneWidget);
    expect(backend.terminalSnippets, isEmpty);

    storage.pendingWrite = null;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text(saveFailed), findsNothing);
    expect(storage.config.terminalSnippets.single.command, 'df -h');
  });

  testWidgets('failed delete preserves the snippet and editor', (tester) async {
    final storage = _MemoryStorage();
    final backend = TaildeckBackend(storage: storage);
    addTearDown(backend.dispose);
    await backend.setTerminalSnippets([
      const TerminalSnippet(id: 'uptime', name: 'Uptime', command: 'uptime'),
    ]);
    await _openSheet(tester, backend);
    await tester.tap(find.text('Uptime'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'uptime -p');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    final write = Completer<void>();
    storage.pendingWrite = write.future;
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Delete'),
      ),
    );
    await tester.pump();
    write.completeError(StateError('storage unavailable'));
    await tester.pumpAndSettle();
    final editor = tester.element(find.byType(TextField).last);
    expect(
      find.text(AppLocalizations.of(editor).settingsSaveFailed),
      findsOneWidget,
    );
    expect(find.text('uptime -p'), findsOneWidget);
    expect(storage.config.terminalSnippets.single.command, 'uptime');
  });

  testWidgets('the send row exposes a separate edit action', (tester) async {
    final backend = TaildeckBackend(storage: _MemoryStorage());
    addTearDown(backend.dispose);
    await backend.setTerminalSnippets([
      const TerminalSnippet(id: 'uptime', name: 'Uptime', command: 'uptime'),
    ]);
    var sent = false;
    await _openSheet(tester, backend, onSend: (_) => sent = true);

    final row = tester.getSemantics(
      find.bySemanticsLabel('Send snippet: Uptime'),
    );
    final data = row.getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    final edit = data.customSemanticsActionIds!.singleWhere(
      (id) => CustomSemanticsAction.getAction(id)?.label == 'Edit',
    );
    row.owner!.performAction(row.id, SemanticsAction.customAction, edit);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    expect(sent, isFalse);
  });
}
