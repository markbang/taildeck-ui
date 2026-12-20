import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../backend.dart';
import '../connection_memory.dart';
import '../data.dart';
import '../l10n.dart';
import '../motion.dart';
import '../native/bridge.dart';
import '../native/ssh.dart';
import '../native/storage.dart';
import '../services.dart';
import '../ssh_identities.dart';
import '../widgets/controls.dart';
import '../widgets/entry_row.dart';
import '../widgets/foundation.dart';
import '../widgets/select_row.dart';
import '../widgets/bottom_sheet.dart';

/// What the sheet hands back. The password and the key id stay in memory so a
/// reconnect after a drop can dial again without asking.
typedef SshChoice = ({
  String user,
  int port,
  SshAuth auth,
  String password,
  String identityId,
  SshSession? session,
});

/// [service] scopes the remembered login to one service on [node], so both
/// targets keep their own user and port. Without one, the sheet opens with
/// the device's saved connection and saves it again after a connect; [error]
/// says why the saved one just failed.
Future<SshChoice?> showSshSheet(
  BuildContext context,
  NodeItem node, {
  Service? service,
  String error = '',
}) {
  // The sheet lives on its own route, above the BackendScope in the page tree,
  // so the backend is handed in from here.
  final backend = BackendScope.of(context);
  return showMotionSheet<SshChoice>(
    context: context,
    builder: (context) => _SshSheet(
      node: node,
      backend: backend,
      loginKey: sshLoginKey(node.name, service: service?.id ?? ''),
      saved: service == null ? backend.connectionFor(node) : null,
      error: error,
    ),
  );
}

class _SshSheet extends StatefulWidget {
  const _SshSheet({
    required this.node,
    required this.backend,
    required this.loginKey,
    this.saved,
    this.error = '',
  });

  final NodeItem node;
  final TaildeckBackend backend;

  /// Config key the last login for this target is saved under.
  final String loginKey;

  /// The device's saved connection; null for a service target.
  final SavedConnection? saved;
  final String error;

  @override
  State<_SshSheet> createState() => _SshSheetState();
}

class _SshSheetState extends State<_SshSheet> {
  late final _initialPort =
      widget.saved?.port ?? widget.backend.sshPortFor(widget.loginKey);
  late final _user = TextEditingController(text: _initialUser());
  late final _port = TextEditingController(text: '$_initialPort');
  late bool _showAdvanced = _initialPort != 22;
  String _userError = '';
  String _portError = '';
  late SshAuth _auth = widget.saved?.auth ?? SshAuth.tailscale;
  final _password = TextEditingController();
  List<SshIdentity> _identities = const [];
  late String _identityId = widget.saved?.dialIdentity ?? builtinKeyId;
  String _keyError = '';
  bool _busy = false;
  late String _error = widget.error;

  @override
  void initState() {
    super.initState();
    _user.addListener(_validateUser);
    _port.addListener(_validatePort);
    if (widget.backend.available) unawaited(_loadKeys(widget.backend));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _validateUser();
    _validatePort();
  }

  /// Last login for this target, the node's last one, the tailnet login, then
  /// root.
  late final _userSuggestions = [
    for (final user in {
      widget.saved?.user ?? '',
      widget.backend.sshUserFor(widget.loginKey),
      if (widget.loginKey != widget.node.name)
        widget.backend.sshUserFor(widget.node.name),
      widget.node.suggestedSshUser,
      'root',
    })
      if (user.isNotEmpty) user,
  ];

