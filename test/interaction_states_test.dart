import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/native/bridge.dart';
import 'package:taildeck_ui/src/native/storage.dart';
import 'package:taildeck_ui/src/pages/nodes.dart';
import 'package:taildeck_ui/src/widgets/controls.dart';
import 'package:taildeck_ui/src/widgets/foundation.dart';
import 'package:taildeck_ui/src/widgets/select_row.dart';

import 'golden/fake_backend.dart';
import 'golden/golden_harness.dart';

class _Bridge extends FakeBridge {
  bool failStart = false;
  Completer<void>? gate;

  @override
  Future<Map<String, dynamic>> start({
    required String dir,
    String hostname = 'taildeck',
    String controlURL = '',
    String authKey = '',
    int gatewayPort = 0,
    String platform = 'go',
  }) async {
    if (failStart) throw const BridgeException('offline');
    return {'gatewayPort': 19000};
  }

  @override
  Future<Map<String, dynamic>> status() async {
    await gate?.future;
    return statusReply;
  }
}

Future<TaildeckBackend> _nodes(WidgetTester tester, _Bridge bridge) async {
  final backend = TaildeckBackend(
    bridge: bridge,
    storage: MemoryStorage()..config = const StoredConfig(signedIn: true),
  );
  addTearDown(backend.dispose);
  await backend.init();
  usePhone(tester);
  await tester.pumpWidget(
    goldenApp(
      home: BackendScope(
        backend: backend,
        child: NodesPage(onOpenNode: (_) {}, onToggleTheme: () {}),
      ),
    ),
  );
  await tester.pump();
  return backend;
}

void main() {
  setUpAll(loadGoldenFonts);

  for (final state in ['error', 'Stopped', 'NeedsMachineAuth']) {
    testWidgets('$state has an actionable recovery instead of an empty list', (
      tester,
    ) async {
      final bridge = _Bridge()
        ..failStart = state == 'error'
        ..statusReply = {'state': state, 'netmap': false};
      await _nodes(tester, bridge);
      expect(find.text('No nodes yet.'), findsNothing);
      expect(find.text('Connecting to the tailnet…'), findsNothing);
      bridge.failStart = false;
      bridge.statusReply = FakeBridge.readyStatus;
      await tester.tap(
        find.text(state == 'NeedsMachineAuth' ? 'Check again' : 'Retry'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Online · 1'), findsOneWidget);
    });
  }

  testWidgets('an idle peer with a home DERP is not an active relay', (
    tester,
  ) async {
    final bridge = _Bridge()
      ..statusReply = {
        ...FakeBridge.readyStatus,
        'peers': [
          {
            'name': 'idle',
            'ips': ['100.64.0.2'],
            'online': true,
            'active': false,
            'relay': 'tok',
          },
        ],
      };
    await _nodes(tester, bridge);
    await tester.pumpAndSettle();
    expect(find.text('idle'), findsOneWidget);
    expect(find.text('Relay · tok'), findsNothing);
  });

  testWidgets('relay label yields to the address on a narrow screen', (
    tester,
  ) async {
    const ip = '100.123.200.99';
    final bridge = _Bridge()
      ..statusReply = {
        ...FakeBridge.readyStatus,
        'peers': [
          {
            'name': 'studio-macbook-air',
            'ips': [ip],
            'online': true,
            'active': true,
            'relay': 'tok',
          },
        ],
      };
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _nodes(tester, bridge);
    tester.view.physicalSize = const Size(320, 690);
    await tester.pumpAndSettle();
    final address = tester.getRect(find.text(ip));
    expect(address.height, lessThan(30));
    expect(
      tester.getTopLeft(find.text('Relay · tok')).dy,
      greaterThanOrEqualTo(address.bottom),
    );
  });

  testWidgets('self card only repeats peers when traffic is expanded', (
    tester,
  ) async {
    await _nodes(tester, _Bridge());
    await tester.pumpAndSettle();
    final self = find.text('This device · 100.64.0.1');
    expect(find.text('bangwu'), findsOneWidget);
    await tester.tap(self);
    await tester.pumpAndSettle();
    expect(find.text('bangwu'), findsNWidgets(2));
    expect(find.text('0 B'), findsNWidgets(2));
    await tester.tap(self);
    await tester.pumpAndSettle();
    expect(find.text('bangwu'), findsOneWidget);
    expect(find.text('0 B'), findsNothing);
  });

  testWidgets('a gap demotes the last snapshot and concurrent refreshes wait', (
    tester,
  ) async {
    final bridge = _Bridge();
    final backend = await _nodes(tester, bridge);
    bridge.statusReply = {'state': 'Starting', 'netmap': false};
    bridge.gate = Completer<void>();
    final poll = backend.refresh();
    var done = false;
    final manual = backend.refresh().then((_) => done = true);
    await tester.pump();
    expect(done, isFalse);
    bridge.gate!.complete();
    await Future.wait([poll, manual]);
    await tester.pump();
    expect(find.text('Online · 1'), findsNothing);
    expect(find.text('Last synced nodes'), findsOneWidget);
    await tester.pump(const Duration(seconds: 21));
    expect(find.text('Check again'), findsOneWidget);
    bridge.statusReply = FakeBridge.readyStatus;
    await backend.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Online · 1'), findsOneWidget);
  });

  testWidgets(
    'action pills share a line and form actions stay compact and accessible',
    (tester) async {
      usePhone(tester, size: const Size(320, 680));
      for (final busy in [false, true]) {
        await tester.pumpWidget(
          goldenApp(
            home: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    for (final label in ['Open', 'Edit'])
                      ActionPill(
                        label: label,
                        glyph: Glyphs.search,
                        onPressed: () {},
                      ),
                  ],
                ),
                LoadingButton(label: 'Submit', onPressed: () {}, loading: busy),
                SelectRow(
                  value: 'one',
                  label: 'Menu',
                  options: const [('one', 'One')],
                  onChanged: (_) {},
                  enabled: !busy,
                ),
              ],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final pills = find.byType(ActionPill);
        expect(
          tester.getTopLeft(pills.first).dy,
          tester.getTopLeft(pills.last).dy,
        );
        expect(tester.getSize(pills.first).height, greaterThanOrEqualTo(44));
        final button = find.byType(FilledButton);
        expect(tester.getSize(button).width, lessThan(200));
        for (final finder in [button, find.byType(SelectRow<String>)]) {
          final semantics = tester.getSemantics(finder).getSemanticsData();
          expect(semantics.hasAction(SemanticsAction.tap), !busy);
        }
      }
    },
  );
}
