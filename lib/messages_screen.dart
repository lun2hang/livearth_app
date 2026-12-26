import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'models/order.dart';
import 'main.dart';
import 'chat_screen.dart';
import 'order_detail_screen.dart';
import 'services/map_marker_helper.dart';
import 'theme/app_theme.dart';
import 'l10n/app_lang.dart';

/// 底部第 4 槽位：消息（聊天）Tab，基于订单会话 + Agora RTM 未读实时联动
class MessagesScreen extends StatefulWidget {
  final VoidCallback? onRequestLogin;

  const MessagesScreen({super.key, this.onRequestLogin});

  @override
  State<MessagesScreen> createState() => MessagesScreenState();
}

class MessagesScreenState extends State<MessagesScreen> {
  List<OrderWithDetails> _orders = [];
  bool _isLoading = true;
  bool _isLoggedIn = false;
  String? _currentUserId;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    const storage = FlutterSecureStorage();
    final token = await storage.read(key: 'access_token');
    final uid = await storage.read(key: 'user_id');

    if (token == null || uid == null) {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.canvasBg,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 顶部大标题
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
              child: Row(
                children: [
                  Text(
                    context.tr('消息', 'Messages'),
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
                    tooltip: context.tr('刷新会话', 'Refresh chats'),
                  ),
                ],
              ),
            ),
            Expanded(child: _buildBody()),
          ],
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
                  color: AppTheme.watchBlue.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.chat_bubble_outline_rounded, size: 32, color: AppTheme.watchBlue),
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('登录后查看聊天消息', 'Sign in to view messages'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.inkPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                context.tr('匹配订单后可在此与对方实时沟通开播细节', 'Chat in real time with your host or viewer after matching'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppTheme.inkSecondary),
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
                child: Text(context.tr('前往登录', 'Sign In'), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      );
    }

    if (_orders.isEmpty) {
      return RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 60, 20, 120),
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
                  Icon(Icons.forum_outlined, size: 44, color: Colors.grey[400]),
                  const SizedBox(height: 12),
                  Text(
                    context.tr('暂无聊天会话', 'No conversations yet'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.inkPrimary),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    context.tr('预订供给或接单匹配后，会自动在这里生成订单专属聊天室', 'A chat room opens automatically once an order is matched'),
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

    return ValueListenableBuilder<Map<String, int>>(
      valueListenable: RtmManager().unreadCountsNotifier,
      builder: (context, unreadMap, _) {
        // 未读会话置顶，其次保持最新订单在前
        final sorted = List<OrderWithDetails>.from(_orders)
          ..sort((a, b) {
            final ua = unreadMap[a.id.toString()] ?? 0;
            final ub = unreadMap[b.id.toString()] ?? 0;
            if (ua > 0 && ub == 0) return -1;
            if (ub > 0 && ua == 0) return 1;
            return b.createdAt.compareTo(a.createdAt);
          });

        return RefreshIndicator(
          onRefresh: reload,
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
            itemCount: sorted.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final order = sorted[index];
              final unreadCount = unreadMap[order.id.toString()] ?? 0;
              return _buildConversationCard(order, unreadCount);
            },
          ),
        );
      },
    );
  }

  Widget _buildConversationCard(OrderWithDetails order, int unreadCount) {
    final isConsumer = _currentUserId == order.consumer.id;
    final other = isConsumer ? order.provider : order.consumer;
    final otherName = other.nickname?.isNotEmpty == true ? other.nickname! : other.username;
    final otherRoleLabel = isConsumer ? 'Inspector' : 'Client';

    final taskTitle = (order.itemTitle != null && order.itemTitle!.trim().isNotEmpty)
        ? order.itemTitle!.trim()
        : 'Inspection Order #${order.id}';
    final category = TaskCategoryMeta.resolve(
      taskTitle,
      order.itemDescription,
      category: order.itemCategory,
    );

    // 从 RtmManager 缓存读取该订单最后一条聊天消息
    final cachedMsgs = RtmManager().getMessages(other.id, order.id.toString());
    String previewText = 'Tap to coordinate access, timing & checklist';
    String timeText = _formatShortTime(order.createdAt);

    if (cachedMsgs.isNotEmpty) {
      final last = cachedMsgs.last;
      final prefix = last['_isMe'] == true ? 'Me: ' : '';
      previewText = '$prefix${last['content'] ?? ''}';
      final ts = (last['timestamp'] as num?)?.toInt();
      if (ts != null && ts > 0) {
        final dt = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
        timeText = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      }
    }

    return Material(
      color: AppTheme.cardBg,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          if (_currentUserId == null) return;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ChatScreen(
                orderId: order.id,
                currentUserId: _currentUserId!,
                otherUserName: otherName,
                otherUserId: other.id,
                order: order,
              ),
            ),
          ).then((_) {
            if (mounted) setState(() {});
          });
        },
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.cardBorder),
            boxShadow: AppTheme.softCardShadow,
          ),
          child: Row(
            children: [
              // 头像 + 未读气泡
              Stack(
                clipBehavior: Clip.none,
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: AppTheme.canvasBg,
                    backgroundImage: other.avatar != null && other.avatar!.isNotEmpty
                        ? NetworkImage(other.avatar!)
                        : null,
                    child: (other.avatar == null || other.avatar!.isEmpty)
                        ? const Icon(Icons.person_rounded, color: AppTheme.inkMuted, size: 26)
                        : null,
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.liveRed,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        child: Text(
                          unreadCount > 99 ? '99+' : '$unreadCount',
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              // 中间昵称、右侧灰色身份标签与时间、任务标题上下文、最后消息
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            otherName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.inkPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.canvasBg,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppTheme.cardBorder),
                          ),
                          child: Text(
                            otherRoleLabel,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.inkSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          timeText,
                          style: const TextStyle(fontSize: 11, color: AppTheme.inkMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(category.icon, size: 12.5, color: AppTheme.inkSecondary),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            taskTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            previewText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: unreadCount > 0 ? AppTheme.inkPrimary : AppTheme.inkSecondary,
                              fontWeight: unreadCount > 0 ? FontWeight.w600 : FontWeight.normal,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => OrderDetailScreen(order: order)),
                            ).then((_) => reload());
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppTheme.canvasBg,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppTheme.cardBorder),
                            ),
                            child: Text(
                              '\$${order.amount.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.inkPrimary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatShortTime(String iso) {
    try {
      var normalized = iso;
      if (!normalized.endsWith('Z')) normalized += 'Z';
      final dt = DateTime.parse(normalized).toLocal();
      return '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
    }
  }
}
