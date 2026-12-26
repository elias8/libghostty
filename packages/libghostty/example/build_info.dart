import 'package:libghostty/libghostty.dart';

void main() {
  final info = LibGhosttyBuildInfo.instance;
  print('Version: ${info.versionString}');
  print('Optimization mode: ${info.optimizeMode.name}');
  print('SIMD: ${info.simd}');
  print('Kitty graphics: ${info.kittyGraphics}');
  print('tmux control mode: ${info.tmuxControlMode}');
}
