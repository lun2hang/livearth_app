/// Stripe 状态及响应数据模型

class StripeStatusResponse {
  final bool hasCustomerId;
  final bool hasPaymentMethod;
  final String? cardBrand;
  final String? cardLast4;
  final bool hasConnectAccount;
  final bool stripeConnectOnboarded;
  final String? stripeCustomerId;
  final String? stripeConnectId;

  StripeStatusResponse({
    required this.hasCustomerId,
    this.hasPaymentMethod = false,
    this.cardBrand,
    this.cardLast4,
    required this.hasConnectAccount,
    required this.stripeConnectOnboarded,
    this.stripeCustomerId,
    this.stripeConnectId,
  });

  factory StripeStatusResponse.fromJson(Map<String, dynamic> json) {
    return StripeStatusResponse(
      hasCustomerId: json['has_customer_id'] ?? false,
      hasPaymentMethod: json['has_payment_method'] ?? false,
      cardBrand: json['card_brand'],
      cardLast4: json['card_last4'],
      hasConnectAccount: json['has_connect_account'] ?? false,
      stripeConnectOnboarded: json['stripe_connect_onboarded'] ?? false,
      stripeCustomerId: json['stripe_customer_id'],
      stripeConnectId: json['stripe_connect_id'],
    );
  }

  String? get formattedCard {
    if (!hasPaymentMethod || cardLast4 == null || cardLast4!.isEmpty) return null;
    final brand = (cardBrand ?? 'CARD').toUpperCase();
    return '$brand •••• $cardLast4';
  }
}

class SetupIntentResponse {
  final String clientSecret;
  final String customerId;
  final String ephemeralKey;

  SetupIntentResponse({
    required this.clientSecret,
    required this.customerId,
    required this.ephemeralKey,
  });

  factory SetupIntentResponse.fromJson(Map<String, dynamic> json) {
    return SetupIntentResponse(
      clientSecret: json['client_secret'] ?? '',
      customerId: json['customer_id'] ?? '',
      ephemeralKey: json['ephemeral_key'] ?? '',
    );
  }
}

class ConnectAccountLinkResponse {
  final String url;
  final String accountId;

  ConnectAccountLinkResponse({
    required this.url,
    required this.accountId,
  });

  factory ConnectAccountLinkResponse.fromJson(Map<String, dynamic> json) {
    return ConnectAccountLinkResponse(
      url: json['url'] ?? '',
      accountId: json['account_id'] ?? '',
    );
  }
}

class BookSupplyResponse {
  final bool success;
  final bool requiresPaymentSheet;
  final int? orderId;
  final String? clientSecret;
  final String? ephemeralKey;
  final String? customerId;
  final int amountCents;
  final String currency;
  final String? errorMessage;

  BookSupplyResponse({
    required this.success,
    this.requiresPaymentSheet = false,
    this.orderId,
    this.clientSecret,
    this.ephemeralKey,
    this.customerId,
    this.amountCents = 0,
    this.currency = 'usd',
    this.errorMessage,
  });

  factory BookSupplyResponse.fromJson(Map<String, dynamic> json) {
    return BookSupplyResponse(
      success: true,
      requiresPaymentSheet: json['requires_payment_sheet'] == true,
      orderId: json['order_id'] as int?,
      clientSecret: json['client_secret'] as String?,
      ephemeralKey: json['ephemeral_key'] as String?,
      customerId: json['customer_id'] as String?,
      amountCents: (json['amount_cents'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'usd',
    );
  }
}

class CancelPreviewResponse {
  final bool canCancel;
  final bool isConsumer;
  final int penaltyCents;
  final double penaltyAmount;
  final String currency;
  final String ruleCode;
  final String message;

  CancelPreviewResponse({
    required this.canCancel,
    required this.isConsumer,
    required this.penaltyCents,
    required this.penaltyAmount,
    this.currency = 'usd',
    required this.ruleCode,
    required this.message,
  });

  factory CancelPreviewResponse.fromJson(Map<String, dynamic> json) {
    return CancelPreviewResponse(
      canCancel: json['can_cancel'] ?? false,
      isConsumer: json['is_consumer'] ?? true,
      penaltyCents: (json['penalty_cents'] as num?)?.toInt() ?? 0,
      penaltyAmount: (json['penalty_amount'] as num?)?.toDouble() ?? 0.0,
      currency: json['currency'] as String? ?? 'usd',
      ruleCode: json['rule_code'] as String? ?? '',
      message: json['message'] as String? ?? '',
    );
  }
}
