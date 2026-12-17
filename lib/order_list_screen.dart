import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'models/order.dart';
import 'main.dart';
import 'order_detail_screen.dart';
import 'chat_screen.dart'; // 导入 RtmManager
import 'theme/app_theme.dart';
import 'l10n/app_lang.dart';

class OrderListScreen extends StatefulWidget {
  final bool embedded;
  final VoidCallback? onRequestLogin;

  const OrderListScreen({
    super.key,
    this.embedded = false,
    this.onRequestLogin,
  });

  @override
  State<OrderListScreen> createState() => OrderListScreenState();
}

class OrderListScreenState extends State<OrderListScreen> {
  List<OrderWithDetails> _orders = [];
  bool _isLoading = true;
  bool _isLoggedIn = true;
  // 0 = 待开播 / 待结算 (进行中), 1 = 全部历史
  int _selectedSegment = 0;

  static const Set<String> _activeStatuses = {
    'matched',
    'live_start',
    'live_end',
    'pending_settlement',
    'disputed',
  };

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    const storage = FlutterSecureStorage();
    final token = await storage.read(key: 'access_token');
    if (token == null) {
      if (mounted) {
        setState(() {
          _isLoggedIn = false;
          _orders = [];
          _isLoading = false;
        });
      }
      return;
    }