  /// The saved login, else the first suggested one that is not the root
  /// default.
  String _initialUser() {
    final saved = widget.saved?.user ?? '';
    if (saved.isNotEmpty) return saved;
    for (final user in _userSuggestions) {
      if (user != 'root') return user;
    }
    return 'root';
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

  Future<void> _loadKeys(TaildeckBackend backend) async {
    try {
      final keys = await backend.sshIdentities();
      if (!mounted) return;
      setState(() {
        _identities = keys;
        if (keys.isNotEmpty && !keys.any((key) => key.id == _identityId)) {
          _identityId = keys.first.id;
        }
      });
    } on Object catch (error) {
      if (mounted) setState(() => _keyError = _message(error));
    }
  }

  SshIdentity? get _identity {
    for (final key in _identities) {
      if (key.id == _identityId) return key;
    }
    return null;
  }

  static String _message(Object error) =>
      error is BridgeException ? error.message : '$error';

  @override
  void dispose() {
    _user.dispose();
    _port.dispose();
    _password.dispose();
    super.dispose();
  }

  String _portSummaryValue() {
    final text = _port.text.trim();
    return text.isEmpty ? '22' : text;
  }

  void _toggleAdvanced() {
    if (_busy || _portError.isNotEmpty) return;
    setState(() => _showAdvanced = !_showAdvanced);
  }

  Future<void> _connect() async {
    _validateUser();
    _validatePort();
    if (_busy || _userError.isNotEmpty || _portError.isNotEmpty) return;
    final user = _user.text.trim();
    final port = portValue(_port.text)!;
    final backend = widget.backend;
    final saved = SavedConnection(
      user: user,
      port: port,
      auth: _auth,
      identityId: _auth == SshAuth.key ? _identityId : '',
    );
    final device = widget.loginKey == widget.node.name;
    if (!backend.available) {
      if (device) await backend.rememberConnection(widget.node, saved);
      if (!mounted) return;
      Navigator.of(context).pop((
        user: user,
        port: port,
        auth: _auth,
        password: _auth == SshAuth.password ? _password.text : '',
        identityId: _identityId,
        session: null,
      ));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      if (!device) {
        await backend.rememberSshLogin(widget.loginKey, user: user, port: port);
      }
      final session = await backend.openSshSession(
        host: widget.node.name,
        user: user,
        port: port,
        password: _auth == SshAuth.password ? _password.text : '',
        identityId: saved.dialIdentity,
      );
      if (device) await backend.rememberConnection(widget.node, saved);
      if (!mounted) {
        session.close();
        return;
      }
      Navigator.of(context).pop((
        user: user,
        port: port,
        auth: _auth,
        password: _auth == SshAuth.password ? _password.text : '',
        identityId: saved.dialIdentity,
        session: session,
      ));
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = sshFailureText(
            AppLocalizations.of(context),
            widget.node.name,
            _message(error),
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: !_busy, child: _buildForm(context));

  Widget _buildForm(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = context.colorScheme;
    final backend = widget.backend;
    final showAdvanced = _showAdvanced || _portError.isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        22,
        20,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.ssh,
                        style: AppTextStyle.title2.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.node.name} · ${widget.node.ip}',
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  icon: const GlyphIcon(Glyphs.close),
                  tooltip: l10n.close,
                ),
              ],
            ),
            const SizedBox(height: 14),
            generateGroup([
              EntryRow(
                label: l10n.sshUser,
                controller: _user,
                hintText: 'root',
                errorText: _userError.isEmpty ? null : _userError,
                enabled: !_busy,
                autofillHints: const [AutofillHints.username],
                suggestions: _userSuggestions,
              ),
              _SshSelectRow<SshAuth>(
                label: l10n.sshAuth,
                value: _auth,
                options: [
                  for (final auth in SshAuth.values)
                    (auth, authLabel(l10n, auth)),
                ],
                enabled: !_busy,
                onChanged: (value) => setState(() => _auth = value),
              ),
              if (_auth == SshAuth.password)
                EntryRow(
                  label: l10n.authPassword,
                  controller: _password,
                  // A saved password login opens here: the password is the
                  // one thing it needs.
                  autofocus: widget.saved?.auth == SshAuth.password,
                  hintText: l10n.sshPasswordHint,
                  obscure: true,
                  enabled: !_busy,
                ),
              if (_auth == SshAuth.key && _identities.length > 1)
                SelectRow<String>(
                  label: l10n.sshIdentity,
                  value: _identityId,
                  options: [
                    for (final key in _identities)
                      (key.id, key.builtin ? l10n.builtinKey : key.name),
                  ],
                  enabled: !_busy,
                  onChanged: (value) => setState(() => _identityId = value),
                ),
            ]),
            const SizedBox(height: 12),
            AnimatedContentSize(
              child: generateGroup([
                Semantics(
                  container: true,
                  button: true,
                  expanded: showAdvanced,
                  enabled: !_busy && _portError.isEmpty,
                  label:
                      '${l10n.sshAdvanced}, ${l10n.sshPortSummary(_portSummaryValue())}',
                  onTap: _busy || _portError.isNotEmpty
                      ? null
                      : _toggleAdvanced,
                  excludeSemantics: true,
                  child: Opacity(
                    opacity: _busy ? 0.55 : 1,
                    child: DecorationListItem(
                      key: const ValueKey('ssh-advanced-toggle'),
                      title: Text(l10n.sshAdvanced),
                      onPressed: _busy || _portError.isNotEmpty
                          ? null
                          : _toggleAdvanced,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RowValue(
                            l10n.sshPortSummary(_portSummaryValue()),
                            maxWidth: 160,
                          ),
                          const SizedBox(width: 6),
                          AnimatedRotation(
                            turns: showAdvanced ? 0.5 : 0,
                            duration: motionDuration(context, chevron),
                            curve: context.disableAnimations
                                ? Curves.linear
                                : chevron.curve,
                            child: GlyphIcon(
                              Glyphs.chevronDown,
                              size: 16,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (showAdvanced)
                  EntryRow(
                    label: l10n.sshPort,
                    controller: _port,
                    hintText: '22',
                    numeric: true,
                    errorText: _portError.isEmpty ? null : _portError,
                    enabled: !_busy,
                    onChanged: (_) => setState(() {}),
                  ),
              ]),
            ),
            if (_auth == SshAuth.key) ...[
              const SizedBox(height: 12),
              Card(
                radius: AppCorner.lg,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.sshKeyTitle,
                        style: AppTextStyle.body.of(context, emphasized: true),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        switch (_identity?.publicKey) {
                          final String key when key.isNotEmpty => key,
                          _ when _keyError.isNotEmpty => _keyError,
                          _ => '…',
                        },
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(
                              fontFamily: 'DejaVuSansMono',
                              fontSize: 11,
                              color: _keyError.isEmpty ? null : scheme.error,
                            ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.sshKeyHint,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (!backend.available) ...[
              const SizedBox(height: 12),
              InlineNotice(
                text: l10n.sshNoBackend,
                tint: scheme.onSurfaceVariant,
              ),
            ],
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 12),
              Semantics(liveRegion: true, child: InlineNotice(text: _error)),
            ],
            const SizedBox(height: 16),
            LoadingButton(
              label: l10n.connect,
              loading: _busy,
              onPressed: _userError.isNotEmpty || _portError.isNotEmpty
                  ? null
                  : _connect,
            ),
          ],
        ),
      ),
    );
  }
}

/// Stacks the selected value under the label on very narrow sheets (320px at
/// 1.3x text scale) so values like "Tailscale SSH" never truncate.
class _SshSelectRow<T> extends StatefulWidget {
  const _SshSelectRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final bool enabled;

