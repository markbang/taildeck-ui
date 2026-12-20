import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/demo/demo.dart';
import 'package:taildeck_ui/src/demo/demo_herdr.dart';
import 'package:taildeck_ui/src/l10n.dart';
import 'package:taildeck_ui/src/native/bridge.dart';
import 'package:taildeck_ui/src/native/ssh.dart';
import 'package:taildeck_ui/src/pages/agent_chat.dart';
import 'package:taildeck_ui/src/pages/agent_model.dart';
import 'package:taildeck_ui/src/pages/agents.dart';
import 'package:taildeck_ui/src/pages/term_toolbar.dart';
import 'package:taildeck_ui/src/pages/terminal.dart';
import 'package:taildeck_ui/src/terminal_appearance.dart';
import 'package:taildeck_ui/src/terminal_keys.dart';
import 'package:taildeck_ui/src/terminal_store.dart';
import 'package:taildeck_ui/src/theme.dart';
import 'package:taildeck_ui/src/widgets/foundation.dart';
import 'package:taildeck_ui/src/widgets/header.dart';
import 'package:taildeck_ui/src/widgets/herdr_route.dart';

import 'golden/fake_backend.dart';
import 'golden/golden_harness.dart';

Widget _app({required Widget home, Locale locale = const Locale('en')}) {
  final theme = TaildeckTheme();
  return PrismApp(
    title: 'Taildeck',
    theme: theme.light,
    darkTheme: theme.dark,
    themeMode: ThemeMode.dark,
    locale: locale,
    localizationsDelegates: const [AppLocalizations.delegate],
    supportedLocales: const [Locale('en'), Locale('zh')],
    debugShowCheckedModeBanner: false,
    home: home,
  );
}

class _DroppedBridge extends FakeBridge {
  final controller = StreamController<SshOutput>.broadcast();

  @override
  Stream<SshOutput> sshOutput(int id) => controller.stream;

  @override
  void sshResize(int id, int cols, int rows) {}

  @override
  void sshClose(int id) {}
}

