import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flterm/src/controller/terminal_controller.dart';
import 'package:flterm/src/foundation.dart';
import 'package:flterm/src/input/selection_session.dart' show SelectionEndpoint;
import 'package:flterm/src/links/link_settings.dart';
import 'package:flterm/src/rendering.dart';
import 'package:flterm/src/view/terminal_scope.dart';
import 'package:flterm/src/view/terminal_scroll_controller.dart';
import 'package:flterm/src/view/terminal_view.dart';
import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        debugDefaultTargetPlatformOverride,
        defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart'
    as vt
    show ColorScheme, ColorSchemeReportEncode;
import 'package:libghostty/libghostty.dart' hide ColorScheme, KeyEvent;
import 'package:material_ui/material_ui.dart';

extension _SelectionEdges on Selection {
  Position get _startPoint => start.positionIn(.viewport)!;

  Position get _endPoint => end.positionIn(.viewport)!;

  bool get _forward {
    final start = _startPoint;
    final end = _endPoint;
    return start.row != end.row ? start.row < end.row : start.col <= end.col;
  }

  int get endCol => _forward ? _endPoint.col + 1 : _endPoint.col;

  TerminalSelectionShape get mode {
    return rectangle
        ? TerminalSelectionShape.rectangle
        : TerminalSelectionShape.normal;
  }
}

