import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/favicons.dart';
import 'package:taildeck_ui/src/native/storage.dart';
import 'package:taildeck_ui/src/notifications.dart';
import 'package:taildeck_ui/src/notifications_platform.dart';
import 'package:taildeck_ui/src/pages/agent_chat.dart';
import 'package:taildeck_ui/src/services.dart';
import 'package:taildeck_ui/src/shell.dart';
import 'package:taildeck_ui/src/theme.dart';
import 'package:prism_ui/prism_ui.dart';

import 'golden/fake_backend.dart';
import 'golden/golden_harness.dart';

class _LaunchAlert implements NotificationPlatform {
  final Completer<String?> launch = Completer<String?>();
  @override
  bool get supported => true;
  @override
  Future<void> init(void Function(String pane) onPane) async {}
  @override
  Future<String?> launchPane() => launch.future;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _shell(WidgetTester tester, TaildeckBackend backend) async {
  usePhone(tester);
  final store = ServiceStore.open();
  addTearDown(store.dispose);
  final icons = FaviconsController(fetch: (_) async => null);
  await tester.pumpWidget(
    goldenApp(
      home: ViewScope(
        size: phoneSize,
        isMobile: true,
        child: BackendScope(
          backend: backend,
          child: ServicesScope(
            store: store,
            child: FaviconsScope(
              controller: icons,
              child: TaildeckShell(theme: TaildeckTheme()),
            ),
          ),
        ),
      ),
    ),
  );
  await pumpFrames(tester, const Duration(milliseconds: 850));
}

void main() {
  setUpAll(loadGoldenFonts);

  test(
    'clearing a pending launch also invalidates an in-flight lookup',
    () async {
      final platform = _LaunchAlert();
      final alerts = AgentNotifications(platform);
      final init = alerts.init();
      await Future<void>.delayed(Duration.zero);
      alerts.clearPendingPane();
      platform.launch.complete('w1:p1');
      await init;
      expect(alerts.takePendingPane(), isNull);
      alerts.dispose();
    },
  );

  testWidgets('cold notification waits for the agent list', (tester) async {
    final platform = _LaunchAlert()..launch.complete('w1:p1');
    final bridge = FakeBridge()
      ..statusReply = {'state': 'Starting', 'netmap': false};
    final backend = TaildeckBackend(
      bridge: bridge,
      notifications: AgentNotifications(platform),
      storage: MemoryStorage()
        ..config = const StoredConfig(signedIn: true, herdrNode: 'bangwu'),
    );
    addTearDown(backend.dispose);
    await backend.init();
    await _shell(tester, backend);
    expect(find.byType(AgentChatPage), findsNothing);
    bridge.statusReply = FakeBridge.readyStatus;
    await backend.refresh();
    await pumpFrames(tester, const Duration(seconds: 1));
    expect(find.byType(AgentChatPage), findsOneWidget);
  });

  testWidgets('address taps copy a single value and report clipboard errors', (
    tester,
  ) async {
    const ip = '100.64.0.2';
    const ipv6 = 'fd7a:115c:a1e0:abcd:1234:5678:90ab:cdef';
    const dns = 'bangwu.tailnet.example.test';
    final bridge = FakeBridge()
      ..statusReply = {
        ...FakeBridge.readyStatus,
        'peers': [
          {
            'name': 'bangwu',
            'ips': [ip, ipv6],
            'dnsName': dns,
            'online': true,
          },
        ],
      };
    final backend = TaildeckBackend(
      bridge: bridge,
      storage: MemoryStorage()..config = const StoredConfig(signedIn: true),
    );
    addTearDown(backend.dispose);
    await backend.init();
    await _shell(tester, backend);
    await tester.tap(find.text('bangwu'));
    await pumpFrames(tester, const Duration(milliseconds: 800));
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final text = (call.arguments as Map)['text'] as String;
          if (text == dns) throw PlatformException(code: 'denied');
          copied.add(text);
        }
        return null;
      },
    );
    for (final value in [ip, ipv6, dns]) {
      await tester.tap(find.text(value).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      if (value == dns) {
        expect(find.textContaining('Could not copy'), findsOneWidget);
      } else {
        expect(
          tester.getSemantics(find.bySemanticsLabel(value)).value,
          'Copied',
        );
      }
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(tester.getSemantics(find.bySemanticsLabel(value)).value, isEmpty);
    }
    expect(copied, [ip, ipv6]);
  });

  testWidgets('node detail separates the path from herdr and its target', (
    tester,
  ) async {
    final bridge = FakeBridge()
      ..statusReply = {
        ...FakeBridge.readyStatus,
        'peers': [
          {
            'name': 'bangwu',
            'ips': ['100.64.0.2'],
            'online': true,
            'active': true,
            'relay': 'tok',
            'os': 'linux',
          },
        ],
      };
    final backend = failedHerdrBackend(bridge);
    addTearDown(backend.dispose);
    await backend.init();
    await _shell(tester, backend);
    await tester.tap(find.text('bangwu').last);
    await pumpFrames(tester, const Duration(milliseconds: 800));
    expect(find.text('Linux · Relay · tok'), findsOneWidget);
    final gate = bridge.herdrGate = Completer<void>();
    final dial = backend.connectHerdr(node: '100.64.0.2', user: 'root');
    await tester.pump();
    expect(find.text('Connecting to herdr…'), findsOneWidget);
    bridge.herdrError = 'connect timed out';
    gate.complete();
    await dial;
    await tester.pump();
    expect(find.text('Connection to herdr timed out'), findsOneWidget);
    bridge.herdrError = '';
    await backend.connectHerdr(node: 'other', user: 'root');
    await tester.pump();
    expect(find.text('Connected to herdr · other'), findsOneWidget);
    expect(find.text('No agents yet'), findsNothing);
  });

  testWidgets('node detail follows its stable id and leaves when removed', (
    tester,
  ) async {
    final bridge = FakeBridge();
    Map<String, dynamic> status({required bool online, bool present = true}) =>
        {
          ...FakeBridge.readyStatus,
          'peers': [
            if (present)
              {
                'id': 'peer-1',
                'name': 'bangwu',
                'ips': ['100.64.0.2'],
                'online': online,
                'os': 'linux',
              },
          ],
        };
    bridge.statusReply = status(online: true);
    final backend = TaildeckBackend(
      bridge: bridge,
      storage: MemoryStorage()..config = const StoredConfig(signedIn: true),
    );
    addTearDown(backend.dispose);
    await backend.init();
    await _shell(tester, backend);
    await tester.tap(find.text('bangwu').last);
    await pumpFrames(tester, const Duration(milliseconds: 800));
    bridge.statusReply = status(online: false);
    await backend.refresh();
    await pumpFrames(tester, const Duration(milliseconds: 800));
    expect(find.textContaining('Linux · Offline'), findsOneWidget);
    bridge.statusReply = status(online: false, present: false);
    await backend.refresh();
    await pumpFrames(tester, const Duration(milliseconds: 800));
    expect(find.textContaining('Linux · Offline'), findsNothing);
  });
}
