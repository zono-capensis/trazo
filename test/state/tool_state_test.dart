import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/models/brush_type.dart';
import 'package:trazo/state/tool_state.dart';

void main() {
  group('ToolController', () {
    test('maintains independent stroke width and opacity per brush', () {
      final ToolController tools = ToolController();
      addTearDown(tools.dispose);

      expect(tools.brushType, equals(BrushType.pen));
      tools.setStrokeWidth(7.5);
      tools.setOpacity(0.8);

      tools.selectBrush(BrushType.marker);
      expect(tools.strokeWidth, greaterThan(10.0));
      tools.setStrokeWidth(22.0);
      tools.setOpacity(0.4);

      tools.selectBrush(BrushType.pen);
      expect(tools.strokeWidth, equals(7.5));
      expect(tools.opacity, equals(0.8));

      tools.selectBrush(BrushType.marker);
      expect(tools.strokeWidth, equals(22.0));
      expect(tools.opacity, equals(0.4));
    });

    test('deduplicates and caps recentColors with newest color first', () {
      final ToolController tools = ToolController(
        initialColor: const Color(0xFF111111),
        maxRecentColors: 3,
      );
      addTearDown(tools.dispose);

      expect(tools.recentColors, equals(<Color>[const Color(0xFF111111)]));

      tools.recordUsedColor(const Color(0xFF222222));
      tools.recordUsedColor(const Color(0xFF333333));
      tools.recordUsedColor(const Color(0xFF111111));

      expect(
        tools.recentColors,
        equals(<Color>[
          const Color(0xFF111111),
          const Color(0xFF333333),
          const Color(0xFF222222),
        ]),
      );

      // Adding a 4th distinct color drops the oldest (0xFF222222).
      tools.recordUsedColor(const Color(0xFF444444));
      expect(
        tools.recentColors,
        equals(<Color>[
          const Color(0xFF444444),
          const Color(0xFF111111),
          const Color(0xFF333333),
        ]),
      );
    });
  });
}
