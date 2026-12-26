import 'package:flutter/material.dart';

/// Scheme 2: Fresh Lifestyle Editorial / Playful Bento 视觉设计系统
class AppTheme {
  // 基础画布与卡片色
  static const Color canvasBg = Color(0xFFF7F6F2);
  static const Color cardBg = Colors.white;
  static const Color cardBorder = Color(0xFFEEECE6);

  // 4 色语义系统（一色一义，零歧义）
  static const Color primary = Color(0xFF2563EB); // 1. 品牌主色：核心行动、选中态、价格、己方气泡
  static const Color primaryLight = Color(0xFF3B82F6);
  static const Color verified = Color(0xFF10B981); // 2. 信任/成功色：GPS 核验、已认证、实收、Join Live
  static const Color warning = Color(0xFFD97706); // 3. 托管/提醒色：24h Escrow、待设置、临近提示
  static const Color danger = Color(0xFFEF4444); // 4. 警示/错误色：报错、挂断、申诉、未读红点

  // 3 级中性墨色
  static const Color inkPrimary = Color(0xFF18181B);
  static const Color inkSecondary = Color(0xFF71717A);
  static const Color inkMuted = Color(0xFFA1A1AA);

  // 兼容别名（映射到上方 4 色语义 Token）
  static const Color watchBlue = primary;
  static const Color watchBlueLight = primaryLight;
  static const Color streamCoral = warning;
  static const Color streamCoralLight = warning;
  static const Color liveRed = danger;
  static const Color successGreen = verified;

  static Color rolePrimary(bool isConsumer) => primary;

  static LinearGradient roleGradient(bool isConsumer) => const LinearGradient(
        colors: [primary, primaryLight],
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