void main() {
  test('l10n uses AI 助手 / 助手 in Chinese and keeps Agents in English', () {
    final zh = AppLocalizations(const Locale('zh'));
    final en = AppLocalizations(const Locale('en'));

    expect(zh.tabAgents, 'AI 助手');
    expect(zh.agentsTitle, 'AI 助手');
    expect(zh.newAgent, '新建助手');
    expect(zh.herdrNoAgents, '暂无助手');
    expect(zh.agentPromptHint, '发消息给助手…');
    expect(zh.agentBlocked, '助手在等你的输入');
    expect(zh.agentNotifications, '助手通知');
    expect(zh.agentNotificationsOn, contains('助手需要你'));
    expect(zh.agentNotificationsOff, contains('助手需要你'));
    expect(zh.a11yAgentNotifications(true, false), startsWith('助手通知'));
    expect(zh.terminalToolbar, '终端工具栏');

    expect(en.tabAgents, 'Agents');
    expect(en.agentsTitle, 'Agents');
    expect(en.newAgent, 'New agent');
    expect(en.herdrNoAgents, 'No agents yet');
    expect(en.agentToolSteps(1), '1 step');
    expect(en.agentToolSteps(2), '2 steps');
    expect(en.terminalToolbar, 'Terminal toolbar');
    expect(en.terminalToolbar, isNot(en.terminalArrowKeys));
  });

  testWidgets('agents list keeps HerdrRoute and makes rows discoverable', (
    tester,
  ) async {
    usePhone(tester);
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
          },
        ],
      };
    final backend = failedHerdrBackend(bridge);
    addTearDown(backend.dispose);
    await backend.init();

    await tester.pumpWidget(
      _app(
        locale: const Locale('zh'),
        home: BackendScope(backend: backend, child: const AgentsPage()),
      ),
    );
    await pumpFrames(tester, const Duration(milliseconds: 750));

    expect(find.text('AI 助手'), findsOneWidget);
    expect(find.text('新建助手'), findsOneWidget);
    expect(find.byType(HerdrRoute), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is GlyphIcon && w.glyph == Glyphs.chevronForward,
      ),
      findsAtLeastNWidgets(1),
    );
  });

  testWidgets('chat removes duplicate working pill and keeps >=44px targets', (
    tester,
  ) async {
    usePhone(tester);
    final herdr = demoHerdr();
    addTearDown(herdr.dispose);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    await tester.pumpWidget(
      _app(
        home: AgentChatPage(agent: herdr.agents.first, herdr: herdr),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    // Top bar omits the duplicate Working pill while the bottom bar is active.
    expect(
      find.descendant(
        of: find.byType(PageHeader),
        matching: find.byType(StatusPill),
      ),
      findsNothing,
    );
    final modelRect = tester.getRect(
      find.byKey(const ValueKey('model-capsule')),
    );
    expect(modelRect.height, greaterThanOrEqualTo(44));

    final workingBar = find.byKey(const ValueKey('agent-working-bar'));
    expect(workingBar, findsOneWidget);
    final stopButton = find.byKey(const ValueKey('agent-stop-button'));
    expect(stopButton, findsOneWidget);
    expect(tester.getRect(stopButton).height, greaterThanOrEqualTo(44));

    final sendButton = find.byKey(const ValueKey('agent-send-button'));
    expect(sendButton, findsOneWidget);
    expect(tester.getRect(sendButton).width, greaterThanOrEqualTo(44));
    expect(tester.getRect(sendButton).height, greaterThanOrEqualTo(44));

    // The collapsed running tool row should not duplicate its label inside
    // the transcript (one occurrence in transcript, one in working bar).
    expect(find.text('Bash · tool/golden.sh'), findsNWidgets(2));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('terminal title bar exposes >=44px close, status and toolbar', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    usePhone(tester);
    final backend = TaildeckBackend();
    addTearDown(backend.dispose);
    final terminal = SshTerminal(
      node: demoPeers.first,
      credentials: const SshCredentials(user: 'root', port: 22),
      session: null,
    );
    addTearDown(terminal.dispose);
    var closed = 0;

    await tester.pumpWidget(
      _app(
        locale: const Locale('zh'),
        home: BackendScope(
          backend: backend,
          child: TerminalPage(
            node: demoPeers.first,
            terminal: terminal,
            demo: true,
            onClose: () => closed++,
          ),
        ),
      ),
    );
    await tester.pump();

    final closeBtn = find.byKey(const ValueKey('terminal-close'));
    expect(closeBtn, findsOneWidget);
    expect(tester.getRect(closeBtn).width, greaterThanOrEqualTo(44));
    expect(tester.getRect(closeBtn).height, greaterThanOrEqualTo(44));
    expect(find.text('SSH · 演示'), findsOneWidget);

    final toggleBtn = find.byKey(const ValueKey('terminal-toolbar-toggle'));
    expect(toggleBtn, findsOneWidget);
    expect(tester.getRect(toggleBtn).width, greaterThanOrEqualTo(44));
    expect(tester.getRect(toggleBtn).height, greaterThanOrEqualTo(44));
    expect(find.bySemanticsLabel('终端工具栏'), findsOneWidget);

    expect(find.byType(TerminalToolbar), findsNothing);
    await tester.tap(toggleBtn);
    await tester.pump();
    expect(find.byType(TerminalToolbar), findsOneWidget);
    expect(find.byKey(const ValueKey('terminal-key-ctrl')), findsOneWidget);

    await tester.tap(closeBtn);
    await tester.pump();
    expect(closed, 1);
  });

  testWidgets('ModelCapsule exposes tap and longPress semantics actions', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    var longPresses = 0;

    await tester.pumpWidget(
      _app(
        home: Center(
          child: ModelCapsule(
            settings: (model: 'claude-opus-4-1', effort: 'high'),
            onTap: () => taps++,
            onLongPress: () => longPresses++,
          ),
        ),
      ),
    );
    await tester.pump();

    final node = tester.getSemantics(
      find.byKey(const ValueKey('model-capsule')),
    );
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(
      node.getSemanticsData().hasAction(SemanticsAction.longPress),
      isTrue,
    );
    final capsuleSemantics = find.semantics.byLabel(RegExp('Model: Opus 4.1'));
    tester.semantics.tap(capsuleSemantics);
    tester.semantics.longPress(capsuleSemantics);
    expect(taps, 1);
    expect(longPresses, 1);
    semantics.dispose();
  });

  testWidgets('1120px chat aligns bottom composer to 760px content column', (
    tester,
  ) async {
    usePhone(tester, size: const Size(1120, 896));
    final herdr = demoHerdr();
    addTearDown(herdr.dispose);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    await tester.pumpWidget(
      _app(
        home: AgentChatPage(agent: herdr.agents.first, herdr: herdr),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    final barRect = tester.getRect(
      find.byKey(const ValueKey('agent-working-bar')),
    );
    expect(barRect.width, lessThanOrEqualTo(760));
    expect(barRect.left, greaterThan(150));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    '320px disconnected terminal has no overflow and allows keyboard focus',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      usePhone(tester, size: const Size(320, 640));

      final bridge = _DroppedBridge();
      addTearDown(bridge.controller.close);
      final backend = failedHerdrBackend(bridge);
      addTearDown(backend.dispose);
      await backend.init();
      final terminal = SshTerminal(
        node: demoPeers.first,
        credentials: const SshCredentials(user: 'root', port: 22),
        session: SshSession(bridge, 1),
      );
      addTearDown(terminal.dispose);
      var reconnected = 0;

      await tester.pumpWidget(
        _app(
          home: BackendScope(
            backend: backend,
            child: TerminalPage(
              node: demoPeers.first,
              terminal: terminal,
              onClose: () {},
              onReconnect: () => reconnected++,
              onAgents: () {},
            ),
          ),
        ),
      );
      await pumpFrames(tester, const Duration(milliseconds: 750));
      bridge.controller.add(SshOutput.closed('connection lost'));
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('terminal-reconnect')), findsOneWidget);
      expect(find.text('SSH · Disconnected'), findsNothing);

      // Keyboard Tab moves focus into the title bar instead of being swallowed.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, isNotNull);

      await tester.tap(find.byKey(const ValueKey('terminal-reconnect')));
      await tester.pump();
      expect(reconnected, 1);
    },
  );

  testWidgets('320px TerminalToolbar keeps >=44px touch targets', (
    tester,
  ) async {
    usePhone(tester, size: const Size(320, 640));
    await tester.pumpWidget(
      _app(
        home: Align(
          alignment: Alignment.bottomCenter,
          child: TerminalToolbar(
            palette: defaultTerminalPalette,
            mods: TerminalMods(),
            pages: defaultTerminalKeyPages,
            expanded: false,
            keyboardVisible: false,
            onToggleExpanded: () {},
            onKey: (_) {},
            onModifier: (_) {},
            onSnippets: () {},
            onPaste: () {},
            onCompose: () {},
            onKeyboard: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    for (final key in const [
      'terminal-key-ctrl',
      'terminal-key-esc',
      'terminal-key-tab',
      'terminal-key-dpad',
      'terminal-key-snippets',
      'terminal-key-paste',
      'terminal-key-compose',
      'terminal-key-keyboard',
    ]) {
      final rect = tester.getRect(find.byKey(ValueKey(key)));
      expect(rect.width, greaterThanOrEqualTo(44), reason: key);
      expect(rect.height, greaterThanOrEqualTo(44), reason: key);
    }
  });
}
