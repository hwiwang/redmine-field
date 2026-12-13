import 'dart:ui' as ui;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/models/redmine_models.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';
import '../../services/local_file_store.dart';
import '../../services/photo_processor.dart';
import '../widgets/local_photo_image.dart';

class PhotoAnnotateScreen extends ConsumerStatefulWidget {
  final String imagePath;
  final String projectName;
  final String unitName;
  final String discipline;

  const PhotoAnnotateScreen({
    super.key,
    required this.imagePath,
    this.projectName = '',
    this.unitName = '',
    this.discipline = '',
  });

  @override
  ConsumerState<PhotoAnnotateScreen> createState() =>
      _PhotoAnnotateScreenState();
}

class _PhotoAnnotateScreenState extends ConsumerState<PhotoAnnotateScreen> {
  final List<AnnotationStroke> _strokes = [];
  AnnotationStroke? _activeStroke;
  AnnotationTool _tool = AnnotationTool.circle;
  bool _watermarkEnabled = false;
  bool _saving = false;
  Size? _imageSize;

  @override
  void initState() {
    super.initState();
    _watermarkEnabled = ref.read(appSettingsProvider).watermarkEnabled;
    _probeImageSize();
  }

  Future<void> _probeImageSize() async {
    final bytes = await LocalFileStore.readBytes(widget.imagePath);
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    if (mounted) {
      setState(() {
        _imageSize =
            Size(frame.image.width.toDouble(), frame.image.height.toDouble());
      });
    }
    frame.image.dispose();
  }

  Offset _toNormalized(Offset localPos, Size boxSize) {
    return Offset(
      (localPos.dx / boxSize.width).clamp(0.0, 1.0),
      (localPos.dy / boxSize.height).clamp(0.0, 1.0),
    );
  }

  Future<void> _save() async {
    final s = AppStrings.of(context);
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final settings = ref
          .read(appSettingsProvider)
          .copyWith(watermarkEnabled: _watermarkEnabled);
      if (_strokes.isEmpty && !_watermarkEnabled) {
        if (mounted) Navigator.of(context).pop(widget.imagePath);
        return;
      }
      final outPath = await PhotoProcessor.renderAnnotatedAndWatermarkedPhoto(
        srcPath: widget.imagePath,
        strokes: _strokes,
        watermark: WatermarkData(
          projectName: widget.projectName,
          unitName: widget.unitName,
          discipline: widget.discipline,
        ),
        settings: settings,
      );
      if (mounted) Navigator.of(context).pop(outPath);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${s.saveAnnotationErrorPrefix}$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final settings = ref
        .watch(appSettingsProvider)
        .copyWith(watermarkEnabled: _watermarkEnabled);
    final wmLines = _watermarkEnabled
        ? WatermarkData(
            projectName: widget.projectName,
            unitName: widget.unitName,
            discipline: widget.discipline,
          ).buildLines(settings)
        : const <String>[];

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(s.annotateScreenTitle),
        actions: [
          IconButton(
            tooltip: s.undoStrokeTooltip,
            onPressed: _strokes.isEmpty
                ? null
                : () => setState(() => _strokes.removeLast()),
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: s.clearStrokesTooltip,
            onPressed:
                _strokes.isEmpty ? null : () => setState(() => _strokes.clear()),
            icon: const Icon(Icons.delete_outline),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(s.done),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: _imageSize == null
                  ? const CircularProgressIndicator(color: Colors.white)
                  : AspectRatio(
                      aspectRatio: _imageSize!.width / _imageSize!.height,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final size = Size(
                            constraints.maxWidth,
                            constraints.maxHeight,
                          );
                          return GestureDetector(
                            onPanStart: (d) {
                              final norm = _toNormalized(d.localPosition, size);
                              setState(() {
                                _activeStroke = AnnotationStroke(
                                  tool: _tool,
                                  points: [norm, norm],
                                );
                              });
                            },
                            onPanUpdate: (d) {
                              final active = _activeStroke;
                              if (active == null) return;
                              final norm = _toNormalized(d.localPosition, size);
                              setState(() {
                                if (_tool == AnnotationTool.freehand) {
                                  _activeStroke = AnnotationStroke(
                                    tool: active.tool,
                                    points: [...active.points, norm],
                                  );
                                } else {
                                  _activeStroke = AnnotationStroke(
                                    tool: active.tool,
                                    points: [active.points.first, norm],
                                  );
                                }
                              });
                            },
                            onPanEnd: (_) {
                              final active = _activeStroke;
                              if (active != null) {
                                setState(() {
                                  _strokes.add(active);
                                  _activeStroke = null;
                                });
                              }
                            },
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                LocalPhotoImage(
                                  path: widget.imagePath,
                                  fit: BoxFit.fill,
                                ),
                                CustomPaint(
                                  painter: _AnnotatePainter(
                                    strokes: [
                                      ..._strokes,
                                      ?_activeStroke,
                                    ],
                                    watermarkLines: wmLines,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ),
          Container(
            color: const Color(0xFF0F172A),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _ToolChip(
                        icon: Icons.circle_outlined,
                        label: s.toolCircle,
                        selected: _tool == AnnotationTool.circle,
                        onTap: () => setState(() => _tool = AnnotationTool.circle),
                      ),
                      _ToolChip(
                        icon: Icons.crop_square,
                        label: s.toolRect,
                        selected: _tool == AnnotationTool.rect,
                        onTap: () => setState(() => _tool = AnnotationTool.rect),
                      ),
                      _ToolChip(
                        icon: Icons.north_east,
                        label: s.toolArrow,
                        selected: _tool == AnnotationTool.arrow,
                        onTap: () => setState(() => _tool = AnnotationTool.arrow),
                      ),
                      _ToolChip(
                        icon: Icons.gesture,
                        label: s.toolFreehand,
                        selected: _tool == AnnotationTool.freehand,
                        onTap: () =>
                            setState(() => _tool = AnnotationTool.freehand),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          s.overlayWatermarkToggle,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Switch(
                        value: _watermarkEnabled,
                        onChanged: (v) => setState(() => _watermarkEnabled = v),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ToolChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFEF4444) : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnnotatePainter extends CustomPainter {
  final List<AnnotationStroke> strokes;
  final List<String> watermarkLines;

  _AnnotatePainter({
    required this.strokes,
    required this.watermarkLines,
  });

  @override
  void paint(Canvas canvas, Size size) {
    PhotoProcessor.drawAnnotationsOnCanvas(canvas, size, strokes);
    if (watermarkLines.isNotEmpty) {
      PhotoProcessor.drawWatermarkOnCanvas(canvas, size, watermarkLines);
    }
  }

  @override
  bool shouldRepaint(covariant _AnnotatePainter oldDelegate) => true;
}
