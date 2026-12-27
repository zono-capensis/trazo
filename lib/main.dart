import 'package:flutter/services.dart' show SystemChrome, SystemUiMode;
import 'package:material_ui/material_ui.dart';

import 'canvas/canvas.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const TrazoApp());
}

/// Root widget for the Trazo collaborative drawing application.
class TrazoApp extends StatelessWidget {
  /// Creates the root [TrazoApp].
  const TrazoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Trazo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1F2937),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: const CanvasScreen(),
    );
  }
}

/// Minimalist fullscreen drawing screen hosting [DrawingCanvas] and a compact
/// toggle button for stylus-only palm rejection mode.
class CanvasScreen extends StatefulWidget {
  /// Creates a [CanvasScreen].
  const CanvasScreen({super.key});

  @override
  State<CanvasScreen> createState() => _CanvasScreenState();
}

class _CanvasScreenState extends State<CanvasScreen> {
  final DrawingController _drawingController = DrawingController();
  final TransformationController _transformationController =
      TransformationController();

  bool _stylusOnly = true;

  @override
  void dispose() {
    _drawingController.dispose();
    _transformationController.dispose();
    super.dispose();
  }

  void _toggleStylusOnly() {
    setState(() {
      _stylusOnly = !_stylusOnly;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: const Color(0xFFFAFAFA),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          DrawingCanvas(
            controller: _drawingController,
            transformationController: _transformationController,
            stylusOnly: _stylusOnly,
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: _StylusOnlyToggleButton(
                  stylusOnly: _stylusOnly,
                  colorScheme: colors,
                  onPressed: _toggleStylusOnly,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StylusOnlyToggleButton extends StatelessWidget {
  const _StylusOnlyToggleButton({
    required this.stylusOnly,
    required this.colorScheme,
    required this.onPressed,
  });

  final bool stylusOnly;
  final ColorScheme colorScheme;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final Color backgroundColor = stylusOnly
        ? colorScheme.primary
        : colorScheme.surface.withValues(alpha: 0.92);
    final Color foregroundColor = stylusOnly
        ? colorScheme.onPrimary
        : colorScheme.onSurfaceVariant;

    return Material(
      color: backgroundColor,
      elevation: 2,
      shape: StadiumBorder(
        side: BorderSide(
          color: stylusOnly
              ? colorScheme.primary
              : colorScheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('stylus_only_toggle'),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                stylusOnly ? Icons.edit : Icons.touch_app,
                size: 16,
                color: foregroundColor,
              ),
              const SizedBox(width: 6),
              Text(
                'Solo lápiz',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: foregroundColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
