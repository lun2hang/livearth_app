import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'call_screen.dart';
import 'chat_screen.dart';
import 'main.dart';
import 'models/order.dart';
import 'order_detail_screen.dart';
import 'services/map_marker_helper.dart';
import 'theme/app_theme.dart';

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
  String? _currentUserId;

  // 0 = Active (Upcoming / Live / Settling), 1 = All History
  int _selectedSegment = 0;
  // 'all' | 'hiring' | 'inspecting'
  String _roleFilter = 'all';

  static const Set<String> _activeStatuses = {
    'pending_auth',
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
    final uid = await storage.read(key: 'user_id');
    if (token == null) {
      if (mounted) {
        setState(() {
          _isLoggedIn = false;
          _currentUserId = null;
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
        _currentUserId = uid;
        _orders = orders;
        _isLoading = false;
      });
    }
  }

  bool _isInspecting(OrderWithDetails order) =>
      _currentUserId != null && order.provider.id == _currentUserId;

  List<OrderWithDetails> get _filteredOrders {
    Iterable<OrderWithDetails> list = _orders;
    if (_selectedSegment == 0) {
      list = list.where((o) => _activeStatuses.contains(o.status));
    }
    if (_roleFilter == 'hiring') {
      list = list.where((o) => !_isInspecting(o));
    } else if (_roleFilter == 'inspecting') {
      list = list.where(_isInspecting);
    }
    return list.toList();
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _orders.where((o) => _activeStatuses.contains(o.status)).length;

    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text(
                'Order History',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              backgroundColor: AppTheme.canvasBg,
              surfaceTintColor: Colors.transparent,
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
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
                child: Row(
                  children: [
                    const Text(
                      'Orders',
                      style: TextStyle(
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
                      tooltip: 'Refresh orders',
                    ),
                  ],
                ),
              ),

            if (_isLoggedIn) ...[
              // Primary segment: Active vs History
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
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
                        label: activeCount > 0 ? 'Active ($activeCount)' : 'Active',
                      ),
                      _buildSegmentTab(
                        index: 1,
                        label: 'History (${_orders.length})',
                      ),
                    ],
                  ),
                ),
              ),

              // Secondary role filter pills: All / Hiring / Inspecting
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Row(
                  children: [
                    _buildRoleChip('all', 'All'),
                    const SizedBox(width: 8),
                    _buildRoleChip('hiring', 'Hiring'),
                    const SizedBox(width: 8),
                    _buildRoleChip('inspecting', 'Inspecting'),
                  ],
                ),
              ),
            ],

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
          duration: const Duration(milliseconds: 180),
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

  Widget _buildRoleChip(String key, String label) {
    final selected = _roleFilter == key;
    return GestureDetector(
      onTap: () => setState(() => _roleFilter = key),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primary : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppTheme.primary : AppTheme.cardBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppTheme.inkSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.watchBlue));
    }

    if (!_isLoggedIn) {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 28),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: AppTheme.cardBg,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.cardBorder),
            boxShadow: AppTheme.softCardShadow,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.watchBlue.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.receipt_long_rounded, size: 32, color: AppTheme.watchBlue),
              ),
              const SizedBox(height: 16),
              const Text(
                'Sign in to manage orders',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppTheme.inkPrimary),
              ),
              const SizedBox(height: 6),
              const Text(
                'Join live GPS-verified inspections, chat with your match, and track Stripe Escrow payouts.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppTheme.inkSecondary),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: widget.onRequestLogin,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.watchBlue,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text('Sign In', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      );
    }

    final list = _filteredOrders;
    if (list.isEmpty) {
      return RefreshIndicator(
        color: AppTheme.watchBlue,
        onRefresh: reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(20, 48, 20, widget.embedded ? 120 : 40),
          children: [
            Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: AppTheme.cardBg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppTheme.cardBorder),
                boxShadow: AppTheme.softCardShadow,
              ),
              child: Column(
                children: [
                  Icon(Icons.event_available_outlined, size: 42, color: Colors.grey[400]),
                  const SizedBox(height: 12),
                  Text(
                    _selectedSegment == 0 ? 'No active inspections' : 'No order history yet',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _selectedSegment == 0
                        ? 'Post a live inspection request with "+" or accept an open request in Explore.'
                        : 'Pull down to refresh your latest inspection orders.',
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
      color: AppTheme.watchBlue,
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
    final isInspecting = _isInspecting(order);
    final roleLabel = isInspecting ? 'Inspecting' : 'Hiring';

    final displayTitle = (order.itemTitle != null && order.itemTitle!.trim().isNotEmpty)
        ? order.itemTitle!.trim()
        : 'Inspection Order #${order.id}';
    final category = TaskCategoryMeta.resolve(
      displayTitle,
      order.itemDescription,
      category: order.itemCategory,
    );
    final statusColor = _getStatusColor(order.status);

    final otherUser = isInspecting ? order.consumer : order.provider;
    final otherName = otherUser.nickname ?? otherUser.username;
    final otherRolePrefix = isInspecting ? 'Client' : 'Inspector';

    final bool canJoinLive = ['matched', 'live_start', 'live_end'].contains(order.status);
    final bool isSettling = order.status == 'pending_settlement';

    return GestureDetector(
      onTap: () => _openOrderDetail(order),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: AppTheme.cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.cardBorder),
          boxShadow: AppTheme.softCardShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: Neutral role badge + Semantic status badge + Price
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: AppTheme.canvasBg,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: AppTheme.cardBorder),
                  ),
                  child: Text(
                    roleLabel,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.inkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_getStatusIcon(order.status), size: 12, color: statusColor),
                      const SizedBox(width: 4),
                      Text(
                        _getStatusLabel(order.status),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Text(
                  '\$${order.amount.toStringAsFixed(0)}',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: isInspecting ? AppTheme.verified : AppTheme.inkPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),

            // Row 2: Neutral Category Icon + Real Title + Address + Time
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppTheme.canvasBg,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: AppTheme.cardBorder),
                  ),
                  child: Icon(category.icon, color: AppTheme.inkPrimary, size: 22),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.inkPrimary,
                        ),
                      ),
                      if (order.itemAddress != null && order.itemAddress!.trim().isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            const Icon(Icons.location_on_outlined, size: 13, color: AppTheme.inkMuted),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                order.itemAddress!.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: AppTheme.inkSecondary),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(Icons.schedule_rounded, size: 13, color: AppTheme.inkSecondary),
                          const SizedBox(width: 4),
                          Text(
                            _formatTime(order.startTime ?? order.createdAt),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.inkPrimary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '· $otherRolePrefix: $otherName',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: AppTheme.inkSecondary),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // Row 3: Quick Action Bar for Active Orders
            if (canJoinLive) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ValueListenableBuilder<Map<String, int>>(
                      valueListenable: RtmManager().unreadCountsNotifier,
                      builder: (context, counts, _) {
                        final unread = counts[order.id.toString()] ?? 0;
                        return OutlinedButton.icon(
                          onPressed: () => _openChat(order, otherUser.id, otherName),
                          icon: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                              if (unread > 0)
                                Positioned(
                                  right: -4,
                                  top: -4,
                                  child: Container(
                                    width: 8,
                                    height: 8,
                                    decoration: const BoxDecoration(
                                      color: AppTheme.liveRed,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          label: Text(
                            unread > 0 ? 'Chat ($unread)' : 'Chat',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.inkPrimary,
                            side: const BorderSide(color: AppTheme.cardBorder),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      onPressed: () => _joinLiveCall(order, isInspecting),
                      icon: const Icon(Icons.videocam_rounded, size: 17),
                      label: Text(
                        order.status == 'live_start' ? 'Rejoin Live' : 'Join Live',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.successGreen,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
            ] else if (isSettling) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.shield_outlined, size: 16, color: Color(0xFFB45309)),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        isInspecting
                            ? '24h Escrow · ${_remainingSettlementText(order.settlementDueAt)}'
                            : '24h Escrow · Tap to confirm & release or dispute',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, size: 18, color: Color(0xFFB45309)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openOrderDetail(OrderWithDetails order) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => OrderDetailScreen(order: order)),
    );
    if (result == true || mounted) {
      reload();
    }
  }

  Future<void> _openChat(OrderWithDetails order, String otherId, String otherName) async {
    if (_currentUserId == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          orderId: order.id,
          currentUserId: _currentUserId!,
          otherUserName: otherName,
          otherUserId: otherId,
          order: order,
        ),
      ),
    );
    if (mounted) reload();
  }

  Future<void> _joinLiveCall(OrderWithDetails order, bool isProvider) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CallScreen(orderId: order.id, isProvider: isProvider),
      ),
    );
    if (mounted) reload();
  }

  String _remainingSettlementText(String? dueIso) {
    if (dueIso == null) return 'Auto-releases in 24h';
    final due = DateTime.tryParse(dueIso)?.toUtc();
    if (due == null) return 'Auto-releases in 24h';
    final diff = due.difference(DateTime.now().toUtc());
    if (diff.isNegative) return 'Processing payout';
    if (diff.inHours >= 1) return 'Auto-releases in ${diff.inHours}h';
    return 'Auto-releases in ${diff.inMinutes}m';
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'pending_auth':
      case 'pending_settlement':
        return AppTheme.warning;
      case 'matched':
      case 'live_end':
        return AppTheme.primary;
      case 'live_start':
      case 'completed':
      case 'paid':
        return AppTheme.verified;
      case 'disputed':
        return AppTheme.danger;
      case 'canceled':
      case 'timeout':
        return AppTheme.inkMuted;
      default:
        return AppTheme.inkSecondary;
    }
  }

  IconData _getStatusIcon(String status) {
    switch (status) {
      case 'pending_auth':
        return Icons.hourglass_top_rounded;
      case 'matched':
        return Icons.event_available_rounded;
      case 'live_start':
        return Icons.videocam_rounded;
      case 'live_end':
        return Icons.check_circle_outline_rounded;
      case 'pending_settlement':
        return Icons.schedule_rounded;
      case 'completed':
      case 'paid':
        return Icons.verified_rounded;
      case 'disputed':
        return Icons.gavel_rounded;
      case 'canceled':
      case 'timeout':
        return Icons.cancel_outlined;
      default:
        return Icons.info_outline_rounded;
    }
  }

  String _getStatusLabel(String status) {
    switch (status) {
      case 'pending_auth':
        return 'Pending Hold';
      case 'matched':
        return 'Upcoming';
      case 'live_start':
        return 'Live Now';
      case 'live_end':
        return 'Call Ended';
      case 'pending_settlement':
        return '24h Escrow';
      case 'completed':
      case 'paid':
        return 'Completed';
      case 'disputed':
        return 'Disputed';
      case 'canceled':
        return 'Canceled';
      case 'timeout':
        return 'Expired';
      default:
        return status;
    }
  }

  String _formatTime(String isoString) {
    try {
      final dt = DateTime.parse(isoString).toLocal();
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      String two(int n) => n.toString().padLeft(2, '0');
      return '${months[dt.month - 1]} ${dt.day} · ${two(dt.hour)}:${two(dt.minute)}';
    } catch (_) {
      return isoString;
    }
  }
}
