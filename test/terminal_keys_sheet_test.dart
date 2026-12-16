import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart'
    show Chip, PrismApp, TextButton, ViewScope;
import 'package:taildeck_ui/src/backend.dart';
import 'package:taildeck_ui/src/l10n.dart';
import 'package:taildeck_ui/src/pages/terminal_keys_sheet.dart';
import 'package:taildeck_ui/src/terminal_keys.dart';

class _Backend extends TaildeckBackend {
  @override
  List<List<String>> terminalKeyPages = defaultTerminalKeyPages;

  Future<void>? pendingWrite;
  int writes = 0;

  @override
  Future<void> setTerminalKeyPages(List<List<String>> pages) async {
    writes++;
    await pendingWrite;
    terminalKeyPages = parseTerminalKeyPages(pages);
  }
}

void main() {
  testWidgets(
    'key changes save immediately and failed writes keep selections',
    (tester) async {
      final backend = _Backend();
      addTearDown(backend.dispose);
      await tester.pumpWidget(
        PrismApp(
          locale: const Locale('en'),
          localizationsDelegates: const [AppLocalizations.delegate],
          supportedLocales: const [Locale('en')],
          builder: (context, child) => ViewScope(
            size: MediaQuery.sizeOf(context),
            isMobile: true,
            child: child!,
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTerminalKeysSheet(context, backend),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final title = find.text('Extra key row');
      final context = tester.element(title);
      final l10n = AppLocalizations.of(context);
      final error = find.text(l10n.settingsSaveFailed);
      final reset = find.text(l10n.terminalKeysReset);
      final esc = find.widgetWithText(Chip, 'Esc');
      bool escSelected() => tester.widget<Chip>(esc).selected;

      expect(find.text(l10n.submit), findsNothing);
      expect(reset, findsNothing);
      expect(escSelected(), isTrue);

      final toggle = Completer<void>();
      backend.pendingWrite = toggle.future;
      await tester.tap(esc);
      await tester.tap(find.text('Tab'));
      await tester.pump();
      expect(backend.writes, 1);
      expect(escSelected(), isTrue);
      await Navigator.of(context).maybePop();
      expect(ModalRoute.of(context)!.isCurrent, isTrue);

      toggle.completeError(StateError('storage unavailable'));
      await tester.pumpAndSettle();
      expect(error, findsOneWidget);
      expect(escSelected(), isTrue);
      expect(reset, findsNothing);

      backend.pendingWrite = null;
      await tester.tap(esc);
      await tester.pumpAndSettle();
      expect(error, findsNothing);
      expect(escSelected(), isFalse);
      expect(backend.terminalKeyPages.first, isNot(contains('esc')));
      expect(reset, findsOneWidget);

      final resetWrite = Completer<void>();
      backend.pendingWrite = resetWrite.future;
      await tester.tap(reset);
      await tester.pump();
      resetWrite.completeError(StateError('storage unavailable'));
      await tester.pumpAndSettle();
      expect(error, findsOneWidget);
      expect(escSelected(), isFalse);
      expect(reset, findsOneWidget);

      backend.pendingWrite = null;
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(escSelected(), isTrue);
      expect(backend.terminalKeyPages, defaultTerminalKeyPages);
      expect(reset, findsNothing);
      expect(error, findsNothing);
    },
  );
}
