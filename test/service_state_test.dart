import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/favicons.dart';
import 'package:taildeck_ui/src/native/storage.dart';
import 'package:taildeck_ui/src/pages/services.dart';
import 'package:taildeck_ui/src/services.dart';
import 'package:taildeck_ui/src/widgets/controls.dart';
import 'package:taildeck_ui/src/widgets/entry_row.dart';
import 'package:taildeck_ui/src/widgets/select_row.dart';

import 'golden/fake_backend.dart';
import 'golden/golden_harness.dart';

class _Storage extends MemoryStorage {
  String? json;
  Future<String?>? pendingRead;
  Completer<void>? nextWrite;
  int writes = 0;

  @override
  Future<String?> readServicesJson() async {
    final read = pendingRead;
    return read == null ? json : await read;
  }

  @override
  Future<void> writeServicesJson(String value) async {
    writes++;
    final gate = nextWrite;
    nextWrite = null;
    await gate?.future;
    json = value;
  }
}

const _existing = Service(
  id: 'existing',
  node: 'bangwu',
  name: 'Existing',
  url: 'http://bangwu:80/',
);
const _added = Service(
  id: 'added',
  node: 'bangwu',
  name: 'Added',
  url: 'http://bangwu:81/',
);

Future<TaildeckBackend> _showPage(
  WidgetTester tester,
  ServiceStore store,
  FakeBridge bridge,
) async {
  usePhone(tester);
  final backend = TaildeckBackend(
    bridge: bridge,
    storage: MemoryStorage()..config = const StoredConfig(signedIn: true),
  );
  addTearDown(backend.dispose);
  await backend.init();
  await tester.pumpWidget(
    goldenApp(
      home: BackendScope(
        backend: backend,
        child: ServicesScope(
          store: store,
          child: FaviconsScope(
            controller: FaviconsController(fetch: (_) async => null),
            child: const ServicesPage(),
          ),
        ),
      ),
    ),
  );
  return backend;
}

Finder _icon(String tooltip) => find.byWidgetPredicate(
  (widget) => widget is IconButton && widget.tooltip == tooltip,
);

void main() {
  setUpAll(loadGoldenFonts);

  test(
    'mutations wait for load and failed writes do not block the queue',
    () async {
      final read = Completer<String?>();
      final write = Completer<void>();
      final storage = _Storage()
        ..pendingRead = read.future
        ..nextWrite = write;
      final store = ServiceStore.withStorage(storage);
      addTearDown(store.dispose);

      final removing = store.remove(_existing.id);
      final adding = store.upsert(_added);
      final failure = StateError('write failed');
      final rejected = expectLater(removing, throwsA(same(failure)));
      await Future<void>.delayed(Duration.zero);
      expect(storage.writes, 0);
      expect(store.loaded, isFalse);

      read.complete(jsonEncode([_existing.toJson()]));
      await store.load();
      await Future<void>.delayed(Duration.zero);
      expect(storage.writes, 1);
      expect(store.all.single.id, _existing.id);

      write.completeError(failure);
      await rejected;
      await adding;
      expect(store.all.map((service) => service.id), [_existing.id, _added.id]);

      const edited = Service(
        id: 'added',
        node: 'bangwu',
        name: 'Edited',
        url: 'http://bangwu:81/',
      );
      await Future.wait([store.remove(_existing.id), store.upsert(edited)]);
      final reopened = ServiceStore.withStorage(storage..pendingRead = null);
      addTearDown(reopened.dispose);
      await reopened.load();
      expect(reopened.all.single.id, _added.id);
      expect(reopened.all.single.name, 'Edited');
    },
  );

  testWidgets('pending and failed reads do not render empty or allow writes', (
    tester,
  ) async {
    final read = Completer<String?>();
    final storage = _Storage()..pendingRead = read.future;
    final store = ServiceStore.withStorage(storage);
    addTearDown(store.dispose);
    final empty = find.textContaining('No services yet');

    unawaited(store.load());
    await _showPage(tester, store, FakeBridge());
    expect(empty, findsNothing);

    final adding = expectLater(store.upsert(_added), throwsStateError);
    await tester.pump();
    read.completeError(StateError('read failed'));
    await adding;
    await tester.pump();
    expect(storage.writes, 0);
    expect(empty, findsNothing);
    expect(find.textContaining('read failed'), findsOneWidget);

    storage.pendingRead = null;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(empty, findsOneWidget);
  });

  testWidgets('open form gets live nodes and keeps the draft on save failure', (
    tester,
  ) async {
    final storage = _Storage();
    final store = ServiceStore.withStorage(storage);
    addTearDown(store.dispose);
    await store.load();
    final bridge = FakeBridge()
      ..statusReply = {'state': 'Starting', 'netmap': false};
    final backend = await _showPage(tester, store, bridge);
    final addButton = find.text('Add service');
    await tester.tap(
      addButton.evaluate().isNotEmpty ? addButton : _icon('Add service'),
    );
    await pumpFrames(tester, const Duration(milliseconds: 600));

    final selects = find.byType(SelectRow<String>);
    expect(tester.widget<SelectRow<String>>(selects.first).options, isEmpty);
    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), '3000');
    await tester.enterText(fields.at(1), 'Example');
    await tester.tap(find.byKey(const ValueKey('service-scheme-path-toggle')));
    await pumpFrames(tester, const Duration(milliseconds: 600));
    await tester.enterText(fields.at(2), '/health');

    bridge.statusReply = FakeBridge.readyStatus;
    await backend.refresh();
    await tester.pump();
    expect(tester.widget<SelectRow<String>>(selects.first).value, 'bangwu');
    expect(
      tester.widget<EditableText>(fields.at(1)).controller.text,
      'Example',
    );

    final write = storage.nextWrite = Completer<void>();
    final save = find.text('Save');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pump();
    expect(storage.writes, 1);
    expect(store.all, isEmpty);
    expect(
      tester
          .widget<LoadingButton>(
            find.ancestor(of: save, matching: find.byType(LoadingButton)),
          )
          .onPressed,
      isNull,
    );
    expect(tester.widget<IconButton>(_icon('Close')).onPressed, isNull);
    expect(
      tester
          .widgetList<EntryRow>(find.byType(EntryRow))
          .every((row) => !row.enabled),
      isTrue,
    );
    expect(
      tester
          .widgetList<SelectRow<String>>(selects)
          .every((row) => !row.enabled),
      isTrue,
    );
    await tester.tapAt(const Offset(10, 100));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(save, findsOneWidget);

    write.completeError(StateError('write failed'));
    await tester.pump();
    expect(find.textContaining('Save failed:'), findsOneWidget);
    expect(find.text('Service saved'), findsNothing);
    expect(store.all, isEmpty);
    expect(
      tester.widget<EditableText>(fields.at(1)).controller.text,
      'Example',
    );

    await tester.ensureVisible(save);
    await tester.tap(save);
    await pumpFrames(tester, const Duration(milliseconds: 500));
    expect(find.text('Service saved'), findsOneWidget);
    expect(save, findsNothing);
    expect(store.all.single.name, 'Example');
    expect(store.all.single.url, 'http://bangwu:3000/health');
  });
}
