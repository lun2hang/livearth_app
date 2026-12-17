import 'package:flutter/material.dart';

/// Scheme 2: Fresh Lifestyle Editorial / Playful Bento 视觉设计系统
class AppTheme {
  // 基础画布与卡片色
  static const Color canvasBg = Color(0xFFF7F6F2);
  static const Color cardBg = Colors.white;
  static const Color cardBorder = Color(0xFFEEECE6);

  // 角色主题色（高饱和多巴胺）
  static const Color watchBlue = Color(0xFF2563EB);
  static const Color watchBlueLight = Color(0xFF3B82F6);
  static const Color streamCoral = Color(0xFFFF5A36);
  static const Color streamCoralLight = Color(0xFFFF7A59);

  // 状态与语义色
  static const Color liveRed = Color(0xFFFF3B5C);
  static const Color successGreen = Color(0xFF10B981);
  static const Color inkPrimary = Color(0xFF18181B);
  static const Color inkSecondary = Color(0xFF71717A);
  static const Color inkMuted = Color(0xFFA1A1AA);

  static Color rolePrimary(bool isConsumer) => isConsumer ? watchBlue : streamCoral;

  static LinearGradient roleGradient(bool isConsumer) => LinearGradient(
        colors: isConsumer
            ? const [watchBlue, watchBlueLight]
            : const [streamCoral, streamCoralLight],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  static List<BoxShadow> softCardShadow = const [
    BoxShadow(
      color: Color(0x0D000000),
      blurRadius: 16,
      offset: Offset(0, 6),
    ),
  ];

  static List<BoxShadow> floatingDockShadow = const [
    BoxShadow(
      color: Color(0x1A000000),
      blurRadius: 24,
      offset: Offset(0, 8),
    ),
  ];

  /// 清新马卡龙社区风 Google Maps 自定义 JSON 样式（隐藏杂乱商铺 POI，保留清新道路、浅蓝水系与嫩绿公园）
  static const String pastelMapStyle = '''
[
  {"elementType": "geometry", "stylers": [{"color": "#f6f5f0"}]},
  {"elementType": "labels.icon", "stylers": [{"visibility": "off"}]},
  {"elementType": "labels.text.fill", "stylers": [{"color": "#7b818c"}]},
  {"elementType": "labels.text.stroke", "stylers": [{"color": "#ffffff"}, {"weight": 2}]},
  {"featureType": "poi.business", "stylers": [{"visibility": "off"}]},
  {"featureType": "poi.government", "stylers": [{"visibility": "off"}]},
  {"featureType": "poi.medical", "stylers": [{"visibility": "off"}]},
  {"featureType": "poi.school", "stylers": [{"visibility": "off"}]},
  {"featureType": "poi.park", "elementType": "geometry", "stylers": [{"color": "#d8f0dc"}]},
  {"featureType": "poi.park", "elementType": "labels.text.fill", "stylers": [{"color": "#5f8c67"}]},
  {"featureType": "road", "elementType": "geometry", "stylers": [{"color": "#ffffff"}]},
  {"featureType": "road.arterial", "elementType": "geometry", "stylers": [{"color": "#ffffff"}]},
  {"featureType": "road.highway", "elementType": "geometry", "stylers": [{"color": "#fdecc8"}]},
  {"featureType": "road.highway", "elementType": "geometry.stroke", "stylers": [{"color": "#f7d99c"}]},
  {"featureType": "transit", "stylers": [{"visibility": "off"}]},
  {"featureType": "water", "elementType": "geometry", "stylers": [{"color": "#c9e6ff"}]},
  {"featureType": "water", "elementType": "labels.text.fill", "stylers": [{"color": "#5e92c2"}]}
]
''';

  static ThemeData buildTheme() {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: watchBlue,
        surface: cardBg,
      ),
      scaffoldBackgroundColor: canvasBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: cardBg,
        surfaceTintColor: cardBg,
        foregroundColor: inkPrimary,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: inkPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
