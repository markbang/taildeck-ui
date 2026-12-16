import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../backend.dart';
import '../l10n.dart';
import '../terminal_keys.dart';
import '../widgets/foundation.dart';

/// Edits which keys each page of the terminal's extra key row shows.
Future<void> showTerminalKeysSheet(
  BuildContext context,
  TaildeckBackend backend,
) {
  return showFormSheet<void>(
    context: context,
    builder: (context) => _TerminalKeysSheet(backend: backend),
  );
}

class _TerminalKeysSheet extends StatefulWidget {
  const _TerminalKeysSheet({required this.backend});

  final TaildeckBackend backend;

  @override
  State<_TerminalKeysSheet> createState() => _TerminalKeysSheetState();
}

class _TerminalKeysSheetState extends State<_TerminalKeysSheet> {
  late List<List<String>> _pages = widget.backend.terminalKeyPages;
  int _page = 0;
  bool _blocked = false;
  bool _writing = false;
  String _error = '';

  List<String> _keysOn(int page) =>
      page < _pages.length ? _pages[page] : const [];

  bool get _modified =>
      !listEquals(_signature(_pages), _signature(defaultTerminalKeyPages));

  static List<String> _signature(List<List<String>> pages) => [
    for (final page in pages) page.join(','),
  ];

  Future<void> _toggle(TerminalKey key) async {
    if (_writing) return;
    final pages = [
      for (final page in _pages) [...page],
    ];
    while (pages.length <= _page) {
      pages.add(<String>[]);
    }
    final current = pages[_page];
    if (current.contains(key.id)) {
      current.remove(key.id);
    } else {
      if (current.length >= maxKeysPerPage) {
        setState(() => _blocked = true);
        return;
      }
      for (final page in pages) {
        page.remove(key.id);
      }
      current.add(key.id);
    }
    await _write(pages);
  }

  Future<void> _write(List<List<String>> pages) async {
    if (_writing) return;
    final saveFailed = AppLocalizations.of(context).settingsSaveFailed;
    setState(() {
      _writing = true;
      _blocked = false;
      _error = '';
    });
    try {
      await widget.backend.setTerminalKeyPages(pages);
      if (!mounted) return;
      setState(() {
        _pages = widget.backend.terminalKeyPages;
        _writing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = saveFailed;
        _writing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final selected = _keysOn(_page);
    final full = selected.length >= maxKeysPerPage;
    final content = Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        22,
        20,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.terminalKeyRow,
                  style: AppTextStyle.title2.of(context, emphasized: true),
                ),
              ),
              IconButton(
                onPressed: _writing
                    ? null
                    : () {
                        if (!_writing) Navigator.of(context).pop();
                      },
                icon: const GlyphIcon(Glyphs.close),
                tooltip: l10n.close,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(l10n.terminalKeysIntro, style: context.listCaptionStyle),
          const SizedBox(height: 16),
          SegmentedControl<int>(
            segments: [
              for (var page = 0; page < maxKeyPages; page++)
                (page, l10n.terminalKeyPage(page + 1)),
            ],
            value: _page,
            onChanged: (page) => setState(() {
              _page = page;
              _blocked = false;
            }),
          ),
          const SizedBox(height: 16),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final key in terminalKeyCatalog)
                        Chip(
                          label: key.kind == TerminalKeyKind.character
                              ? l10n.terminalKeyName(key.id)
                              : key.label,
                          selected: selected.contains(key.id),
                          onPressed: _writing ? null : () => _toggle(key),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    selected.isEmpty
                        ? l10n.terminalKeysEmptyPage
                        : _blocked && full
                        ? l10n.terminalKeysPageFull
                        : '',
                    style: context.listCaptionStyle,
                  ),
                ],
              ),
            ),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 10),
            InlineNotice(text: _error),
          ],
          if (_modified || _writing) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                if (_modified)
                  TextButton(
                    onPressed: _writing
                        ? null
                        : () => _write(defaultTerminalKeyPages),
                    style: ButtonStyle.from(
                      foregroundColor: context.colorScheme.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: Size.zero,
                    ),
                    child: Text(l10n.terminalKeysReset),
                  ),
                if (_writing) ...[
                  const Spacer(),
                  ActivityIndicator(size: 18, semanticLabel: l10n.pleaseWait),
                ],
              ],
            ),
          ],
        ],
      ),
    );
    return PopScope(canPop: !_writing, child: content);
  }
}
