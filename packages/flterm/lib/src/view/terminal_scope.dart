import 'package:flutter/widgets.dart';

import '../rendering/atlas_pool.dart';

/// Returns the shared terminal atlas pool nearest to [context], if any.
AtlasPool? terminalScopeAtlasPoolOf(BuildContext context) {
  return context
      .dependOnInheritedWidgetOfExactType<_TerminalScopeInherited>()
      ?.atlasPool;
}

final _fallbackAtlasPool = AtlasPool();

Widget terminalFallbackScope(Widget child) =>
    _TerminalScopeInherited(atlasPool: _fallbackAtlasPool, child: child);

/// Shares terminal resources across descendant [TerminalView] widgets.
///
/// Wrapping multiple terminals in the same scope lets compatible renderers
/// reuse compatible glyph atlases. Terminals outside a scope share the
/// fallback pool automatically.
class const TerminalScope({super.key, required final Widget child})
    extends StatefulWidget {
  @override
  State<TerminalScope> createState() => _TerminalScopeState();
}

final class _TerminalScopeState() extends State<TerminalScope> {
  final _atlasPool = AtlasPool();

  @override
  Widget build(BuildContext context) {
    return _TerminalScopeInherited(atlasPool: _atlasPool, child: widget.child);
  }

  @override
  void dispose() {
    _atlasPool.dispose();
    super.dispose();
  }
}

final class const _TerminalScopeInherited({
  required final AtlasPool atlasPool,
  required super.child,
}) extends InheritedWidget {
  @override
  bool updateShouldNotify(_TerminalScopeInherited oldWidget) {
    return !identical(atlasPool, oldWidget.atlasPool);
  }
}
