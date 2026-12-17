import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../theme/app_theme.dart';

/// 使用 Flutter Canvas 动态绘制高颜值气泡胶囊 Marker（价格 + LIVE 红点 / 蓝色脉冲 "You"）
class MapMarkerHelper {
  static final Map<String, BitmapDescriptor> _cache = {};

  /// 绘制「价格 + LIVE 点」白底圆角胶囊 Marker
  static Future<BitmapDescriptor> createPricePillMarker({
    required double price,
    required bool isSupply,
  }) async {
    final priceText = price == price.roundToDouble()
        ? '\$${price.toInt()}'
        : '\$${price.toStringAsFixed(1)}';
    final cacheKey = '${isSupply ? 'S' : 'T'}_$priceText';
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    const double scale = 2.6;
    const double height = 38.0;
    const double pointerH = 7.0;
    const double padH = 12.0;

    final textPainter = TextPainter(
      text: TextSpan(
        text: priceText,
        style: const TextStyle(
          color: AppTheme.inkPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final double dotSize = 8.0;
    final double gap = 6.0;
    final double pillWidth = padH + dotSize + gap + textPainter.width + padH;
    final double totalW = pillWidth + 8;
    final double totalH = height + pointerH + 6;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(scale);

    final pillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(4, 2, pillWidth, height - 4),
      const Radius.circular(18),
    );

    // 柔和阴影
    canvas.drawRRect(
      pillRect.shift(const Offset(0, 3)),
      Paint()
        ..color = const Color(0x28000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    // 白底胶囊
    canvas.drawRRect(pillRect, Paint()..color = Colors.white);

    // 柔和边框
    canvas.drawRRect(
      pillRect,
      Paint()
        ..color = isSupply
            ? AppTheme.streamCoral.withValues(alpha: 0.35)
            : AppTheme.watchBlue.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // 底部小三角尖角
    final cx = totalW / 2;
    final bottomY = height - 3;
    final triPath = Path()
      ..moveTo(cx - 6, bottomY)
      ..lineTo(cx, bottomY + pointerH)
      ..lineTo(cx + 6, bottomY)
      ..close();
    canvas.drawPath(triPath, Paint()..color = Colors.white);

    // 左侧呼吸红/橙/蓝 LIVE 指示点
    final dotColor = isSupply ? AppTheme.streamCoral : AppTheme.watchBlue;
    final dotCenter = Offset(4 + padH + dotSize / 2, 2 + (height - 4) / 2);
    canvas.drawCircle(
      dotCenter,
      dotSize / 2 + 2.5,
      Paint()..color = dotColor.withValues(alpha: 0.22),
    );
    canvas.drawCircle(dotCenter, dotSize / 2, Paint()..color = dotColor);

    // 价格文字
    textPainter.paint(
      canvas,
      Offset(
        4 + padH + dotSize + gap,
        2 + ((height - 4) - textPainter.height) / 2,
      ),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (totalW * scale).ceil(),
      (totalH * scale).ceil(),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);

    final descriptor = BitmapDescriptor.bytes(
      bytes!.buffer.asUint8List(),
      imagePixelRatio: scale,
    );
    _cache[cacheKey] = descriptor;
    return descriptor;
  }

  /// 绘制「You」蓝色脉冲自身位置 Marker
  static Future<BitmapDescriptor> createSelfMarker() async {
    const cacheKey = '__self_you__';
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    const double scale = 2.6;
    const double totalW = 54.0;
    const double totalH = 60.0;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(scale);

    const center = Offset(totalW / 2, 22);

    // 外圈浅蓝光晕
    canvas.drawCircle(
      center,
      20,
      Paint()..color = AppTheme.watchBlue.withValues(alpha: 0.18),
    );
    // 白底边框圆
    canvas.drawCircle(center, 11, Paint()..color = Colors.white);
    // 蓝色实心圆点
    canvas.drawCircle(center, 7.5, Paint()..color = AppTheme.watchBlue);

    // 下方 "我" 蓝色小胶囊
    final labelPainter = TextPainter(
      text: const TextSpan(
        text: 'You',
        style: TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final badgeW = labelPainter.width + 14;
    final badgeRect = RRect.fromRectAndRadius(
      Rect.fromLTWH((totalW - badgeW) / 2, 37, badgeW, 18),
      const Radius.circular(9),
    );
    canvas.drawRRect(badgeRect, Paint()..color = AppTheme.watchBlue);
    labelPainter.paint(
      canvas,
      Offset((totalW - labelPainter.width) / 2, 37 + (18 - labelPainter.height) / 2),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (totalW * scale).ceil(),
      (totalH * scale).ceil(),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);

    final descriptor = BitmapDescriptor.bytes(
      bytes!.buffer.asUint8List(),
      imagePixelRatio: scale,
    );
    _cache[cacheKey] = descriptor;
    return descriptor;
  }
}
