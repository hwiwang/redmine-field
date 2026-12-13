import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../data/models/app_settings.dart';
import '../data/models/redmine_models.dart';

class WatermarkData {
  final String projectName;
  final String unitName;
  final String discipline;
  final String customText;
  final DateTime timestamp;

  WatermarkData({
    this.projectName = '',
    this.unitName = '',
    this.discipline = '',
    this.customText = '',
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  List<String> buildLines(AppSettings settings) {
    final lines = <String>[];
    if (settings.watermarkShowProject && projectName.trim().isNotEmpty) {
      lines.add('项目: ${projectName.trim()}');
    }
    final parts = <String>[];
    if (settings.watermarkShowUnit && unitName.trim().isNotEmpty) {
      parts.add('单元: ${unitName.trim()}');
    }
    if (settings.watermarkShowUnit && discipline.trim().isNotEmpty) {
      parts.add('专业: ${discipline.trim()}');
    }
    if (parts.isNotEmpty) {
      lines.add(parts.join('  |  '));
    }
    if (settings.watermarkShowTime) {
      lines.add('时间: ${DateFormat('yyyy-MM-dd HH:mm').format(timestamp)}');
    }
    if (customText.trim().isNotEmpty) {
      lines.add(customText.trim());
    } else if (settings.watermarkCustomText.trim().isNotEmpty) {
      lines.add(settings.watermarkCustomText.trim());
    }
    return lines;
  }
}

class PhotoProcessor {
  static const _uuid = Uuid();

  static Future<Directory> _photosDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'photos'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<String> compressPhotoFile(
    String srcPath, {
    int maxDimension = 1600,
    int quality = 82,
  }) async {
    final dir = await _photosDir();
    final outPath = p.join(dir.path, 'photo_${_uuid.v4()}.jpg');

    try {
      final result = await FlutterImageCompress.compressAndGetFile(
        srcPath,
        outPath,
        minWidth: maxDimension,
        minHeight: maxDimension,
        quality: quality,
        autoCorrectionAngle: true,
        format: CompressFormat.jpeg,
      );
      if (result != null && await File(result.path).exists()) {
        return result.path;
      }
    } catch (_) {
      // Fallback to pure Dart image decoder/encoder
    }

    final raw = await File(srcPath).readAsBytes();
    final decoded = img.decodeImage(raw);
    if (decoded == null) {
      await File(srcPath).copy(outPath);
      return outPath;
    }
    final baked = img.bakeOrientation(decoded);
    final resized = _resizePureImage(baked, maxDimension);
    final encoded = img.encodeJpg(resized, quality: quality);
    await File(outPath).writeAsBytes(encoded);
    return outPath;
  }

  static img.Image _resizePureImage(img.Image src, int maxDim) {
    if (src.width <= maxDim && src.height <= maxDim) return src;
    if (src.width >= src.height) {
      return img.copyResize(src, width: maxDim);
    }
    return img.copyResize(src, height: maxDim);
  }

  static Future<String> renderAnnotatedAndWatermarkedPhoto({
    required String srcPath,
    required List<AnnotationStroke> strokes,
    WatermarkData? watermark,
    required AppSettings settings,
  }) async {
    final rawBytes = await File(srcPath).readAsBytes();
    final codec = await ui.instantiateImageCodec(rawBytes);
    final frame = await codec.getNextFrame();
    final srcImg = frame.image;

    final maxDim = settings.photoMaxDimension;
    final scale = math.min(
      1.0,
      math.min(maxDim / srcImg.width, maxDim / srcImg.height),
    );
    final outW = math.max(1, (srcImg.width * scale).round());
    final outH = math.max(1, (srcImg.height * scale).round());

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final srcRect =
        Rect.fromLTWH(0, 0, srcImg.width.toDouble(), srcImg.height.toDouble());
    final dstRect = Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble());
    canvas.drawImageRect(srcImg, srcRect, dstRect, Paint());

    // Draw vector annotation strokes
    drawAnnotationsOnCanvas(
      canvas,
      Size(outW.toDouble(), outH.toDouble()),
      strokes,
    );

    // Draw optional Chinese/English engineering watermark
    if (watermark != null && settings.watermarkEnabled) {
      final lines = watermark.buildLines(settings);
      if (lines.isNotEmpty) {
        drawWatermarkOnCanvas(
          canvas,
          Size(outW.toDouble(), outH.toDouble()),
          lines,
        );
      }
    }

    final picture = recorder.endRecording();
    final renderedImage = await picture.toImage(outW, outH);
    final byteData =
        await renderedImage.toByteData(format: ui.ImageByteFormat.png);
    srcImg.dispose();
    renderedImage.dispose();

    if (byteData == null) {
      throw Exception('Failed to rasterize annotated photo');
    }

    final pngBytes = byteData.buffer.asUint8List();
    final dir = await _photosDir();
    final outPath = p.join(dir.path, 'edited_${_uuid.v4()}.jpg');

    try {
      final jpgBytes = await FlutterImageCompress.compressWithList(
        pngBytes,
        minWidth: outW,
        minHeight: outH,
        quality: settings.photoJpegQuality,
        format: CompressFormat.jpeg,
      );
      await File(outPath).writeAsBytes(jpgBytes);
      return outPath;
    } catch (_) {
      final decoded = img.decodePng(pngBytes);
      if (decoded == null) {
        await File(outPath).writeAsBytes(pngBytes);
      } else {
        await File(outPath)
            .writeAsBytes(img.encodeJpg(decoded, quality: settings.photoJpegQuality));
      }
      return outPath;
    }
  }

  static void drawAnnotationsOnCanvas(
    Canvas canvas,
    Size canvasSize,
    List<AnnotationStroke> strokes,
  ) {
    final minSide = math.min(canvasSize.width, canvasSize.height);
    for (final s in strokes) {
      if (s.points.length < 2) continue;
      final paint = Paint()
        ..color = Color(s.colorValue)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(3.0, minSide * s.strokeWidthFraction)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final mapped = s.points
          .map(
            (pt) => Offset(
              pt.dx * canvasSize.width,
              pt.dy * canvasSize.height,
            ),
          )
          .toList();

      switch (s.tool) {
        case AnnotationTool.freehand:
          final path = Path()..moveTo(mapped.first.dx, mapped.first.dy);
          for (var i = 1; i < mapped.length; i++) {
            path.lineTo(mapped[i].dx, mapped[i].dy);
          }
          canvas.drawPath(path, paint);
        case AnnotationTool.rect:
          final rect = Rect.fromPoints(mapped.first, mapped.last);
          canvas.drawRect(rect, paint);
        case AnnotationTool.circle:
          final rect = Rect.fromPoints(mapped.first, mapped.last);
          canvas.drawOval(rect, paint);
        case AnnotationTool.arrow:
          final start = mapped.first;
          final end = mapped.last;
          canvas.drawLine(start, end, paint);
          final angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
          final headLen = math.max(18.0, paint.strokeWidth * 4.2);
          final p1 = Offset(
            end.dx - headLen * math.cos(angle - math.pi / 6),
            end.dy - headLen * math.sin(angle - math.pi / 6),
          );
          final p2 = Offset(
            end.dx - headLen * math.cos(angle + math.pi / 6),
            end.dy - headLen * math.sin(angle + math.pi / 6),
          );
          final headPaint = Paint()
            ..color = Color(s.colorValue)
            ..style = PaintingStyle.fill;
          final arrowHead = Path()
            ..moveTo(end.dx, end.dy)
            ..lineTo(p1.dx, p1.dy)
            ..lineTo(p2.dx, p2.dy)
            ..close();
          canvas.drawPath(arrowHead, headPaint);
      }
    }
  }

  static void drawWatermarkOnCanvas(
    Canvas canvas,
    Size canvasSize,
    List<String> lines,
  ) {
    final fontSize = math.max(14.0, canvasSize.width * 0.022);
    final textPainter = TextPainter(
      text: TextSpan(
        text: lines.join('\n'),
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          height: 1.35,
          shadows: const [
            Shadow(color: Colors.black54, blurRadius: 3, offset: Offset(1, 1)),
          ],
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    );
    textPainter.layout(maxWidth: canvasSize.width * 0.86);

    final padH = fontSize * 0.7;
    final padV = fontSize * 0.5;
    final margin = math.max(12.0, canvasSize.width * 0.02);
    final boxRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        margin,
        canvasSize.height - textPainter.height - padV * 2 - margin,
        textPainter.width + padH * 2,
        textPainter.height + padV * 2,
      ),
      const Radius.circular(8),
    );

    canvas.drawRRect(
      boxRect,
      Paint()..color = const Color(0xA60F172A),
    );
    textPainter.paint(
      canvas,
      Offset(boxRect.left + padH, boxRect.top + padV),
    );
  }

  static Future<Uint8List> readBytesSafe(String path) async {
    return File(path).readAsBytes();
  }
}
