// Draws the app icon, the launch logo and the Google Play graphics.
//
//   flutter test tool/make_brand_images.dart
//   dart run flutter_launcher_icons
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:chessdna/theme/app_colors.dart';
import 'package:chessdna/theme/app_theme.dart';
import 'package:chessdna/widgets/chess_piece.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const Color _white = Color(0xFFFBFCF5);

/// A pawn whose body is a double helix, on a field of 100 by 100.
void paintPawn(Canvas canvas) {
  const top = 43.0, height = 36.0, width = 6.6, steps = 160;
  double x(double t, int side) =>
      50 + side * (10 + 8 * t) * math.cos(t * 2 * math.pi);
  Path strand(int side, [double from = 0, double to = 1]) {
    final path = Path();
    for (int i = (from * steps).round(); i <= (to * steps).round(); i++) {
      final t = i / steps;
      i == (from * steps).round()
          ? path.moveTo(x(t, side), top + height * t)
          : path.lineTo(x(t, side), top + height * t);
    }
    return path;
  }

  void line(Path path, Color color, double width) => canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = width);

  for (final t in const [.42, .58, .93]) {
    line(
        Path()
          ..moveTo(x(t, 1), top + height * t)
          ..lineTo(x(t, -1), top + height * t),
        AppColors.greenLight,
        3.6);
  }
  line(strand(1), _white, width);
  line(strand(-1), AppColors.yellow, width);
  // At each crossing one strand passes in front, with a gap around it.
  line(strand(1, .17, .33), AppColors.green, width + 5);
  line(strand(1, .13, .37), _white, width);
  line(strand(-1, .67, .83), AppColors.green, width + 5);
  line(strand(-1, .63, .87), AppColors.yellow, width);

  final fill = Paint()..color = _white;
  canvas
    ..drawCircle(const Offset(50, 24), 13, fill)
    ..drawRect(const Rect.fromLTRB(34, 37, 66, 44), fill)
    ..drawRect(const Rect.fromLTRB(25, 79, 75, 88), fill);
}

/// The pawn centred at [scale] of [size].
void _icon(Canvas canvas, double size,
    {double scale = 1, bool ground = true, double radius = 0}) {
  if (ground) {
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Offset.zero & Size.square(size), Radius.circular(radius)),
        Paint()..color = AppColors.green);
  }
  canvas
    ..save()
    ..translate(size * (1 - scale) / 2, size * (1 - scale) / 2)
    ..scale(size * scale / 100);
  paintPawn(canvas);
  canvas.restore();
}

TextPainter _line(String text, TextStyle style) => TextPainter(
    text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr)
  ..layout();

/// The board on the left with the pawn on it, the question on the right.
void _feature(Canvas canvas, List<String> question) {
  const width = 1024.0, height = 500.0, square = 100.0, left = 440.0;
  canvas.drawRect(const Rect.fromLTWH(0, 0, width, height),
      Paint()..color = AppColors.green);
  const SquaresPainter(columns: 4, rows: 5)
      .paint(canvas, const Size(square * 4, height));
  canvas
    ..drawRect(const Rect.fromLTWH(square, square, square * 2, square * 3),
        Paint()..color = AppColors.green)
    ..save()
    ..translate(square * 2 - 50 * 3.1, height / 2 - 49.5 * 3.1)
    ..scale(3.1);
  paintPawn(canvas);
  canvas.restore();

  // As large as the longer line allows.
  TextStyle style(double size) =>
      AppText.display(size, weight: 900, height: 1, color: AppColors.onGreen);
  final widest =
      question.map((l) => _line(l, style(100)).width).reduce(math.max);
  final size = 100 * (width - left - 36) / widest;
  final name = _line(
      'ChessDNA', AppText.display(46, color: AppColors.yellow, height: 1));
  final leading = size * .96;
  var y = (height - name.height - 22 - leading * question.length) / 2;
  name.paint(canvas, Offset(left, y));
  y += name.height + 22;
  for (final text in question) {
    _line(text, style(size)).paint(canvas, Offset(left, y));
    y += leading;
  }
}

Future<void> _save(
    String file, int width, int height, void Function(Canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  await File(file).writeAsBytes(data!.buffer.asUint8List());
}

void main() {
  testWidgets('draws the images', (tester) async {
    await tester.runAsync(() async {
      for (final (family, file) in const [
        (AppText.bodyFamily, 'SofiaSans'),
        (AppText.displayFamily, 'SofiaSansCondensed'),
      ]) {
        await (FontLoader(family)
              ..addFont(rootBundle.load('assets/fonts/$file.ttf')))
            .load();
      }

      await _save('assets/icon.png', 1024, 1024,
          (c) => _icon(c, 1024, radius: 1024 * .22));
      await _save(
          'assets/icon/icon_full.png', 1024, 1024, (c) => _icon(c, 1024));
      // Launchers cut the outer third of this one off.
      await _save('assets/icon/icon_foreground.png', 1024, 1024,
          (c) => _icon(c, 1024, scale: .667, ground: false));

      for (final (density, size) in const [
        ('mdpi', 96),
        ('hdpi', 144),
        ('xhdpi', 192),
        ('xxhdpi', 288),
        ('xxxhdpi', 384),
      ]) {
        await _save(
            'android/app/src/main/res/drawable-$density/launch_logo.png',
            size,
            size,
            (c) => _icon(c, size.toDouble(), ground: false));
      }

      for (final (locale, question) in const [
        ('en-US', ['Which grandmaster', 'do you play like?']),
        ('tr-TR', ['Hangi büyükusta', 'gibi oynuyorsun?']),
      ]) {
        final dir = 'fastlane/metadata/android/$locale/images';
        await _save('$dir/icon.png', 512, 512, (c) => _icon(c, 512));
        await _save(
            '$dir/featureGraphic.png', 1024, 500, (c) => _feature(c, question));
      }
    });
  });
}
