import 'dart:async';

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
