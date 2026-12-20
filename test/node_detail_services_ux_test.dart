import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/data.dart';
import 'package:taildeck_ui/src/favicons.dart';
import 'package:taildeck_ui/src/l10n.dart';
import 'package:taildeck_ui/src/native/storage.dart';
import 'package:taildeck_ui/src/pages/node_detail.dart';
import 'package:taildeck_ui/src/pages/services.dart';
import 'package:taildeck_ui/src/services.dart';
import 'package:taildeck_ui/src/theme.dart';
import 'package:taildeck_ui/src/widgets/controls.dart';
import 'package:taildeck_ui/src/widgets/foundation.dart';

import 'golden/fake_backend.dart';
import 'golden/golden_harness.dart';

class _TestBridge extends FakeBridge {
  Completer<List<int>>? probeGate;
  List<int> probeReply = const [8080];
  Future<Map<String, dynamic>> Function(String ip)? onPing;

  @override
  Future<List<int>> probe(String host, String ports) async {
    final gate = probeGate;
    if (gate != null) return gate.future;
    return probeReply;
  }

  @override
  Future<Map<String, dynamic>> ping(String ip) async {
    final fn = onPing;
    if (fn != null) return fn(ip);
    return {'ok': true, 'latencyMs': 12.4, 'derp': 'tok'};
  }
}

const _sampleNode = NodeItem(
  name: 'devbox',
  ip: '100.71.200.9',
  ips: ['100.71.200.9'],
  dns: 'devbox.tail4a2c.ts.net',
  os: 'Linux',
  online: true,
  direct: false,
  relay: 'tok',
  owner: 'markbang@github',
  tags: ['tag:dev'],
  expiry: '2027-03-02',
  rx: '93.5 MB',
  tx: '29.6 MB',
);

const _sampleService = Service(
  id: 'svc-1',
  node: 'devbox',
  name: 'Grafana',
  url: 'http://devbox:3000/',
);

Widget _testApp({
  required Widget home,
  required TaildeckBackend backend,
  required ServiceStore store,
  required FaviconsController icons,
  Locale locale = const Locale('en'),
  ThemeMode themeMode = ThemeMode.dark,
  double textScale = 1.0,
  Size size = phoneSize,
}) {
  final theme = TaildeckTheme();
  return PrismApp(
    title: 'Taildeck',
    theme: theme.light,
    darkTheme: theme.dark,
    themeMode: themeMode,
    locale: locale,
    localizationsDelegates: const [AppLocalizations.delegate],
    supportedLocales: const [Locale('en'), Locale('zh')],
    debugShowCheckedModeBanner: false,
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: const EdgeInsets.only(top: statusBar, bottom: gestureBar),
        textScaler: TextScaler.linear(textScale),
      ),
      child: ViewScope(
        size: size,
        isMobile: true,
        child: BackendScope(
          backend: backend,
          child: ServicesScope(
            store: store,
            child: FaviconsScope(controller: icons, child: home),
          ),
        ),
      ),
    ),
  );
}

Future<
  ({TaildeckBackend backend, ServiceStore store, FaviconsController icons})
