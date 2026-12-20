import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/herdr.dart';
import 'package:taildeck_ui/src/l10n.dart';
import 'package:taildeck_ui/src/native/bridge.dart';
import 'package:taildeck_ui/src/native/storage.dart';
import 'package:taildeck_ui/src/pages/agents.dart';
import 'package:taildeck_ui/src/widgets/controls.dart';
import 'package:taildeck_ui/src/widgets/select_row.dart';

import 'golden/fake_backend.dart';
import 'golden/golden_harness.dart';

class _Bridge extends FakeBridge {
  final dials = <(String, String, int, String)>[];
  bool failList = false;
  bool emptyList = false;
  int listCalls = 0;
  Completer<String>? listGate;

  @override
  Future<Map<String, dynamic>> herdrConnect({
    required String host,
    int port = 22,
    String user = 'root',
    String password = '',
    String keyPath = '',
    String passphrase = '',
    String certPath = '',
  }) {
    dials.add((host, user, port, password));
    return super.herdrConnect(
      host: host,
      port: port,
      user: user,
      password: password,
    );
  }

  @override
  Future<String> herdrCall(String method, [String paramsJSON = '{}']) async {
    if (method == 'agent.list') {
      listCalls++;
      if (listGate case final gate?) return gate.future;
      if (failList) throw const BridgeException('list failed');
      if (emptyList) return '{"agents":[]}';
    }
    return super.herdrCall(method, paramsJSON);
  }
}

