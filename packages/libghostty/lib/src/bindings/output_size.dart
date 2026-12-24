/// Estimates the buffer capacity for the next format or snapshot request.
///
/// Only two consecutive large results justify a larger initial allocation.
/// This keeps a single large write from inflating the next small request.
final class OutputSize() {
  static const scratchCapacity = 4096;
  var capacity = scratchCapacity;
  var _previousWasLarge = false;

  void recordLength(int length) {
    final isLarge = length > scratchCapacity;
    // A short buffer makes Ghostty repeat the operation to count bytes
    // before we retry. Leave room for new lines without retaining a buffer.
    capacity = isLarge && _previousWasLarge
        ? ((length + scratchCapacity - 1) ~/ scratchCapacity) * scratchCapacity
        : scratchCapacity;
    _previousWasLarge = isLarge;
  }
}
