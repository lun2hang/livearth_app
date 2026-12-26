import '../l10n/app_lang.dart';

class UserInfo {
  final String id;
  final String username;
  final String? nickname;
  final String? avatar;

  UserInfo({required this.id, required this.username, this.nickname, this.avatar});

  factory UserInfo.fromJson(Map<String, dynamic> json) {
    return UserInfo(
      id: json['id'] as String,
      username: json['username'] as String,
      nickname: json['nickname'] as String?,
      avatar: json['avatar'] as String?,
    );
  }
}

class OrderWithDetails {
  final int id;
  final UserInfo consumer;
  final UserInfo provider;
  final int? taskId;
  final double amount;
  final String currency;
  final int amountCents;
  final int capturedAmountCents;
  final int platformFeeCents;
  final int providerPayoutCents;
  final String status;
  final String paymentStatus;
  final String transferStatus;
  final int liveDurationSeconds;
  final String? settlementDueAt;
  final String? disputeReason;
  final String createdAt;
  final String? startTime;
  final String? itemTitle;
  final String? itemAddress;
  final String? itemDescription;
  final String? itemCategory;
  final int? durationMinutes;

  OrderWithDetails({
    required this.id,
    required this.consumer,
    required this.provider,
    this.taskId,
    required this.amount,
    this.currency = 'usd',
    this.amountCents = 0,
    this.capturedAmountCents = 0,
    this.platformFeeCents = 0,
    this.providerPayoutCents = 0,
    required this.status,
    this.paymentStatus = 'unpaid',
    this.transferStatus = 'none',
    this.liveDurationSeconds = 0,
    this.settlementDueAt,
    this.disputeReason,
    required this.createdAt,
    this.startTime,
    this.itemTitle,
    this.itemAddress,
    this.itemDescription,
    this.itemCategory,
    this.durationMinutes,
  });

  factory OrderWithDetails.fromJson(Map<String, dynamic> json) {
    final amountVal = (json['amount'] as num).toDouble();
    return OrderWithDetails(
      id: json['id'] as int,
      consumer: json['consumer'] != null
          ? UserInfo.fromJson(json['consumer'] as Map<String, dynamic>)
          : UserInfo(id: "unknown", username: AppLang.tr("未知用户", "Unknown User")),
      provider: json['provider'] != null
          ? UserInfo.fromJson(json['provider'] as Map<String, dynamic>)
          : UserInfo(id: "unknown", username: AppLang.tr("未知用户", "Unknown User")),
      taskId: json['task_id'] as int?,
      amount: amountVal,
      currency: json['currency'] as String? ?? 'usd',
      amountCents: (json['amount_cents'] as num?)?.toInt() ?? (amountVal * 100).round(),
      capturedAmountCents: (json['captured_amount_cents'] as num?)?.toInt() ?? 0,
      platformFeeCents: (json['platform_fee_cents'] as num?)?.toInt() ?? 0,
      providerPayoutCents: (json['provider_payout_cents'] as num?)?.toInt() ?? 0,
      status: json['status'] as String,
      paymentStatus: json['payment_status'] as String? ?? 'unpaid',
      transferStatus: json['transfer_status'] as String? ?? 'none',
      liveDurationSeconds: (json['live_duration_seconds'] as num?)?.toInt() ?? 0,
      settlementDueAt: json['settlement_due_at'] as String?,
      disputeReason: json['dispute_reason'] as String?,
      createdAt: json['created_at'] as String,
      startTime: json['start_time'] as String?,
      itemTitle: json['item_title'] as String?,
      itemAddress: json['item_address'] as String?,
      itemDescription: json['item_description'] as String?,
      itemCategory: json['item_category'] as String?,
      durationMinutes: (json['duration_minutes'] as num?)?.toInt(),
    );
  }
}
