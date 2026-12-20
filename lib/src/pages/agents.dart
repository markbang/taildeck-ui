import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../agents_phase.dart';
import '../backend.dart';
import '../data.dart';
import '../demo/demo.dart';
import '../demo/demo_herdr.dart';
import '../glyphs.dart';
import '../herdr.dart';
import '../l10n.dart';
import '../motion.dart';
import '../native/bridge.dart';
import '../preview_env.dart';
import '../ssh_identities.dart';
import '../widgets/controls.dart';
import '../widgets/entry_row.dart';
import '../widgets/foundation.dart';
import '../widgets/herdr_route.dart';
import '../widgets/net_loading.dart';
import '../widgets/select_row.dart';
import '../widgets/shape_badge.dart';
import 'agent_chat.dart';
import 'new_agent_sheet.dart';

class AgentsPage extends StatefulWidget {
  const AgentsPage({super.key});

  @override
  State<AgentsPage> createState() => _AgentsPageState();
}

class _AgentsPageState extends State<AgentsPage> {
  /// The last phase logged, so the smoke test can follow the page in logcat.
  AgentsPhase? _loggedPhase;

  /// Demo list: the web preview and hosts without the shared library.
  late final List<({String section, List<DemoAgent> items})> _demo = [
    for (final group in demoAgents)
      (section: group.section, items: [...group.items]),
  ];
  String _notice = '';
  bool _loadingWorkspaces = false;
  bool _previewRetried = false;
  HerdrController? _demoHerdr;

  @override
  void dispose() {
    _demoHerdr?.dispose();
    super.dispose();
  }

  /// Whether this page's tab is the one on screen; `TabSwitcher` keeps every
  /// page alive and ticks only the current one.
  bool _live = false;

