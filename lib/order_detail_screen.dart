import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'models/order.dart';
import 'main.dart'; // 导入 MockAPI
import 'user_profile_screen.dart';
import 'call_screen.dart';
import 'chat_screen.dart';
import 'l10n/app_lang.dart';

class OrderDetailScreen extends StatefulWidget {
  final OrderWithDetails order;

  const OrderDetailScreen({super.key, required this.order});

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  bool _isLoading = false;
  String? _currentUserId;
  late OrderWithDetails _order = widget.order;

  bool get _isConsumer => _currentUserId != null && _currentUserId == _order.consumer.id;

  @override
  void initState() {
    super.initState();
    _loadCurrentUser();
    _fetchDetail();
  }

  Future<void> _fetchDetail() async {
    final detailedOrder = await MockAPI.fetchOrderDetail(_order.id);
    if (detailedOrder != null && mounted) {
      setState(() {
        _order = detailedOrder;
      });
    }
  }

  Future<void> _loadCurrentUser() async {
    const storage = FlutterSecureStorage();
    final uid = await storage.read(key: 'user_id');
    if (mounted) setState(() => _currentUserId = uid);
  }

  Future<void> _handleCancel() async {
    setState(() => _isLoading = true);
    final preview = await MockAPI.fetchCancelPreview(_order.id);
    if (!mounted) return;
    setState(() => _isLoading = false);

    final String warningText = preview?.message.isNotEmpty == true
        ? preview!.message
        : context.tr('取消后无法恢复，您确定要取消这个订单吗？', 'This cannot be undone. Are you sure you want to cancel this order?');

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('确认取消订单', 'Cancel Order')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.warning_amber_rounded, size: 48, color: Colors.orange),
            const SizedBox(height: 12),
            Text(warningText, textAlign: TextAlign.center, style: const TextStyle(height: 1.4)),
          ],
        ),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ctx.tr('再想想', 'Keep')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(ctx.tr('确定取消', 'Confirm Cancel')),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isLoading = true);
    final (success, data, errMsg) = await MockAPI.cancelEntryDetailed(_order.id, 'order');
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      final penalty = (data?['penalty_amount'] as num?)?.toDouble() ?? 0.0;
      final tip = penalty > 0
          ? context.tr(
              '订单已取消，已扣除 \$${penalty.toStringAsFixed(2)} USD 违约金赔付给供给者',
              'Order canceled. \$${penalty.toStringAsFixed(2)} USD cancellation fee paid to host.',
            )
          : context.tr('订单已取消，冻结资金已释放', 'Order canceled. Pre-authorized funds released.');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tip)));
      Navigator.pop(context, true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errMsg ?? context.tr('取消失败，请重试', 'Cancellation failed. Please retry.')), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _handleConfirmCompletion() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('确认服务完成并付款', 'Confirm Completion & Pay')),
        content: Text(
          ctx.tr(
            '确认后将立即从您的预授权额度中扣款 \$${_order.amount.toStringAsFixed(2)} USD，并结算给供给者（平台收取 5% 服务费）。',
            'Confirming will capture \$${_order.amount.toStringAsFixed(2)} USD from your pre-authorization and pay out the host (5% platform fee applies).',
          ),
          style: const TextStyle(height: 1.4),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('暂不确认', 'Not Now'))),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
            child: Text(ctx.tr('确认付款', 'Confirm & Pay')),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _isLoading = true);
    final (ok, errMsg) = await MockAPI.confirmOrderCompletion(_order.id);
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('已确认完成并结算付款！', 'Confirmed and settled!')), backgroundColor: Colors.green),
      );
      await _fetchDetail();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errMsg ?? context.tr('确认结算失败，请重试', 'Confirmation failed. Please retry.')), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _handleDispute() async {
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('申请止付 / 申诉', 'Hold Payment / Dispute')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ctx.tr(
                '提交申诉后，系统将暂停自动扣款与打款，冻结资金等待平台核实处理。',
                'Submitting a dispute pauses automatic capture and payout while our team reviews the session.',
              ),
              style: const TextStyle(fontSize: 13, color: Colors.black87, height: 1.4),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: ctx.tr('请简要说明问题（如未到指定地点、画面黑屏等）...', 'Briefly describe the issue (e.g. wrong location, black screen)...'),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('取消', 'Cancel'))),
          ElevatedButton(
            onPressed: () {
              final text = reasonController.text.trim();
              if (text.length < 2) {
                ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(ctx.tr('请填写申诉原因', 'Please enter a reason'))));
                return;
              }
              Navigator.pop(ctx, text);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: Text(ctx.tr('提交止付', 'Submit Dispute')),
          ),
        ],
      ),
    );
    reasonController.dispose();

    if (reason == null || reason.isEmpty) return;

    setState(() => _isLoading = true);
    final (ok, errMsg) = await MockAPI.disputeOrder(_order.id, reason);
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('已发起止付申诉，自动结算已暂停', 'Dispute submitted. Auto-settlement paused.')),
          backgroundColor: Colors.orange,
        ),
      );
      await _fetchDetail();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errMsg ?? context.tr('提交申诉失败，请重试', 'Failed to submit dispute.')), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTaskOrder = _order.taskId != null;
    final typeLabel = isTaskOrder ? context.tr("需求订单", "Request Order") : context.tr("供给订单", "Stream Order");
    final relatedId = isTaskOrder ? _order.taskId : _order.supplyId;
    final statusColor = _getStatusColor(_order.status);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('订单详情', 'Order Details')),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 1,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _fetchDetail,
          ),
        ],
      ),
      backgroundColor: Colors.grey[100],
      body: RefreshIndicator(
        onRefresh: _fetchDetail,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 状态与金额卡片
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Icon(_getStatusIcon(_order.status), size: 56, color: statusColor),
                    const SizedBox(height: 12),
                    Text(
                      _getStatusLabel(_order.status),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: statusColor),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "\$${_order.amount.toStringAsFixed(2)} USD",
                      style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.red),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.blueGrey.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        "${context.tr('资金状态', 'Payment')}: ${_getPaymentStatusLabel(_order.paymentStatus)}",
                        style: TextStyle(fontSize: 12, color: Colors.blueGrey[700], fontWeight: FontWeight.w500),
                      ),
                    ),
                    if (_order.status == 'pending_settlement' && _order.settlementDueAt != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amber.shade200),
                        ),
                        child: Text(
                          context.tr(
                            "24小时冷静期：将于 ${_formatTime(_order.settlementDueAt!)} 自动扣款并结算给供给者，您可提前确认或发起止付申诉。",
                            "24h cooling-off period: auto-settlement occurs at ${_formatTime(_order.settlementDueAt!)}. You may confirm early or submit a dispute.",
                          ),
                          style: TextStyle(fontSize: 12, color: Colors.amber[900], height: 1.4),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                    if (_order.status == 'disputed') ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.red.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Text(
                          "${context.tr('已申请止付（自动结算已暂停）', 'Dispute opened (auto-settlement paused)')}${_order.disputeReason != null ? '\n${context.tr('申诉原因', 'Reason')}: ${_order.disputeReason}' : ''}",
                          style: TextStyle(fontSize: 12, color: Colors.red[800], height: 1.4),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 消费者在通话结束后可主动确认完成或发起止付申诉
              if (_isConsumer && ['live_end', 'pending_settlement'].contains(_order.status)) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.tr("服务验收与结算", "Review & Settlement"), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(
                        context.tr(
                          "累计双人有效通话时长: ${_order.liveDurationSeconds} 秒",
                          "Verified live duration: ${_order.liveDurationSeconds}s",
                        ),
                        style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton(
                              onPressed: _isLoading ? null : _handleConfirmCompletion,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              child: Text(context.tr("确认完成并付款", "Confirm & Pay")),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _isLoading ? null : _handleDispute,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.red,
                                side: const BorderSide(color: Colors.red),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              child: Text(context.tr("申请止付 / 申诉", "Dispute")),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // 基本信息
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.tr("基本信息", "Order Info"), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    const Divider(height: 24),
                    _buildInfoRow(context.tr("订单编号", "Order ID"), "#${_order.id}"),
                    const SizedBox(height: 12),
                    _buildInfoRow(context.tr("订单类型", "Type"), typeLabel),
                    const SizedBox(height: 12),
                    _buildInfoRow(context.tr("关联ID", "Listing ID"), "#$relatedId"),
                    const SizedBox(height: 12),
                    _buildInfoRow(context.tr("创建时间", "Created At"), _formatTime(_order.createdAt)),
                    if (_order.startTime != null) ...[
                      const SizedBox(height: 12),
                      _buildInfoRow(context.tr("开始时间", "Start Time"), _formatTime(_order.startTime!)),
                    ],
                    if (_order.liveDurationSeconds > 0) ...[
                      const SizedBox(height: 12),
                      _buildInfoRow(
                        context.tr("累计有效通话", "Live Duration"),
                        context.tr("${_order.liveDurationSeconds} 秒", "${_order.liveDurationSeconds}s"),
                      ),
                    ],
                    if (_order.capturedAmountCents > 0) ...[
                      const Divider(height: 24),
                      _buildInfoRow(context.tr("实扣金额", "Captured"), "\$${(_order.capturedAmountCents / 100).toStringAsFixed(2)} USD"),
                      const SizedBox(height: 8),
                      _buildInfoRow(context.tr("平台服务费 (5%)", "Platform Fee (5%)"), "\$${(_order.platformFeeCents / 100).toStringAsFixed(2)} USD"),
                      const SizedBox(height: 8),
                      _buildInfoRow(
                        context.tr("供给者实得", "Host Payout"),
                        "\$${(_order.providerPayoutCents / 100).toStringAsFixed(2)} USD (${_getTransferStatusLabel(_order.transferStatus)})",
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 交易方信息
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.tr("交易方信息", "Participants"), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    const Divider(height: 24),
                    _buildUserRow(context.tr("消费者", "Viewer"), _order.consumer),
                    const SizedBox(height: 12),
                    _buildUserRow(context.tr("供给者", "Host"), _order.provider),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: ['matched', 'live_start', 'live_end', 'pending_settlement'].contains(_order.status)
          ? Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: MediaQuery.of(context).size.width / 3,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => CallScreen(
                            orderId: _order.id,
                            isProvider: _order.provider.id == _currentUserId,
                          ),
                        ),
                      ).then((_) => _fetchDetail());
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade50,
                      foregroundColor: Colors.green,
                      side: const BorderSide(color: Colors.green),
                      minimumSize: const Size(0, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    child: Text(context.tr('进入视频', 'Join Live'), style: const TextStyle(fontSize: 16)),
                  ),
                ),
                if (_order.status == 'matched') ...[
                  const SizedBox(width: 20),
                  SizedBox(
                    width: MediaQuery.of(context).size.width / 3,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _handleCancel,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.grey[700],
                        side: BorderSide(color: Colors.grey.shade300),
                        elevation: 0,
                        minimumSize: const Size(0, 48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: _isLoading
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(context.tr('取消订单', 'Cancel'), style: const TextStyle(fontSize: 16)),
                    ),
                  ),
                ],
              ],
            )
          : null,
    );
  }

  String _getStatusLabel(String status) {
    switch (status) {
      case 'matched':
        return context.tr('已匹配 · 待开播', 'Matched · Upcoming');
      case 'live_start':
        return context.tr('实时视频进行中', 'Live Session in Progress');
      case 'live_end':
        return context.tr('通话已暂停 · 可重连', 'Paused · Rejoin Anytime');
      case 'pending_settlement':
        return context.tr('待确认结算 (24h冷静期)', 'Pending Settlement (24h)');
      case 'paid':
      case 'paied':
        return context.tr('已完成并结算', 'Completed & Settled');
      case 'disputed':
        return context.tr('申诉止付处理中', 'Dispute Under Review');
      case 'canceled':
        return context.tr('已取消', 'Canceled');
      case 'timeout':
        return context.tr('已超时释放', 'Expired & Released');
      default:
        return status;
    }
  }

  String _getPaymentStatusLabel(String status) {
    switch (status) {
      case 'authorized':
        return context.tr('已预授权冻结', 'Pre-Authorized (Held)');
      case 'pending_auth':
        return context.tr('待开播前24h自动冻结', 'Auto-Hold 24h Before Start');
      case 'captured':
        return context.tr('已扣款', 'Captured');
      case 'partially_captured':
        return context.tr('已扣违约金/部分扣款', 'Partially Captured');
      case 'canceled':
        return context.tr('冻结已释放', 'Hold Released');
      case 'refunded':
        return context.tr('已退款', 'Refunded');
      case 'failed':
        return context.tr('支付异常', 'Payment Failed');
      default:
        return status;
    }
  }

  String _getTransferStatusLabel(String status) {
    switch (status) {
      case 'transferred':
        return context.tr('已打款', 'Paid Out');
      case 'pending':
        return context.tr('待打款', 'Pending Payout');
      case 'held':
        return context.tr('已止付冻结', 'Held');
      case 'failed':
        return context.tr('打款异常', 'Payout Failed');
      default:
        return status;
    }
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'paid':
      case 'paied':
        return Colors.green;
      case 'matched':
      case 'live_start':
        return Colors.blue;
      case 'pending_settlement':
        return Colors.orange;
      case 'disputed':
      case 'timeout':
        return Colors.red;
      case 'canceled':
        return Colors.grey;
      default:
        return Colors.blueGrey;
    }
  }

  IconData _getStatusIcon(String status) {
    switch (status) {
      case 'paid':
      case 'paied':
        return Icons.verified_outlined;
      case 'live_start':
        return Icons.videocam;
      case 'pending_settlement':
        return Icons.hourglass_bottom;
      case 'disputed':
        return Icons.gavel_outlined;
      case 'canceled':
        return Icons.cancel_outlined;
      case 'timeout':
        return Icons.timer_off_outlined;
      default:
        return Icons.check_circle_outline;
    }
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.grey)),
        Flexible(
          child: SelectableText(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }

  Widget _buildUserRow(String role, UserInfo user) {
    final isOther = _currentUserId != null && user.id != _currentUserId;
    return Row(
      children: [
        InkWell(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => UserProfileScreen(
                  userId: user.id,
                  initialNickname: user.nickname ?? user.username,
                  initialAvatar: user.avatar,
                ),
              ),
            );
          },
          borderRadius: BorderRadius.circular(20),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                backgroundImage: user.avatar != null ? NetworkImage(user.avatar!) : null,
                radius: 20,
                child: user.avatar == null ? const Icon(Icons.person, color: Colors.grey) : null,
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(role, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  Text(user.nickname ?? user.username, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, decoration: TextDecoration.underline)),
                ],
              ),
            ],
          ),
        ),
        const Spacer(),
        if (isOther)
          IconButton(
            icon: ValueListenableBuilder<Map<String, int>>(
              valueListenable: RtmManager().unreadCountsNotifier,
              builder: (context, counts, child) {
                final count = counts[_order.id.toString()] ?? 0;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(Icons.chat_bubble_outline, color: Colors.blue),
                    if (count > 0)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle)),
                      ),
                  ],
                );
              },
            ),
            onPressed: () {
              if (_currentUserId != null) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => ChatScreen(
                      orderId: _order.id,
                      currentUserId: _currentUserId!,
                      otherUserName: user.nickname ?? user.username,
                      otherUserId: user.id,
                    ),
                  ),
                );
              }
            },
          ),
      ],
    );
  }

  String _formatTime(String iso) {
    try {
      if (!iso.endsWith('Z')) iso += 'Z';
      final dt = DateTime.parse(iso).toLocal();
      return "${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}";
    } catch (e) {
      return iso;
    }
  }
}
