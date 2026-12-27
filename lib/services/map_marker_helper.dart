import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../theme/app_theme.dart';

/// 验看任务品类视觉元数据（Apartment / Used Car / On-Site）
class TaskCategoryMeta {
  final String key;
  final String label;
  final IconData icon;
  final Color color;
  final Color lightBg;
  final Color lightBgEnd;

  const TaskCategoryMeta({
    required this.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.lightBg,
    required this.lightBgEnd,
  });

  static const housing = TaskCategoryMeta(
    key: 'housing',
    label: 'Apartment',
    icon: Icons.apartment_rounded,
    color: AppTheme.inkPrimary,
    lightBg: Color(0xFFF3F2EE),
    lightBgEnd: Color(0xFFE7E5DF),
  );

  static const vehicle = TaskCategoryMeta(
    key: 'vehicle',
    label: 'Used Car',
    icon: Icons.directions_car_rounded,
    color: AppTheme.inkPrimary,
    lightBg: Color(0xFFF3F2EE),
    lightBgEnd: Color(0xFFE7E5DF),
  );

  static const onsite = TaskCategoryMeta(
    key: 'onsite',
    label: 'On-Site',
    icon: Icons.where_to_vote_rounded,
    color: AppTheme.inkPrimary,
    lightBg: Color(0xFFF3F2EE),
    lightBgEnd: Color(0xFFE7E5DF),
  );

  static TaskCategoryMeta resolve(
    String title,
    String? description, {
    String? category,
  }) {
    switch (category) {
      case 'housing':
        return housing;
      case 'vehicle':
        return vehicle;
      case 'onsite':
        return onsite;
    }
    final desc = (description ?? '').toLowerCase();
    final combined = '${title.toLowerCase()} $desc';
    if (desc.contains('[apartment') ||
        combined.contains('apt') ||
        combined.contains('apartment') ||
        combined.contains('house') ||
        combined.contains('room') ||
        combined.contains('rent') ||
        combined.contains('房')) {
      return housing;
    }
    if (desc.contains('[used car') ||
        combined.contains('car') ||
        combined.contains('vehicle') ||
        combined.contains('civic') ||
        combined.contains('toyota') ||
        combined.contains('tesla') ||
        combined.contains('bmw') ||
        combined.contains('vin') ||
        combined.contains('车')) {
      return vehicle;
    }
    return onsite;
  }
}

/// 使用 Flutter Canvas 动态绘制高颜值气泡胶囊 Marker（品类图标 + 标题 + 日期 + 价格 / 蓝色脉冲 "You"）
class MapMarkerHelper {
  static final Map<String, BitmapDescriptor> _cache = {};

  /// 绘制极简 Airbnb 风格紧凑任务胶囊：[品类图标 + 价格]
  static Future<BitmapDescriptor> createTaskBubbleMarker({
    required String title,
    required String dateText,
    required double price,
    required TaskCategoryMeta category,
  }) async {
    final priceText = price == price.roundToDouble()
        ? '\$${price.toInt()}'
        : '\$${price.toStringAsFixed(1)}';
    final cacheKey = 'COMPACT_${category.key}_$priceText';
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    const double scale = 2.6;
    const double pillH = 32.0;
    const double pointerH = 5.5;
    const double outerPadX = 4.0;
    const double outerPadTop = 2.0;
    const double padLeft = 9.0;
    const double padRight = 10.0;
    const double iconSize = 14.0;
    const double gap = 5.0;

    final pricePainter = TextPainter(
      text: TextSpan(
        text: priceText,
        style: const TextStyle(
          color: AppTheme.primary,
          fontSize: 13.0,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    final double pillW = padLeft + iconSize + gap + pricePainter.width + padRight;
    final double totalW = pillW + outerPadX * 2;
    final double totalH = outerPadTop + pillH + pointerH + 4.0;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(scale);

    final pillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(outerPadX, outerPadTop, pillW, pillH),
      const Radius.circular(16),
    );

    // 柔和阴影
    canvas.drawRRect(
      pillRect.shift(const Offset(0, 2.5)),
      Paint()
        ..color = const Color(0x30000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0),
    );

    // 白底圆角胶囊
    canvas.drawRRect(pillRect, Paint()..color = Colors.white);

    // 柔和描边
    canvas.drawRRect(
      pillRect,
      Paint()
        ..color = AppTheme.cardBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // 底部小三角尖角
    final cx = totalW / 2;
    final bottomY = outerPadTop + pillH - 1.0;
    final triPath = Path()
      ..moveTo(cx - 5.5, bottomY)
      ..lineTo(cx, bottomY + pointerH)
      ..lineTo(cx + 5.5, bottomY)
      ..close();
    canvas.drawPath(triPath, Paint()..color = Colors.white);

    // 左侧品类小图标
    final iconPainter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(category.icon.codePoint),
        style: TextStyle(
          fontSize: iconSize,
          fontFamily: category.icon.fontFamily,
          package: category.icon.fontPackage,
          color: AppTheme.inkPrimary,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    iconPainter.paint(
      canvas,
      Offset(
        outerPadX + padLeft,
        outerPadTop + (pillH - iconPainter.height) / 2,
      ),
    );

    // 右侧品牌钴蓝价格
    pricePainter.paint(
      canvas,
      Offset(
        outerPadX + padLeft + iconSize + gap,
        outerPadTop + (pillH - pricePainter.height) / 2,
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

    canvas.drawCircle(
      center,
      20,
      Paint()..color = AppTheme.watchBlue.withValues(alpha: 0.18),
    );
    canvas.drawCircle(center, 11, Paint()..color = Colors.white);
    canvas.drawCircle(center, 7.5, Paint()..color = AppTheme.watchBlue);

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
