import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/connection_memory.dart';
import 'package:taildeck_ui/src/data.dart';
import 'package:taildeck_ui/src/l10n.dart';
import 'package:taildeck_ui/src/native/storage.dart';
import 'package:taildeck_ui/src/pages/service_sheet.dart';
import 'package:taildeck_ui/src/pages/ssh_sheet.dart';
import 'package:taildeck_ui/src/services.dart';
import 'package:taildeck_ui/src/theme.dart';
import 'package:taildeck_ui/src/widgets/controls.dart';
import 'package:taildeck_ui/src/widgets/entry_row.dart';

import 'golden/fake_backend.dart';
import 'golden/golden_harness.dart';

const _node = NodeItem(
  name: 'nas',
  id: 'nNas',
  ip: '100.71.200.9',
  os: 'Linux',
  online: true,
);

Future<void> _pumpHost(
  WidgetTester tester, {
  required VoidCallback Function(BuildContext context) onOpen,
  TaildeckBackend? backend,
  Locale locale = const Locale('en'),
  Size size = phoneSize,
  double textScale = 1.0,
}) async {
  usePhone(tester, size: size);
  late BuildContext hostContext;
  final child = Builder(
    builder: (context) {
      hostContext = context;
      return const SizedBox.expand();
    },
  );
  final theme = TaildeckTheme();
  await tester.pumpWidget(
    PrismApp(
      theme: theme.light,
      darkTheme: theme.dark,
      themeMode: ThemeMode.dark,
      locale: locale,
      localizationsDelegates: const [AppLocalizations.delegate],
      supportedLocales: const [Locale('en'), Locale('zh')],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: statusBar, bottom: gestureBar),
          textScaler: TextScaler.linear(textScale),
        ),
        child: ViewScope(
          size: size,
          isMobile: true,
          child: backend == null
              ? child!
              : BackendScope(backend: backend, child: child!),
        ),
      ),
      home: child,
    ),
  );
  onOpen(hostContext)();
  await pumpFrames(tester, const Duration(milliseconds: 600));
}