    final orders = await MockAPI.fetchUserOrders();
    if (mounted) {
      setState(() {
        _isLoggedIn = true;
        _orders = orders;
        _isLoading = false;
      });
    }
  }

  List<OrderWithDetails> get _filteredOrders {
    if (_selectedSegment == 0) {
      return _orders.where((o) => _activeStatuses.contains(o.status)).toList();
    }
    return _orders;
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _orders.where((o) => _activeStatuses.contains(o.status)).length;

    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(context.tr('我的订单', 'My Orders')),
              backgroundColor: AppTheme.cardBg,
              surfaceTintColor: AppTheme.cardBg,
              elevation: 0,
            ),
      backgroundColor: AppTheme.canvasBg,
      body: SafeArea(
        top: widget.embedded,
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.embedded)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Row(
                  children: [
                    Text(
                      context.tr('订单', 'Orders'),
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.inkPrimary,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded, color: AppTheme.inkSecondary),
                      onPressed: reload,
                      tooltip: context.tr('刷新订单', 'Refresh orders'),
                    ),
                  ],
                ),
              ),

            // 顶部胶囊分段切换：待开播/待结算 vs 全部历史
            if (_isLoggedIn)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.cardBorder),
                  ),
                  child: Row(
                    children: [
                      _buildSegmentTab(
                        index: 0,
                        label: activeCount > 0
                            ? context.tr('待开播 / 待结算 ($activeCount)', 'Active ($activeCount)')
                            : context.tr('待开播 / 待结算', 'Active'),
                      ),
                      _buildSegmentTab(
                        index: 1,
                        label: context.tr('全部历史 (${_orders.length})', 'All History (${_orders.length})'),
                      ),
                    ],
                  ),
                ),
              ),

            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildSegmentTab({required int index, required String label}) {
    final selected = _selectedSegment == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedSegment = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppTheme.inkPrimary : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppTheme.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!_isLoggedIn) {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 28),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: AppTheme.cardBg,
            borderRadius: BorderRadius.circular(24),
            boxShadow: AppTheme.softCardShadow,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.streamCoral.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.receipt_long_rounded, size: 32, color: AppTheme.streamCoral),
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('登录后管理你的订单', 'Sign in to manage orders'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.inkPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                context.tr('查看即将开播的匹配、进入视频与确认结算', 'Track upcoming live sessions, join calls, and settle payouts'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppTheme.inkSecondary),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: widget.onRequestLogin,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.streamCoral,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text(context.tr('前往登录', 'Sign In'), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      );
    }

    final list = _filteredOrders;
    if (list.isEmpty) {
      return RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(20, 56, 20, widget.embedded ? 120 : 40),
          children: [
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: AppTheme.cardBg,
                borderRadius: BorderRadius.circular(24),
                boxShadow: AppTheme.softCardShadow,
              ),
              child: Column(
                children: [
                  Icon(Icons.event_available_outlined, size: 44, color: Colors.grey[400]),
                  const SizedBox(height: 12),
                  Text(
                    _selectedSegment == 0
                        ? context.tr('暂无待开播或待结算订单', 'No active orders yet')
                        : context.tr('暂无订单记录', 'No order history yet'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.inkPrimary),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _selectedSegment == 0
                        ? context.tr('去「发现」逛逛附近供给或接一笔新需求吧', 'Explore nearby streams or accept a request in Explore')
                        : context.tr('下拉可刷新最新订单状态', 'Pull down to refresh order status'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, color: AppTheme.inkSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: reload,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 2, 16, widget.embedded ? 120 : 24),
        itemCount: list.length,
        itemBuilder: (context, index) => _buildOrderCard(list[index]),
      ),
    );
  }

  Widget _buildOrderCard(OrderWithDetails order) {
    final isTaskOrder = order.taskId != null;
    final title = isTaskOrder
        ? context.tr("需求订单 #${order.taskId}", "Request Order #${order.taskId}")
        : context.tr("供给订单 #${order.supplyId}", "Stream Order #${order.supplyId}");
    final icon = isTaskOrder ? Icons.lightbulb_rounded : Icons.videocam_rounded;
    final accentColor = isTaskOrder ? AppTheme.watchBlue : AppTheme.streamCoral;
    final statusColor = _getStatusColor(order.status);

    return Stack(
      children: [
        GestureDetector(
          onTap: () async {
            final result = await Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => OrderDetailScreen(order: order)),
            );
            if (result == true || mounted) {
              reload();
            }
          },
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.cardBorder),
              boxShadow: AppTheme.softCardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: accentColor, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            context.tr(
                              "开播时间: ${_formatTime(order.startTime ?? order.createdAt)}",
                              "Start: ${_formatTime(order.startTime ?? order.createdAt)}",
                            ),
                            style: const TextStyle(fontSize: 12, color: AppTheme.inkSecondary),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: accentColor,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '\$${order.amount.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_getStatusIcon(order.status), size: 14, color: statusColor),
                          const SizedBox(width: 4),
                          Text(
                            _getStatusLabel(order.status),
                            style: TextStyle(fontSize: 12, color: statusColor, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      "${order.consumer.nickname ?? order.consumer.username} ↔ ${order.provider.nickname ?? order.provider.username}",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: AppTheme.inkSecondary),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        // 右上角未读红点
        Positioned(
          right: 10,
          top: 10,
          child: ValueListenableBuilder<Map<String, int>>(
            valueListenable: RtmManager().unreadCountsNotifier,
            builder: (context, counts, child) {
              final count = counts[order.id.toString()] ?? 0;
              if (count == 0) return const SizedBox.shrink();
              return Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(color: AppTheme.liveRed, shape: BoxShape.circle),
              );
            },
          ),
        ),
      ],
    );
  }

  String _formatTime(String iso) {
    try {
      if (!iso.endsWith('Z')) iso += 'Z';
      final dt = DateTime.parse(iso).toLocal();
      return "${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}";
    } catch (e) {
      return iso;
    }
  }

  String _getStatusLabel(String status) {
    switch (status) {
      case 'matched':
        return context.tr('已匹配 · 待开播', 'Matched · Upcoming');
      case 'live_start':
        return context.tr('实时通话中', 'Live Now');
      case 'live_end':
        return context.tr('通话暂停 · 可重连', 'Paused · Rejoin');
      case 'pending_settlement':
        return context.tr('待确认结算 (24h)', 'Pending Settlement (24h)');
      case 'paid':
      case 'paied':
        return context.tr('已完成结算', 'Completed');
      case 'disputed':
        return context.tr('申诉止付中', 'Disputed');
      case 'canceled':
        return context.tr('已取消', 'Canceled');
      case 'timeout':
        return context.tr('已超时释放', 'Expired');
      default:
        return status;
    }
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'created':
      case 'matched':
      case 'live_start':
        return AppTheme.watchBlue;
      case 'paid':
      case 'paied':
      case 'completed':
        return AppTheme.successGreen;
      case 'pending_settlement':
        return AppTheme.streamCoral;
      case 'canceled':
        return AppTheme.inkMuted;
      case 'timeout':
      case 'disputed':
        return AppTheme.liveRed;
      default:
        return AppTheme.streamCoral;
    }
  }

  IconData _getStatusIcon(String status) {
    switch (status) {
      case 'created':
      case 'matched':
        return Icons.schedule_rounded;
      case 'live_start':
        return Icons.videocam_rounded;
      case 'pending_settlement':
        return Icons.hourglass_bottom_rounded;
      case 'paid':
      case 'paied':
      case 'completed':
        return Icons.verified_rounded;
      case 'disputed':
        return Icons.gavel_rounded;
      case 'canceled':
        return Icons.cancel_outlined;
      case 'timeout':
        return Icons.timer_off_outlined;
      default:
        return Icons.info_outline;
    }
  }
}