void main() {
  group('TerminalView', () {
    Future<void> sendSelectAllShortcut(WidgetTester tester) async {
      switch (defaultTargetPlatform) {
        case TargetPlatform.macOS || TargetPlatform.iOS:
          await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
        case TargetPlatform.linux || TargetPlatform.fuchsia:
          await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
        case TargetPlatform.windows || TargetPlatform.android:
          await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      }
      await tester.pump();
    }

    void writeUtf8(TerminalController controller, String text) {
      controller.write(Uint8List.fromList(utf8.encode(text)));
    }

    Terminal terminal(TerminalController controller) {
      return (controller as TerminalSession).terminal;
    }

    Selection? activeSelection(TerminalController controller) {
      return terminal(controller).selection;
    }

    String decodeOutput(List<Uint8List> output) {
      return utf8.decode(
        Uint8List.fromList(output.expand((chunk) => chunk).toList()),
      );
    }

    ({int height, int width}) physicalSizeReport(List<Uint8List> output) {
      final match = RegExp(
        '\x1b\\[4;(\\d+);(\\d+)t',
      ).firstMatch(decodeOutput(output))!;
      return (
        height: int.parse(match.group(1)!),
        width: int.parse(match.group(2)!),
      );
    }

    Future<void> sendTextInputDeltas(List<Map<String, Object?>> deltas) async {
      final messageBytes = const JSONMessageCodec().encodeMessage({
        'method': 'TextInputClient.updateEditingStateWithDeltas',
        'args': [
          -1,
          {'deltas': deltas},
        ],
      });
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            SystemChannels.textInput.name,
            messageBytes,
            (_) {},
          );
    }

    List<MethodCall> recordTextInputCalls() {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.textInput, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.textInput, null);
      });
      return calls;
    }

    Map<String, Object?> lastTextInputCall(
      List<MethodCall> calls,
      String method,
    ) {
      return calls.lastWhere((call) => call.method == method).arguments!
          as Map<String, Object?>;
    }

    Future<void> withMacOSPlatform(Future<void> Function() body) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await body();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    Future<void> withWindowsPlatform(Future<void> Function() body) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await body();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    Future<void> releaseControlIfPressed(WidgetTester tester) async {
      if (!HardwareKeyboard.instance.isControlPressed) return;
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    }

    Widget wrapInApp({
      required TerminalController controller,
      FocusNode? focusNode,
      TerminalTheme? theme,
      TerminalScrollController? scrollController,
      bool autofocus = false,
      bool showKeyboard = true,
      MouseAutoHide mouseAutoHide = .onInput,
      TerminalGestureSettings gestureSettings = const TerminalGestureSettings(),
      LinkSettings linkSettings = const LinkSettings(),
      EdgeInsets padding = EdgeInsets.zero,
      double width = 800,
      double height = 480,
      Uint8List? fontData,
      TargetPlatform? platform,
    }) {
      return MaterialApp(
        theme: platform == null ? null : ThemeData(platform: platform),
        home: Scaffold(
          body: SizedBox(
            width: width,
            height: height,
            child: TerminalView(
              controller: controller,
              focusNode: focusNode,
              theme: theme,
              scrollController: scrollController,
              autofocus: autofocus,
              showKeyboard: showKeyboard,
              mouseAutoHide: mouseAutoHide,
              gestureSettings: gestureSettings,
              linkSettings: linkSettings,
              padding: padding,
              fontData: fontData,
            ),
          ),
        ),
      );
    }

    Widget wrapSplitTerminals({
      required TerminalController controller,
      required TerminalController controller2,
      bool scoped = false,
    }) {
      final terminals = Column(
        children: [
          Expanded(
            child: TerminalView(
              controller: controller,
              padding: EdgeInsets.zero,
            ),
          ),
          Expanded(
            child: TerminalView(
              controller: controller2,
              padding: EdgeInsets.zero,
            ),
          ),
        ],
      );
      return MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 480,
            child: scoped ? TerminalScope(child: terminals) : terminals,
          ),
        ),
      );
    }

    late TerminalController controller;

    setUp(() => controller = TerminalController());

    tearDown(() => controller.dispose());

    group('snapshot restoration', () {
      void replaceWithHistorySnapshot({int lineCount = 10000}) {
        final source = Terminal(cols: 12, rows: 3)
          ..scrollbackMaxBytes = 16 * 1024 * 1024
          ..scrollbackMaxLines = null;
        addTearDown(source.dispose);
        source.write(
          utf8.encode(
            List.generate(lineCount, (index) => 'line$index').join('\r\n'),
          ),
        );
        expect(source.scrollbackRows, lineCount - 3);
        controller.dispose();
        controller = TerminalController.fromSnapshot(source.encodeSnapshot());
      }

      testWidgets('renders the saved grid while history loads', (tester) async {
        replaceWithHistorySnapshot();

        await tester.pumpWidget(wrapInApp(controller: controller));

        final renderBox = tester.renderObject<TerminalRenderBox>(
          find.byType(TerminalRenderer),
        );
        expect(renderBox.debugGridSize, (cols: 12, rows: 3));

        controller.dispose();
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('commits the measured grid after restoration', (
        tester,
      ) async {
        replaceWithHistorySnapshot();
        await tester.pumpWidget(wrapInApp(controller: controller));

        await tester.pumpAndSettle();

        final renderBox = tester.renderObject<TerminalRenderBox>(
          find.byType(TerminalRenderer),
        );
        expect(renderBox.debugGridSize, isNot((cols: 12, rows: 3)));
      });

      testWidgets(
        'keeps the visible scrollback row anchored as history arrives',
        (tester) async {
          replaceWithHistorySnapshot();
          final scrollController = TerminalScrollController();
          addTearDown(scrollController.dispose);
          await tester.pumpWidget(
            wrapInApp(
              controller: controller,
              scrollController: scrollController,
            ),
          );
          await tester.pump(const Duration(milliseconds: 1));
          final cellHeight = tester
              .widget<TerminalRenderer>(find.byType(TerminalRenderer))
              .metrics
              .cellHeight;
          scrollController.jumpTo(
            scrollController.position.maxScrollExtent / 2,
          );
          await tester.pump();
          final pixelsBefore = scrollController.position.pixels;
          final rowsBefore = controller.scrollbackRows;

          await tester.pump(const Duration(milliseconds: 1));

          final addedRows = controller.scrollbackRows - rowsBefore;
          expect(addedRows, greaterThan(0));
          expect(
            scrollController.position.pixels,
            closeTo(pixelsBefore + addedRows * cellHeight, 0.01),
          );

          controller.dispose();
          await tester.pumpWidget(const SizedBox());
        },
      );
    });

    void writeNumberedLines(int count) {
      for (var i = 0; i < count; i++) {
        writeUtf8(controller, 'line $i\r\n');
      }
    }

    TerminalRenderer renderer(WidgetTester tester) {
      return tester.widget<TerminalRenderer>(find.byType(TerminalRenderer));
    }

    Future<TerminalScrollController> pumpBlinkingScrollableTerminal(
      WidgetTester tester,
    ) async {
      controller.dispose();
      controller = TerminalController(
        config: const TerminalConfig(cursorBlink: true),
      );
      final scrollController = TerminalScrollController();
      final theme = TerminalTheme.dark().copyWith(
        cursor: const CursorTheme(blinkInterval: Duration(milliseconds: 10)),
      );
      addTearDown(scrollController.dispose);
      await tester.pumpWidget(
        wrapInApp(
          controller: controller,
          theme: theme,
          scrollController: scrollController,
          autofocus: true,
          showKeyboard: false,
          width: 400,
          height: 80,
        ),
      );
      await tester.pump();
      writeNumberedLines(40);
      await tester.pump();
      await tester.pump();
      return scrollController;
    }

    testWidgets('renders with controller', (tester) async {
      await tester.pumpWidget(wrapInApp(controller: controller));
      expect(find.byType(TerminalView), findsOneWidget);
    });

    testWidgets('uses the shared fallback without explicit scope', (
      tester,
    ) async {
      final controller2 = TerminalController();
      addTearDown(controller2.dispose);

      await tester.pumpWidget(
        wrapSplitTerminals(controller: controller, controller2: controller2),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TerminalRenderer), findsNWidgets(2));
      expect(find.byType(TerminalScope), findsNothing);
    });

    testWidgets('uses explicit TerminalScope for descendant terminals', (
      tester,
    ) async {
      final controller2 = TerminalController();
      addTearDown(controller2.dispose);

      await tester.pumpWidget(
        wrapSplitTerminals(
          controller: controller,
          controller2: controller2,
          scoped: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TerminalRenderer), findsNWidgets(2));
      expect(find.byType(TerminalScope), findsOneWidget);
    });

    testWidgets('onResize fires with dimensions from layout', (tester) async {
      final cols = <int>[];
      final rows = <int>[];
      controller.onResize = (reportedCols, reportedRows) {
        cols.add(reportedCols);
        rows.add(reportedRows);
      };

      await tester.pumpWidget(wrapInApp(controller: controller));
      await tester.pumpAndSettle();

      expect(cols, isNotEmpty);
      expect(cols.last, greaterThan(0));
      expect(rows.last, greaterThan(0));
    });

    testWidgets('sizes a pinned Kitty placement during first layout', (
      tester,
    ) async {
      final kittyController = TerminalController(
        config: const TerminalConfig(cursorBlink: false),
      );
      addTearDown(kittyController.dispose);
      final fontData = File(
        'test/fixtures/fonts/JetBrainsMono-Regular.ttf',
      ).readAsBytesSync();
      const payload = '/wAA';
      kittyController.write(
        Uint8List.fromList(
          '\x1b_Gf=24,s=1,v=1,a=T,i=1,c=1,r=1;$payload\x1b\\'.codeUnits,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 480,
              child: TerminalView(
                controller: kittyController,
                padding: EdgeInsets.zero,
                fontData: fontData,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final nativeTerminal = terminal(kittyController);
      final placement = KittyGraphics.of(nativeTerminal)!.placements().single;
      final geometry = nativeTerminal.geometry;
      expect(
        (placement.renderInfo.pixelWidth, placement.renderInfo.pixelHeight),
        (geometry.widthPx ~/ geometry.cols, geometry.heightPx ~/ geometry.rows),
      );
    });

    testWidgets('geometry uses the Flutter view device pixel ratio', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              final overriddenMediaQuery = MediaQuery.of(
                context,
              ).copyWith(devicePixelRatio: 7);
              return Scaffold(
                body: MediaQuery(
                  data: overriddenMediaQuery,
                  child: SizedBox(
                    width: 800,
                    height: 480,
                    child: TerminalView(controller: controller),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(renderer(tester).devicePixelRatio, tester.view.devicePixelRatio);
    });

    for (final devicePixelRatio in [1.0, 2.0]) {
      testWidgets('first mount at DPR $devicePixelRatio sizes and hits links', (
        tester,
      ) async {
        tester.view
          ..devicePixelRatio = devicePixelRatio
          ..physicalSize = const Size(800, 480) * devicePixelRatio;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final links = <ActivatedLink>[];
        writeUtf8(
          controller,
          '          \x1b]8;;https://initial.example\x07LINK\x1b]8;;\x07',
        );

        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            linkSettings: LinkSettings(
              modifier: .none,
              types: const {LinkType.osc8},
              onActivate: links.add,
            ),
          ),
        );

        final renderBox = renderer(tester);
        final metrics = renderBox.metrics;
        expect(renderBox.devicePixelRatio, devicePixelRatio);
        expect(
          tester
              .renderObject<TerminalRenderBox>(find.byType(TerminalRenderer))
              .debugGridSize,
          (
            cols: (800 / metrics.cellWidth).floor(),
            rows: (480 / metrics.cellHeight).floor(),
          ),
        );
        await tester.tapAt(
          tester.getTopLeft(find.byType(TerminalView)) +
              Offset(metrics.cellWidth * 10.5, metrics.cellHeight / 2),
        );
        expect(links.single.uri, Uri.parse('https://initial.example'));
      });
    }

    testWidgets('DPR changes recommit physical geometry', (tester) async {
      final output = <Uint8List>[];
      controller.onOutput = output.add;
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(800, 480);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(wrapInApp(controller: controller));
      await tester.pumpAndSettle();
      controller.write(Uint8List.fromList(utf8.encode('\x1b[14t')));
      final initial = physicalSizeReport(output);
      output.clear();

      tester.view
        ..devicePixelRatio = 2
        ..physicalSize = const Size(1600, 960);
      await tester.pumpAndSettle();
      controller.write(Uint8List.fromList(utf8.encode('\x1b[14t')));

      expect(physicalSizeReport(output), (
        height: initial.height * 2,
        width: initial.width * 2,
      ));
    });

    testWidgets('tap to focus', (tester) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      final calls = recordTextInputCalls();
      await tester.pumpWidget(
        wrapInApp(controller: controller, focusNode: focusNode),
      );

      expect(focusNode.hasFocus, isFalse);

      await tester.tap(find.byType(TerminalView));
      await tester.pumpAndSettle();

      expect(focusNode.hasFocus, isTrue);
      expect(
        calls.where((call) => call.method == 'TextInput.show'),
        isNotEmpty,
      );
    });

    testWidgets('mode 1049 clears with the primary pen on each entry', (
      tester,
    ) async {
      final font = File(
        'test/fixtures/fonts/JetBrainsMono-Regular.ttf',
      ).readAsBytesSync();
      final boundaryKey = GlobalKey();
      TerminalViewGeometry? geometry;
      const untouched = [Position(row: 3, col: 7), Position(row: 2, col: 6)];
      const enter = '\x1b[?1049h';
      const leave = '\x1b[?1049l';

      Future<List<int>> backgrounds() async {
        await tester.pump();
        await tester.pump();
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        return (await tester.runAsync(() async {
          final frame = await boundary.toImage();
          try {
            final data = (await frame.toByteData())!;
            return [
              for (final cell in untouched)
                data.getUint32(
                  (geometry!.cellRect(cell)!.center.dy.floor() * frame.width +
                          geometry!.cellRect(cell)!.center.dx.floor()) *
                      4,
                ),
            ];
          } finally {
            frame.dispose();
          }
        }))!;
      }

      try {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 360,
                height: 210,
                child: RepaintBoundary(
                  key: boundaryKey,
                  child: TerminalView(
                    controller: controller,
                    fontData: font,
                    padding: EdgeInsets.zero,
                    showKeyboard: false,
                    overlayBuilder: (_, value) {
                      geometry = value;
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        writeUtf8(controller, '\x1b[?25l\x1b[49m');
        final primary = await backgrounds();

        writeUtf8(controller, '$enter\x1b[48;2;200;0;0m$leave');
        expect(await backgrounds(), primary);
        writeUtf8(controller, '$enter\x1b[H\x1b[49mhello');
        expect(
          await backgrounds(),
          primary,
          reason: 'Entering again must not use the previous alternate pen.',
        );
        writeUtf8(controller, '\x1b[2J');
        expect(await backgrounds(), primary);

        writeUtf8(
          controller,
          '$leave\x1b[48;2;0;88;121m$enter\x1b[H\x1b[49mhello',
        );
        expect(await backgrounds(), [
          0x005879ff,
          0x005879ff,
        ], reason: 'Untouched cells must use the inherited primary pen.');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }, tags: const ['ffi']);

    testWidgets('alternate screen keeps soft keyboard enabled', (tester) async {
      final calls = recordTextInputCalls();
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();

      writeUtf8(controller, '\x1b[?1049h');
      await tester.pump();

      expect(
        calls.where((call) => call.method == 'TextInput.show'),
        isNotEmpty,
      );
    });

    testWidgets('autofocus focuses on mount', (tester) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      await tester.pumpWidget(
        wrapInApp(
          controller: controller,
          focusNode: focusNode,
          autofocus: true,
        ),
      );
      await tester.pump();

      expect(focusNode.hasFocus, isTrue);
    });

    testWidgets('scrolling into scrollback keeps the cursor visible', (
      tester,
    ) async {
      final scrollController = await pumpBlinkingScrollableTerminal(tester);

      scrollController.jumpTo(0);
      await tester.pump();

      expect(terminal(controller).isViewportActive, isFalse);
      expect(renderer(tester).blinkVisible, isTrue);

      await tester.pump(const Duration(milliseconds: 11));
      await tester.pump();

      expect(renderer(tester).blinkVisible, isTrue);
    });

    testWidgets('scrolling to the live viewport restarts cursor blinking', (
      tester,
    ) async {
      final scrollController = await pumpBlinkingScrollableTerminal(tester);

      scrollController.jumpTo(0);
      await tester.pump();
      scrollController.jumpTo(scrollController.position.maxScrollExtent);
      await tester.pump();

      expect(terminal(controller).isViewportActive, isTrue);

      await tester.pump(const Duration(milliseconds: 11));
      await tester.pump();

      expect(renderer(tester).blinkVisible, isFalse);
    });

    testWidgets('focus loss stops cursor blinking in the visible phase', (
      tester,
    ) async {
      controller.dispose();
      controller = TerminalController(
        config: const TerminalConfig(cursorBlink: true),
      );
      final focusNode = FocusNode();
      final theme = TerminalTheme.dark().copyWith(
        cursor: const CursorTheme(blinkInterval: Duration(milliseconds: 10)),
      );
      addTearDown(focusNode.dispose);
      await tester.pumpWidget(
        wrapInApp(
          controller: controller,
          focusNode: focusNode,
          theme: theme,
          autofocus: true,
          showKeyboard: false,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 11));
      await tester.pump();
      expect(renderer(tester).blinkVisible, isFalse);

      focusNode.unfocus();
      await tester.pump();
      await tester.pump();

      expect(focusNode.hasFocus, isFalse);
      expect(renderer(tester).focused, isFalse);
      expect(renderer(tester).blinkVisible, isTrue);
    });

    testWidgets('text input produces output via onOutput', (tester) async {
      final output = <Uint8List>[];
      controller.onOutput = output.add;

      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();

      tester.testTextInput.enterText('a');
      await tester.pump();

      expect(utf8.decode(output.single), 'a');
    });

    testWidgets('reattaches the same render box and keeps painting and input', (
      tester,
    ) async {
      final theme = TerminalTheme.dark();
      const surfaceKey = ValueKey('reattached terminal surface');

      Widget host() => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 480,
            child: RepaintBoundary(
              key: surfaceKey,
              child: TerminalView(
                controller: controller,
                theme: theme,
                padding: EdgeInsets.zero,
                autofocus: true,
              ),
            ),
          ),
        ),
      );

      Future<Uint8List> capturePixels() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(surfaceKey),
        );
        final bytes = await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final data = await image.toByteData();
            return Uint8List.fromList(
              data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            );
          } finally {
            image.dispose();
          }
        });
        return bytes!;
      }

      await tester.pumpWidget(host());
      writeUtf8(controller, '\x1b[48;2;40;50;60m \x1b[0mBEFORE');
      await tester.pump();
      final pixelsBefore = await capturePixels();
      expect(pixelsBefore.take(4), [40, 50, 60, 255]);
      final renderBoxBefore = tester.renderObject<TerminalRenderBox>(
        find.byType(TerminalRenderer),
      );

      final renderView = tester.binding.renderViews.single;
      final pipelineOwner = renderView.owner!;
      renderView.detach();
      expect(renderBoxBefore.attached, isFalse);
      renderView.attach(pipelineOwner);
      final renderBoxAfter = tester.renderObject<TerminalRenderBox>(
        find.byType(TerminalRenderer),
      );
      expect(identical(renderBoxAfter, renderBoxBefore), isTrue);
      expect(renderBoxAfter.attached, isTrue);

      writeUtf8(controller, '\r\x1b[2K\x1b[48;2;11;22;33m \x1b[0mAFTER');
      await tester.pump();
      final pixelsAfter = await capturePixels();
      expect(pixelsAfter, hasLength(pixelsBefore.length));
      expect(pixelsAfter, isNot(orderedEquals(pixelsBefore)));
      expect(pixelsAfter.take(4), [11, 22, 33, 255]);

      final output = <Uint8List>[];
      controller.onOutput = output.add;
      await tester.tap(find.byType(TerminalView));
      output.clear();
      tester.testTextInput.enterText('x');
      await tester.pump();
      expect(output, hasLength(1));
      expect(output.single, utf8.encode('x'));
    });

    testWidgets('reparents one view state with live links, paint, and input', (
      tester,
    ) async {
      final replacement = TerminalController();
      addTearDown(replacement.dispose);
      final key = GlobalKey();
      final output = <Uint8List>[];
      final links = <ActivatedLink>[];
      controller.onOutput = output.add;
      replacement.onOutput = output.add;

      Future<Uint8List> capturePixels() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('reparented terminal surface')),
        );
        final bytes = await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final data = await image.toByteData();
            return Uint8List.fromList(
              data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            );
          } finally {
            image.dispose();
          }
        });
        return bytes!;
      }

      Widget terminalWithBoundary(TerminalController target) => RepaintBoundary(
        key: const ValueKey('reparented terminal surface'),
        child: TerminalView(
          key: key,
          controller: target,
          padding: EdgeInsets.zero,
          autofocus: true,
          linkSettings: LinkSettings(
            modifier: .none,
            types: const {LinkType.osc8},
            onActivate: links.add,
          ),
        ),
      );

      Widget host({required bool right, required TerminalController target}) =>
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                height: 480,
                child: Row(
                  children: [
                    Expanded(
                      child: right
                          ? const SizedBox()
                          : terminalWithBoundary(target),
                    ),
                    Expanded(
                      child: right
                          ? terminalWithBoundary(target)
                          : const SizedBox(),
                    ),
                  ],
                ),
              ),
            ),
          );

      await tester.pumpWidget(host(right: false, target: controller));
      final state = key.currentState;
      final renderBoxBefore = tester.renderObject<TerminalRenderBox>(
        find.byType(TerminalRenderer),
      );
      writeUtf8(
        controller,
        '\x1b]8;;https://before.example\x07BEFORE\x1b]8;;\x07',
      );
      await tester.pump();
      final pixelsBefore = await capturePixels();
      await tester.tapAt(
        tester.getTopLeft(find.byType(TerminalView)) + const Offset(4, 8),
      );
      expect(links.single.uri, Uri.parse('https://before.example'));
      links.clear();

      await tester.pumpWidget(host(right: true, target: controller));
      expect(tester.takeException(), isNull);
      expect(key.currentState, same(state));
      final renderBoxAfter = tester.renderObject<TerminalRenderBox>(
        find.byType(TerminalRenderer),
      );
      expect(renderBoxAfter, same(renderBoxBefore));

      writeUtf8(
        controller,
        '\r\x1b[2K\x1b]8;;https://after.example\x07AFTER\x1b]8;;\x07',
      );
      await tester.pump();
      final pixelsAfter = await capturePixels();
      expect(pixelsAfter, hasLength(pixelsBefore.length));
      expect(pixelsAfter, isNot(orderedEquals(pixelsBefore)));
      await tester.tapAt(
        tester.getTopLeft(find.byType(TerminalView)) + const Offset(4, 8),
      );
      expect(links.single.uri, Uri.parse('https://after.example'));
      links.clear();

      tester.testTextInput.enterText('reparented');
      await tester.pump();
      expect(decodeOutput(output), 'reparented');

      writeUtf8(
        replacement,
        '\x1b]8;;https://replacement.example\x07REPLACED\x1b]8;;\x07',
      );
      await tester.pumpWidget(host(right: false, target: replacement));
      expect(tester.takeException(), isNull);
      controller.dispose();
      await tester.tapAt(
        tester.getTopLeft(find.byType(TerminalView)) + const Offset(4, 8),
      );
      expect(links.single.uri, Uri.parse('https://replacement.example'));
      output.clear();
      tester.testTextInput.enterText('replacement');
      await tester.pump();
      expect(decodeOutput(output), 'replacement');

      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(host(right: false, target: replacement));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('text input applies virtual ctrl to single-char commit', (
      tester,
    ) async {
      final output = <Uint8List>[];
      controller.onOutput = output.add;
      controller.toggleMod(const Mods.ctrl());

      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();

      tester.testTextInput.enterText('c');
      await tester.pump();

      expect(output.single, utf8.encode('\x03'));
      expect(controller.virtualMods, const Mods.none());
    });

    testWidgets('text input applies virtual ctrl to punctuation commit', (
      tester,
    ) async {
      final output = <Uint8List>[];
      controller.onOutput = output.add;
      controller.toggleMod(const Mods.ctrl());

      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();

      tester.testTextInput.enterText('[');
      await tester.pump();

      expect(output.single, utf8.encode('\x1b[91;5u'));
      expect(controller.virtualMods, const Mods.none());
    });

    testWidgets('text input emits multi-character commit as plain text', (
      tester,
    ) async {
      final output = <Uint8List>[];
      controller.onOutput = output.add;
      controller.toggleMod(const Mods.ctrl());

      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();

      tester.testTextInput.enterText('hello');
      await tester.pump();

      expect(decodeOutput(output), 'hello');
      expect(controller.virtualMods, const Mods.none());
    });

    testWidgets('text input emits unmapped commit as plain text', (
      tester,
    ) async {
      final output = <Uint8List>[];
      controller.onOutput = output.add;
      controller.toggleMod(const Mods.ctrl());

      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();

      tester.testTextInput.enterText('\u{1F600}');
      await tester.pump();

      expect(decodeOutput(output), '\u{1F600}');
      expect(controller.virtualMods, const Mods.none());
    });

    testWidgets('text input deletion respects back-arrow key mode', (
      tester,
    ) async {
      final output = <Uint8List>[];
      controller.onOutput = output.add;
      controller.modeSet(const TerminalMode.backArrowKeyMode(), value: true);

      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();

      await sendTextInputDeltas([
        {
          'oldText': 'x',
          'deltaText': '',
          'deltaStart': 0,
          'deltaEnd': 1,
          'selectionBase': 0,
          'selectionExtent': 0,
          'selectionAffinity': 'TextAffinity.downstream',
          'selectionIsDirectional': false,
          'composingBase': -1,
          'composingExtent': -1,
        },
      ]);
      await tester.pump();

      expect(output.single, utf8.encode('\x08'));
    });

    testWidgets('desktop text input commit after key event produces output', (
      tester,
    ) async {
      await withMacOSPlatform(() async {
        final output = <Uint8List>[];
        controller.onOutput = output.add;

        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        tester.testTextInput.enterText('a');
        await tester.pump();

        expect(utf8.decode(output.single), 'a');
      });
    });

    testWidgets('keyboard input remains available to desktop text input', (
      tester,
    ) async {
      await withMacOSPlatform(() async {
        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();

        final handled = await tester.sendKeyEvent(LogicalKeyboardKey.keyA);

        expect(handled, isFalse);
      });
    });

    testWidgets('desktop printable key respects terminal keyboard protocol', (
      tester,
    ) async {
      await withMacOSPlatform(() async {
        writeUtf8(controller, '\x1b[=31u');
        final output = <Uint8List>[];
        controller.onOutput = output.add;

        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();

        final handled = await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.pump();

        expect(handled, isTrue);
        expect(decodeOutput(output), isNot('a'));
        expect(decodeOutput(output), startsWith('\x1b'));
      });
    });

    testWidgets('shifted printable key emits text in keyboard protocol mode', (
      tester,
    ) async {
      writeUtf8(controller, '\x1b[=1u');
      final output = <Uint8List>[];
      controller.onOutput = output.add;

      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true, showKeyboard: false),
      );
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(
        LogicalKeyboardKey.semicolon,
        physicalKey: PhysicalKeyboardKey.semicolon,
        character: ':',
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pump();

      expect(decodeOutput(output), ':');
    });

    testWidgets('AltGr printable input emits committed text once', (
      tester,
    ) async {
      await withWindowsPlatform(() async {
        final output = <Uint8List>[];
        controller.onOutput = output.add;
        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altRight);
        await tester.sendKeyEvent(
          LogicalKeyboardKey.keyQ,
          physicalKey: PhysicalKeyboardKey.keyQ,
          character: '@',
        );
        tester.testTextInput.enterText('@');
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altRight);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();

        expect(decodeOutput(output), '@');
      });
    });

    group('hardware key ownership', () {
      testWidgets('a replacement controller does not inherit held keys', (
        tester,
      ) async {
        final replacement = TerminalController();
        final focus = FocusNode();
        addTearDown(replacement.dispose);
        addTearDown(focus.dispose);
        writeUtf8(controller, '\x1b[=31u');
        writeUtf8(replacement, '\x1b[=31u');
        final originalOutput = <Uint8List>[];
        final replacementOutput = <Uint8List>[];
        controller.onOutput = originalOutput.add;
        replacement.onOutput = replacementOutput.add;

        Future<void> show(TerminalController target) async {
          await tester.pumpWidget(
            wrapInApp(controller: target, focusNode: focus, autofocus: true),
          );
          await tester.pump();
        }

        await show(controller);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
        expect(decodeOutput(originalOutput), '\x1b[1;1:1D\x1b[1;1:1C');

        await show(replacement);
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);

        expect(
          decodeOutput(replacementOutput),
          '\x1b[1;1:1D\x1b[1;1:2D\x1b[1;1:3D',
        );
      }, variant: TargetPlatformVariant.all());

      testWidgets('focus gain does not claim a key already held', (
        tester,
      ) async {
        final focus = FocusNode();
        addTearDown(focus.dispose);
        await tester.pumpWidget(
          wrapInApp(controller: controller, focusNode: focus),
        );
        final output = <Uint8List>[];
        controller.onOutput = output.add;

        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
        focus.requestFocus();
        await tester.pump();
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);

        expect(decodeOutput(output), '\x1b[D\x1b[D');
      });
    });

    testWidgets('Kitty keyboard input reports Caps Lock', (tester) async {
      writeUtf8(controller, '\x1b[=31u');
      final output = <Uint8List>[];
      controller.onOutput = output.add;
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true, showKeyboard: false),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.capsLock);
      output.clear();

      await tester.sendKeyDownEvent(
        LogicalKeyboardKey.keyJ,
        physicalKey: PhysicalKeyboardKey.keyJ,
        character: 'J',
      );
      final encoded = decodeOutput(output);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
      await tester.sendKeyEvent(LogicalKeyboardKey.capsLock);

      expect(encoded, '\x1b[106;65;74u');
    });

    testWidgets('Kitty keyboard input reports Num Lock', (tester) async {
      writeUtf8(controller, '\x1b[=31u');
      final output = <Uint8List>[];
      controller.onOutput = output.add;
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true, showKeyboard: false),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.numLock);
      output.clear();

      await tester.sendKeyDownEvent(
        LogicalKeyboardKey.keyJ,
        physicalKey: PhysicalKeyboardKey.keyJ,
        character: 'j',
      );
      final encoded = decodeOutput(output);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
      await tester.sendKeyEvent(LogicalKeyboardKey.numLock);

      expect(encoded, '\x1b[106;129;106u');
    });

    testWidgets('composition updates preedit without output', (tester) async {
      final output = <Uint8List>[];
      controller.onOutput = output.add;

      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'ni',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        ),
      );
      await tester.pump();

      expect(
        tester
            .widget<TerminalRenderer>(find.byType(TerminalRenderer))
            .preeditText,
        'ni',
      );
      expect(output, isEmpty);
    });

    testWidgets('composition clears selection when it starts', (tester) async {
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();
      controller.selectRange(
        start: const Position(row: 0, col: 0),
        end: const Position(row: 0, col: 4),
      );

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'ni',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        ),
      );
      await tester.pump();

      expect(controller.hasSelection, isFalse);
    });

    testWidgets('composition scrolls to bottom when it starts', (tester) async {
      controller.dispose();
      controller = TerminalController(
        config: const TerminalConfig(cols: 20, rows: 3),
      );

      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();
      writeNumberedLines(100);
      controller.scrollToTop();

      expect(controller.scrollbar.offset, lessThan(controller.scrollbackRows));

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'ni',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        ),
      );
      await tester.pump();

      expect(controller.scrollbar.offset, controller.scrollbackRows);
    });

    testWidgets('delayed desktop composition emits only committed text', (
      tester,
    ) async {
      await withMacOSPlatform(() async {
        final output = <Uint8List>[];
        controller.onOutput = output.add;

        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
        await tester.pump(const Duration(milliseconds: 2));
        await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
        await tester.pump(const Duration(milliseconds: 2));
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'ni',
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 0, end: 2),
          ),
        );
        await tester.pump();
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '你',
            selection: TextSelection.collapsed(offset: 1),
          ),
        );
        await tester.pump();

        expect(decodeOutput(output), '你');
      });
    });

    testWidgets('composition keeps desktop keyboard input available', (
      tester,
    ) async {
      await withMacOSPlatform(() async {
        final output = <Uint8List>[];
        controller.onOutput = output.add;

        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();

        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'n',
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange(start: 0, end: 1),
          ),
        );
        await tester.pump();

        final handled = await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
        await tester.pump(const Duration(milliseconds: 1));

        expect(handled, isFalse);
        expect(output, isEmpty);
      });
    });

    testWidgets('finalized composition commits text and clears preedit', (
      tester,
    ) async {
      final output = <Uint8List>[];
      controller.onOutput = output.add;

      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'ni',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        ),
      );
      await tester.pump();

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '日',
          selection: TextSelection.collapsed(offset: 1),
        ),
      );
      await tester.pump();

      expect(
        tester
            .widget<TerminalRenderer>(find.byType(TerminalRenderer))
            .preeditText,
        isEmpty,
      );
      expect(utf8.decode(output.single), '日');
    });

    testWidgets(
      'desktop backspace with Caps Lock forwards after candidate commit',
      (tester) async {
        await withMacOSPlatform(() async {
          final calls = recordTextInputCalls();
          final output = <Uint8List>[];
          controller.onOutput = output.add;
          controller.modeSet(
            const TerminalMode.backArrowKeyMode(),
            value: true,
          );

          await tester.pumpWidget(
            wrapInApp(controller: controller, autofocus: true),
          );
          await tester.pump();
          tester.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: 'ni',
              selection: TextSelection.collapsed(offset: 2),
              composing: TextRange(start: 0, end: 2),
            ),
          );
          await tester.pump();
          tester.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: '你',
              selection: TextSelection.collapsed(offset: 1),
            ),
          );
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.capsLock);
          calls.clear();
          output.clear();

          final handled = await tester.sendKeyEvent(
            LogicalKeyboardKey.backspace,
          );
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.capsLock);

          expect(handled, isFalse);
          expect(decodeOutput(output), '\x08');
          expect(
            calls.where((call) => call.method == 'TextInput.clearClient'),
            isEmpty,
          );
          expect(
            calls.where((call) => call.method == 'TextInput.hide'),
            isEmpty,
          );

          await sendTextInputDeltas([
            {
              'oldText': '你',
              'deltaText': '',
              'deltaStart': 0,
              'deltaEnd': 1,
              'selectionBase': 0,
              'selectionExtent': 0,
              'selectionAffinity': 'TextAffinity.downstream',
              'selectionIsDirectional': false,
              'composingBase': -1,
              'composingExtent': -1,
            },
          ]);
          await tester.pump();

          expect(decodeOutput(output), '\x08');
        });
      },
    );

    testWidgets(
      'desktop modified backspace after candidate commit stays terminal-only',
      (tester) async {
        await withMacOSPlatform(() async {
          final output = <Uint8List>[];
          controller.onOutput = output.add;
          controller.modeSet(
            const TerminalMode.backArrowKeyMode(),
            value: true,
          );

          await tester.pumpWidget(
            wrapInApp(controller: controller, autofocus: true),
          );
          await tester.pump();
          tester.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: 'ni',
              selection: TextSelection.collapsed(offset: 2),
              composing: TextRange(start: 0, end: 2),
            ),
          );
          await tester.pump();
          tester.testTextInput.updateEditingValue(
            const TextEditingValue(
              text: '你',
              selection: TextSelection.collapsed(offset: 1),
            ),
          );
          await tester.pump();
          output.clear();

          await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
          final handled = await tester.sendKeyEvent(
            LogicalKeyboardKey.backspace,
          );
          await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
          await tester.pump();

          expect(handled, isTrue);
          expect(output, hasLength(1));

          await sendTextInputDeltas([
            {
              'oldText': 'x',
              'deltaText': '',
              'deltaStart': 0,
              'deltaEnd': 1,
              'selectionBase': 0,
              'selectionExtent': 0,
              'selectionAffinity': 'TextAffinity.downstream',
              'selectionIsDirectional': false,
              'composingBase': -1,
              'composingExtent': -1,
            },
          ]);
          await tester.pump();

          expect(output, hasLength(2));
        });
      },
    );

    testWidgets('text input geometry tracks terminal cursor cell', (
      tester,
    ) async {
      final calls = recordTextInputCalls();
      writeUtf8(controller, 'prompt\r\nab');

      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();
      await tester.pump();

      final renderBox = tester.renderObject<TerminalRenderBox>(
        find.byType(TerminalRenderer),
      );
      final expected = renderBox.textInputCaretRect;
      final editable = lastTextInputCall(
        calls,
        'TextInput.setEditableSizeAndTransform',
      );
      final caret = lastTextInputCall(calls, 'TextInput.setCaretRect');
      final composing = lastTextInputCall(calls, 'TextInput.setMarkedTextRect');

      expect(editable['width'], renderBox.size.width);
      expect(editable['height'], renderBox.size.height);
      expect(caret['x'], expected.left);
      expect(caret['y'], expected.top);
      expect(composing['x'], expected.left);
      expect(composing['y'], expected.top);
      expect(expected.left, greaterThan(0));
      expect(expected.top, greaterThan(0));
    });

    group('text input geometry', () {
      testWidgets('follows ancestor transforms without terminal changes', (
        tester,
      ) async {
        final calls = recordTextInputCalls();
        final translation = ValueNotifier(Offset.zero);
        addTearDown(translation.dispose);
        await tester.pumpWidget(
          ValueListenableBuilder<Offset>(
            valueListenable: translation,
            child: RepaintBoundary(
              child: wrapInApp(controller: controller, autofocus: true),
            ),
            builder: (context, offset, child) =>
                Transform.translate(offset: offset, child: child),
          ),
        );
        await tester.pump();
        final before =
            lastTextInputCall(
                  calls,
                  'TextInput.setEditableSizeAndTransform',
                )['transform']!
                as List<Object?>;
        calls.clear();

        translation.value = const Offset(21, 34);
        await tester.pump();

        final after =
            lastTextInputCall(
                  calls,
                  'TextInput.setEditableSizeAndTransform',
                )['transform']!
                as List<Object?>;
        expect(after[12], (before[12]! as num) + 21);
        expect(after[13], (before[13]! as num) + 34);
      });

      testWidgets('follows cursor movement from backend output', (
        tester,
      ) async {
        final calls = recordTextInputCalls();
        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();

        writeUtf8(controller, '\x1b[4;8H');
        await tester.pump();

        final renderBox = tester.renderObject<TerminalRenderBox>(
          find.byType(TerminalRenderer),
        );
        final caret = lastTextInputCall(calls, 'TextInput.setCaretRect');
        expect(
          Offset(caret['x']! as double, caret['y']! as double),
          renderBox.textInputCaretRect.topLeft,
        );
      });
    });

    group('unmount', () {
      Widget keyedView(TerminalController controller, ValueKey<int> key) {
        return MaterialApp(
          home: TerminalView(
            key: key,
            controller: controller,
            padding: EdgeInsets.zero,
          ),
        );
      }

      testWidgets('clears focus state', (tester) async {
        final focusNode = FocusNode();
        addTearDown(focusNode.dispose);
        await tester.pumpWidget(
          wrapInApp(controller: controller, focusNode: focusNode),
        );
        focusNode.requestFocus();
        await tester.pump();

        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        await tester.pumpAndSettle();

        expect(focusNode.hasFocus, isFalse);
      });

      testWidgets('leaves the application-owned controller usable', (
        tester,
      ) async {
        final output = <Uint8List>[];
        controller.onOutput = output.add;
        await tester.pumpWidget(wrapInApp(controller: controller));

        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        controller.sendText('ready');

        expect(decodeOutput(output), 'ready');
      });

      testWidgets('releases the controller view attachment', (tester) async {
        await tester.pumpWidget(wrapInApp(controller: controller));
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));

        await tester.pumpWidget(wrapInApp(controller: controller));

        expect(find.byType(TerminalView), findsOneWidget);
      });

      testWidgets('transfers the controller during keyed replacement', (
        tester,
      ) async {
        await tester.pumpWidget(keyedView(controller, const ValueKey(1)));

        await tester.pumpWidget(keyedView(controller, const ValueKey(2)));

        expect(tester.takeException(), isNull);
      });

      testWidgets('ignores metrics while the replaced view is deactivated', (
        tester,
      ) async {
        await tester.pumpWidget(keyedView(controller, const ValueKey(1)));

        await tester.pumpWidget(keyedView(controller, const ValueKey(2)));
        tester.binding.handleMetricsChanged();

        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('changing theme updates metrics', (tester) async {
      await tester.pumpWidget(wrapInApp(controller: controller));

      final largeTheme = TerminalTheme(
        palette: ColorPalette(
          ansiColors: List.generate(16, (_) => const Color(0xFF888888)),
          background: const Color(0xFF000000),
          foreground: const Color(0xFFFFFFFF),
        ),
        fontSize: 24.0,
      );

      await tester.pumpWidget(
        wrapInApp(controller: controller, theme: largeTheme),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TerminalView), findsOneWidget);
    });

    testWidgets('changing font data updates metrics', (tester) async {
      final theme = TerminalTheme.dark().copyWith(
        fontFamily: 'Missing Font',
        fontSize: 24,
      );
      final fontData = File(
        'test/fixtures/fonts/JetBrainsMono-Regular.ttf',
      ).readAsBytesSync();
      await tester.pumpWidget(wrapInApp(controller: controller, theme: theme));
      final initialMetrics = renderer(tester).metrics;

      await tester.pumpWidget(
        wrapInApp(controller: controller, theme: theme, fontData: fontData),
      );

      expect(renderer(tester).metrics, isNot(initialMetrics));
    });

    testWidgets('reports light color scheme for perceived-light backgrounds', (
      tester,
    ) async {
      final output = <Uint8List>[];
      controller.onOutput = output.add;
      final theme = TerminalTheme(
        palette: ColorPalette(
          ansiColors: List.filled(16, const Color(0xFF888888)),
          background: const Color(0xFFFF8000),
          foreground: const Color(0xFF000000),
        ),
      );

      await tester.pumpWidget(wrapInApp(controller: controller, theme: theme));
      writeUtf8(controller, '\x1b[?996n');

      expect(decodeOutput(output), vt.ColorScheme.light.encode());
    });

    testWidgets('sendText via controller produces onOutput', (tester) async {
      final output = <Uint8List>[];
      controller.onOutput = output.add;

      await tester.pumpWidget(wrapInApp(controller: controller));
      await tester.pump();

      controller.sendText('hello');

      expect(output, hasLength(1));
      expect(utf8.decode(output.first), 'hello');
    });

    testWidgets('changing controller detaches old and attaches new', (
      tester,
    ) async {
      final controller2 = TerminalController();
      addTearDown(controller2.dispose);

      await tester.pumpWidget(wrapInApp(controller: controller));

      await tester.pumpWidget(wrapInApp(controller: controller2));
      await tester.pumpAndSettle();

      expect(find.byType(TerminalView), findsOneWidget);
    });

    testWidgets('changing controller reports focus loss to the old terminal', (
      tester,
    ) async {
      final controller2 = TerminalController();
      final output = <Uint8List>[];
      controller.onOutput = output.add;
      writeUtf8(controller, '\x1b[?1004h');
      addTearDown(controller2.dispose);
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();
      output.clear();

      await tester.pumpWidget(
        wrapInApp(controller: controller2, autofocus: true),
      );

      expect(decodeOutput(output), FocusEvent.lost.encode());
    });

    testWidgets('changing controller reports focus gain to the new terminal', (
      tester,
    ) async {
      final controller2 = TerminalController();
      final output = <Uint8List>[];
      controller2.onOutput = output.add;
      writeUtf8(controller2, '\x1b[?1004h');
      addTearDown(controller2.dispose);
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pump();

      await tester.pumpWidget(
        wrapInApp(controller: controller2, autofocus: true),
      );

      expect(decodeOutput(output), FocusEvent.gained.encode());
    });

    testWidgets('controller and focus node change atomically', (tester) async {
      final calls = recordTextInputCalls();
      final controller2 = TerminalController();
      final firstFocusNode = FocusNode();
      final secondFocusNode = FocusNode();
      addTearDown(controller2.dispose);
      addTearDown(firstFocusNode.dispose);
      addTearDown(secondFocusNode.dispose);

      await tester.pumpWidget(
        wrapInApp(
          controller: controller,
          focusNode: firstFocusNode,
          autofocus: true,
        ),
      );
      await tester.pump();
      calls.clear();

      await tester.pumpWidget(
        wrapInApp(controller: controller2, focusNode: secondFocusNode),
      );
      await tester.pump();

      expect(firstFocusNode.hasFocus, isFalse);
      expect(secondFocusNode.hasFocus, isFalse);
      expect(
        calls.where((call) => call.method == 'TextInput.clearClient'),
        hasLength(1),
      );
      expect(
        calls.where((call) => call.method == 'TextInput.setClient'),
        isEmpty,
      );
    });

    testWidgets('syncs the scroll screen when changing to an alternate TUI', (
      tester,
    ) async {
      final controller2 = TerminalController();
      final scrollController = TerminalScrollController();
      addTearDown(controller2.dispose);
      addTearDown(scrollController.dispose);
      writeUtf8(controller2, '\x1b[?1049h');

      await tester.pumpWidget(
        wrapInApp(controller: controller, scrollController: scrollController),
      );
      await tester.pump();

      await tester.pumpWidget(
        wrapInApp(controller: controller2, scrollController: scrollController),
      );
      await tester.pump();

      expect(scrollController.activeScreen, TerminalScreen.alternate);
    });

    testWidgets('changing scrollController keeps the view mounted', (
      tester,
    ) async {
      final sc1 = TerminalScrollController();
      final sc2 = TerminalScrollController();
      addTearDown(sc1.dispose);
      addTearDown(sc2.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 480,
              child: TerminalView(
                controller: controller,
                scrollController: sc1,
                padding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 480,
              child: TerminalView(
                controller: controller,
                scrollController: sc2,
                padding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TerminalView), findsOneWidget);
    });

    testWidgets('showKeyboard false skips keyboard show on focus', (
      tester,
    ) async {
      final calls = recordTextInputCalls();
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        wrapInApp(
          controller: controller,
          focusNode: focusNode,
          showKeyboard: false,
        ),
      );

      await tester.tap(find.byType(TerminalView));
      await tester.pumpAndSettle();

      expect(focusNode.hasFocus, isTrue);
      expect(
        calls.where((call) => call.method == 'TextInput.setClient'),
        hasLength(1),
      );
      expect(calls.where((call) => call.method == 'TextInput.show'), isEmpty);
    });

    group('text input connection', () {
      List<MethodCall> lifecycleCalls(List<MethodCall> calls) {
        return calls
            .where(
              (call) => const {
                'TextInput.setClient',
                'TextInput.clearClient',
                'TextInput.show',
                'TextInput.hide',
                'TextInput.updateConfig',
              }.contains(call.method),
            )
            .toList();
      }

      testWidgets('uses the containing Flutter view', (tester) async {
        final calls = recordTextInputCalls();

        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();
        final setClient = calls.singleWhere(
          (call) => call.method == 'TextInput.setClient',
        );
        final arguments = setClient.arguments! as List<Object?>;
        final configuration = arguments[1]! as Map<String, Object?>;

        expect(configuration['viewId'], tester.view.viewId);
      });

      testWidgets('keeps the connection across same-view dependency changes', (
        tester,
      ) async {
        final calls = recordTextInputCalls();
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();
        calls.clear();

        tester.view.devicePixelRatio = tester.view.devicePixelRatio + 1;
        await tester.pump();

        expect(lifecycleCalls(calls), isEmpty);
      });

      testWidgets('closes the connection when the focus node changes', (
        tester,
      ) async {
        final calls = recordTextInputCalls();
        final firstFocusNode = FocusNode();
        final secondFocusNode = FocusNode();
        addTearDown(firstFocusNode.dispose);
        addTearDown(secondFocusNode.dispose);

        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            focusNode: firstFocusNode,
            autofocus: true,
          ),
        );
        await tester.pump();
        calls.clear();

        await tester.pumpWidget(
          wrapInApp(controller: controller, focusNode: secondFocusNode),
        );
        await tester.pump();

        expect(
          calls.where((call) => call.method == 'TextInput.clearClient'),
          hasLength(1),
        );
        expect(
          calls.where((call) => call.method == 'TextInput.setClient'),
          isEmpty,
        );
      });
    });

    testWidgets('touch drag does not create selection', (tester) async {
      writeUtf8(controller, 'hello world');
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pumpAndSettle();

      final center = tester.getCenter(find.byType(TerminalView));

      final downEvent = PointerDownEvent(position: center);
      await tester.sendEventToBinding(downEvent);
      await tester.pump();

      final moveEvent = PointerMoveEvent(
        position: center + const Offset(100, 0),
        pointer: downEvent.pointer,
      );
      await tester.sendEventToBinding(moveEvent);
      await tester.pump();

      final upEvent = PointerUpEvent(
        position: center + const Offset(100, 0),
        pointer: downEvent.pointer,
      );
      await tester.sendEventToBinding(upEvent);
      await tester.pumpAndSettle();

      expect(controller.hasSelection, isFalse);
    });

    group('link interaction', () {
      testWidgets('mouse tap ignores link without modifier', (tester) async {
        final links = <ActivatedLink>[];
        writeUtf8(controller, 'https://example.test');

        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            linkSettings: LinkSettings(
              modifier: .control,
              types: const {LinkType.text},
              onActivate: links.add,
            ),
            width: 400,
            height: 80,
          ),
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.byType(TerminalView));
        final gesture = await tester.startGesture(
          topLeft + const Offset(4, 8),
          kind: PointerDeviceKind.mouse,
        );
        await gesture.up();
        await tester.pump();

        expect(links, isEmpty);
      });

      testWidgets('mouse tap activates link with modifier', (tester) async {
        final links = <ActivatedLink>[];
        writeUtf8(controller, 'https://example.test');

        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            autofocus: true,
            linkSettings: LinkSettings(
              modifier: .control,
              types: const {LinkType.text},
              onActivate: links.add,
            ),
            width: 400,
            height: 80,
          ),
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.byType(TerminalView));
        addTearDown(() => releaseControlIfPressed(tester));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
        final gesture = await tester.startGesture(
          topLeft + const Offset(4, 8),
          kind: PointerDeviceKind.mouse,
        );
        await gesture.up();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
        await tester.pump();

        expect(links, [
          isA<ActivatedLink>().having(
            (link) => link.text,
            'text',
            'https://example.test',
          ),
        ]);
      });

      testWidgets('modifier hover highlights link', (tester) async {
        writeUtf8(controller, 'https://example.test');

        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            autofocus: true,
            linkSettings: LinkSettings(
              modifier: .control,
              types: const {LinkType.text},
              onActivate: (_) {},
            ),
            width: 400,
            height: 80,
          ),
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.byType(TerminalView));
        addTearDown(() => releaseControlIfPressed(tester));
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        addTearDown(gesture.removePointer);
        await gesture.addPointer(location: topLeft + const Offset(4, 8));
        await gesture.moveTo(topLeft + const Offset(4, 8));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
        await tester.pump();

        expect(
          renderer(tester).links!.snapshot().highlighted,
          const CellRange(
            start: Position(row: 0, col: 0),
            end: Position(row: 0, col: 19),
          ),
        );
      });

      testWidgets('touch tap activates link without modifier', (tester) async {
        final links = <ActivatedLink>[];
        writeUtf8(controller, 'https://example.test');

        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            linkSettings: LinkSettings(
              types: const {LinkType.text},
              onActivate: links.add,
            ),
            width: 400,
            height: 80,
          ),
        );
        await tester.pumpAndSettle();

        final topLeft = tester.getTopLeft(find.byType(TerminalView));
        await tester.tapAt(topLeft + const Offset(4, 8));
        await tester.pump();

        expect(links, [
          isA<ActivatedLink>().having(
            (link) => link.text,
            'text',
            'https://example.test',
          ),
        ]);
      });
    });

    testWidgets('long press starts normal selection by default', (
      tester,
    ) async {
      writeUtf8(controller, 'hello world');
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pumpAndSettle();

      final center = tester.getCenter(find.byType(TerminalView));
      final gesture = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(80, 40));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      final sel = activeSelection(controller);
      expect(sel, isNotNull);
      expect(sel!.mode, TerminalSelectionShape.normal);
    });

    group('touch selection handles', () {
      const startHandle = ValueKey(SelectionEndpoint.start);
      const endHandle = ValueKey(SelectionEndpoint.end);

      Future<void> pumpSubject(
        WidgetTester tester, {
        TerminalGestureSettings settings = const TerminalGestureSettings(),
        TerminalScrollController? scrollController,
      }) async {
        writeUtf8(controller, 'alpha bravo charlie delta echo foxtrot golf');
        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            gestureSettings: settings,
            scrollController: scrollController,
            showKeyboard: false,
            platform: TargetPlatform.android,
            width: 320,
            height: 96,
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> createTouchSelection(WidgetTester tester) async {
        final origin = tester.getTopLeft(find.byType(TerminalView));
        final gesture = await tester.startGesture(
          origin + const Offset(24, 16),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(const Offset(96, 24));
        await gesture.up();
        await tester.pump();
        await tester.pump();
      }

      testWidgets('shows both handles after long-press selection', (
        tester,
      ) async {
        await pumpSubject(tester);

        await createTouchSelection(tester);

        expect(find.byKey(startHandle), findsOneWidget);
        expect(find.byKey(endHandle), findsOneWidget);
      });

      testWidgets('keeps handles hidden when disabled', (tester) async {
        await pumpSubject(
          tester,
          settings: const TerminalGestureSettings(touchSelectionHandles: false),
        );

        await createTouchSelection(tester);

        expect(find.byKey(startHandle), findsNothing);
      });

      testWidgets('keeps handles hidden after mouse selection', (tester) async {
        await pumpSubject(tester);
        final origin = tester.getTopLeft(find.byType(TerminalView));
        final gesture = await tester.startGesture(
          origin + const Offset(24, 16),
          kind: PointerDeviceKind.mouse,
        );

        await gesture.moveBy(const Offset(96, 24));
        await gesture.up();
        await tester.pump();

        expect(find.byKey(startHandle), findsNothing);
      });

      testWidgets('hides handles after programmatic selection', (tester) async {
        await pumpSubject(tester);
        await createTouchSelection(tester);

        controller.selectRange(
          start: const Position(row: 0, col: 0),
          end: const Position(row: 0, col: 0),
          pointTag: PointTag.viewport,
        );
        await tester.pump();
        await tester.pump();

        expect(find.byKey(startHandle), findsNothing);
      });

      testWidgets('moves both handles with terminal viewport scrolling', (
        tester,
      ) async {
        final scrollController = TerminalScrollController();
        addTearDown(scrollController.dispose);
        writeNumberedLines(80);
        await pumpSubject(tester, scrollController: scrollController);
        await createTouchSelection(tester);
        final before = (
          start: tester.getCenter(find.byKey(startHandle)),
          end: tester.getCenter(find.byKey(endHandle)),
        );
        final cellHeight = renderer(tester).metrics.cellHeight;

        scrollController.jumpTo(scrollController.offset - cellHeight);
        await tester.pump();

        expect(
          (
            start: tester.getCenter(find.byKey(startHandle)),
            end: tester.getCenter(find.byKey(endHandle)),
          ),
          (
            start: before.start.translate(0, cellHeight),
            end: before.end.translate(0, cellHeight),
          ),
        );
      });
    });

    group('scrolling', () {
      Future<
        ({
          TerminalScrollController scrollController,
          Terminal terminal,
          double cellHeight,
        })
      >
      pumpScrollableTerminal(WidgetTester tester) async {
        final scrollController = TerminalScrollController();
        addTearDown(scrollController.dispose);

        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            scrollController: scrollController,
            showKeyboard: false,
            width: 400,
            height: 80,
          ),
        );
        await tester.pump();
        writeNumberedLines(80);
        await tester.pump();
        await tester.pump();

        return (
          scrollController: scrollController,
          terminal: terminal(controller),
          cellHeight: renderer(tester).metrics.cellHeight,
        );
      }

      List<int> sgrMouseCodes(List<Uint8List> output) {
        return RegExp('\x1b\\[<(\\d+);')
            .allMatches(decodeOutput(output))
            .map((match) => int.parse(match.group(1)!))
            .toList();
      }

      List<int> sgrMouseCodesAfter(List<Uint8List> output, int index) {
        return sgrMouseCodes(output.sublist(index));
      }

      List<({int x, int y})> sgrMousePositions(List<Uint8List> output) {
        return RegExp('\x1b\\[<\\d+;(\\d+);(\\d+)[Mm]')
            .allMatches(decodeOutput(output))
            .map(
              (match) => (
                x: int.parse(match.group(1)!),
                y: int.parse(match.group(2)!),
              ),
            )
            .toList();
      }

      testWidgets('initializes an alternate-screen scroll position', (
        tester,
      ) async {
        writeUtf8(controller, '\x1b[?1049h');
        final scrollController = TerminalScrollController();
        addTearDown(scrollController.dispose);

        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            scrollController: scrollController,
            showKeyboard: false,
          ),
        );
        await tester.pump();

        final position = scrollController.position;
        expect(scrollController.activeScreen, TerminalScreen.alternate);
        expect(position.minScrollExtent, double.negativeInfinity);
        expect(position.maxScrollExtent, double.infinity);
      });

      testWidgets('restores primary scroll state after alternate screen', (
        tester,
      ) async {
        final fixture = await pumpScrollableTerminal(tester);
        fixture.scrollController.jumpTo(0);
        await tester.pump();
        final primaryPixels = fixture.scrollController.position.pixels;

        writeUtf8(controller, '\x1b[?1049h');
        await tester.pump();
        writeUtf8(controller, '\x1b[?1049l');
        await tester.pump();
        await tester.pump();

        expect(
          fixture.scrollController.position.pixels,
          closeTo(primaryPixels, 0.01),
        );
      });

      Future<void> sendHorizontalTrackpadFling(
        WidgetTester tester,
        TestPointer pointer,
        Offset position,
        Duration startTime,
        ({double first, double second, double third}) pan,
      ) async {
        await tester.sendEventToBinding(
          pointer.panZoomStart(position, timeStamp: startTime),
        );
        await tester.pump();
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            position,
            pan: Offset(pan.first, 0),
            timeStamp: startTime + const Duration(milliseconds: 8),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            position,
            pan: Offset(pan.second, 0),
            timeStamp: startTime + const Duration(milliseconds: 16),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            position,
            pan: Offset(pan.third, 0),
            timeStamp: startTime + const Duration(milliseconds: 24),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomEnd(
            timeStamp: startTime + const Duration(milliseconds: 25),
          ),
        );
        await tester.pump();
      }

      Future<void> sendPausedHorizontalTrackpadFling(
        WidgetTester tester,
        TestPointer pointer,
        Offset position,
        Duration startTime,
      ) async {
        await tester.sendEventToBinding(
          pointer.panZoomStart(position, timeStamp: startTime),
        );
        await tester.pump();
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            position,
            pan: const Offset(100, 0),
            timeStamp: startTime + const Duration(milliseconds: 8),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            position,
            pan: const Offset(100, 0),
            timeStamp: startTime + const Duration(milliseconds: 33),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            position,
            pan: const Offset(200, 0),
            timeStamp: startTime + const Duration(milliseconds: 41),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            position,
            pan: const Offset(300, 0),
            timeStamp: startTime + const Duration(milliseconds: 49),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomEnd(
            timeStamp: startTime + const Duration(milliseconds: 50),
          ),
        );
        await tester.pump();
      }

      testWidgets('scroll event changes scroll offset', (tester) async {
        final fixture = await pumpScrollableTerminal(tester);
        final initialPixels = fixture.scrollController.position.pixels;
        final center = tester.getCenter(find.byType(TerminalView));

        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: center,
            scrollDelta: const Offset(0, -100),
          ),
        );
        await tester.pumpAndSettle();

        expect(fixture.scrollController.position.pixels, isNot(initialPixels));
      });

      testWidgets('tracked scroll claims the signal before local scrolling', (
        tester,
      ) async {
        final fixture = await pumpScrollableTerminal(tester);
        final initialPixels = fixture.scrollController.position.pixels;
        writeUtf8(controller, '\x1b[?1003h\x1b[?1006h');
        await tester.pump();

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final center = tester.getCenter(find.byType(TerminalView));
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: center,
            scrollDelta: const Offset(0, -100),
          ),
        );
        await tester.pumpAndSettle();

        expect(decodeOutput(output), contains('\x1b[<64;'));
        expect(fixture.scrollController.position.pixels, initialPixels);
      });

      testWidgets('tracked trackpad pan claims the gesture before scrolling', (
        tester,
      ) async {
        final fixture = await pumpScrollableTerminal(tester);
        final initialPixels = fixture.scrollController.position.pixels;
        writeUtf8(controller, '\x1b[?1003h\x1b[?1006h');
        await tester.pump();

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final pointer = TestPointer(100, PointerDeviceKind.trackpad);
        final center = tester.getCenter(find.byType(TerminalView));
        await tester.sendEventToBinding(pointer.panZoomStart(center));
        await tester.pump();
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(center, pan: const Offset(0, 100)),
        );
        await tester.pumpAndSettle();
        await tester.sendEventToBinding(pointer.panZoomEnd());
        await tester.pump();

        expect(decodeOutput(output), contains('\x1b[<64;'));
        expect(fixture.scrollController.position.pixels, initialPixels);
      });

      testWidgets('trackpad fling continues with terminal momentum', (
        tester,
      ) async {
        await pumpScrollableTerminal(tester);
        writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
        await tester.pump();

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final center = tester.getCenter(find.byType(TerminalView));
        final pointer = TestPointer(104, PointerDeviceKind.trackpad);
        await tester.sendEventToBinding(pointer.panZoomStart(center));
        await tester.pump();
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            center,
            pan: const Offset(0, 30),
            timeStamp: const Duration(milliseconds: 8),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            center,
            pan: const Offset(0, 60),
            timeStamp: const Duration(milliseconds: 16),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            center,
            pan: const Offset(0, 100),
            timeStamp: const Duration(milliseconds: 24),
          ),
        );
        await tester.pump();
        final initialReportCount = sgrMouseCodes(output).length;
        await tester.sendEventToBinding(
          pointer.panZoomEnd(timeStamp: const Duration(milliseconds: 25)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(sgrMouseCodes(output).length, greaterThan(initialReportCount));
      });

      testWidgets('wheel input interrupts vertical momentum immediately', (
        tester,
      ) async {
        await pumpScrollableTerminal(tester);
        writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
        await tester.pump();

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final center = tester.getCenter(find.byType(TerminalView));
        final pointer = TestPointer(115, PointerDeviceKind.trackpad);
        await tester.sendEventToBinding(pointer.panZoomStart(center));
        await tester.pump();
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            center,
            pan: const Offset(0, 30),
            timeStamp: const Duration(milliseconds: 8),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            center,
            pan: const Offset(0, 60),
            timeStamp: const Duration(milliseconds: 16),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            center,
            pan: const Offset(0, 100),
            timeStamp: const Duration(milliseconds: 24),
          ),
        );
        await tester.sendEventToBinding(
          pointer.panZoomEnd(timeStamp: const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 32));
        output.clear();

        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: center,
            scrollDelta: const Offset(0, 160),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          sgrMouseCodes(output),
          allOf(isNotEmpty, everyElement(equals(65))),
        );
      });

      testWidgets('repeated horizontal flings carry active momentum', (
        tester,
      ) async {
        await withMacOSPlatform(() async {
          await pumpScrollableTerminal(tester);
          writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
          await tester.pump();

          final output = <Uint8List>[];
          controller.onOutput = output.add;
          final center = tester.getCenter(find.byType(TerminalView));
          final singlePointer = TestPointer(108, PointerDeviceKind.trackpad);
          await sendHorizontalTrackpadFling(
            tester,
            singlePointer,
            center,
            Duration.zero,
            (first: 100, second: 200, third: 300),
          );
          output.clear();
          await tester.pump(const Duration(milliseconds: 100));
          final singleFlingReportCount = sgrMouseCodes(output).length;
          await tester.sendEventToBinding(
            singlePointer.scrollInertiaCancel(
              timeStamp: const Duration(milliseconds: 150),
            ),
          );
          await tester.pump();

          await sendHorizontalTrackpadFling(
            tester,
            TestPointer(109, PointerDeviceKind.trackpad),
            center,
            const Duration(milliseconds: 200),
            (first: 30, second: 60, third: 100),
          );
          await tester.pump(const Duration(milliseconds: 32));
          await sendHorizontalTrackpadFling(
            tester,
            TestPointer(110, PointerDeviceKind.trackpad),
            center,
            const Duration(milliseconds: 257),
            (first: 100, second: 200, third: 300),
          );
          output.clear();
          await tester.pump(const Duration(milliseconds: 100));

          expect(
            sgrMouseCodes(output).length,
            greaterThan(singleFlingReportCount + 1),
          );
        });
      });

      testWidgets('stationary pan drops carried horizontal momentum', (
        tester,
      ) async {
        await withMacOSPlatform(() async {
          await pumpScrollableTerminal(tester);
          writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
          await tester.pump();

          final output = <Uint8List>[];
          controller.onOutput = output.add;
          final center = tester.getCenter(find.byType(TerminalView));
          final singlePointer = TestPointer(112, PointerDeviceKind.trackpad);
          await sendHorizontalTrackpadFling(
            tester,
            singlePointer,
            center,
            Duration.zero,
            (first: 100, second: 200, third: 300),
          );
          output.clear();
          await tester.pump(const Duration(milliseconds: 100));
          final singleFlingReportCount = sgrMouseCodes(output).length;
          await tester.sendEventToBinding(
            singlePointer.scrollInertiaCancel(
              timeStamp: const Duration(milliseconds: 150),
            ),
          );
          await tester.pump();

          await sendHorizontalTrackpadFling(
            tester,
            TestPointer(113, PointerDeviceKind.trackpad),
            center,
            const Duration(milliseconds: 200),
            (first: 30, second: 60, third: 100),
          );
          await tester.pump(const Duration(milliseconds: 32));
          await sendPausedHorizontalTrackpadFling(
            tester,
            TestPointer(114, PointerDeviceKind.trackpad),
            center,
            const Duration(milliseconds: 257),
          );
          output.clear();
          await tester.pump(const Duration(milliseconds: 100));

          expect(
            sgrMouseCodes(output).length,
            lessThanOrEqualTo(singleFlingReportCount + 1),
          );
        });
      });

      testWidgets('restarts after terminal modes change during inertia', (
        tester,
      ) async {
        await withMacOSPlatform(() async {
          await pumpScrollableTerminal(tester);
          writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
          await tester.pump();

          final output = <Uint8List>[];
          controller.onOutput = output.add;
          final center = tester.getCenter(find.byType(TerminalView));
          await sendHorizontalTrackpadFling(
            tester,
            TestPointer(119, PointerDeviceKind.trackpad),
            center,
            Duration.zero,
            (first: 100, second: 200, third: 300),
          );
          await tester.pump(const Duration(milliseconds: 32));

          writeUtf8(controller, '\x1b[?1003l\x1b[?1006l\x1b[?1049l');
          await tester.pump();
          writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
          await tester.pump();
          output.clear();

          await sendHorizontalTrackpadFling(
            tester,
            TestPointer(120, PointerDeviceKind.trackpad),
            center,
            const Duration(milliseconds: 100),
            (first: 100, second: 200, third: 300),
          );
          await tester.pump(const Duration(milliseconds: 100));

          expect(
            sgrMouseCodes(output),
            allOf(isNotEmpty, everyElement(equals(66))),
          );
        });
      });

      testWidgets('touch drag emits alternate-scroll key input', (
        tester,
      ) async {
        await pumpScrollableTerminal(tester);
        writeUtf8(controller, '\x1b[?1049h');
        await tester.pump();

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final center = tester.getCenter(find.byType(TerminalView));
        final gesture = await tester.startGesture(center);
        await gesture.moveBy(const Offset(0, -300));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        expect(decodeOutput(output), contains('\x1b[B'));
      });

      testWidgets('fast touch scrolling keeps one vertical direction', (
        tester,
      ) async {
        await pumpScrollableTerminal(tester);
        writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
        await tester.pump();

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final center = tester.getCenter(find.byType(TerminalView));
        final gesture = await tester.startGesture(center);
        await gesture.moveBy(const Offset(0, -60));
        await gesture.moveBy(const Offset(0, -60));
        await gesture.moveBy(const Offset(0, -60));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        final codes = sgrMouseCodes(output);
        expect(codes, allOf(isNotEmpty, everyElement(equals(65))));
      });

      testWidgets('touch scroll stays at its sequence start position', (
        tester,
      ) async {
        await pumpScrollableTerminal(tester);
        writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
        await tester.pump();

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final terminalView = find.byType(TerminalView);
        final center = tester.getCenter(terminalView);
        final localStart = center - tester.getTopLeft(terminalView);
        final startCell = renderer(tester).metrics.cellAt(localStart);
        final gesture = await tester.startGesture(center);
        await gesture.moveBy(const Offset(-60, -10));
        await gesture.moveBy(const Offset(-60, -10));
        await gesture.moveBy(const Offset(-60, -10));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        final positions = sgrMousePositions(output);
        expect(
          positions,
          allOf(
            isNotEmpty,
            everyElement(equals((x: startCell.col + 1, y: startCell.row + 1))),
          ),
        );
      });

      testWidgets('touch scrolling clears the active selection', (
        tester,
      ) async {
        await pumpScrollableTerminal(tester);
        writeUtf8(controller, '\x1b[?1049h');
        controller.selectAll();
        await tester.pump();

        final center = tester.getCenter(find.byType(TerminalView));
        final gesture = await tester.startGesture(center);
        await gesture.moveBy(const Offset(0, -100));
        await tester.pump();
        final selectionCleared = !controller.hasSelection;
        await gesture.up();
        await tester.pump();

        expect(selectionCleared, isTrue);
      });

      testWidgets('alternate wheel scrolling clears the active selection', (
        tester,
      ) async {
        await pumpScrollableTerminal(tester);
        writeUtf8(controller, '\x1b[?1049h');
        controller.selectAll();
        await tester.pump();

        final center = tester.getCenter(find.byType(TerminalView));
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: center,
            scrollDelta: const Offset(0, -16),
          ),
        );
        await tester.pump();

        expect(controller.hasSelection, isFalse);
      });

      testWidgets('touch horizontal scroll emits right-wheel reports', (
        tester,
      ) async {
        await pumpScrollableTerminal(tester);
        writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
        await tester.pump();

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final center = tester.getCenter(find.byType(TerminalView));
        final gesture = await tester.startGesture(center);
        await gesture.moveBy(const Offset(-100, 0));
        await tester.pump();
        await gesture.up();
        await tester.pump();

        expect(decodeOutput(output), contains('\x1b[<67;'));
      });

      testWidgets('touch horizontal momentum keeps the fling direction', (
        tester,
      ) async {
        await pumpScrollableTerminal(tester);
        writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
        await tester.pump();

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final center = tester.getCenter(find.byType(TerminalView));
        final pointer = TestPointer(107);
        await tester.sendEventToBinding(pointer.down(center));
        await tester.sendEventToBinding(
          pointer.move(
            center.translate(-30, 0),
            timeStamp: const Duration(milliseconds: 8),
          ),
        );
        await tester.sendEventToBinding(
          pointer.move(
            center.translate(-60, 0),
            timeStamp: const Duration(milliseconds: 16),
          ),
        );
        await tester.sendEventToBinding(
          pointer.move(
            center.translate(-100, 0),
            timeStamp: const Duration(milliseconds: 24),
          ),
        );
        await tester.pump();
        final dragEventCount = output.length;
        await tester.sendEventToBinding(
          pointer.up(timeStamp: const Duration(milliseconds: 25)),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final momentumCodes = sgrMouseCodesAfter(output, dragEventCount);
        expect(momentumCodes, allOf(isNotEmpty, everyElement(equals(67))));
      });

      testWidgets('touch scrolling focuses the touched split terminal', (
        tester,
      ) async {
        final controller2 = TerminalController();
        final focusNode = FocusNode();
        final focusNode2 = FocusNode();
        addTearDown(controller2.dispose);
        addTearDown(focusNode.dispose);
        addTearDown(focusNode2.dispose);
        writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
        writeUtf8(controller2, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                height: 480,
                child: Column(
                  children: [
                    Expanded(
                      child: TerminalView(
                        controller: controller,
                        focusNode: focusNode,
                        autofocus: true,
                      ),
                    ),
                    Expanded(
                      child: TerminalView(
                        controller: controller2,
                        focusNode: focusNode2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final bottom = find.byType(TerminalView).last;
        final gesture = await tester.startGesture(tester.getCenter(bottom));
        await gesture.moveBy(const Offset(0, -100));
        await tester.pump();
        await gesture.up();
        await tester.pump();

        expect(focusNode.hasFocus, isFalse);
        expect(focusNode2.hasFocus, isTrue);
      });

      testWidgets('touch sequence remains owned by its starting split', (
        tester,
      ) async {
        final controller2 = TerminalController();
        addTearDown(controller2.dispose);
        writeUtf8(controller, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');
        writeUtf8(controller2, '\x1b[?1049h\x1b[?1003h\x1b[?1006h');

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 800,
                height: 480,
                child: Row(
                  children: [
                    Expanded(child: TerminalView(controller: controller)),
                    Expanded(child: TerminalView(controller: controller2)),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final firstOutput = <Uint8List>[];
        final secondOutput = <Uint8List>[];
        controller.onOutput = firstOutput.add;
        controller2.onOutput = secondOutput.add;
        final terminals = find.byType(TerminalView);
        final start = tester.getCenter(terminals.first);
        final other = tester.getCenter(terminals.last);
        final pointer = TestPointer(116);

        await tester.sendEventToBinding(pointer.down(start));
        await tester.sendEventToBinding(
          pointer.move(
            start.translate(0, -100),
            timeStamp: const Duration(milliseconds: 16),
          ),
        );
        await tester.sendEventToBinding(
          pointer.move(
            other.translate(0, -100),
            timeStamp: const Duration(milliseconds: 32),
          ),
        );
        await tester.pump();
        final routing = (
          startReceived: firstOutput.isNotEmpty,
          otherReceived: secondOutput.isNotEmpty,
        );
        await tester.sendEventToBinding(
          pointer.up(timeStamp: const Duration(milliseconds: 48)),
        );

        expect(routing, (startReceived: true, otherReceived: false));
      });

      testWidgets('touch drag starts while prior momentum is active', (
        tester,
      ) async {
        await pumpScrollableTerminal(tester);
        writeUtf8(controller, '\x1b[?1049h');
        await tester.pump();

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final center = tester.getCenter(find.byType(TerminalView));
        final firstPointer = TestPointer(105);
        await tester.sendEventToBinding(firstPointer.down(center));
        await tester.sendEventToBinding(
          firstPointer.move(
            center.translate(0, -100),
            timeStamp: const Duration(milliseconds: 8),
          ),
        );
        await tester.sendEventToBinding(
          firstPointer.move(
            center.translate(0, -200),
            timeStamp: const Duration(milliseconds: 16),
          ),
        );
        await tester.sendEventToBinding(
          firstPointer.move(
            center.translate(0, -300),
            timeStamp: const Duration(milliseconds: 24),
          ),
        );
        await tester.sendEventToBinding(
          firstPointer.up(timeStamp: const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 32));
        final secondPointer = TestPointer(106);
        await tester.sendEventToBinding(
          secondPointer.down(
            center,
            timeStamp: const Duration(milliseconds: 57),
          ),
        );
        output.clear();
        await tester.sendEventToBinding(
          secondPointer.move(
            center.translate(0, -100),
            timeStamp: const Duration(milliseconds: 73),
          ),
        );
        await tester.pump();
        final restarted = output.isNotEmpty;
        await tester.sendEventToBinding(
          secondPointer.up(timeStamp: const Duration(milliseconds: 89)),
        );

        expect(restarted, isTrue);
      });

      testWidgets('touch contact immediately holds active momentum', (
        tester,
      ) async {
        await pumpScrollableTerminal(tester);
        writeUtf8(controller, '\x1b[?1049h');
        await tester.pump();

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final center = tester.getCenter(find.byType(TerminalView));
        final firstPointer = TestPointer(117);
        await tester.sendEventToBinding(firstPointer.down(center));
        await tester.sendEventToBinding(
          firstPointer.move(
            center.translate(0, -100),
            timeStamp: const Duration(milliseconds: 8),
          ),
        );
        await tester.sendEventToBinding(
          firstPointer.move(
            center.translate(0, -200),
            timeStamp: const Duration(milliseconds: 16),
          ),
        );
        await tester.sendEventToBinding(
          firstPointer.move(
            center.translate(0, -300),
            timeStamp: const Duration(milliseconds: 24),
          ),
        );
        await tester.sendEventToBinding(
          firstPointer.up(timeStamp: const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 32));

        final secondPointer = TestPointer(118);
        await tester.sendEventToBinding(
          secondPointer.down(
            center,
            timeStamp: const Duration(milliseconds: 57),
          ),
        );
        output.clear();
        await tester.pump(const Duration(milliseconds: 100));
        final held = output.isEmpty;
        await tester.sendEventToBinding(
          secondPointer.up(timeStamp: const Duration(milliseconds: 157)),
        );

        expect(held, isTrue);
      });

      testWidgets('untracked trackpad pan remains available to scrolling', (
        tester,
      ) async {
        final fixture = await pumpScrollableTerminal(tester);
        final initialPixels = fixture.scrollController.position.pixels;

        final pointer = TestPointer(101, PointerDeviceKind.trackpad);
        final center = tester.getCenter(find.byType(TerminalView));
        await tester.sendEventToBinding(pointer.panZoomStart(center));
        await tester.pump();
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(center, pan: const Offset(0, 100)),
        );
        await tester.pumpAndSettle();
        await tester.sendEventToBinding(pointer.panZoomEnd());
        await tester.pump();

        expect(fixture.scrollController.position.pixels, isNot(initialPixels));
      });

      testWidgets('Shift pan reports to the tracked terminal', (tester) async {
        final fixture = await pumpScrollableTerminal(tester);
        final initialPixels = fixture.scrollController.position.pixels;
        writeUtf8(controller, '\x1b[?1003h\x1b[?1006h');
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final pointer = TestPointer(102, PointerDeviceKind.trackpad);
        final center = tester.getCenter(find.byType(TerminalView));
        await tester.sendEventToBinding(pointer.panZoomStart(center));
        await tester.pump();
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(center, pan: const Offset(0, 100)),
        );
        await tester.pumpAndSettle();
        await tester.sendEventToBinding(pointer.panZoomEnd());
        await tester.pump();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);

        expect(
          utf8.decode(output.expand((bytes) => bytes).toList()),
          contains('\x1b[<68;'),
        );
        expect(fixture.scrollController.position.pixels, initialPixels);
      });

      testWidgets('virtual Shift pan reports to the tracked terminal', (
        tester,
      ) async {
        final fixture = await pumpScrollableTerminal(tester);
        final initialPixels = fixture.scrollController.position.pixels;
        writeUtf8(controller, '\x1b[?1003h\x1b[?1006h');
        await tester.pump();
        controller.toggleMod(const Mods.shift());

        final output = <Uint8List>[];
        controller.onOutput = output.add;
        final pointer = TestPointer(103, PointerDeviceKind.trackpad);
        final center = tester.getCenter(find.byType(TerminalView));
        await tester.sendEventToBinding(pointer.panZoomStart(center));
        await tester.pump();
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(center, pan: const Offset(0, 100)),
        );
        await tester.pumpAndSettle();
        await tester.sendEventToBinding(pointer.panZoomEnd());
        await tester.pump();

        expect(
          utf8.decode(output.expand((bytes) => bytes).toList()),
          contains('\x1b[<68;'),
        );
        expect(fixture.scrollController.position.pixels, initialPixels);
      });

      testWidgets('pixel offset maps to terminal row after existing scroll', (
        tester,
      ) async {
        final fixture = await pumpScrollableTerminal(tester);
        final targetRow = fixture.terminal.scrollbackRows ~/ 2;
        fixture.terminal.scrollToBottom();

        fixture.scrollController.jumpTo(targetRow * fixture.cellHeight);
        await tester.pump();

        expect(fixture.terminal.scrollbar.offset, targetRow);
      });

      testWidgets('controller viewport commands synchronize Flutter scroll', (
        tester,
      ) async {
        final fixture = await pumpScrollableTerminal(tester);

        controller.scrollToTop();
        await tester.pump();

        expect(fixture.terminal.scrollbar.offset, 0);
        expect(fixture.scrollController.position.pixels, 0);

        controller.scrollToBottom();
        await tester.pump();

        expect(
          fixture.terminal.scrollbar.offset,
          fixture.terminal.scrollbackRows,
        );
        expect(
          fixture.scrollController.position.pixels,
          fixture.scrollController.position.maxScrollExtent,
        );
      });

      testWidgets('negative pixel offset clamps to top row', (tester) async {
        final fixture = await pumpScrollableTerminal(tester);

        fixture.scrollController.jumpTo(-100);
        await tester.pump();

        expect(fixture.terminal.scrollbar.offset, 0);
      });

      testWidgets('overscroll pixel offset clamps to live row', (tester) async {
        final fixture = await pumpScrollableTerminal(tester);
        final position = fixture.scrollController.position;

        fixture.scrollController.jumpTo(position.maxScrollExtent + 100);
        await tester.pump();

        expect(
          fixture.terminal.scrollbar.offset,
          fixture.terminal.scrollbackRows,
        );
      });
    });

    testWidgets('selectAll via controller updates view', (tester) async {
      writeUtf8(controller, 'hello world');
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pumpAndSettle();

      controller.selectAll();
      await tester.pump();

      expect(controller.hasSelection, isTrue);
    });

    testWidgets('selectAll shortcut selects content by default', (
      tester,
    ) async {
      writeUtf8(controller, 'hello world');
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pumpAndSettle();

      await sendSelectAllShortcut(tester);

      expect(controller.hasSelection, isTrue);
    });

    testWidgets('selectAll shortcut blocked when selectAllShortcut is false', (
      tester,
    ) async {
      writeUtf8(controller, 'hello world');
      await tester.pumpWidget(
        wrapInApp(
          controller: controller,
          autofocus: true,
          gestureSettings: const TerminalGestureSettings(
            selectAllShortcut: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await sendSelectAllShortcut(tester);

      expect(controller.hasSelection, isFalse);
    });

    testWidgets('disabled select-all stays disabled during a render hold', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapInApp(
          controller: controller,
          autofocus: true,
          gestureSettings: const TerminalGestureSettings(
            selectAllShortcut: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      writeUtf8(controller, '\x1b[?2026hHIDDEN');

      await sendSelectAllShortcut(tester);

      expect(controller.modeGet(const TerminalMode.syncOutput()), isTrue);
      expect(controller.hasSelection, isFalse);
    });

    testWidgets('Ctrl+C without selection reaches the terminal during a hold', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final output = <Uint8List>[];
        controller.onOutput = output.add;
        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pumpAndSettle();
        writeUtf8(controller, '\x1b[?2026hHIDDEN');

        await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.control);

        expect(controller.modeGet(const TerminalMode.syncOutput()), isTrue);
        expect(output.map(utf8.decode).join(), '\x03');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('typing clears selection when selectionClearOnTyping is true', (
      tester,
    ) async {
      writeUtf8(controller, 'hello world');
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pumpAndSettle();

      controller.selectRange(
        start: const Position(row: 0, col: 0),
        end: const Position(row: 0, col: 4),
      );
      expect(controller.hasSelection, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.pump();

      expect(controller.hasSelection, isFalse);
    });

    testWidgets('shift+arrow extends existing selection', (tester) async {
      writeUtf8(controller, 'hello world');
      await tester.pumpWidget(
        wrapInApp(controller: controller, autofocus: true),
      );
      await tester.pumpAndSettle();

      controller.selectRange(
        start: const Position(row: 0, col: 0),
        end: const Position(row: 0, col: 4),
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pump();

      expect(activeSelection(controller)!.endCol, 6);
    });

    group('virtual mods', () {
      testWidgets('focus loss clears virtual mods', (tester) async {
        final focusNode = FocusNode();
        addTearDown(focusNode.dispose);
        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            focusNode: focusNode,
            autofocus: true,
          ),
        );
        await tester.pump();

        controller.toggleMod(const Mods.ctrl());
        expect(controller.virtualMods.hasCtrl, isTrue);

        focusNode.unfocus();
        await tester.pumpAndSettle();

        expect(controller.virtualMods, const Mods.none());
      });
    });

    group('mouse cursor', () {
      MouseCursor findMouseCursor(WidgetTester tester) {
        final mouseRegion = tester.widget<MouseRegion>(
          find.descendant(
            of: find.byType(TerminalView),
            matching: find.byType(MouseRegion),
          ),
        );
        return mouseRegion.cursor;
      }

      testWidgets('defaults to text cursor', (tester) async {
        await tester.pumpWidget(wrapInApp(controller: controller));
        expect(findMouseCursor(tester), SystemMouseCursors.text);
      });

      testWidgets('switches to basic when mouse tracking is active', (
        tester,
      ) async {
        await tester.pumpWidget(wrapInApp(controller: controller));
        expect(findMouseCursor(tester), SystemMouseCursors.text);

        writeUtf8(controller, '\x1b[?1000h');
        await tester.pumpAndSettle();

        expect(findMouseCursor(tester), SystemMouseCursors.basic);
      });

      testWidgets('hides cursor on key input when mouseAutoHide is onInput', (
        tester,
      ) async {
        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();
        expect(findMouseCursor(tester), SystemMouseCursors.text);

        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.pump();

        expect(findMouseCursor(tester), SystemMouseCursors.none);
      });

      testWidgets('shows cursor on mouse hover after hiding', (tester) async {
        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.pump();
        expect(findMouseCursor(tester), SystemMouseCursors.none);

        final center = tester.getCenter(find.byType(TerminalView));
        final gesture = await tester.createGesture(kind: .mouse);
        await gesture.addPointer(location: center);
        await gesture.moveTo(center + const Offset(10, 0));
        await tester.pump();

        expect(findMouseCursor(tester), isNot(SystemMouseCursors.none));
        await gesture.removePointer();
      });

      testWidgets('does not hide cursor when mouseAutoHide is never', (
        tester,
      ) async {
        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            autofocus: true,
            mouseAutoHide: .never,
          ),
        );
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.pump();

        expect(findMouseCursor(tester), isNot(SystemMouseCursors.none));
      });
    });

    group('paste', () {
      Future<void> mockClipboard(WidgetTester tester, String text) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.getData') {
              return <String, dynamic>{'text': text};
            }
            return null;
          },
        );
      }

      Future<void> sendPasteShortcut(WidgetTester tester) async {
        switch (defaultTargetPlatform) {
          case TargetPlatform.macOS || TargetPlatform.iOS:
            await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
            await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
          case TargetPlatform.linux || TargetPlatform.fuchsia:
            await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
            await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
          case TargetPlatform.windows || TargetPlatform.android:
            await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
            await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
        }
        await tester.pump();
      }

      tearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      testWidgets('cancels pending paste when the controller changes', (
        tester,
      ) async {
        final clipboard = Completer<Object?>();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => call.method == 'Clipboard.getData'
              ? await clipboard.future
              : null,
        );
        final replacement = TerminalController();
        addTearDown(replacement.dispose);
        final output = <Uint8List>[];
        replacement.onOutput = output.add;
        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();
        await sendPasteShortcut(tester);

        await tester.pumpWidget(
          wrapInApp(controller: replacement, autofocus: true),
        );
        clipboard.complete({'text': 'stale paste'});
        await tester.pump();

        expect(decodeOutput(output), isNot(contains('stale paste')));
      });

      testWidgets('paste shortcut sends clipboard text to onOutput', (
        tester,
      ) async {
        await mockClipboard(tester, 'pasted');
        final output = <Uint8List>[];
        controller.onOutput = output.add;

        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();

        await sendPasteShortcut(tester);
        await tester.pumpAndSettle();

        final pasted = output.where((b) => utf8.decode(b).contains('pasted'));
        expect(pasted, isNotEmpty);
      });

      testWidgets('paste wraps with bracketed paste when mode is active', (
        tester,
      ) async {
        writeUtf8(controller, '\x1b[?2004h');
        await mockClipboard(tester, 'hello');
        final output = <Uint8List>[];
        controller.onOutput = output.add;

        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();

        await sendPasteShortcut(tester);
        await tester.pumpAndSettle();

        final pasted = output
            .map((b) => utf8.decode(b))
            .where((s) => s.contains('hello'));
        expect(pasted, isNotEmpty);
        expect(pasted.first, contains('\x1b[200~'));
        expect(pasted.first, contains('\x1b[201~'));
      });

      testWidgets('paste with empty clipboard produces no output', (
        tester,
      ) async {
        await mockClipboard(tester, '');
        final output = <Uint8List>[];
        controller.onOutput = output.add;

        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pump();

        await sendPasteShortcut(tester);
        await tester.pumpAndSettle();

        final pasted = output.where(
          (b) => utf8.decode(b).contains('\x1b[200~'),
        );
        expect(pasted, isEmpty);
      });
    });

    group('padding', () {
      testWidgets('padding reduces reported grid size', (tester) async {
        final cols = <int>[];
        final rows = <int>[];
        controller.onResize = (c, r) {
          cols.add(c);
          rows.add(r);
        };

        await tester.pumpWidget(wrapInApp(controller: controller));
        await tester.pumpAndSettle();
        final noPaddingCols = cols.last;
        final noPaddingRows = rows.last;

        cols.clear();
        rows.clear();
        await tester.pumpWidget(
          wrapInApp(controller: controller, padding: const EdgeInsets.all(20)),
        );
        await tester.pumpAndSettle();

        expect(cols.last, lessThan(noPaddingCols));
        expect(rows.last, lessThan(noPaddingRows));
      });
    });

    group('transparent background', () {
      testWidgets('opaque theme paints ColoredBox with theme.background', (
        tester,
      ) async {
        final theme = TerminalTheme.dark();
        await tester.pumpWidget(
          wrapInApp(controller: controller, theme: theme),
        );
        await tester.pumpAndSettle();

        final box = tester.widget<ColoredBox>(
          find.descendant(
            of: find.byType(TerminalView),
            matching: find.byType(ColoredBox),
          ),
        );
        expect(box.color, theme.background);
      });

      testWidgets('backgroundOpacity < 1 scales backdrop alpha to match', (
        tester,
      ) async {
        final theme = TerminalTheme.dark().copyWith(backgroundOpacity: 0.5);
        await tester.pumpWidget(
          wrapInApp(controller: controller, theme: theme),
        );
        await tester.pumpAndSettle();

        final box = tester.widget<ColoredBox>(
          find.descendant(
            of: find.byType(TerminalView),
            matching: find.byType(ColoredBox),
          ),
        );
        expect(box.color.a, closeTo(0.5, 0.01));
        expect(box.color.r, theme.background.r);
        expect(box.color.g, theme.background.g);
        expect(box.color.b, theme.background.b);
      });
    });

    group('synchronized output', () {
      const syncOutput = TerminalMode.syncOutput();

      Future<Uint8List> surfacePixels(WidgetTester tester) async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('synchronized output surface')),
        );
        final pixels = await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final data = await image.toByteData();
            return Uint8List.fromList(
              data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            );
          } finally {
            image.dispose();
          }
        });
        return pixels!;
      }

      Widget wrappedPixelSurface({TerminalController? pixelController}) =>
          MaterialApp(
            home: Scaffold(
              body: RepaintBoundary(
                key: const ValueKey('synchronized output surface'),
                child: SizedBox(
                  width: 800,
                  height: 480,
                  child: TerminalView(
                    controller: pixelController ?? controller,
                  ),
                ),
              ),
            ),
          );

      testWidgets('shows the captured frame until the deadline', (
        tester,
      ) async {
        await tester.pumpWidget(wrappedPixelSurface());
        writeUtf8(controller, 'READY');
        await tester.pump();
        final readyFrame = await surfacePixels(tester);

        writeUtf8(controller, '\x1b[?2026h\x1b[2J\x1b[HPARTIAL');
        await tester.pump();
        expect(await surfacePixels(tester), orderedEquals(readyFrame));

        await tester.pump(const Duration(seconds: 1));

        expect(controller.modeGet(syncOutput), isFalse);
        expect(await surfacePixels(tester), isNot(orderedEquals(readyFrame)));
      });

      testWidgets('preserves a captured hold when an output callback throws', (
        tester,
      ) async {
        await tester.pumpWidget(wrappedPixelSurface());
        writeUtf8(controller, '\x1b[?12lREADY');
        await tester.pump();
        final readyFrame = await surfacePixels(tester);
        final error = StateError('bell callback');
        controller.onBell = () => throw error;

        expect(
          () => writeUtf8(controller, '\x1b[?2026h\x1b[2J\x1b[HPARTIAL\x07'),
          throwsA(same(error)),
        );
        expect(controller.modeGet(syncOutput), isTrue);
        await tester.pump();
        expect(await surfacePixels(tester), orderedEquals(readyFrame));

        controller.onBell = null;
        writeUtf8(controller, '\x1b[?2026l');
        await tester.pump();
        expect(controller.modeGet(syncOutput), isFalse);
        expect(await surfacePixels(tester), isNot(orderedEquals(readyFrame)));
      });

      testWidgets('preserves unpainted bytes before a completed hold', (
        tester,
      ) async {
        const initial = '\x1b[?12l\x1b[HREADY';
        const before = '\x1b[2;1H\x1b[31;44mBEFORE\x1b[0m';
        const after = '\x1b[3;1H\x1b[32mAFTER\x1b[0m';
        await tester.pumpWidget(wrappedPixelSurface());
        writeUtf8(controller, initial);
        await tester.pump();

        writeUtf8(controller, '$before\x1b[?2026h$after\x1b[?2026l');
        await tester.pump();
        final completedFrame = await surfacePixels(tester);

        final oracle = TerminalController();
        addTearDown(oracle.dispose);
        await tester.pumpWidget(wrappedPixelSurface(pixelController: oracle));
        writeUtf8(oracle, '$initial$before$after');
        await tester.pump();

        expect(completedFrame, orderedEquals(await surfacePixels(tester)));
      });

      testWidgets('captures unpainted styled cells and the wide cursor cell', (
        tester,
      ) async {
        const initial = '\x1b[?12l\x1b[HREADY';
        const before =
            '\x1b[2;1H\x1b[31;44mBEFORE'
            '\x1b[3;1H界Z\x1b[0m\x1b[3;2H\x1b[32m';
        const after = '\x1b[0m\x1b[2J\x1b[HAFTER\x1b[4;8H';
        final oracle = TerminalController();
        addTearDown(oracle.dispose);
        await tester.pumpWidget(wrappedPixelSurface(pixelController: oracle));
        writeUtf8(oracle, '$initial$before');
        await tester.pump();
        final callbackFrame = await surfacePixels(tester);

        await tester.pumpWidget(wrappedPixelSurface());
        writeUtf8(controller, initial);
        await tester.pump();
        final readyFrame = await surfacePixels(tester);
        expect(callbackFrame, isNot(orderedEquals(readyFrame)));

        writeUtf8(controller, '$before\x1b[?2026h');
        writeUtf8(controller, after);
        await tester.pump();
        expect(await surfacePixels(tester), orderedEquals(callbackFrame));

        writeUtf8(controller, '\x1b[?2026l');
        await tester.pump();
        final releasedFrame = await surfacePixels(tester);
        expect(releasedFrame, isNot(orderedEquals(callbackFrame)));

        await tester.pumpWidget(wrappedPixelSurface(pixelController: oracle));
        writeUtf8(oracle, after);
        await tester.pump();
        expect(releasedFrame, orderedEquals(await surfacePixels(tester)));
      });

      testWidgets('preserves rows through completed holds without painting', (
        tester,
      ) async {
        const initial = '\x1b[?12l\x1b[HREADY';
        final before = <String>[
          for (var row = 2; row <= 9; row++)
            '\x1b[$row;1H\x1b[31;44mBEFORE $row\x1b[0m',
        ];
        final after = <String>[
          for (var row = 2; row <= 9; row++)
            '\x1b[$row;20H\x1b[32mAFTER $row\x1b[0m',
        ];
        await tester.pumpWidget(wrappedPixelSurface());
        writeUtf8(controller, initial);
        await tester.pump();

        for (var index = 0; index < before.length; index++) {
          writeUtf8(
            controller,
            '${before[index]}\x1b[?2026h${after[index]}\x1b[?2026l',
          );
        }
        await tester.pump();
        final completedFrame = await surfacePixels(tester);

        final oracle = TerminalController();
        addTearDown(oracle.dispose);
        await tester.pumpWidget(wrappedPixelSurface(pixelController: oracle));
        writeUtf8(oracle, initial);
        for (var index = 0; index < before.length; index++) {
          writeUtf8(oracle, '${before[index]}${after[index]}');
        }
        await tester.pump();

        expect(completedFrame, orderedEquals(await surfacePixels(tester)));
      });

      testWidgets(
        'consumes the click before activating a replaced OSC 8 link',
        (tester) async {
          final links = <ActivatedLink>[];
          await tester.pumpWidget(
            wrapInApp(
              controller: controller,
              width: 400,
              height: 80,
              linkSettings: LinkSettings(
                modifier: .none,
                types: const {LinkType.osc8},
                onActivate: links.add,
              ),
            ),
          );
          writeUtf8(
            controller,
            '\x1b]8;;https://old.example\x07VISIBLE\x1b]8;;\x07',
          );
          await tester.pumpAndSettle();

          final topLeft = tester.getTopLeft(find.byType(TerminalView));
          await tester.tapAt(topLeft + const Offset(4, 8));
          expect(links.single.uri, Uri.parse('https://old.example'));
          links.clear();

          writeUtf8(
            controller,
            '\x1b[?2026h\x1b[2J\x1b[H'
            '\x1b]8;;https://new.example\x07HIDDEN\x1b]8;;\x07',
          );
          expect(controller.modeGet(syncOutput), isTrue);

          final firstClick = await tester.startGesture(
            topLeft + const Offset(4, 8),
            kind: PointerDeviceKind.mouse,
          );
          await firstClick.up();
          expect(links, isEmpty);
          expect(controller.modeGet(syncOutput), isFalse);

          final rapidClick = await tester.startGesture(
            topLeft + const Offset(4, 8),
            kind: PointerDeviceKind.mouse,
          );
          await rapidClick.up();
          expect(links, isEmpty);

          await tester.pump();
          await tester.tapAt(topLeft + const Offset(4, 8));
          expect(links, [
            isA<ActivatedLink>().having(
              (link) => link.uri,
              'uri',
              Uri.parse('https://new.example'),
            ),
          ]);
        },
      );

      testWidgets('releases when the controller disables the mode', (
        tester,
      ) async {
        await tester.pumpWidget(wrapInApp(controller: controller));
        writeUtf8(controller, 'READY');
        writeUtf8(controller, '\x1b[?2026h\x1b[2J\x1b[HPARTIAL');

        expect(controller.modeGet(syncOutput), isTrue);

        controller.modeSet(syncOutput, value: false);
        await tester.pump();

        expect(controller.modeGet(syncOutput), isFalse);
      });

      testWidgets('consumes the first primary screen wheel gesture', (
        tester,
      ) async {
        final scrollController = TerminalScrollController();
        addTearDown(scrollController.dispose);
        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            scrollController: scrollController,
            width: 400,
            height: 80,
          ),
        );
        await tester.pumpAndSettle();
        writeNumberedLines(80);
        await tester.pumpAndSettle();
        scrollController.jumpTo(scrollController.position.maxScrollExtent);
        await tester.pump();
        final initialPixels = scrollController.position.pixels;
        expect(initialPixels, greaterThan(0));

        writeUtf8(controller, '\x1b[?2026hPARTIAL');
        expect(controller.modeGet(syncOutput), isTrue);
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(find.byType(TerminalView)),
            scrollDelta: const Offset(0, -100),
          ),
        );
        expect(controller.modeGet(syncOutput), isFalse);
        expect(scrollController.position.pixels, initialPixels);

        await tester.pumpAndSettle();
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(find.byType(TerminalView)),
            scrollDelta: const Offset(0, -100),
          ),
        );
        await tester.pumpAndSettle();
        expect(scrollController.position.pixels, isNot(initialPixels));
      });

      testWidgets('consumes a trackpad pan that starts during a hold', (
        tester,
      ) async {
        final scrollController = TerminalScrollController();
        addTearDown(scrollController.dispose);
        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            scrollController: scrollController,
            width: 400,
            height: 80,
          ),
        );
        await tester.pumpAndSettle();
        writeNumberedLines(80);
        await tester.pumpAndSettle();
        scrollController.jumpTo(scrollController.position.maxScrollExtent);
        await tester.pump();
        final initialPixels = scrollController.position.pixels;
        expect(initialPixels, greaterThan(0));

        writeUtf8(controller, '\x1b[?2026hPARTIAL');
        final position = tester.getCenter(find.byType(TerminalView));
        final heldPointer = TestPointer(101, PointerDeviceKind.trackpad);
        await tester.sendEventToBinding(
          heldPointer.panZoomStart(
            position,
            timeStamp: const Duration(milliseconds: 10),
          ),
        );
        expect(controller.modeGet(syncOutput), isFalse);
        await tester.pump();
        await tester.sendEventToBinding(
          heldPointer.panZoomUpdate(
            position,
            pan: const Offset(0, 100),
            timeStamp: const Duration(milliseconds: 20),
          ),
        );
        await tester.pump();
        await tester.sendEventToBinding(
          heldPointer.panZoomEnd(timeStamp: const Duration(milliseconds: 30)),
        );
        expect(scrollController.position.pixels, initialPixels);
        await tester.pump();

        await tester.pumpAndSettle();
        final resumedPointer = TestPointer(102, PointerDeviceKind.trackpad);
        await tester.sendEventToBinding(
          resumedPointer.panZoomStart(
            position,
            timeStamp: const Duration(milliseconds: 40),
          ),
        );
        await tester.pump();
        await tester.sendEventToBinding(
          resumedPointer.panZoomUpdate(
            position,
            pan: const Offset(0, 100),
            timeStamp: const Duration(milliseconds: 50),
          ),
        );
        await tester.pumpAndSettle();
        await tester.sendEventToBinding(
          resumedPointer.panZoomEnd(
            timeStamp: const Duration(milliseconds: 60),
          ),
        );
        await tester.pump();
        expect(scrollController.position.pixels, isNot(initialPixels));
      });

      testWidgets('consumes select-all until the released frame paints', (
        tester,
      ) async {
        await tester.pumpWidget(
          wrapInApp(controller: controller, autofocus: true),
        );
        await tester.pumpAndSettle();
        writeUtf8(controller, '\x1b[?2026hHIDDEN');

        await sendSelectAllShortcut(tester);
        expect(controller.modeGet(syncOutput), isFalse);
        expect(controller.hasSelection, isFalse);

        await sendSelectAllShortcut(tester);
        expect(controller.hasSelection, isTrue);
      });

      testWidgets('stops an existing scroll fling when a hold begins', (
        tester,
      ) async {
        final scrollController = TerminalScrollController();
        addTearDown(scrollController.dispose);
        await tester.pumpWidget(
          wrapInApp(
            controller: controller,
            scrollController: scrollController,
            width: 400,
            height: 80,
          ),
        );
        await tester.pumpAndSettle();
        writeNumberedLines(80);
        await tester.pumpAndSettle();
        scrollController.jumpTo(0);
        await tester.pump();

        await tester.fling(
          find.byType(TerminalView),
          const Offset(0, -800),
          1500,
        );
        await tester.pump(const Duration(milliseconds: 16));
        final movingPixels = scrollController.position.pixels;
        await tester.pump(const Duration(milliseconds: 16));
        expect(scrollController.position.pixels, isNot(movingPixels));

        writeUtf8(controller, '\x1b[?2026hHOLD');
        final heldPixels = scrollController.position.pixels;
        await tester.pump(const Duration(milliseconds: 32));
        expect(scrollController.position.pixels, heldPixels);
      });

      testWidgets('times out once even when another start is received', (
        tester,
      ) async {
        await tester.pumpWidget(wrapInApp(controller: controller));
        writeUtf8(controller, '\x1b[?2026hFIRST');
        await tester.pump(const Duration(milliseconds: 700));
        writeUtf8(controller, '\x1b[?2026hSECOND');

        expect(controller.modeGet(syncOutput), isTrue);
        await tester.pump(const Duration(milliseconds: 300));

        expect(controller.modeGet(syncOutput), isFalse);
      });

      testWidgets('resets an unrenderable hold after the write', (
        tester,
      ) async {
        writeUtf8(controller, '\x1b[?2026hPARTIAL');

        expect(controller.modeGet(syncOutput), isFalse);
      });

      testWidgets('releases when its view detaches', (tester) async {
        await tester.pumpWidget(wrapInApp(controller: controller));
        writeUtf8(controller, '\x1b[?2026hPARTIAL');
        expect(controller.modeGet(syncOutput), isTrue);

        await tester.pumpWidget(const SizedBox());

        expect(controller.modeGet(syncOutput), isFalse);
      });

      testWidgets('releases when the terminal resets', (tester) async {
        await tester.pumpWidget(wrapInApp(controller: controller));
        writeUtf8(controller, '\x1b[?2026hPARTIAL');
        expect(controller.modeGet(syncOutput), isTrue);

        writeUtf8(controller, '\x1bc');

        expect(controller.modeGet(syncOutput), isFalse);
      });

      testWidgets('releases when the terminal resizes', (tester) async {
        await tester.pumpWidget(wrapInApp(controller: controller));
        writeUtf8(controller, '\x1b[?2026hPARTIAL');
        expect(controller.modeGet(syncOutput), isTrue);
        final currentGeometry = terminal(controller).geometry;

        terminal(controller).resize(
          cols: currentGeometry.cols + 1,
          rows: currentGeometry.rows,
          cellWidthPx: 8,
          cellHeightPx: 16,
        );

        expect(controller.modeGet(syncOutput), isFalse);
      });
    });
  });
}
