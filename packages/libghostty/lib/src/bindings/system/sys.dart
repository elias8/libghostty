import '../../types/types.dart';

abstract interface class SystemBindings() {
  void sysClearLogCallback();
  void sysClearPngDecoder();
  void sysClearRandomSecure();
  void sysSetLogCallback(SysLogCallback callback);
  void sysSetLogToStderr();
  void sysSetPngDecoder(PngDecoder decoder);
  void sysSetRandomSecure(SysRandomSecureCallback callback);
}

bool validImage(DecodedImage image) {
  final pixels = image.rgba.length ~/ 4;
  return image.width > 0 &&
      image.height > 0 &&
      image.rgba.length % 4 == 0 &&
      pixels % image.width == 0 &&
      pixels ~/ image.width == image.height;
}
