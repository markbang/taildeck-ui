import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../backend.dart';
import '../glyphs.dart';
import '../l10n.dart';
import '../motion.dart';
import '../preview_env.dart';
import '../splash.dart';
import '../widgets/controls.dart';
import '../widgets/entry_row.dart';
import '../widgets/snackbar.dart';
import '../widgets/foundation.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.onSignedIn, this.onCancel});

  final VoidCallback onSignedIn;
  final VoidCallback? onCancel;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

enum _Stage { idle, waiting }

class _LoginPageState extends State<LoginPage> {
  // Preview-only stage (web, or a run without the native library).
  _Stage _previewStage = previewParam('login') == 'waiting'
      ? _Stage.waiting
      : _Stage.idle;
  bool _authKey = previewParam('auth') == '1';
  bool _advanced = false;
  bool _busy = previewParam('busy') == '1';
  String _openedUrl = '';
  static const _previewUrl = 'login.tailscale.com/a/4f2c9e';
  final _key = TextEditingController();
  final _control = TextEditingController();
  Timer? _demoTimer;

  @override
  void dispose() {
    _demoTimer?.cancel();
    _key.dispose();
    _control.dispose();
    super.dispose();
  }

  void _startBrowserLogin() {
    setState(() => _previewStage = _Stage.waiting);
    _demoTimer?.cancel();
    _demoTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) widget.onSignedIn();
    });
  }

  void _cancel() {
    _demoTimer?.cancel();
    setState(() => _previewStage = _Stage.idle);
  }

  String? _controlURL() {
    final value = _control.text.trim();
    return _advanced && value.isNotEmpty ? value : null;
  }

  Future<void> _connectWithKey(TaildeckBackend backend) async {
    if (_busy) return;
    setState(() => _busy = true);
    await backend.signInWithKey(_key.text, controlURL: _controlURL());
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _connectInBrowser(TaildeckBackend backend) async {
    if (_busy) return;
    setState(() => _busy = true);
    await backend.signInInBrowser(controlURL: _controlURL());
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _leaveWaiting(TaildeckBackend backend) async {
    await backend.cancelSignIn();
    if (mounted) setState(() => _previewStage = _Stage.idle);
  }

  /// The node hands us the login URL; open it once in the system browser.
  void _openLoginUrl(String url) {
    if (url.isEmpty || url == _openedUrl) return;
    _openedUrl = url;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      } on Object {
        // No browser on this host: the URL stays visible and copyable.
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final l10n = AppLocalizations.of(context);
    final backend = BackendScope.of(context);
    final live = backend.available;
    final waiting =
        live &&
        (backend.waitingForLogin ||
            (backend.needsLogin && backend.authUrl.isNotEmpty));
    if (live) _openLoginUrl(backend.authUrl);
    final previewWaiting = !live && _previewStage == _Stage.waiting;
    final showError = live && backend.error.isNotEmpty && !waiting;
    return Surface(
      color: SurfaceLevel.page.colorOf(scheme),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 64,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            width: 56,
                            height: 56,
                            alignment: Alignment.center,
                            decoration: ShapeDecoration(
                              color: splashBackground,
                              shape: AppShape.all(18),
                            ),
                            child: const Center(
                              child: SplashMark(dotsSpan: 44),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Taildeck',
                          style: AppTextStyle.largeTitle.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        const SizedBox(height: 28),
                        _StageSwap(
                          waiting: waiting || previewWaiting,
                          child: waiting || previewWaiting
                              ? _waiting(
                                  context,
                                  url: waiting ? backend.authUrl : _previewUrl,
                                  onCancel: waiting
                                      ? () => _leaveWaiting(backend)
                                      : _cancel,
                                )
                              : live
                              ? _buildLiveChoices(context, backend)
                              : _buildPreviewChoices(context),
                        ),
                        if (live && backend.state == BackendState.starting) ...[
                          const SizedBox(height: 12),
                          Text(
                            l10n.startingNode,
                            textAlign: TextAlign.center,
                            style: AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                        if (showError) ...[
                          const SizedBox(height: 14),
                          Semantics(
                            liveRegion: true,
                            child: InlineNotice(
                              text: '${l10n.signInFailed}: ${backend.error}',
                            ),
                          ),
                        ],
                        if (!live && !kIsWeb) ...[
                          const SizedBox(height: 14),
                          InlineNotice(text: l10n.backendUnavailable),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLiveChoices(BuildContext context, TaildeckBackend backend) {
    return _Choices(
      authKey: _authKey,
      advanced: _advanced,
      keyController: _key,
      controlController: _control,
      connectEnabled: !_busy,
      requireKey: true,
      busy: _busy,
      onToggleAuthKey: () => setState(() => _authKey = !_authKey),
      onToggleAdvanced: () => setState(() => _advanced = !_advanced),
      onConnect: () => _connectWithKey(backend),
      onBrowser: () => _connectInBrowser(backend),
    );
  }

  Widget _buildPreviewChoices(BuildContext context) {
    return _Choices(
      authKey: _authKey,
      advanced: _advanced,
      keyController: _key,
      controlController: _control,
      connectEnabled: true,
      requireKey: false,
      busy: _busy,
      onToggleAuthKey: () => setState(() => _authKey = !_authKey),
      onToggleAdvanced: () => setState(() => _advanced = !_advanced),
      onConnect: widget.onSignedIn,
      onBrowser: _startBrowserLogin,
    );
  }

  Widget _waiting(
    BuildContext context, {
    required String url,
    required VoidCallback onCancel,
  }) {
    final scheme = context.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Card(
      radius: AppCorner.xxl,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.waitingTitle,
                  style: AppTextStyle.body.of(context, emphasized: true),
                ),
              ),
              const ActivityIndicator(size: 20),
            ],
          ),
          const SizedBox(height: 10),
          if (BackendScope.of(context).approvalPending)
            Text(l10n.nodeApproval, style: context.listSubtitleStyle)
          else if (url.isEmpty)
            Text(l10n.waitingForUrl, style: context.listSubtitleStyle)
          else ...[
            Text(l10n.waitingBody, style: context.listSubtitleStyle),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: ShapeDecoration(
                color: scheme.surfaceContainerHigh,
                shape: AppShape.all(AppCorner.sm),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      url,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(
                            fontFamily: 'DejaVuSansMono',
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    child: IconButton(
                      icon: const GlyphIcon(Glyphs.copy, size: 18),
                      tooltip: l10n.copy,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: url));
                        if (context.mounted) {
                          showMotionSnack(context, l10n.terminalCopied);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextButton(
            onPressed: onCancel,
            style: ButtonStyle.from(minimumSize: const Size(44, 44)),
            child: Text(
              l10n.cancel,
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.primary),
            ),
          ),
        ],
      ),
    );
  }
}

class _Choices extends StatelessWidget {
  const _Choices({
    required this.authKey,
    required this.advanced,
    required this.keyController,
    required this.controlController,
    required this.connectEnabled,
    required this.requireKey,
    required this.busy,
    required this.onToggleAuthKey,
    required this.onToggleAdvanced,
    required this.onConnect,
    required this.onBrowser,
  });

  final bool authKey;
  final bool advanced;
  final TextEditingController keyController;
  final TextEditingController controlController;
  final bool connectEnabled;
  final bool requireKey;
  final bool busy;
  final VoidCallback onToggleAuthKey;
  final VoidCallback onToggleAdvanced;
  final VoidCallback onConnect;
  final VoidCallback onBrowser;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controlController,
          builder: (context, value, _) {
            final customServer = advanced && value.text.trim().isNotEmpty;
            final primaryLabel = customServer
                ? l10n.signInToControlServer
                : l10n.signInToTailscale;
            return Semantics(
              container: true,
              button: true,
              label: primaryLabel,
              hint: l10n.continueInBrowser,
              value: busy ? l10n.pleaseWait : null,
              enabled: !busy,
              onTap: busy ? null : onBrowser,
              excludeSemantics: true,
              child: FilledButton(
                onPressed: busy ? null : onBrowser,
                style: ButtonStyle.from(
                  minimumSize: const Size(double.infinity, 48),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (busy)
                      ActivityIndicator(
                        size: 18,
                        semanticLabel: l10n.pleaseWait,
                      )
                    else
                      const GlyphIcon(Glyphs2.globe, size: 18),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        primaryLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        GroupSurface(
          child: ClipRSuperellipse(
            borderRadius: AppRadius.all(AppCorner.listGroup),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  container: true,
                  button: true,
                  expanded: authKey,
                  enabled: !busy,
                  label: l10n.useAuthKey,
                  onTap: busy ? null : onToggleAuthKey,
                  excludeSemantics: true,
                  child: TapFeedback(
                    onTap: busy ? null : onToggleAuthKey,
                    excludeFromSemantics: true,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            GlyphIcon(
                              Glyphs2.key,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                l10n.useAuthKey,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.listTitleStyle,
                              ),
                            ),
                            GlyphIcon(
                              authKey
                                  ? Glyphs.chevronDown
                                  : Glyphs.chevronForward,
                              size: 16,
                              color: scheme.onSurfaceVariant.opacity50,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                ExpandVisibility(
                  visible: authKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Divider(height: 0.5, thickness: 0.5),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: keyController,
                          builder: (context, value, _) {
                            final canConnect =
                                connectEnabled &&
                                (!requireKey || value.text.trim().isNotEmpty);
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 44,
                                  ),
                                  child: Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: Semantics(
                                      label: l10n.useAuthKey,
                                      child: TextField(
                                        controller: keyController,
                                        enabled: !busy,
                                        obscureText: true,
                                        onSubmitted: (_) {
                                          if (canConnect) onConnect();
                                        },
                                        style: AppTextStyle.footnote
                                            .of(context)
                                            .copyWith(
                                              fontFamily: 'DejaVuSansMono',
                                              fontSize: 13,
                                            ),
                                        decoration: InputDecoration.collapsed(
                                          hintText: l10n.pasteKey,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                LoadingButton(
                                  label: l10n.connect,
                                  loading: busy,
                                  onPressed: canConnect ? onConnect : null,
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: Semantics(
            expanded: advanced,
            child: TextButton(
              onPressed: busy ? null : onToggleAdvanced,
              style: ButtonStyle.from(minimumSize: const Size(44, 44)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    l10n.controlServer,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 4),
                  GlyphIcon(
                    advanced ? Glyphs.chevronDown : Glyphs.chevronForward,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        ExpandVisibility(
          visible: advanced,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: generateGroup([
              EntryRow(
                label: l10n.controlServer,
                enabled: !busy,
                controller: controlController,
                hintText: 'controlplane.tailscale.com',
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

/// Login's stage switch (Compose's AnimatedContent with a vertical slide of a
/// sixth of the height, a fade, and a size transform that does not clip).
class _StageSwap extends StatelessWidget {
  const _StageSwap({required this.waiting, required this.child});

  final bool waiting;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedContentSize(
      child: AnimatedSwitcher(
        duration: motionDuration(context, slowSpatial),
        switchInCurve: context.disableAnimations
            ? Curves.linear
            : slowSpatial.curve,
        switchOutCurve: fadeFast.curve,
        layoutBuilder: (current, previous) => Stack(
          alignment: AlignmentDirectional.topCenter,
          children: [...previous, ?current],
        ),
        transitionBuilder: (child, animation) {
          final slide = Tween<Offset>(
            begin: const Offset(0, 1 / 6),
            end: Offset.zero,
          ).animate(animation);
          return FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: fade.curve),
            child: SlideTransition(position: slide, child: child),
          );
        },
        child: KeyedSubtree(key: ValueKey(waiting), child: child),
      ),
    );
  }
}
