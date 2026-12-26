import 'package:libghostty/libghostty.dart';

void main() {
  final parser = SgrParser();
  try {
    // In ESC[1;31m, 1 selects bold text and 31 selects the red palette entry.
    for (final attribute in parser.parse([1, 31])) {
      switch (attribute.tag) {
        case .bold:
          print('Bold');
        case .fg8:
          print('Foreground palette index: ${attribute.paletteIndex}');
        case _:
          print(attribute.tag);
      }
    }
  } finally {
    parser.dispose();
  }
}
