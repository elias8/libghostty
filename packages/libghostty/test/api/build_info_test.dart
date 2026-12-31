import 'package:libghostty/libghostty.dart';
import 'package:libghostty/src/bindings/bindings.dart';
import 'package:libghostty/src/generated/libghostty_enums.g.dart'
    show BuildInfo;
import 'package:test/test.dart';

import '../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('LibGhosttyBuildInfo', () {
    test('returns the same singleton instance', () {
      final a = LibGhosttyBuildInfo.instance;
      final b = LibGhosttyBuildInfo.instance;
      expect(identical(a, b), isTrue);
    });

    test(
      'reports the loaded library version and semantic version components',
      () {
        final info = LibGhosttyBuildInfo.instance;
        expect(LibGhostty.version, info.versionString);
        expect(info.versionMajor, isNonNegative);
        expect(info.versionMinor, isNonNegative);
        expect(info.versionPatch, isNonNegative);
        final version =
            '${info.versionMajor}.${info.versionMinor}.${info.versionPatch}'
            '${info.versionPre.isEmpty ? '' : '-${info.versionPre}'}'
            '${info.versionBuild.isEmpty ? '' : '+${info.versionBuild}'}';
        expect(LibGhostty.version, version);
      },
    );

    test('reports each feature from the loaded library', () {
      final info = LibGhosttyBuildInfo.instance;
      final features = <BuildInfo, bool>{
        BuildInfo.simd: info.simd,
        BuildInfo.kittyGraphics: info.kittyGraphics,
        BuildInfo.tmuxControlMode: info.tmuxControlMode,
        BuildInfo.featureSnapshot: info.featureSnapshot,
        BuildInfo.featureFormatter: info.featureFormatter,
        BuildInfo.featureSelection: info.featureSelection,
        BuildInfo.featureSearch: info.featureSearch,
        BuildInfo.featureRenderState: info.featureRenderState,
        BuildInfo.featureInputEncode: info.featureInputEncode,
        BuildInfo.featureColor: info.featureColor,
        BuildInfo.featureGridIntrospection: info.featureGridIntrospection,
        BuildInfo.featureGlyphProtocol: info.featureGlyphProtocol,
      };
      for (final feature in features.entries) {
        expect(
          feature.value,
          bindings.utility.buildInfoBool(feature.key),
          reason: feature.key.name,
        );
      }
      if (isBrowser) expect(info.kittyGraphics, isTrue);
    });

    test('reports the linked optimization mode', () {
      expect(
        LibGhosttyBuildInfo.instance.optimizeMode.value,
        bindings.utility.buildInfo(BuildInfo.optimize),
      );
    });
  });
}
