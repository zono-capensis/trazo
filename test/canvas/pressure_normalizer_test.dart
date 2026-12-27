import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/canvas/pressure_normalizer.dart';

void main() {
  group('PressureNormalizer', () {
    const PressureNormalizer normalizer = PressureNormalizer();

    test('returns default neutral pressure for non-stylus input', () {
      final double touchPressure = normalizer.normalizeRaw(
        pressure: 1.0,
        pressureMin: 0.0,
        pressureMax: 1.0,
        kind: PointerDeviceKind.touch,
      );
      final double mousePressure = normalizer.normalizeRaw(
        pressure: 0.0,
        pressureMin: 0.0,
        pressureMax: 1.0,
        kind: PointerDeviceKind.mouse,
      );

      expect(touchPressure, equals(normalizer.defaultPressure));
      expect(mousePressure, equals(normalizer.defaultPressure));
    });

    test('normalizes heterogeneous stylus ranges into [0.0, 1.0]', () {
      // Simulates a stylus with non-standard hardware range [0.1, 2.1].
      final double low = normalizer.normalizeRaw(
        pressure: 0.1,
        pressureMin: 0.1,
        pressureMax: 2.1,
        kind: PointerDeviceKind.stylus,
      );
      final double mid = normalizer.normalizeRaw(
        pressure: 1.1,
        pressureMin: 0.1,
        pressureMax: 2.1,
        kind: PointerDeviceKind.stylus,
      );
      final double high = normalizer.normalizeRaw(
        pressure: 2.5, // Out-of-range spike gets clamped.
        pressureMin: 0.1,
        pressureMax: 2.1,
        kind: PointerDeviceKind.invertedStylus,
      );

      expect(low, equals(0.0));
      expect(mid, greaterThan(0.5));
      expect(mid, lessThan(1.0));
      expect(high, equals(1.0));
    });

    test('falls back safely when pressure range is collapsed or invalid', () {
      final double collapsed = normalizer.normalizeRaw(
        pressure: 0.5,
        pressureMin: 1.0,
        pressureMax: 1.0,
        kind: PointerDeviceKind.stylus,
      );
      final double nanPressure = normalizer.normalizeRaw(
        pressure: double.nan,
        pressureMin: 0.0,
        pressureMax: 1.0,
        kind: PointerDeviceKind.stylus,
      );

      expect(collapsed, equals(normalizer.defaultPressure));
      expect(nanPressure, equals(normalizer.defaultPressure));
    });

    test('smooths consecutive stylus pressure samples and resolves widths', () {
      final double smoothed = normalizer.normalizeRaw(
        pressure: 1.0,
        pressureMin: 0.0,
        pressureMax: 1.0,
        kind: PointerDeviceKind.stylus,
        previousPressure: 0.2,
      );

      expect(smoothed, greaterThan(0.2));
      expect(smoothed, lessThan(1.0));

      final double lightWidth = normalizer.resolveStrokeWidth(
        baseWidth: 4.0,
        pressure: 0.0,
      );
      final double heavyWidth = normalizer.resolveStrokeWidth(
        baseWidth: 4.0,
        pressure: 1.0,
      );
      final double eraserWidth = normalizer.resolveStrokeWidth(
        baseWidth: 4.0,
        pressure: 0.5,
        isEraser: true,
      );

      expect(lightWidth, lessThan(heavyWidth));
      expect(eraserWidth, greaterThan(heavyWidth));
    });
  });
}