  /// Dials started when the tab opened, and whether one was already running:
  /// the two together say which failures belong to this visit.
  int _dialsAtOpen = 0;
  bool _dialOpenAtOpen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final live = TickerMode.valuesOf(context).enabled;
    if (live == _live) return;
    _live = live;
    if (!live) return;
    final backend = BackendScope.of(context);
    final herdr = backend.herdr;
    if (herdr != null) {
      _dialsAtOpen = herdr.dials;
      _dialOpenAtOpen = herdr.waking || herdr.link == HerdrLink.connecting;
    }
    // Opening the tab wakes the saved target: one dial, and a listener cannot
    // be told to rebuild inside this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_keepFailure(backend, herdr)) backend.wakeHerdr();
    });
  }

  Future<void> _addDemoAgent() async {
    final choice = await showNewAgentSheet(context);
    if (choice == null || !mounted) return;
    setState(() {
      final index = _demo.indexWhere((g) => g.section == choice.project);
      final item = DemoAgent(
        name: choice.harness,
        state: DemoAgentState.idle,
        task: choice.task,
        project: choice.project,
        window: 'w1:p1',
      );
      if (index == -1) {
        _demo.add((section: choice.project, items: [item]));
      } else {
        _demo[index].items.add(item);
      }
      _notice = AppLocalizations.of(context).agentCreated(choice.harness);
    });
  }

  Future<void> _addAgent(HerdrController herdr) async {
    if (_loadingWorkspaces) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _loadingWorkspaces = true);
    final workspaces = await _workspaces(herdr);
    if (!mounted) return;
    setState(() => _loadingWorkspaces = false);
    if (!_live || !herdr.ready) return;
    final created = await showNewAgentSheet(
      context,
      herdr: herdr,
      workspaces: workspaces,
    );
    if (created == null || !mounted) return;
    final promptError = created.promptError;
    setState(() {
      _notice = promptError.isNotEmpty
          ? l10n.agentPromptFailed(promptError)
          : l10n.agentCreated(created.harness);
    });
  }

  static Future<List<({String id, String label})>> _workspaces(
    HerdrController herdr,
  ) async {
    try {
      return await herdr.workspaces();
    } on Object {
      return const [];
    }
  }

  void _openAgent(HerdrController herdr, HerdrAgent agent) {
    BaseNavigator.push(context, AgentChatPage(agent: agent, herdr: herdr));
  }

  void _openDemoAgent(HerdrAgent agent) {
    final herdr = _demoHerdr ??= demoHerdr(status: agent.status.name);
    BaseNavigator.push(context, AgentChatPage(agent: agent, herdr: herdr));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final backend = BackendScope.of(context);
    final herdr = backend.herdr;
    if (herdr == null) {
      return demoData ? _demoPage(l10n, backend) : _unavailablePage(l10n);
    }
    return ListenableBuilder(
      listenable: herdr,
      builder: (context, _) {
        final phase = backend.tailnetPending
            ? AgentsPhase.tailnet
            : _phaseOf(backend, herdr);
        if (phase != _loggedPhase) {
          _loggedPhase = phase;
          debugPrint('taildeck agents: ${phase.name}');
        }
        final node = herdr.node.isEmpty
            ? backend.herdrAttempt.node
            : herdr.node;
        final local = backend.self;
        final peer = backend.peerForHost(node);
        final route =
            phase != AgentsPhase.tailnet &&
            phase != AgentsPhase.setup &&
            local != null &&
            peer != null &&
            peer.online &&
            (peer.direct || peer.relay != null);
        return PageBody(
          title: l10n.agentsTitle,
          subtitle: switch (phase) {
            AgentsPhase.tailnet || AgentsPhase.setup => null,
            AgentsPhase.connecting when !herdr.ready => null,
            AgentsPhase.failed when herdr.failure == HerdrFailure.unknownHost =>
              null,
            _ when route => herdr.ready ? l10n.herdrConnected : null,
            _ => 'herdr · $node',
          },
          trailing: phase == AgentsPhase.ready
              ? _newAgentButton(l10n, () => unawaited(_addAgent(herdr)))
              : null,
          onRefresh: phase == AgentsPhase.ready ? herdr.refresh : null,
          children: [
            if (route) ...[
              HerdrRoute(local: local, peer: peer),
              const SizedBox(height: 12),
            ],
            if (_notice.isNotEmpty) ...[
              InlineNotice(
                text: _notice,
                tint: context.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 14),
            ],
            // Opening the tab starts the switcher over: a transition
            // frozen while another tab was up would fade its old phase in.
            ScaleFadeSwitcher(
              key: ValueKey(_live),
              child: KeyedSubtree(
                key: ValueKey(_phaseKey(phase, herdr)),
                child: _body(context, l10n, backend, herdr, phase, route),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _newAgentButton(AppLocalizations l10n, VoidCallback onPressed) =>
      LoadingButton(
        key: const ValueKey('herdr-new-agent'),
        label: l10n.newAgent,
        glyph: Glyphs2.plus,
        loading: _loadingWorkspaces,
        onPressed: onPressed,
      );

  /// What the page shows: the node comes up first, then herdr, and only a
  /// real failure gets an error.
  AgentsPhase _phaseOf(TaildeckBackend backend, HerdrController herdr) =>
      agentsPhaseOf(
        herdrReady: herdr.ready,
        waking: backend.herdrWaking,
        link: herdr.link,
        tailnetReady: backend.tailnetReady,
        hasTarget: backend.herdrAttempt.node.isNotEmpty,
        staleFailure: !_keepFailure(backend, herdr) && _staleFailure(herdr),
        agentsLoaded: herdr.agentsLoaded,
        agentsLoadFailed: herdr.agentsLoadFailed,
      );

  // Reopening the tab must not replace a failed edit with the saved target,
  // or attempt another password dial without prompting.
  static bool _keepFailure(TaildeckBackend backend, HerdrController? herdr) {
    if (herdr == null || herdr.failureDial == 0) return false;
    final attempt = backend.herdrAttempt;
    final saved = backend.herdrTarget;
    return attempt.auth == 'password' ||
        attempt.node != saved.node ||
        attempt.user != saved.user ||
        attempt.port != saved.port ||
        attempt.auth != saved.auth ||
        (attempt.auth == 'key' &&
            _keyId(attempt.identity) != _keyId(saved.identity));
  }

  static String _keyId(String id) => id.isEmpty ? builtinKeyId : id;

  /// A failure is this page's to show only when its dial started in this visit
  /// or was already running when the tab opened; one left over from an earlier
  /// dial (while another tab was up) would paint a stale error.
  bool _staleFailure(HerdrController herdr) {
    final dial = herdr.failureDial;
    if (dial == 0) return false;
    if (dial > _dialsAtOpen) return false;
    return !(_dialOpenAtOpen && dial == _dialsAtOpen);
  }

  /// Which of herdr's states the page is drawing, so the swap animates only
  /// when that changes (Kotlin's `AnimatedContent(state?.javaClass)`).
  static String _phaseKey(AgentsPhase phase, HerdrController herdr) {
    return switch (phase) {
      AgentsPhase.ready when herdr.agents.isEmpty => 'empty',
      AgentsPhase.ready =>
        'agents:${_groups(herdr.agents).map((g) => g.section).join('|')}',
      AgentsPhase.failed => 'failed:${herdr.failure.name}',
      _ => phase.name,
    };
  }

  Widget _body(
    BuildContext context,
    AppLocalizations l10n,
    TaildeckBackend backend,
    HerdrController herdr,
    AgentsPhase phase,
    bool route,
  ) {
    final node = herdr.node.isEmpty ? backend.herdrAttempt.node : herdr.node;
    switch (phase) {
      case AgentsPhase.tailnet:
        return const TailnetStatus();
      case AgentsPhase.connecting:
        return _ConnectionProgress(
          herdr.ready
              ? l10n.herdrLoadingAgents
              : route
              ? l10n.herdrDialing
              : l10n.herdrConnecting(node),
        );
      case AgentsPhase.failed:
      case AgentsPhase.idle:
        final failed = phase == AgentsPhase.failed;
        final target = backend.herdrAttempt;
        return _HerdrSettingsSection(
          key: ValueKey((herdr.dials, target)),
          backend: backend,
          target: target,
          message: failed
              ? l10n.herdrFailure(node, herdr.failure)
              : l10n.herdrIdle,
          actionLabel: failed ? l10n.herdrRetry : l10n.reconnect,
          onRetry: target.auth == 'password'
              ? null
              : () => unawaited(backend.retryHerdr()),
        );
      case AgentsPhase.setup:
        return _HerdrSettingsSection(
          backend: backend,
          initiallyOpen: true,
          showToggle: false,
        );
      case AgentsPhase.listFailed:
      case AgentsPhase.ready:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (herdr.agentsLoadFailed) ...[
              _HerdrMessageCard(
                message: l10n.herdrAgentsLoadFailed,
                actionLabel: l10n.herdrRetry,
                loading: herdr.refreshing,
                onAction: () => unawaited(herdr.refresh()),
              ),
              if (herdr.agentsLoaded) const SizedBox(height: 12),
            ],
            if (herdr.agentsLoaded &&
                !herdr.agentsLoadFailed &&
                herdr.agents.isEmpty)
              EmptyPage(
                label: l10n.herdrNoAgents,
                illustration: PageIllustration.agents,
              )
            else
              for (final (index, group) in _groups(herdr.agents).indexed) ...[
                Reveal(
                  key: ValueKey('agents-heading-${group.section}'),
                  index: index,
                  child: SectionLabel(
                    group.section == 'Needs you'
                        ? l10n.needsYou
                        : group.section,
                  ),
                ),
                Reveal(
                  key: ValueKey('agents-card-${group.section}'),
                  index: index,
                  child: AnimatedGroupCard(
                    dividerInset: 64,
                    children: [
                      for (final agent in group.items)
                        _AgentRow(
                          key: ValueKey(agent.paneId),
                          agent: agent,
                          showProject: group.section == 'Needs you',
                          onTap: () => _openAgent(herdr, agent),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
          ],
        );
    }
  }

  Widget _demoPage(AppLocalizations l10n, TaildeckBackend backend) {
    final scheme = context.colorScheme;
    final preview = _previewRetried ? '' : previewParam('herdr') ?? '';
    final peer = demoPeers.firstWhere(
      (p) => p.name == (preview == 'direct' ? 'nas' : 'devbox'),
    );
    if (preview == 'tailnet' ||
        preview == 'connecting' ||
        preview == 'error' ||
        preview == 'timeout') {
      return PageBody(
        title: l10n.agentsTitle,
        subtitle: l10n.demo,
        children: [
          if (preview == 'tailnet')
            NetLoading(
              title: l10n.tailnetWaiting,
              caption: l10n.tailnetWaitingBody,
            )
          else ...[
            if (preview != 'error') ...[
              HerdrRoute(local: demoSelfNode, peer: peer),
              const SizedBox(height: 12),
            ],
            if (preview == 'connecting')
              _ConnectionProgress(l10n.herdrDialing)
            else
              _HerdrSettingsSection(
                backend: backend,
                preview: true,
                target: (
                  node: preview == 'timeout' ? peer.name : 'bangwu',
                  user: 'root',
                  port: 22,
                  auth: 'tailscale',
                  identity: '',
                ),
                message: preview == 'timeout'
                    ? l10n.herdrErrorTimeout
                    : l10n.herdrErrorNoHost('bangwu'),
                actionLabel: l10n.herdrRetry,
                onRetry: () => setState(() => _previewRetried = true),
              ),
          ],
        ],
      );
    }
    final connect = preview == 'connect';
    return PageBody(
      title: l10n.agentsTitle,
      subtitle: 'herdr · ${l10n.demo}',
      trailing: _newAgentButton(l10n, () => unawaited(_addDemoAgent())),
      children: [
        if (!connect) HerdrRoute(local: demoSelfNode, peer: peer),
        if (_notice.isNotEmpty) ...[
          const SizedBox(height: 6),
          InlineNotice(text: _notice, tint: scheme.onSurfaceVariant),
        ],
        if (connect) ...[
          const SizedBox(height: 14),
          _HerdrConnectCard(backend: backend, preview: true),
        ],
        const SizedBox(height: 6),
        for (final (index, group) in _demo.indexed) ...[
          Reveal(
            key: ValueKey('demo-heading-${group.section}'),
            index: index,
            child: SectionLabel(
              group.section == 'Needs you' ? l10n.needsYou : group.section,
            ),
          ),
          Reveal(
            key: ValueKey('demo-card-${group.section}'),
            index: index,
            child: AnimatedGroupCard(
              dividerInset: 64,
              children: [
                for (final agent in group.items)
                  () {
                    final item = HerdrAgent(
                      paneId: agent.window,
                      kind: agent.name,
                      label: agent.name,
                      workspace: agent.project,
                      status: HerdrStatus.of(agent.state.name),
                      title: agent.demoTask == null
                          ? agent.task
                          : demoTaskText(agent.demoTask, zh: l10n.isZh),
                    );
                    return _AgentRow(
                      key: ObjectKey(agent),
                      showProject: group.section == 'Needs you',
                      agent: item,
                      onTap: () => _openDemoAgent(item),
                    );
                  }(),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  /// A release build without the native library: no demo cards, just why.
  Widget _unavailablePage(AppLocalizations l10n) {
    return PageBody(
      title: l10n.agentsTitle,
      subtitle: 'herdr',
      children: [
        InlineNotice(
          text: l10n.herdrNeedsBackend,
          tint: context.colorScheme.onSurfaceVariant,
        ),
      ],
    );
  }

  static List<({String section, List<HerdrAgent> items})> _groups(
    List<HerdrAgent> all,
  ) {
    final needsYou =
        [
          for (final agent in all)
            if (agent.status == HerdrStatus.blocked ||
                agent.status == HerdrStatus.done)
              agent,
        ]..sort(
          (a, b) => (a.status == HerdrStatus.blocked ? 0 : 1).compareTo(
            b.status == HerdrStatus.blocked ? 0 : 1,
          ),
        );
    final projects = <String, List<HerdrAgent>>{};
    for (final agent in all) {
      if (needsYou.contains(agent)) continue;
      final section = agent.workspace.isEmpty ? 'herdr' : agent.workspace;
      projects.putIfAbsent(section, () => []).add(agent);
    }
    final keys = projects.keys.toList()..sort();
    return [
      if (needsYou.isNotEmpty) (section: 'Needs you', items: needsYou),
      for (final key in keys) (section: key, items: projects[key]!),
    ];
  }
}

/// Kotlin's badge polygons, per status: working spins, blocked bursts, done and
/// idle rest on a cookie (Expressive.kt `ShapeBadge`).
BlobShape _liveShape(HerdrStatus status) => switch (status) {
  HerdrStatus.working => BlobShape.cookie9,
  HerdrStatus.blocked => BlobShape.softBurst,
  HerdrStatus.done => BlobShape.cookie6,
  HerdrStatus.idle || HerdrStatus.unknown => BlobShape.cookie4,
};

class _ConnectionProgress extends StatelessWidget {
  const _ConnectionProgress(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      identifier: 'herdr-progress',
      liveRegion: true,
      container: true,
      label: message,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 12,
          children: [
            ActivityIndicator(size: 20),
            Flexible(child: Text(message, style: context.listSubtitleStyle)),
          ],
        ),
      ),
    );
  }
}

(String, Color) _statusOf(BuildContext context, HerdrStatus status) {
  final l10n = AppLocalizations.of(context);
  final scheme = context.colorScheme;
  return switch (status) {
    HerdrStatus.working => (l10n.working, scheme.primary),
    HerdrStatus.blocked => (l10n.blocked, scheme.warning),
    HerdrStatus.done => (l10n.done, scheme.success),
    HerdrStatus.idle => (l10n.idle, scheme.onSurfaceVariant),
    HerdrStatus.unknown => ('—', scheme.onSurfaceVariant),
  };
}

class _AgentRow extends StatelessWidget {
  const _AgentRow({
    super.key,
    required this.agent,
    required this.showProject,
    this.onTap,
  });

  final HerdrAgent agent;
  final bool showProject;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (label, tint) = _statusOf(context, agent.status);
    final detail = agent.title.isNotEmpty ? agent.title : agent.cwd;
    final project = agent.workspace.isEmpty ? 'herdr' : agent.workspace;
    final meta = [
      if (showProject) project,
      if (agent.kind != agent.label) agent.kind,
      agent.paneId,
    ].join(' · ');
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        spacing: 12,
        children: [
          ShapeBadge(
            shape: _liveShape(agent.status),
            color: tint.withValues(alpha: 0.14),
            size: 36,
            spin: agent.status == HerdrStatus.working,
            child: Text(
              agent.label.characters.first.toUpperCase(),
              style: AppTextStyle.subheadline
                  .of(context, emphasized: true)
                  .copyWith(color: tint),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        agent.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.body.of(context, emphasized: true),
                      ),
                    ),
                    StatusPill(
                      label: label,
                      tint: tint,
                      dot:
                          agent.status == HerdrStatus.working ||
                          agent.status == HerdrStatus.blocked,
                    ),
                  ],
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.listSubtitleStyle,
                  ),
                Text(meta, style: context.listCaptionStyle),
              ],
            ),
          ),
          if (onTap != null)
            GlyphIcon(
              Glyphs.chevronForward,
              size: 15,
              color: context.colorScheme.onSurfaceVariant,
            ),
        ],
      ),
    );
    return RowSemantics(
      label: [
        l10n.agentSemantics(project, agent.label, label),
        if (agent.kind != agent.label) agent.kind,
        if (detail.isNotEmpty) detail,
        agent.paneId,
      ].join(l10n.isZh ? '，' : ', '),
      onTap: onTap,
      child: onTap == null ? row : TapFeedback(onTap: onTap, child: row),
    );
  }
}

/// One sentence about the connection and the action that helps, with no Go
/// error in sight.
class _HerdrMessageCard extends StatelessWidget {
  const _HerdrMessageCard({
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.loading = false,
  });

  final String message;
  final String actionLabel;
  final VoidCallback? onAction;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return GroupSurface(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(message, style: AppTextStyle.subheadline.of(context)),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: LoadingButton(
                key: const ValueKey('herdr-retry'),
                label: actionLabel,
                glyph: Glyphs2.refresh,
                loading: loading,
                onPressed: onAction,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The connection form stays folded behind one row except on first setup.
class _HerdrSettingsSection extends StatefulWidget {
  const _HerdrSettingsSection({
    super.key,
    required this.backend,
    this.target,
    this.message,
    this.actionLabel,
    this.onRetry,
    this.initiallyOpen = false,
    this.showToggle = true,
    this.preview = false,
  });

  final TaildeckBackend backend;
  final HerdrTarget? target;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onRetry;
  final bool initiallyOpen;

  /// First setup: there is nothing else on the page, so the form is the page.
  final bool showToggle;
  final bool preview;

  @override
  State<_HerdrSettingsSection> createState() => _HerdrSettingsSectionState();
}

class _HerdrSettingsSectionState extends State<_HerdrSettingsSection> {
  late bool _open = widget.initiallyOpen;
  bool _busy = false;

  void _retry() {
    final backend = widget.backend;
    final herdr = backend.herdr;
    if (_busy ||
        backend.herdrWaking ||
        herdr?.waking == true ||
        herdr?.ready == true) {
      return;
    }
    final retry = widget.onRetry;
    if (retry == null) {
      setState(() => _open = true);
    } else {
      retry();
    }
  }

  void _toggle() {
    if (!_busy) setState(() => _open = !_open);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final label = _open
        ? l10n.herdrHideConnectionSettings
        : l10n.herdrConnectionSettings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.message case final message?) ...[
          _HerdrMessageCard(
            message: message,
            actionLabel: widget.actionLabel!,
            onAction: _busy ? null : _retry,
          ),
          const SizedBox(height: 4),
        ],
        if (widget.showToggle)
          Semantics(
            identifier: 'herdr-settings',
            expanded: _open,
            container: true,
            button: true,
            enabled: !_busy,
            excludeSemantics: true,
            label: label,
            onTap: _busy ? null : _toggle,
            child: TapFeedback(
              shape: AppShape.all(AppCorner.md),
              onTap: _busy ? null : _toggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    GlyphIcon(
                      Glyphs2.sliders,
                      size: 16,
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(
                              color: context.colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GlyphIcon(
                      _open ? Glyphs2.arrowUp : Glyphs2.arrowDown,
                      size: 12,
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_open) ...[
          if (widget.showToggle) const SizedBox(height: 6),
          _HerdrConnectCard(
            backend: widget.backend,
            target: widget.target,
            preview: widget.preview,
            onBusyChanged: (busy) => setState(() => _busy = busy),
          ),
        ],
      ],
    );
  }
}

/// Node, user and credentials for the herdr connection. Recovery prefills
/// the attempted values, never the password.
class _HerdrConnectCard extends StatefulWidget {
  const _HerdrConnectCard({
    required this.backend,
    this.target,
    this.onBusyChanged,
    this.preview = false,
  });

  final TaildeckBackend backend;
  final HerdrTarget? target;
  final ValueChanged<bool>? onBusyChanged;

  /// Web preview: no node behind the form, so it stays usable.
  final bool preview;

  @override
  State<_HerdrConnectCard> createState() => _HerdrConnectCardState();
}

class _HerdrConnectCardState extends State<_HerdrConnectCard> {
  HerdrTarget get _target => widget.target ?? widget.backend.herdrTarget;

  late String _node = _target.node;
  late final _user = TextEditingController(text: _rememberedUser);
  late final _port = TextEditingController(text: '$_targetPort');
  late String _auth = _target.auth;
  late String _identity = _target.identity;
  String _userError = '';
  String _portError = '';
  final _password = TextEditingController();
  late final _nodeInput = TextEditingController(text: _target.node);
  List<SshIdentity> _identities = const [];
  bool _busy = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _user.addListener(_validateUser);
    _port.addListener(_validatePort);
    if (widget.backend.available) unawaited(_loadKeys());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _validateUser();
    _validatePort();
  }

  void _validateUser() {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final value = _user.text.trim();
    final error = value.isEmpty
        ? l10n.sshUserRequired
        : isValidSshUser(value)
        ? ''
        : l10n.sshUserInvalid;
    if (error != _userError) setState(() => _userError = error);
  }

  void _validatePort() {
    if (!mounted) return;
    final error = portValue(_port.text) == null
        ? AppLocalizations.of(context).portInvalid
        : '';
    if (error != _portError) setState(() => _portError = error);
  }

  Future<void> _loadKeys() async {
    try {
      final keys = await widget.backend.sshIdentities();
      if (!mounted) return;
      setState(() {
        _identities = keys;
        if (_identity.isEmpty && keys.isNotEmpty) {
          _identity = keys.first.id;
        }
      });
    } on Object {
      // The key list is filled in by the SSH sheet; connecting can still work.
    }
  }

  @override
  void dispose() {
    _user.dispose();
    _port.dispose();
    _password.dispose();
    _nodeInput.dispose();
    super.dispose();
  }

  /// The login this node was last reached with, else the last herdr one.
  String get _rememberedUser {
    if (widget.target case final target?) return target.user;
    final saved = widget.backend.sshUserFor(_node);
    return saved.isEmpty ? _target.user : saved;
  }

  /// The port this node was last reached on, else the last herdr one.
  int get _targetPort {
    if (widget.target case final target?) return target.port;
    final saved = widget.backend.sshPortFor(_node);
    return saved == 22 ? _target.port : saved;
  }

  List<NodeItem> get _nodes =>
      widget.preview ? [demoSelfNode, ...demoPeers] : widget.backend.nodes;

  String get _selfName =>
      widget.preview ? demoSelfNode.name : (widget.backend.self?.name ?? '');

  String get _defaultNode {
    final self = _selfName;
    for (final node in _nodes) {
      if (node.name != self) return node.name;
    }
    return _nodes.isEmpty ? '' : _nodes.first.name;
  }

  /// Last login on this node, its tailnet login, then root.
  List<String> get _userSuggestions {
    final name = _node.isEmpty ? _defaultNode : _node;
    final item = _nodes.where((node) => node.name == name).firstOrNull;
    return widget.backend.sshUserSuggestions(
      name,
      login: item?.suggestedSshUser ?? '',
    );
  }

  bool get _disabled =>
      _busy ||
      widget.backend.herdrWaking ||
      widget.backend.herdr?.waking == true ||
      widget.backend.herdr?.ready == true;

  bool get _needsPassword => _auth == 'password' && _password.text.isEmpty;

  void _change(VoidCallback update) {
    if (!_disabled) setState(update);
  }

  Future<void> _connect() async {
    if (_disabled || _needsPassword) return;
    _validateUser();
    _validatePort();
    if (_userError.isNotEmpty || _portError.isNotEmpty) return;
    final l10n = AppLocalizations.of(context);
    final node = _nodes.isEmpty
        ? _nodeInput.text.trim()
        : (_node.isEmpty ? _defaultNode : _node);
    if (node.isEmpty) {
      setState(() => _error = l10n.serviceNode);
      return;
    }
    final port = portValue(_port.text)!;
    final password = _auth == 'password' ? _password.text : '';
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = '';
    });
    widget.onBusyChanged?.call(true);
    _password.clear();
    try {
      if (widget.preview) {
        setState(() => _error = l10n.herdrNeedsBackend);
        return;
      }
      await widget.backend.connectHerdr(
        node: node,
        user: _user.text.trim(),
        port: port,
        auth: _auth,
        identityId: _identity,
        password: password,
      );
    } on Object catch (error) {
      if (!mounted) return;
      final message = error is BridgeException ? error.message : '$error';
      final failure = HerdrFailure.of(message);
      setState(() {
        _error = failure == HerdrFailure.other
            ? message
            : l10n.herdrFailure(node, failure);
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        widget.onBusyChanged?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = context.colorScheme;
    final names = [for (final node in _nodes) (node.name, node.name)];
    if (names.isNotEmpty &&
        _node.isNotEmpty &&
        !names.any((n) => n.$1 == _node)) {
      names.add((_node, _node));
    }
    final enabled = !_disabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
          child: Text(
            l10n.herdrConnectTitle,
            style: AppTextStyle.body.of(context, emphasized: true),
          ),
        ),
        generateGroup([
          if (names.isEmpty)
            EntryRow(
              label: l10n.serviceNode,
              controller: _nodeInput,
              hintText: 'devbox',
              enabled: enabled,
            )
          else
            SelectRow<String>(
              label: l10n.serviceNode,
              value: _node.isEmpty ? _defaultNode : _node,
              options: names,
              enabled: enabled,
              onChanged: (value) => _change(() => _node = value),
            ),
          EntryRow(
            label: l10n.sshUser,
            controller: _user,
            hintText: 'root',
            errorText: _userError.isEmpty ? null : _userError,
            enabled: enabled,
            autofillHints: const [AutofillHints.username],
            suggestions: _userSuggestions,
          ),
          EntryRow(
            label: l10n.sshPort,
            controller: _port,
            hintText: '22',
            numeric: true,
            errorText: _portError.isEmpty ? null : _portError,
            enabled: enabled,
          ),
          SelectRow<String>(
            label: l10n.sshAuth,
            value: _auth,
            options: [
              ('tailscale', l10n.authTailscale),
              ('key', l10n.authKey),
              ('password', l10n.authPassword),
            ],
            enabled: enabled,
            onChanged: (value) => _change(() => _auth = value),
          ),
          if (_auth == 'password')
            EntryRow(
              label: l10n.authPassword,
              controller: _password,
              hintText: l10n.sshPasswordHint,
              obscure: true,
              enabled: enabled,
              onChanged: (_) => setState(() {}),
            ),
          if (_auth == 'key' && _identities.isNotEmpty)
            SelectRow<String>(
              label: l10n.sshIdentity,
              value: _identity,
              options: [
                for (final key in _identities)
                  (key.id, key.builtin ? l10n.builtinKey : key.name),
              ],
              enabled: enabled,
              onChanged: (value) => _change(() => _identity = value),
            ),
        ]),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              _error,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.error),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: LoadingButton(
            label: l10n.connect,
            loading: _busy,
            onPressed:
                enabled &&
                    !_needsPassword &&
                    (widget.backend.tailnetReady || widget.preview) &&
                    _userError.isEmpty &&
                    _portError.isEmpty
                ? _connect
                : null,
          ),
        ),
      ],
    );
  }
}
