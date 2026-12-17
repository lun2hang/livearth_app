import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 全局多语言状态管理（支持中文 / English 实时热切换 + 本地持久化）
class AppLang {
  static const String _storageKey = 'app_language';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static final ValueNotifier<Locale> localeNotifier = ValueNotifier<Locale>(
    const Locale('zh'),
  );

  static Locale get currentLocale => localeNotifier.value;
  static String get languageCode => localeNotifier.value.languageCode;
  static bool get isEnglish => localeNotifier.value.languageCode == 'en';

  /// 启动时读取用户已保存的语言偏好
  static Future<void> init() async {
    try {
      final saved = await _storage.read(key: _storageKey);
      if (saved == 'en') {
        localeNotifier.value = const Locale('en');
      } else if (saved == 'zh') {
        localeNotifier.value = const Locale('zh');
      }
    } catch (_) {}
  }

  /// 切换语言（'zh' 或 'en'）并持久化
  static Future<void> setLanguage(String code) async {
    final normalized = code == 'en' ? 'en' : 'zh';
    if (localeNotifier.value.languageCode != normalized) {
      localeNotifier.value = Locale(normalized);
    }
    try {
      await _storage.write(key: _storageKey, value: normalized);
    } catch (_) {}
  }

  /// 静态翻译（适用于无 BuildContext 的 Service / Model / 回调）
  static String tr(String zh, String en) => isEnglish ? en : zh;

  /// 统一订单状态文案
  static String orderStatusText(String status) {
    switch (status) {
      case 'pending_auth':
        return tr('待预授权', 'Pending Auth');
      case 'created':
        return tr('已创建', 'Created');
      case 'matched':
        return tr('已匹配 / 待开播', 'Matched · Upcoming');
      case 'live_start':
        return tr('直播中', 'Live Now');
      case 'live_end':
        return tr('直播已结束', 'Live Ended');
      case 'pending_settlement':
        return tr('24h 冷静期 / 待结算', '24h Cooling · Pending');
      case 'completed':
        return tr('已完成结算', 'Completed');
      case 'disputed':
        return tr('申诉止付中', 'Disputed');
      case 'canceled':
        return tr('已取消', 'Canceled');
      default:
        return status;
    }
  }

  /// 简短订单状态标签（用于列表徽标）
  static String orderStatusShort(String status) {
    switch (status) {
      case 'pending_auth':
        return tr('待授权', 'Pending');
      case 'created':
        return tr('已创建', 'Created');
      case 'matched':
        return tr('待开播', 'Upcoming');
      case 'live_start':
        return tr('直播中', 'Live');
      case 'live_end':
        return tr('已结束', 'Ended');
      case 'pending_settlement':
        return tr('待结算', 'Settling');
      case 'completed':
        return tr('已完成', 'Done');
      case 'disputed':
        return tr('申诉中', 'Disputed');
      case 'canceled':
        return tr('已取消', 'Canceled');
      default:
        return status;
    }
  }

  /// 发布条目状态（Task / Supply）
  static String entryStatusText(String status) {
    switch (status) {
      case 'active':
        return tr('进行中', 'Active');
      case 'matched':
        return tr('已匹配', 'Matched');
      case 'completed':
        return tr('已完成', 'Completed');
      case 'canceled':
        return tr('已取消', 'Canceled');
      case 'expired':
        return tr('已过期', 'Expired');
      default:
        return status;
    }
  }
}

/// 注入到 MaterialApp.builder 中的响应式语言作用域
class AppLangScope extends InheritedNotifier<ValueNotifier<Locale>> {
  const AppLangScope({
    super.key,
    required ValueNotifier<Locale> notifier,
    required super.child,
  }) : super(notifier: notifier);

  static Locale of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppLangScope>();
    return scope?.notifier?.value ?? AppLang.currentLocale;
  }
}

/// 便捷扩展：任意 Widget 内调用 context.tr('中文', 'English') 即自动订阅语言变更并实时刷新
extension AppLangContext on BuildContext {
  bool get isEn => AppLangScope.of(this).languageCode == 'en';
  String tr(String zh, String en) => isEn ? en : zh;
}
