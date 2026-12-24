import 'dart:io';

import 'package:libghostty/src/hook/ghostty_source.dart';

Future<void> main(List<String> args) async {
  final target = switch (args) {
    [] || ['wasm32-wasi'] => 'wasm32-wasi',
    ['wasm32-freestanding'] => 'wasm32-freestanding',
    _ => throw ArgumentError(
      'Usage: dart run tool/build_wasm.dart [wasm32-wasi|wasm32-freestanding]',
    ),
  };
  final packageRoot = Platform.script.scheme == 'file'
      ? Platform.script.resolve('..')
      : Directory.current.uri;
  final sourceDir = await resolveSource(
    packageRoot: packageRoot,
    cacheBase: packageRoot.resolve('.dart_tool/'),
  );

  stdout.writeln('Compiling libghostty for $target...');
  final prefix = 'zig-out/$target';
  _run(sourceDir, 'zig', [
    'build',
    '--prefix',
    prefix,
    '-Demit-lib-vt=true',
    '-Dtarget=$target',
    '-Doptimize=ReleaseSafe',
    '-Dstrip=true',
  ]);

  // Allow the features used by Zig's stripped module and preserve traps.
  final sdkBin = File(Platform.resolvedExecutable).parent;
  final wasmOpt = Platform.isWindows ? 'wasm-opt.exe' : 'wasm-opt';
  final filename = 'libghostty-$target.wasm';
  final output = '$prefix/bin/$filename';
  _run(sourceDir, '${sdkBin.path}/utils/$wasmOpt', [
    '$prefix/bin/ghostty-vt.wasm',
    '-O3',
    '--enable-simd',
    '--enable-bulk-memory',
    '--enable-nontrapping-float-to-int',
    '-o',
    output,
  ]);

  // Keep the default test and demo assets intact when building freestanding.
  final isWasi = target == 'wasm32-wasi';
  final name = isWasi ? 'libghostty.wasm' : filename;
  final wasmTarget = File.fromUri(packageRoot.resolve('lib/src/wasm/$name'));
  wasmTarget.parent.createSync(recursive: true);
  File('${sourceDir.path}/$output').copySync(wasmTarget.path);

  final example = File.fromUri(
    packageRoot.resolve('../flterm/example/assets/$filename'),
  );
  if (isWasi && example.parent.existsSync()) wasmTarget.copySync(example.path);

  final size = wasmTarget.lengthSync();
  stdout.writeln(
    'Copied $name to lib/src/wasm/ '
    '(${(size / 1024).toStringAsFixed(1)} KiB)',
  );
}

void _run(Directory sourceDir, String tool, List<String> arguments) {
  final result = Process.runSync(
    tool,
    arguments,
    workingDirectory: sourceDir.path,
  );
  if (result.exitCode != 0) {
    throw Exception(
      '$tool failed (exit code ${result.exitCode}):\n'
      'stdout: ${result.stdout}\n'
      'stderr: ${result.stderr}',
    );
  }
}