  @override
  State<_SshSelectRow<T>> createState() => _SshSelectRowState<T>();
}

class _SshSelectRowState<T> extends State<_SshSelectRow<T>> {
  PopupOpen? _openMenu;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack =
            constraints.maxWidth < 300 ||
            (constraints.maxWidth < 350 &&
                MediaQuery.textScalerOf(context).scale(14) > 16);
        if (!stack) {
          return SelectRow<T>(
            label: widget.label,
            value: widget.value,
            options: widget.options,
            enabled: widget.enabled,
            onChanged: widget.onChanged,
          );
        }
        final l10n = AppLocalizations.of(context);
        final shown =
            widget.options
                .where((option) => option.$1 == widget.value)
                .firstOrNull
                ?.$2 ??
            '—';
        final row = DecorationListItem(
          title: Text(widget.label),
          subtitle: Text(shown, maxLines: 1, overflow: TextOverflow.ellipsis),
          onPressed: widget.enabled ? () => _openMenu?.call() : null,
          trailing: PopupAnchor(
            targetBuilder: (open) {
              _openMenu = open;
              return const ExcludeFocus(
                child: IgnorePointer(child: GlyphIcon(Glyphs.picker)),
              );
            },
            popupBuilder: (_) => PopupMenu(
              items: [
                for (final (option, text) in widget.options)
                  PopupMenuItem(
                    label: text,
                    checked: option == widget.value,
                    onPressed: () => widget.onChanged(option),
                  ),
              ],
            ),
          ),
        );
        if (!widget.enabled) return Opacity(opacity: 0.55, child: row);
        return Semantics(
          container: true,
          button: true,
          label: '${widget.label}, $shown',
          hint: l10n.select,
          onTap: () => _openMenu?.call(),
          excludeSemantics: true,
          child: row,
        );
      },
    );
  }
}
