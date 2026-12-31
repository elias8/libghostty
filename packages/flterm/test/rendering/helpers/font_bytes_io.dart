import 'dart:io';
import 'dart:typed_data';

Future<Uint8List> readFont(String filename) =>
    File('test/fixtures/fonts/$filename').readAsBytes();
