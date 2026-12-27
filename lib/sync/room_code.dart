import 'dart:math' show Random;

/// Generates and validates short 6-character room codes using an unambiguous
/// uppercase alphanumeric alphabet (omitting `0/O` and `1/I`).
class RoomCodeGenerator {
  RoomCodeGenerator._();

  /// Length of generated short room codes.
  static const int codeLength = 6;

  static const String _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final Random _random = Random.secure();

  /// Generates a random 6-character uppercase room code (e.g. `K7M9PQ`).
  static String generate() {
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < codeLength; i++) {
      buffer.write(_alphabet[_random.nextInt(_alphabet.length)]);
    }
    return buffer.toString();
  }

  /// Normalizes user input by stripping whitespace/hyphens and uppercasing.
  static String normalize(String input) {
    return input.replaceAll(RegExp(r'[\s\-]+'), '').toUpperCase();
  }

  /// Validates whether [input] normalizes to a 6-character alphanumeric code.
  static bool isValid(String input) {
    final String normalized = normalize(input);
    return normalized.length == codeLength &&
        RegExp(r'^[A-Z0-9]{6}$').hasMatch(normalized);
  }
}
