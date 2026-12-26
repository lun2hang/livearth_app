import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import '../config/stripe_config.dart';
import '../models/stripe_model.dart';
import '../main.dart';
import '../l10n/app_lang.dart';

class StripePaymentResult {
  final bool success;
  final bool canceled;
  final String? message;

  const StripePaymentResult({
    required this.success,
    this.canceled = false,
    this.message,
  });
}

/// 封装 flutter_stripe 原生 PaymentSheet 的初始化、绑卡与预订预授权流程
class StripePaymentService {
  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    if (kIsWeb) return;
    if (!Platform.isIOS && !Platform.isAndroid) return;

    try {
      Stripe.publishableKey = StripeConfig.publishableKey;
      Stripe.urlScheme = 'livearth';
      await Stripe.instance.applySettings();
      _initialized = true;
      debugPrint('✅ [Stripe] SDK 初始化成功');
    } catch (e) {
      debugPrint('⚠️ [Stripe] SDK 初始化异常: $e');
    }
  }

  /// 消费者绑定或更换支付卡 (SetupIntent + PaymentSheet + 后端同步默认卡)
  static Future<StripePaymentResult> setupPaymentCard() async {
    await init();

    final setupRes = await MockAPI.createStripeSetupIntent();
    if (setupRes == null || setupRes.clientSecret.isEmpty) {
      return StripePaymentResult(
        success: false,
        message: AppLang.tr('获取绑卡凭证失败，请检查网络连接', 'Failed to initialize card setup. Check your connection.'),
      );
    }

    // 后端在无真实 Stripe Key 时返回 mock secret 的兼容分支
    if (setupRes.clientSecret.startsWith('seti_mock_')) {
      await MockAPI.syncStripePaymentMethods();
      return StripePaymentResult(success: true, message: AppLang.tr('模拟绑卡成功', 'Mock card saved'));
    }

    try {
      await Stripe.instance.initPaymentSheet(
        paymentSheetParameters: SetupPaymentSheetParameters(
          setupIntentClientSecret: setupRes.clientSecret,
          customerEphemeralKeySecret: setupRes.ephemeralKey,
          customerId: setupRes.customerId,
          merchantDisplayName: 'LocalEyes',
          returnURL: 'livearth://stripe-redirect',
          style: ThemeMode.light,
        ),
      );

      await Stripe.instance.presentPaymentSheet();

      // 绑卡成功后同步到后端，更新 default_payment_method_id 与卡尾号
      final synced = await MockAPI.syncStripePaymentMethods();
      if (!synced) {
        return StripePaymentResult(
          success: true,
          message: AppLang.tr('绑卡成功，状态同步稍后自动生效', 'Card saved. Syncing status shortly.'),
        );
      }

      return StripePaymentResult(success: true, message: AppLang.tr('支付卡绑定成功', 'Payment card saved'));
    } on StripeException catch (e) {
      if (e.error.code == FailureCode.Canceled) {
        return StripePaymentResult(
          success: false,
          canceled: true,
          message: AppLang.tr('已取消绑卡', 'Card setup canceled'),
        );
      }
      return StripePaymentResult(
        success: false,
        message: e.error.localizedMessage ?? AppLang.tr('绑卡失败，请检查卡片信息', 'Failed to save card. Check your card details.'),
      );
    } catch (e) {
      return StripePaymentResult(success: false, message: AppLang.tr('绑卡异常: $e', 'Card setup error: $e'));
    }
  }
}
