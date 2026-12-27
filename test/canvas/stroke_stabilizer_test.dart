import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/canvas/stroke_stabilizer.dart';

double _measureVerticalJitter(List<Offset> points) {
  double sumAbsDeltaY = 0.0;
  for (int i = 1; i < points.length; i++) {
    sumAbsDeltaY += (points[i].dy - points[i - 1].dy).abs();
  }
  return sumAbsDeltaY;
}

void main() {
  group('StrokeStabilizer', () {
    test('passes raw coordinates through unchanged at 0% stabilization', () {
      const List<Offset> raw = <Offset>[
        Offset(0, 10),
        Offset(10, 18),
        Offset(20, 4),
        Offset(30, 16),
      ];

      final List<Offset> output = StrokeStabilizer.stabilizePolyline(raw, 0.0);
      expect(output, equals(raw));
    });

    test('reduces high-frequency jitter proportionally as stabilization increases', () {
      // Simulate shaky hand drawing horizontally around y = 100 with ±12px noise.
      final List<Offset> noisyLine = List<Offset>.generate(
        24,
        (int i) => Offset(i * 10.0, 100.0 + (i.isEven ? 12.0 : -12.0)),
        growable: false,
      );

      final List<Offset> mediumSmoothed = StrokeStabilizer.stabilizePolyline(
        noisyLine,
        0.5,
      );
      final List<Offset> heavySmoothed = StrokeStabilizer.stabilizePolyline(
        noisyLine,
        0.9,
      );

      final double rawJitter = _measureVerticalJitter(noisyLine);
      final double mediumJitter = _measureVerticalJitter(mediumSmoothed);
      final double heavyJitter = _measureVerticalJitter(heavySmoothed);

      expect(mediumJitter, lessThan(rawJitter * 0.65));
      expect(heavyJitter, lessThan(mediumJitter * 0.5));
      expect(heavySmoothed.first, equals(noisyLine.first));
    });

    test('resets internal state cleanly between strokes', () {
      final StrokeStabilizer stabilizer = StrokeStabilizer(stabilization: 0.8);
      stabilizer.start(const Offset(0, 0));
      stabilizer.filter(const Offset(100, 0));

      stabilizer.reset();
      expect(
        stabilizer.start(const Offset(500, 500)),
        equals(const Offset(500, 500)),
      );
    });
  });
}
