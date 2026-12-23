import '../../generated/libghostty_wasm.g.dart';
import '../bindings.dart' as registry;
import '../formatter/wasm.dart' as formatter;
import '../key/wasm.dart' as key;
import '../kitty_graphics/wasm.dart' as kitty_graphics;
import '../mouse/wasm.dart' as mouse;
import '../parser/wasm.dart' as parser;
import '../render/wasm.dart' as render;
import '../search/wasm.dart' as search;
import '../selection/wasm.dart' as selection;
import '../snapshot/wasm.dart' as snapshot;
import '../system/wasm.dart' as system;
import '../terminal/wasm.dart' as terminal;
import '../utility/wasm.dart' as utility;
import '../wasm.dart' as platform;
import 'layouts.dart';
import 'loader.dart';

Uri? _moduleUri;
Future<void>? _loading;

Future<void> loadModule(Uri wasmUri) {
  final current = _moduleUri;
  if (current == null) {
    _moduleUri = wasmUri;
    return _loading = _initialize(wasmUri);
  }
  if (current != wasmUri) {
    throw StateError(
      _loading == null
          ? 'libghostty WebAssembly is already initialized from $current.'
          : 'libghostty WebAssembly initialization is already in progress '
                'for $current.',
    );
  }
  return _loading ?? Future<void>.value();
}

Future<void> _initialize(Uri wasmUri) async {
  try {
    final (exports, layout) = await loadArtifact(wasmUri);
    platform.bindings = createWasmBindings(exports, layout);
  } catch (_) {
    _moduleUri = null;
    rethrow;
  } finally {
    _loading = null;
  }
}

/// Creates bindings that share one module and its memory layout.
registry.Bindings createWasmBindings(GhosttyExports exports, Layouts layout) =>
    registry.Bindings(
      key: key.WasmKeyBindings(exports),
      mouse: mouse.WasmMouseBindings(exports, layout),
      snapshot: snapshot.WasmSnapshotBindings(exports),
      parser: parser.WasmParserBindings(exports, layout),
      render: render.WasmRenderBindings(exports, layout),
      system: system.WasmSystemBindings(exports, layout),
      utility: utility.WasmUtilityBindings(exports, layout),
      terminal: terminal.WasmTerminalBindings(exports, layout),
      selection: selection.WasmSelectionBindings(exports, layout),
      formatter: formatter.WasmFormatterBindings(exports, layout),
      kittyGraphics: kitty_graphics.WasmKittyGraphicsBindings(exports, layout),
      search: search.WasmSearchBindings(exports, layout),
    );