void main() {
  setUpAll(loadGoldenFonts);

  group('service sheet', () {
    testWidgets(
      'omits duplicate node subtitle, uses explicit port/name hints, and '
      'collapses scheme & path into an expandable summary (zh)',
      (tester) async {
        await _pumpHost(
          tester,
          locale: const Locale('zh'),
          onOpen: (context) =>
              () => showServiceSheet(context, nodes: const [_node]),
        );

        expect(find.text('添加服务'), findsOneWidget);
        // Node name appears once in the Device selector, not duplicated under the title.
        expect(find.text('nas'), findsOneWidget);
        expect(find.text('设备'), findsOneWidget);
        expect(find.text('端口'), findsOneWidget);
        expect(find.text('请输入端口'), findsOneWidget);
        expect(find.text('3000'), findsNothing);
        expect(find.text('名称'), findsOneWidget);
        expect(find.text('选填'), findsOneWidget);

        // Scheme & path collapsed by default with summary.
        final toggle = find.byKey(const ValueKey('service-scheme-path-toggle'));
        expect(toggle, findsOneWidget);
        expect(tester.getSize(toggle).height, greaterThanOrEqualTo(44));
        expect(find.text('协议与路径'), findsOneWidget);
        expect(find.text('http · /'), findsOneWidget);
        expect(find.text('协议'), findsNothing);
        expect(find.text('路径'), findsNothing);

        // Save disabled while port is empty.
        expect(
          tester.widget<LoadingButton>(find.byType(LoadingButton)).onPressed,
          isNull,
        );

        // Expand scheme & path and update path; summary updates live.
        await tester.tap(toggle);
        await pumpFrames(tester, const Duration(milliseconds: 600));
        expect(find.text('协议'), findsOneWidget);
        expect(find.text('路径'), findsOneWidget);

        await tester.enterText(find.byType(EditableText).at(2), '/grafana');
        await tester.pump();
        expect(find.text('http · /grafana'), findsOneWidget);
      },
    );

    testWidgets(
      'preserves prefill, validates port, and saves with custom scheme/path',
      (tester) async {
        Service? saved;
        await _pumpHost(
          tester,
          onOpen: (context) =>
              () => showServiceSheet(
                context,
                nodes: const [_node],
                initialNode: 'nas',
                initialPort: 443,
                onSave: (service) async => saved = service,
              ),
        );

        expect(find.text('Add service'), findsOneWidget);
        expect(find.text('nas'), findsOneWidget);
        expect(find.text('Scheme & path'), findsOneWidget);
        expect(find.text('https · /'), findsOneWidget);
        expect(
          tester.widget<LoadingButton>(find.byType(LoadingButton)).onPressed,
          isNotNull,
        );

        // Invalid port shows error and disables save.
        await tester.enterText(find.byType(EditableText).first, '99999');
        await tester.pump();
        expect(find.text('Port must be 1–65535'), findsOneWidget);
        expect(
          tester.widget<LoadingButton>(find.byType(LoadingButton)).onPressed,
          isNull,
        );

        // Fix port and save without expanding scheme & path.
        await tester.enterText(find.byType(EditableText).first, '8443');
        await tester.pump();
        await tester.tap(find.text('Save'));
        await pumpFrames(tester, const Duration(milliseconds: 500));
        expect(saved, isNotNull);
        expect(saved!.node, 'nas');
        expect(saved!.name, '8443');
        expect(saved!.url, 'https://nas:8443/');
      },
    );
  });

  group('ssh sheet', () {
    testWidgets('collapses default port 22 into Advanced and expands on tap', (
      tester,
    ) async {
      final backend = TaildeckBackend(
        bridge: FakeBridge(),
        storage: MemoryStorage()..config = const StoredConfig(signedIn: true),
      );
      addTearDown(backend.dispose);
      await backend.init();

      await _pumpHost(
        tester,
        backend: backend,
        onOpen: (context) =>
            () => showSshSheet(context, _node),
      );

      expect(find.text('User'), findsOneWidget);
      expect(find.text('Authentication'), findsOneWidget);
      final toggle = find.byKey(const ValueKey('ssh-advanced-toggle'));
      expect(toggle, findsOneWidget);
      expect(tester.getSize(toggle).height, greaterThanOrEqualTo(44));
      expect(find.text('Advanced'), findsOneWidget);
      expect(find.text('Port 22'), findsOneWidget);
      expect(find.text('Port'), findsNothing);

      await tester.tap(toggle);
      await pumpFrames(tester, const Duration(milliseconds: 600));
      expect(find.text('Port'), findsOneWidget);
      expect(
        tester
            .widgetList<EntryRow>(find.byType(EntryRow))
            .any((row) => row.label == 'Port'),
        isTrue,
      );
    });

    testWidgets(
      'shows non-standard port on first screen and keeps port errors visible',
      (tester) async {
        final backend = TaildeckBackend(
          bridge: FakeBridge(),
          storage: MemoryStorage()
            ..config = const StoredConfig(
              signedIn: true,
              connections: {
                'nNas': SavedConnection(
                  user: 'deploy',
                  port: 2222,
                  auth: SshAuth.tailscale,
                ),
              },
            ),
        );
        addTearDown(backend.dispose);
        await backend.init();

        await _pumpHost(
          tester,
          backend: backend,
          onOpen: (context) =>
              () => showSshSheet(context, _node, error: 'Connection refused'),
        );

        // Non-standard port and error are both immediately visible.
        expect(find.text('Port'), findsOneWidget);
        expect(find.text('2222'), findsOneWidget);
        expect(find.text('Connection refused'), findsOneWidget);

        // Invalid port keeps the field open even if user taps the toggle.
        await tester.enterText(find.byType(EditableText).last, '0');
        await tester.pump();
        expect(find.text('Port must be 1–65535'), findsOneWidget);
        expect(
          tester.widget<LoadingButton>(find.byType(LoadingButton)).onPressed,
          isNull,
        );

        await tester.tap(find.byKey(const ValueKey('ssh-advanced-toggle')));
        await pumpFrames(tester, const Duration(milliseconds: 400));
        expect(find.text('Port'), findsOneWidget);
        expect(find.text('Port must be 1–65535'), findsOneWidget);
      },
    );

    testWidgets(
      'preserves saved password autofocus and credentials when port is collapsed',
      (tester) async {
        final backend = TaildeckBackend(
          bridge: FakeBridge(),
          storage: MemoryStorage()
            ..config = const StoredConfig(
              signedIn: true,
              connections: {
                'nNas': SavedConnection(user: 'mark', auth: SshAuth.password),
              },
            ),
        );
        addTearDown(backend.dispose);
        await backend.init();

        await _pumpHost(
          tester,
          backend: backend,
          onOpen: (context) =>
              () => showSshSheet(context, _node),
        );

        expect(find.text('Port'), findsNothing);
        expect(find.text('Port 22'), findsOneWidget);
        final lastField = tester.widget<TextField>(find.byType(TextField).last);
        expect(lastField.obscureText, isTrue);
        expect(lastField.autofocus, isTrue);
      },
    );

    testWidgets(
      'stacks auth picker value at 320px 1.3x scale and switches auth option',
      (tester) async {
        final backend = TaildeckBackend(
          bridge: FakeBridge(),
          storage: MemoryStorage()..config = const StoredConfig(signedIn: true),
        );
        addTearDown(backend.dispose);
        await backend.init();

        await _pumpHost(
          tester,
          backend: backend,
          locale: const Locale('zh'),
          size: const Size(320, 640),
          textScale: 1.3,
          onOpen: (context) =>
              () => showSshSheet(context, _node),
        );

        final labelRect = tester.getRect(find.text('认证方式'));
        final valueRect = tester.getRect(find.text('Tailscale SSH'));
        expect(valueRect.top, greaterThanOrEqualTo(labelRect.bottom - 2));
        expect(tester.takeException(), isNull);

        await tester.tap(
          find.ancestor(
            of: find.text('认证方式'),
            matching: find.byType(DecorationListItem),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('密码').last);
        await tester.pumpAndSettle();
        expect(
          tester
              .widgetList<TextField>(find.byType(TextField))
              .any((field) => field.obscureText),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
