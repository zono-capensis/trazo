import 'package:flutter_test/flutter_test.dart';
import 'package:trazo/models/models.dart';
import 'package:trazo/state/layer_manager.dart';

void main() {
  group('LayerManager', () {
    test('starts with one editable default layer', () {
      final LayerManager manager = LayerManager();
      addTearDown(manager.dispose);

      expect(manager.layers, hasLength(1));
      expect(manager.activeLayer.id, equals(DrawingLayer.defaultLayerId));
      expect(manager.activeLayer.name, equals('Capa 1'));
      expect(manager.canDrawOnActiveLayer, isTrue);
      expect(manager.activeLayerBlockReason, isNull);
      expect(manager.canDeleteLayer(DrawingLayer.defaultLayerId), isFalse);
    });

    test('creates, selects, renames, and deletes layers safely', () {
      final LayerManager manager = LayerManager();
      addTearDown(manager.dispose);

      final DrawingLayer layer2 = manager.createLayer();
      expect(layer2.name, equals('Capa 2'));
      expect(layer2.order, equals(1));
      expect(manager.activeLayerId, equals(layer2.id));
      expect(manager.layers, hasLength(2));

      manager.renameLayer(layer2.id, 'Boceto');
      expect(manager.getById(layer2.id)?.name, equals('Boceto'));

      // Deleting active layer falls back to remaining drawing layer.
      expect(manager.deleteLayer(layer2.id), isTrue);
      expect(manager.layers, hasLength(1));
      expect(manager.activeLayerId, equals(DrawingLayer.defaultLayerId));

      // Cannot delete the final remaining drawing layer.
      expect(manager.deleteLayer(DrawingLayer.defaultLayerId), isFalse);
      expect(manager.layers, hasLength(1));
    });

    test('tracks visibility, lock, opacity, and block reasons accurately', () {
      final LayerManager manager = LayerManager();
      addTearDown(manager.dispose);
      final String id = manager.activeLayerId;

      manager.setOpacity(id, 0.42);
      expect(manager.activeLayer.opacity, closeTo(0.42, 0.0001));

      manager.setOpacity(id, 1.5);
      expect(manager.activeLayer.opacity, equals(1.0));

      manager.toggleLock(id);
      expect(manager.canDrawOnActiveLayer, isFalse);
      expect(manager.activeLayerBlockReason, equals(LayerDrawBlockReason.locked));

      manager.toggleVisibility(id);
      expect(manager.canDrawOnActiveLayer, isFalse);
      expect(manager.activeLayerBlockReason, equals(LayerDrawBlockReason.hidden));

      manager.setVisibility(id, true);
      manager.setLock(id, false);
      expect(manager.canDrawOnActiveLayer, isTrue);
      expect(manager.activeLayerBlockReason, isNull);
    });

    test('reorders layers while preserving contiguous 0..n-1 order values', () {
      final LayerManager manager = LayerManager();
      addTearDown(manager.dispose);

      final String l1 = manager.activeLayerId;
      final String l2 = manager.createLayer(name: 'Capa 2').id;
      final String l3 = manager.createLayer(name: 'Capa 3').id;

      expect(
        manager.layers.map((DrawingLayer l) => l.id).toList(),
        equals(<String>[l1, l2, l3]),
      );

      manager.moveLayerUp(l1);
      expect(
        manager.layers.map((DrawingLayer l) => l.id).toList(),
        equals(<String>[l2, l1, l3]),
      );

      manager.moveLayerDown(l3);
      expect(
        manager.layers.map((DrawingLayer l) => l.id).toList(),
        equals(<String>[l2, l3, l1]),
      );

      // Verify top-to-bottom drag-and-drop reorder (move top item to bottom).
      manager.reorderTopToBottom(0, 2);
      expect(
        manager.layers.map((DrawingLayer l) => l.id).toList(),
        equals(<String>[l1, l2, l3]),
      );

      for (int i = 0; i < manager.layers.length; i++) {
        expect(manager.layers[i].order, equals(i));
      }
    });

    test('manages procedural vector templates and reference image layers', () {
      final LayerManager manager = LayerManager();
      addTearDown(manager.dispose);

      final String drawingLayerId = manager.activeLayerId;

      manager.setVectorTemplate(CanvasTemplateType.isometric);
      expect(
        manager.activeVectorTemplateType,
        equals(CanvasTemplateType.isometric),
      );
      expect(manager.vectorTemplateLayer?.isTemplateLayer, isTrue);
      expect(manager.vectorTemplateLayer?.isLocked, isTrue);
      expect(manager.vectorTemplateLayer?.order, equals(0));
      // Active drawing layer stays selected so user can draw immediately.
      expect(manager.activeLayerId, equals(drawingLayerId));

      // Switching template updates in place without duplicating layers.
      manager.setVectorTemplate(CanvasTemplateType.perspective);
      expect(manager.layers, hasLength(2));
      expect(
        manager.activeVectorTemplateType,
        equals(CanvasTemplateType.perspective),
      );

      // Importing a reference image creates a locked template layer.
      final DrawingLayer ref = manager.addReferenceImageLayer(
        imagePath: '/tmp/reference.png',
        opacity: 0.45,
      );
      expect(ref.isTemplateLayer, isTrue);
      expect(ref.isLocked, isTrue);
      expect(ref.opacity, closeTo(0.45, 0.0001));
      expect(ref.template?.imagePath, equals('/tmp/reference.png'));
      expect(manager.referenceImageLayer?.id, equals(ref.id));
      expect(manager.activeLayerId, equals(drawingLayerId));

      // Selecting blank removes vector template layer cleanly.
      manager.setVectorTemplate(CanvasTemplateType.blank);
      expect(manager.vectorTemplateLayer, isNull);
      expect(
        manager.activeVectorTemplateType,
        equals(CanvasTemplateType.blank),
      );
      expect(manager.referenceImageLayer?.id, equals(ref.id));

      // Template layers can always be deleted even if only 1 drawing layer exists.
      expect(manager.deleteLayer(ref.id), isTrue);
      expect(manager.referenceImageLayer, isNull);
    });
  });
}
