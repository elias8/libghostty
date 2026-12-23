import 'ffi.dart' if (dart.library.js_interop) 'wasm.dart' as platform;
import 'formatter/formatter.dart';
import 'key/key.dart';
import 'kitty_graphics/kitty_graphics.dart';
import 'mouse/mouse.dart';
import 'parser/parser.dart';
import 'render/render.dart';
import 'search/search.dart';
import 'selection/selection.dart';
import 'snapshot/snapshot.dart';
import 'system/sys.dart';
import 'terminal/terminal.dart';
import 'utility/utility.dart';
import 'wasm/bootstrap.dart'
    if (dart.library.ffi) 'wasm/bootstrap_stub.dart'
    as bootstrap;

/// Loads the WebAssembly module at [wasmUri] for this isolate.
///
/// Await this before creating a terminal on the web. Calls with the same
/// URI share the download. You can retry after a failed load. On native
/// platforms this returns immediately.
///
/// Throws [StateError] for a conflicting URI, an unsuccessful HTTP response,
/// or a missing memory export. Invalid layout data throws [FormatException].
///
/// ```dart
/// await initializeForWeb(Uri.parse('libghostty.wasm'));
/// ```
Future<void> initializeForWeb(Uri wasmUri) => bootstrap.loadModule(wasmUri);

/// The bindings for the active platform.
Bindings get bindings => platform.bindings;

/// The focused platform bindings used by the public resource wrappers.
///
/// This class only composes module adapters. It does not forward behavior or
/// expose generated declarations.
final class const Bindings({
  /// Terminal and terminal-owned operations.
  required final TerminalBindings terminal,

  /// Keyboard event and encoder operations.
  required final KeyBindings key,

  /// Mouse event and encoder operations.
  required final MouseBindings mouse,

  /// OSC and SGR parser operations.
  required final ParserBindings parser,

  /// Formatter operations.
  required final FormatterBindings formatter,

  /// Stateless utility operations.
  required final UtilityBindings utility,

  /// Render-state, row, cell, and grid-reference operations.
  required final RenderBindings render,

  /// Terminal snapshot encoding and restoration operations.
  required final SnapshotBindings snapshot,

  /// Selection and gesture operations.
  required final SelectionBindings selection,

  /// Kitty graphics operations.
  required final KittyGraphicsBindings kittyGraphics,

  /// Process-global system operations.
  required final SystemBindings system,

  /// Terminal search operations.
  required final SearchBindings search,
});