Future<void> _show(WidgetTester tester, TaildeckBackend backend) async {
  addTearDown(backend.dispose);
  await backend.init();
  usePhone(tester);
  await tester.pumpWidget(
    goldenApp(
      home: BackendScope(backend: backend, child: const AgentsPage()),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) =>
    pumpFrames(tester, const Duration(milliseconds: 750));

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets(
    'relay, direct and idle follow the current target without redialing',
    (tester) async {
      final bridge = _Bridge();
      Map<String, dynamic> status({bool direct = false, bool active = true}) =>
          {
            ...FakeBridge.readyStatus,
            'peers': [
              {
                'name': 'bangwu',
                'ips': ['100.64.0.2'],
                'online': true,
                'active': active,
                'relay': 'tok',
                if (direct) 'curAddr': '192.0.2.1:41641',
              },
            ],
          };
      bridge.statusReply = status();
      bridge.herdrGate = Completer<void>();
      final backend = failedHerdrBackend(bridge);
      await _show(tester, backend);
      expect(
        find.bySemanticsLabel('This device taildeck, bangwu, Relay · tok'),
        findsOneWidget,
      );
      expect(find.text('Connecting to herdr…'), findsOneWidget);
      expect(find.text('New agent'), findsNothing);
      bridge.listGate = Completer<String>();
      bridge.herdrGate!.complete();
      await _settle(tester);
      expect(find.text('Loading agents…'), findsOneWidget);
      bridge.listGate!.complete('{"agents":[]}');
      await _settle(tester);
      expect(find.text('New agent'), findsOneWidget);
      bridge.statusReply = status(direct: true);
      await backend.refresh();
      await _settle(tester);
      expect(find.text('Direct'), findsOneWidget);
      expect(find.text('Relay · tok'), findsNothing);
      bridge.statusReply = status(active: false);
      await backend.refresh();
      await _settle(tester);
      expect(find.text('Direct'), findsNothing);
      expect(find.text('Relay · tok'), findsNothing);
      expect(bridge.dials, hasLength(1));
    },
  );

  testWidgets('keyboard toggles recovery settings without dialing', (
    tester,
  ) async {
    final bridge = _Bridge()..herdrError = 'connection timed out';
    final backend = failedHerdrBackend(bridge);
    await _show(tester, backend);
    final before = bridge.dials.length;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(tester);
    expect(find.text('Hide connection settings'), findsOneWidget);
    expect(bridge.dials, hasLength(before));
  });

  for (final hasSavedTarget in [false, true]) {
    testWidgets(
      hasSavedTarget
          ? 'Retry dials the failed edit, not the last successful target'
          : 'Retry dials the first target even though none has been saved',
      (tester) async {
        final bridge = _Bridge();
        final backend = hasSavedTarget
            ? failedHerdrBackend(bridge)
            : TaildeckBackend(
                bridge: bridge,
                storage: MemoryStorage()
                  ..config = const StoredConfig(signedIn: true),
              );
        await _show(tester, backend);
        bridge.herdrError = 'connection timed out';
        const attempt = ('other', 'alice', 2222, '');
        await backend.connectHerdr(node: 'other', user: 'alice', port: 2222);
        await _settle(tester);
        final before = bridge.dials.length;
        await tester.tap(find.text('Retry'));
        await _settle(tester);
        expect(bridge.dials.skip(before), [attempt]);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'Password Retry opens the attempted target with an empty password',
    (tester) async {
      final bridge = _Bridge();
      final backend = failedHerdrBackend(bridge);
      await _show(tester, backend);
      bridge.herdrError = 'unable to authenticate';
      await backend.connectHerdr(
        node: 'other',
        user: 'alice',
        port: 2222,
        auth: 'password',
        password: 'rejected',
      );
      await _settle(tester);
      final before = bridge.dials.length;
      await tester.tap(find.text('Retry'));
      await _settle(tester);
      expect(bridge.dials, hasLength(before));
      expect(find.text('alice'), findsOneWidget);
      expect(find.text('2222'), findsOneWidget);
      final target = tester.widget<SelectRow<String>>(
        find.byWidgetPredicate(
          (w) => w is SelectRow<String> && w.value == 'other',
        ),
      );
      expect(target.options.map((option) => option.$1), contains('other'));
      final password = find.byWidgetPredicate(
        (w) => w is EditableText && w.obscureText,
      );
      await tester.ensureVisible(password);
      expect(tester.widget<EditableText>(password).controller.text, isEmpty);
      final connect = find.widgetWithText(LoadingButton, 'Connect');
      expect(tester.widget<LoadingButton>(connect).onPressed, isNull);
      await tester.enterText(password, 'replacement');
      await tester.ensureVisible(connect);
      await tester.pump();
      bridge.herdrError = '';
      await tester.tap(find.text('Connect'));
      await _settle(tester);
      expect(bridge.dials.skip(before), [
        ('other', 'alice', 2222, 'replacement'),
      ]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('List errors offer Retry and retain the last successful rows', (
    tester,
  ) async {
    final bridge = _Bridge()..failList = true;
    final backend = failedHerdrBackend(bridge);
    await _show(tester, backend);
    final l10n = AppLocalizations(const Locale('en'));
    final error = find.text(l10n.herdrAgentsLoadFailed);
    final empty = find.text(l10n.herdrNoAgents);
    final retry = find.text('Retry');
    expect(error, findsOneWidget);
    expect(empty, findsNothing);
    final before = bridge.dials.length;

    bridge.failList = false;
    await tester.tap(retry);
    await _settle(tester);
    expect(bridge.dials, hasLength(before));
    expect(error, findsNothing);
    expect(find.text('one'), findsOneWidget);

    bridge.failList = true;
    await backend.herdr!.refresh();
    await _settle(tester);
    expect(error, findsOneWidget);
    expect(find.text('one'), findsOneWidget);
    expect(empty, findsNothing);

    bridge
      ..failList = false
      ..emptyList = true;
    await tester.tap(retry);
    await _settle(tester);
    expect(error, findsNothing);
    expect(empty, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('Concurrent list refreshes both wait for the same response', () async {
    final bridge = _Bridge();
    final herdr = HerdrController(bridge);
    addTearDown(herdr.dispose);
    await herdr.connect(node: 'bangwu');
    final gate = bridge.listGate = Completer<String>();
    final before = bridge.listCalls;
    final first = herdr.refresh();
    var secondDone = false;
    final second = herdr.refresh().then((_) => secondDone = true);
    await Future<void>.delayed(Duration.zero);
    expect(secondDone, isFalse);
    expect(bridge.listCalls, before + 1);
    gate.complete('{"agents":[]}');
    await first;
    await second;
    expect(herdr.agents, isEmpty);
  });
}
