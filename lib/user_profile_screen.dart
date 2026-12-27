import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'models/user_profile.dart';
import 'models/order.dart';
import 'main.dart';
import 'chat_screen.dart';
import 'theme/app_theme.dart';

class UserProfileScreen extends StatefulWidget {
  final String userId;
  final String? initialNickname;
  final String? initialAvatar;
  final OrderWithDetails? order;

  const UserProfileScreen({
    super.key,
    required this.userId,
    this.initialNickname,
    this.initialAvatar,
    this.order,
  });

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  final _storage = const FlutterSecureStorage();
  UserProfilePublic? _profile;
  String? _currentUserId;
  bool _isLoading = true;
  bool _isOpeningChat = false;

  bool get _isSelf =>
      _currentUserId != null && _currentUserId == widget.userId;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final results = await Future.wait([
      _storage.read(key: 'user_id'),
      MockAPI.fetchUserProfile(widget.userId),
    ]);
    if (!mounted) return;
    setState(() {
      _currentUserId = results[0] as String?;
      _profile = results[1] as UserProfilePublic?;
      _isLoading = false;
    });
  }

  Future<void> _openMessage() async {
    if (_isOpeningChat) return;
    if (_currentUserId == null || _currentUserId!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please sign in to send messages.')),
      );
      return;
    }

    final targetName =
        _profile?.nickname ?? widget.initialNickname ?? _profile?.username ?? 'User';

    if (widget.order != null) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            orderId: widget.order!.id,
            currentUserId: _currentUserId!,
            otherUserName: targetName,
            otherUserId: widget.userId,
            order: widget.order,
          ),
        ),
      );
      return;
    }

    setState(() => _isOpeningChat = true);
    try {
      final orders = await MockAPI.fetchUserOrders();
      final shared = orders.where((o) {
        return (o.consumer.id == _currentUserId && o.provider.id == widget.userId) ||
            (o.provider.id == _currentUserId && o.consumer.id == widget.userId);
      }).toList();

      if (!mounted) return;

      if (shared.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Accept a request with $targetName to start a verified order chat.'),
          ),
        );
        return;
      }

      const activeStatuses = {'matched', 'live_start', 'live_end', 'pending_settlement'};
      shared.sort((a, b) {
        final aActive = activeStatuses.contains(a.status) ? 0 : 1;
        final bActive = activeStatuses.contains(b.status) ? 0 : 1;
        if (aActive != bActive) return aActive.compareTo(bActive);
        return b.createdAt.compareTo(a.createdAt);
      });

      final targetOrder = shared.first;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            orderId: targetOrder.id,
            currentUserId: _currentUserId!,
            otherUserName: targetName,
            otherUserId: widget.userId,
            order: targetOrder,
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isOpeningChat = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final nickname = _profile?.nickname ?? widget.initialNickname ?? 'LocalEyes User';
    final avatarUrl = _profile?.avatar ?? widget.initialAvatar;
    final username = _profile?.username ?? widget.userId;
    final joinedYear = _profile?.createdAt?.year;

    return Scaffold(
      backgroundColor: AppTheme.canvasBg,
      appBar: AppBar(
        title: Text(_isSelf ? 'My Profile' : 'Profile'),
        backgroundColor: AppTheme.canvasBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: _isLoading && _profile == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadData,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  // 头部资料卡
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppTheme.cardBorder),
                      boxShadow: AppTheme.softCardShadow,
                    ),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(2.5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: AppTheme.cardBorder, width: 2),
                          ),
                          child: CircleAvatar(
                            radius: 40,
                            backgroundColor: AppTheme.canvasBg,
                            backgroundImage: (avatarUrl != null && avatarUrl.isNotEmpty)
                                ? NetworkImage(avatarUrl)
                                : null,
                            child: (avatarUrl == null || avatarUrl.isEmpty)
                                ? const Icon(Icons.person_rounded, size: 40, color: AppTheme.inkMuted)
                                : null,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          nickname,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          joinedYear != null
                              ? '@$username · Joined $joinedYear'
                              : '@$username',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppTheme.inkSecondary,
                          ),
                        ),
                        if (!_isSelf) ...[
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: _isOpeningChat ? null : _openMessage,
                              icon: _isOpeningChat
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                              label: const Text(
                                'Message',
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 聚合统计卡片（隐私安全：不展示具体历史订单与地址）
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.cardBorder),
                      boxShadow: AppTheme.softCardShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Activity Overview',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: _buildStatTile(
                                label: 'Inspections',
                                count: _profile?.completedInspectionsCount ?? 0,
                                subtitle: 'Completed',
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 44,
                              color: AppTheme.cardBorder,
                            ),
                            Expanded(
                              child: _buildStatTile(
                                label: 'Requests',
                                count: _profile?.historyTasksCount ?? 0,
                                subtitle: 'Posted',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  if (_isSelf) ...[
                    const SizedBox(height: 12),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        children: [
                          Icon(Icons.lock_outline_rounded, size: 14, color: AppTheme.inkMuted),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Only summary stats are shown publicly. Your request and inspection details remain private.',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.inkMuted,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildStatTile({
    required String label,
    required int count,
    required String subtitle,
  }) {
    return Column(
      children: [
        Text(
          '$count',
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: AppTheme.inkPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.inkSecondary,
          ),
        ),
        Text(
          subtitle,
          style: const TextStyle(
            fontSize: 11,
            color: AppTheme.inkMuted,
          ),
        ),
      ],
    );
  }
}