>
_makeDeps({FakeBridge? bridge, List<Service> services = const []}) async {
  final b = bridge ?? _TestBridge();
  final storage = MemoryStorage()..config = const StoredConfig(signedIn: true);
  final backend = TaildeckBackend(bridge: b, storage: storage);
  addTearDown(backend.dispose);
  await backend.init();
  final store = ServiceStore.withStorage(storage);
  addTearDown(store.dispose);
  await store.load();
  for (final s in services) {
    await store.upsert(s);
  }
  final icons = FaviconsController(fetch: (_) async => null);
  return (backend: backend, store: store, icons: icons);
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets(
    'NodeDetailPage shows Connect SSH, Ping, inline Services header with arrow rows, and collapsible details with semantics',
    (tester) async {
      usePhone(tester);
      final deps = await _makeDeps(services: const [_sampleService]);
      var sshOpened = false;
      var editOpened = false;

      await tester.pumpWidget(
        _testApp(
          backend: deps.backend,
          store: deps.store,
          icons: deps.icons,
          home: NodeDetailPage(
            node: _sampleNode,
            onBack: () {},
            onOpenAgents: () {},
            onOpenSsh: () => sshOpened = true,
            onEditConnection: () => editOpened = true,
          ),
        ),
      );
      await pumpFrames(tester, const Duration(milliseconds: 600));

      // Header has no top-right '+' IconButton anymore.
      expect(
        find.byWidgetPredicate(
          (w) => w is IconButton && w.tooltip == 'Add service',
        ),
        findsNothing,
      );

      // Primary and secondary actions + edit connection.
      expect(find.byKey(const ValueKey('node-ssh')), findsOneWidget);
      expect(find.text('Connect SSH'), findsOneWidget);
      expect(find.byKey(const ValueKey('node-ping')), findsOneWidget);
      expect(find.text('Ping'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('node-edit-connection')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('node-ssh')));
      await tester.tap(find.byKey(const ValueKey('node-edit-connection')));
      expect(sshOpened, isTrue);
      expect(editOpened, isTrue);

      // Services section header with Scan ports and Add service.
      expect(find.byKey(const ValueKey('node-scan-ports')), findsOneWidget);
      expect(find.text('Scan ports'), findsOneWidget);
      expect(find.byKey(const ValueKey('node-add-service')), findsOneWidget);
      expect(find.text('Add service'), findsOneWidget);

      // Service row uses forward chevron arrow.
      final serviceTile = tester.widget<ServiceTile>(find.byType(ServiceTile));
      final trailing = serviceTile.trailing;
      expect(trailing, isA<GlyphIcon>());
      expect((trailing! as GlyphIcon).glyph, Glyphs.chevronForward);

      // Section order: Services above Agents above Addresses above Device details.
      final servicesY = tester.getTopLeft(find.text('Services')).dy;
      final agentsY = tester
          .getTopLeft(find.byKey(const ValueKey('node-agents')))
          .dy;
      final addressesY = tester.getTopLeft(find.text('Addresses')).dy;
      final detailsY = tester
          .getTopLeft(find.byKey(const ValueKey('node-details-toggle')))
          .dy;
      expect(servicesY, lessThan(agentsY));
      expect(agentsY, lessThan(addressesY));
      expect(addressesY, lessThan(detailsY));

      // Device details starts collapsed with expanded=false semantics.
      final toggleFinder = find.byKey(const ValueKey('node-details-toggle'));
      final collapsedSemantics = tester.getSemantics(toggleFinder);
      expect(collapsedSemantics.flagsCollection.isExpanded.name, 'isFalse');
      expect(find.text('markbang@github'), findsNothing);

      // Expand Device details -> expanded=true and details visible.
      await tester.ensureVisible(toggleFinder);
      await tester.tap(toggleFinder);
      await pumpFrames(tester, const Duration(milliseconds: 500));
      final expandedSemantics = tester.getSemantics(toggleFinder);
      expect(expandedSemantics.flagsCollection.isExpanded.name, 'isTrue');
      expect(find.text('markbang@github'), findsOneWidget);
      expect(find.text('tag:dev'), findsOneWidget);

      // Collapse again.
      await tester.tap(toggleFinder);
      await pumpFrames(tester, const Duration(milliseconds: 500));
      expect(
        tester.getSemantics(toggleFinder).flagsCollection.isExpanded.name,
        'isFalse',
      );
    },
  );

  testWidgets(
    'NodeDetailPage keeps Scan ports & Add service when empty, shows scan progress and found ports, and supports ping retry',
    (tester) async {
      usePhone(tester);
      final bridge = _TestBridge();
      var pingAttempts = 0;
      bridge.onPing = (_) async {
        pingAttempts++;
        if (pingAttempts == 1) return {'ok': false, 'error': 'timeout'};
        return {'ok': true, 'latencyMs': 8.5, 'derp': 'tok'};
      };
      final gate = bridge.probeGate = Completer<List<int>>();
      final deps = await _makeDeps(bridge: bridge);

      await tester.pumpWidget(
        _testApp(
          backend: deps.backend,
          store: deps.store,
          icons: deps.icons,
          home: NodeDetailPage(
            node: _sampleNode,
            onBack: () {},
            onOpenAgents: () {},
            onOpenSsh: () {},
          ),
        ),
      );
      await pumpFrames(tester, const Duration(milliseconds: 600));

      // Even with no services, Scan ports and Add service are visible.
      expect(find.text('No services yet'), findsOneWidget);
      expect(find.byKey(const ValueKey('node-scan-ports')), findsOneWidget);
      expect(find.byKey(const ValueKey('node-add-service')), findsOneWidget);

      // Tap Scan ports -> scanning progress shown.
      await tester.tap(find.byKey(const ValueKey('node-scan-ports')));
      await tester.pump();
      expect(find.text('Scanning…'), findsOneWidget);

      // Complete scan -> found port shown with add button.
      gate.complete([8080]);
      await pumpFrames(tester, const Duration(milliseconds: 400));
      expect(find.text('1 open ports found'), findsOneWidget);
      expect(find.text('8080'), findsOneWidget);

      // Ping fails then Retry succeeds.
      await tester.tap(find.byKey(const ValueKey('node-ping')));
      await pumpFrames(tester, const Duration(milliseconds: 400));
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await pumpFrames(tester, const Duration(milliseconds: 400));
      expect(find.textContaining('8.5 ms'), findsOneWidget);
    },
  );

  testWidgets(
    'ServicesPage uses + Add service LoadingButton and preserves edit and delete',
    (tester) async {
      usePhone(tester);
      final deps = await _makeDeps(services: const [_sampleService]);

      await tester.pumpWidget(
        _testApp(
          backend: deps.backend,
          store: deps.store,
          icons: deps.icons,
          home: const ServicesPage(),
        ),
      );
      await pumpFrames(tester, const Duration(milliseconds: 600));

      final addButton = find.byKey(const ValueKey('services-add'));
      expect(addButton, findsOneWidget);
      expect(tester.widget(addButton), isA<LoadingButton>());
      expect(find.text('Add service'), findsOneWidget);
      expect(tester.getSize(addButton).height, greaterThanOrEqualTo(44));

      // Open overflow menu for Grafana -> Edit and Delete exist; Delete removes it.
      final moreButton = find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == 'More',
      );
      await tester.tap(moreButton);
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete service'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(deps.store.all, isEmpty);
    },
  );

  for (final locale in const [Locale('en'), Locale('zh')]) {
    testWidgets(
      'NodeDetailPage & ServicesPage fit 320px at 1.3x text scale (${locale.languageCode}) with >=44px targets',
      (tester) async {
        const narrow = Size(320, 640);
        usePhone(tester, size: narrow);
        final deps = await _makeDeps(services: const [_sampleService]);

        await tester.pumpWidget(
          _testApp(
            backend: deps.backend,
            store: deps.store,
            icons: deps.icons,
            locale: locale,
            textScale: 1.3,
            size: narrow,
            home: NodeDetailPage(
              node: _sampleNode,
              onBack: () {},
              onOpenAgents: () {},
              onOpenSsh: () {},
              onEditConnection: () {},
            ),
          ),
        );
        await pumpFrames(tester, const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);

        for (final key in const [
          ValueKey('node-ssh'),
          ValueKey('node-ping'),
          ValueKey('node-edit-connection'),
          ValueKey('node-scan-ports'),
          ValueKey('node-add-service'),
        ]) {
          final finder = find.byKey(key);
          expect(finder, findsOneWidget);
          expect(tester.getSize(finder).height, greaterThanOrEqualTo(44));
        }

        if (locale.languageCode == 'zh') {
          expect(find.text('连接 SSH'), findsOneWidget);
          expect(find.text('测延迟'), findsOneWidget);
          expect(find.text('扫描端口'), findsOneWidget);
          expect(find.text('添加服务'), findsOneWidget);
        }

        // Scroll to Device details on 320px 1.3x, check target size & expand.
        final toggle = find.byKey(const ValueKey('node-details-toggle'));
        await tester.scrollUntilVisible(
          toggle,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await pumpFrames(tester, const Duration(milliseconds: 200));
        expect(toggle, findsOneWidget);
        expect(tester.getSize(toggle).height, greaterThanOrEqualTo(44));
        if (locale.languageCode == 'zh') {
          expect(find.text('设备详情'), findsOneWidget);
        }
        await tester.tap(toggle);
        await pumpFrames(tester, const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);

        // ServicesPage on 320px 1.3x.
        await tester.pumpWidget(
          _testApp(
            backend: deps.backend,
            store: deps.store,
            icons: deps.icons,
            locale: locale,
            textScale: 1.3,
            size: narrow,
            home: const ServicesPage(),
          ),
        );
        await pumpFrames(tester, const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);
        final servicesAdd = find.byKey(const ValueKey('services-add'));
        expect(servicesAdd, findsOneWidget);
        expect(tester.getSize(servicesAdd).height, greaterThanOrEqualTo(44));
      },
    );
  }

  testWidgets('NodeDetailPage secondary pill uses card surface in light mode', (
    tester,
  ) async {
    usePhone(tester);
    final deps = await _makeDeps(services: const [_sampleService]);

    await tester.pumpWidget(
      _testApp(
        backend: deps.backend,
        store: deps.store,
        icons: deps.icons,
        themeMode: ThemeMode.light,
        home: NodeDetailPage(
          node: _sampleNode,
          onBack: () {},
          onOpenAgents: () {},
          onOpenSsh: () {},
        ),
      ),
    );
    await pumpFrames(tester, const Duration(milliseconds: 600));

    final pingContainer = tester.widget<Container>(
      find.descendant(
        of: find.byKey(const ValueKey('node-ping')),
        matching: find.byType(Container),
      ),
    );
    final decoration = pingContainer.decoration! as ShapeDecoration;
    final ctx = tester.element(find.byKey(const ValueKey('node-ping')));
    expect(decoration.color, SurfaceLevel.card.colorOf(ctx.colorScheme));
    expect(tester.takeException(), isNull);
  });
}
