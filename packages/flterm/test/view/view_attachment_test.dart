@Tags(['ffi'])
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flterm/src/controller/terminal_controller.dart';
import 'package:flterm/src/foundation.dart';
import 'package:flterm/src/links/link_interaction.dart';
import 'package:flterm/src/links/link_settings.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart'
    show Mods, RgbColor, Terminal, TerminalScreen;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ViewAttachment', () {
    late TerminalController controller;
    late ViewAttachment attachment;
    late LinkInteraction links;

    setUp(() {
      controller = TerminalController();
      links = LinkInteraction();
      attachment = ViewAttachment(controller, links: links);
    });

    tearDown(() {
      attachment.dispose();
      links.dispose();
      controller.dispose();
    });

    RgbColor rgb(Color color) => RgbColor(
      (color.r * 255).round().clamp(0, 255),
      (color.g * 255).round().clamp(0, 255),
      (color.b * 255).round().clamp(0, 255),
    );

    group('ownership', () {
      test('refreshes retained links changed while detached', () {
        const metrics = CellMetrics(cellWidth: 8, cellHeight: 16, baseline: 12);
        const settings = LinkSettings(types: {LinkType.osc8});
        void configure() => attachment.configureLinks(
          settings: settings,
          idleStyle: const HyperlinkStyle(underline: .single),
          metrics: metrics,
        );
        controller.write(
          Uint8List.fromList(
            utf8.encode('\x1b]8;;https://retained.example\x07LINK\x1b]8;;\x07'),
          ),
        );
        configure();
        expect(links.snapshot().matches, hasLength(1));

        attachment.dispose();
        controller.write(Uint8List.fromList(utf8.encode('\r\x1b[2Kplain')));
        attachment = ViewAttachment(controller, links: links);
        configure();

        expect(links.snapshot().matches, isEmpty);
      });

      test(
        'releases a pending link press without disposing borrowed links',
        () {
          const metrics = CellMetrics(
            cellWidth: 8,
            cellHeight: 16,
            baseline: 12,
          );
          final settings = LinkSettings(
            modifier: .none,
            types: const {LinkType.osc8},
            onActivate: (_) {},
          );
          controller.write(
            Uint8List.fromList(
              utf8.encode(
                '\x1b]8;;https://retained.example\x07LINK\x1b]8;;\x07',
              ),
            ),
          );
          void configure() => attachment.configureLinks(
            settings: settings,
            idleStyle: const HyperlinkStyle(),
            metrics: metrics,
          );
          bool press() => links.handlePress(
            localPosition: const Offset(4, 8),
            metrics: metrics,
            pointerKind: .mouse,
            virtualMods: const Mods.none(),
          );
          configure();
          expect(press(), isTrue);
          attachment.dispose();
          expect(
            links.handleRelease(
              localPosition: const Offset(4, 8),
              metrics: metrics,
            ),
            isNull,
          );

          var changes = 0;
          links.addListener(() => changes++);
          attachment = ViewAttachment(controller, links: links);
          configure();
          expect(press(), isTrue);
          expect(
            links
                .handleRelease(
                  localPosition: const Offset(4, 8),
                  metrics: metrics,
                )
                ?.uri,
            Uri.parse('https://retained.example'),
          );
          links.handleHover(
            localPosition: const Offset(4, 8),
            metrics: metrics,
            virtualMods: const Mods.none(),
          );
          expect(changes, 1);
        },
      );

      test('rejects a second active view attachment', () {
        final secondLinks = LinkInteraction();
        expect(
          () => ViewAttachment(controller, links: secondLinks),
          throwsA(isA<StateError>()),
        );
        secondLinks.dispose();
      });

      test('stale attachment disposal does not detach a newer view', () {
        final first = attachment;
        first.dispose();
        links.dispose();
        links = LinkInteraction();
        final second = ViewAttachment(controller, links: links);
        attachment = second;

        first.dispose();

        final thirdLinks = LinkInteraction();
        expect(
          () => ViewAttachment(controller, links: thirdLinks),
          throwsA(isA<StateError>()),
        );
        thirdLinks.dispose();
      });
    });

    group('interaction state', () {
      test('starts without virtual modifiers', () {
        expect(attachment.readVirtualMods(), const Mods.none());
      });

      test('projects only interaction changes', () {
        var notifications = 0;
        attachment.interaction.addListener(() => notifications++);

        controller.toggleMod(const Mods.ctrl());

        expect(notifications, 0);

        controller.write(Uint8List.fromList(utf8.encode('\x1b[?1049h')));

        expect(notifications, 1);
        expect(
          attachment.interaction.value.activeScreen,
          TerminalScreen.alternate,
        );
      });
    });

    group('applyTheme', () {
      void replaceWithRestored({bool preserveSnapshotColors = true}) {
        final source = Terminal(cols: 12, rows: 3)
          ..foreground = const RgbColor(12, 34, 56)
          ..background = const RgbColor(65, 43, 21);
        addTearDown(source.dispose);
        attachment.dispose();
        links.dispose();
        controller.dispose();
        controller = TerminalController.fromSnapshot(
          source.encodeSnapshot(),
          progressive: false,
          preserveSnapshotColors: preserveSnapshotColors,
        );
        links = LinkInteraction();
        attachment = ViewAttachment(controller, links: links);
      }

      test('applies view colors to the terminal session', () {
        final theme = TerminalTheme.dark();

        attachment.applyTheme(theme);

        final terminal = (controller as TerminalSession).terminal;

        expect(terminal.foreground, rgb(theme.foreground));
        expect(terminal.background, rgb(theme.background));
        expect(terminal.palette[1], rgb(theme.palette[1]));
      });

      test('preserves snapshot colors on initial attachment', () {
        replaceWithRestored();

        attachment.applyTheme(TerminalTheme.dark(), initial: true);

        expect(
          (
            (controller as TerminalSession).terminal.foreground,
            (controller as TerminalSession).terminal.background,
          ),
          (const RgbColor(12, 34, 56), const RgbColor(65, 43, 21)),
        );
      });

      test('applies a later theme after preserving snapshot colors', () {
        replaceWithRestored();
        final theme = TerminalTheme.light();
        attachment.applyTheme(TerminalTheme.dark(), initial: true);

        attachment.applyTheme(theme);

        final terminal = (controller as TerminalSession).terminal;
        expect(
          (terminal.foreground, terminal.background),
          (rgb(theme.foreground), rgb(theme.background)),
        );
      });

      test('applies initial colors when preservation is disabled', () {
        replaceWithRestored(preserveSnapshotColors: false);
        final theme = TerminalTheme.dark();

        attachment.applyTheme(theme, initial: true);

        final terminal = (controller as TerminalSession).terminal;
        expect(
          (terminal.foreground, terminal.background),
          (rgb(theme.foreground), rgb(theme.background)),
        );
      });
    });

    group('handleViewportRowChanged', () {
      test('applies viewport row intents to the terminal session', () {
        controller.write(
          Uint8List.fromList(
            List.filled(40, 'scrollback row\r\n').join().codeUnits,
          ),
        );

        attachment.handleViewportRowChanged(0);

        expect(controller.scrollbar.offset, 0);
      });
    });

    group('attach and detach', () {
      testWidgets('owns view services locally', (tester) async {
        final focusNode = _InspectableFocusNode();
        final scrollController = ScrollController();
        addTearDown(focusNode.dispose);
        addTearDown(scrollController.dispose);

        await tester.pumpWidget(
          Focus(focusNode: focusNode, child: const SizedBox()),
        );
        attachment.attach(focusNode, scrollController, viewId: 0);

        focusNode.requestFocus();
        await tester.pump();

        expect(focusNode.hasFocus, isTrue);

        attachment.detach();

        expect(attachment.preeditText, isEmpty);
      });

      testWidgets('does not duplicate a focus listener when reattached', (
        tester,
      ) async {
        final focusNode = _InspectableFocusNode();
        final scrollController = ScrollController();
        addTearDown(focusNode.dispose);
        addTearDown(scrollController.dispose);

        await tester.pumpWidget(
          Focus(focusNode: focusNode, child: const SizedBox()),
        );

        final initiallyHasListeners = focusNode.hasFocusListeners;
        attachment.attach(focusNode, scrollController, viewId: 0);
        final hasListenersAfterAttach = focusNode.hasFocusListeners;

        attachment.attach(focusNode, scrollController, viewId: 1);

        expect(focusNode.hasFocusListeners, hasListenersAfterAttach);
        attachment.detach();
        expect(focusNode.hasFocusListeners, initiallyHasListeners);
      });
    });

    group('dispose', () {
      test('leaves the application-owned controller usable', () {
        final output = <Uint8List>[];
        controller.onOutput = output.add;

        attachment.dispose();
        controller.sendText('ready');

        expect(utf8.decode(output.single), 'ready');
      });

      test('stops publishing interaction changes', () {
        var notifications = 0;
        attachment.interaction.addListener(() => notifications++);

        attachment.dispose();
        controller.write(Uint8List.fromList(utf8.encode('\x1b[?1049h')));

        expect(notifications, 0);
      });
    });
  });
}

final class _InspectableFocusNode() extends FocusNode {
  bool get hasFocusListeners => hasListeners;
}
