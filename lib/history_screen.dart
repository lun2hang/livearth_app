import 'package:flutter/material.dart';
import 'models/order.dart';
import 'models/task.dart';
import 'order_detail_screen.dart';
import 'services/map_marker_helper.dart';
import 'task_detail_screen.dart';
import 'theme/app_theme.dart';

class HistoryScreen extends StatefulWidget {
  final String title;
  final Future<List<dynamic>> Function() onLoad;

  const HistoryScreen({super.key, required this.title, required this.onLoad});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<dynamic> _items = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final items = await widget.onLoad();
      if (mounted) {
        setState(() {
          _items = items;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        backgroundColor: AppTheme.canvasBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      backgroundColor: AppTheme.canvasBg,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
          : _items.isEmpty
              ? RefreshIndicator(
                  color: AppTheme.primary,
                  onRefresh: _loadData,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 56, 20, 40),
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
                            Icon(Icons.inbox_outlined, size: 42, color: Colors.grey[400]),
                            const SizedBox(height: 12),
                            Text(
                              'No ${widget.title.toLowerCase()} yet',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Pull down to refresh your latest inspection records.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: AppTheme.inkSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  color: AppTheme.primary,
                  onRefresh: _loadData,
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
                    itemCount: _items.length,
                    itemBuilder: (context, index) => _buildBentoCard(_items[index]),
                  ),
                ),
    );
  }

  Widget _buildBentoCard(dynamic item) {
    if (item is Task) {
      final category = TaskCategoryMeta.resolve(
        item.title,
        item.description,
        category: item.category,
      );
      final address = (item.formattedAddress != null && item.formattedAddress!.trim().isNotEmpty)
          ? item.formattedAddress!.trim()
          : (item.addressText?.trim() ?? '');
      final timeText = _formatDateRange(item.validFrom, item.validTo);
      final statusColor = _getStatusColor(item.status);

      return _buildUnifiedCard(
        category: category,
        title: item.title,
        address: address,
        timeLine: timeText,
        priceText: '\$${item.budget.toStringAsFixed(0)}',
        priceColor: AppTheme.primary,
        statusLabel: _getStatusLabel(item.status),
        statusColor: statusColor,
        statusIcon: _getStatusIcon(item.status),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => TaskDetailScreen(task: item)),
          );
          if (mounted) _loadData();
        },
      );
    }

    if (item is OrderWithDetails) {
      final title = (item.itemTitle != null && item.itemTitle!.trim().isNotEmpty)
          ? item.itemTitle!.trim()
          : 'Inspection Order #${item.id}';
      final category = TaskCategoryMeta.resolve(
        title,
        item.itemDescription,
        category: item.itemCategory,
      );
      final address = item.itemAddress?.trim() ?? '';
      final clientName = item.consumer.nickname ?? item.consumer.username;
      final timeText = '${_formatDateTime(item.startTime ?? item.createdAt)} · Client: $clientName';
      final statusColor = _getStatusColor(item.status);
      final payoutUsd = item.providerPayoutCents > 0
          ? item.providerPayoutCents / 100.0
          : item.amount;

      return _buildUnifiedCard(
        category: category,
        title: title,
        address: address,
        timeLine: timeText,
        priceText: '\$${payoutUsd.toStringAsFixed(0)}',
        priceColor: AppTheme.verified,
        statusLabel: _getStatusLabel(item.status),
        statusColor: statusColor,
        statusIcon: _getStatusIcon(item.status),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => OrderDetailScreen(order: item)),
          );
          if (mounted) _loadData();
        },
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildUnifiedCard({
    required TaskCategoryMeta category,
    required String title,
    required String address,
    required String timeLine,
    required String priceText,
    required Color priceColor,
    required String statusLabel,
    required Color statusColor,
    required IconData statusIcon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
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
            // Row 1: Category pill (neutral) + Semantic status pill + Price
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: AppTheme.canvasBg,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: AppTheme.cardBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(category.icon, size: 12, color: AppTheme.inkPrimary),
                      const SizedBox(width: 4),
                      Text(
                        category.label,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.inkSecondary,
                        ),
                      ),
                    ],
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
                      Icon(statusIcon, size: 12, color: statusColor),
                      const SizedBox(width: 4),
                      Text(
                        statusLabel,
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
                  priceText,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: priceColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),

            // Row 2: Neutral Category Icon + Title + Address + Date/Time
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
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.inkPrimary,
                        ),
                      ),
                      if (address.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            const Icon(Icons.location_on_outlined, size: 13, color: AppTheme.inkMuted),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                address,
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
                          Expanded(
                            child: Text(
                              timeLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.inkPrimary,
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
          ],
        ),
      ),
    );
  }

  String _formatDateTime(String iso) {
    try {
      final normalized = iso.endsWith('Z') || iso.contains('+') ? iso : '${iso}Z';
      final dt = DateTime.parse(normalized).toLocal();
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      String two(int n) => n.toString().padLeft(2, '0');
      return '${months[dt.month - 1]} ${dt.day} · ${two(dt.hour)}:${two(dt.minute)}';
    } catch (_) {
      return iso;
    }
  }

  String _formatDateRange(String fromIso, String toIso) {
    try {
      final n1 = fromIso.endsWith('Z') || fromIso.contains('+') ? fromIso : '${fromIso}Z';
      final n2 = toIso.endsWith('Z') || toIso.contains('+') ? toIso : '${toIso}Z';
      final start = DateTime.parse(n1).toLocal();
      final end = DateTime.parse(n2).toLocal();
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      String two(int n) => n.toString().padLeft(2, '0');
      return '${months[start.month - 1]} ${start.day} · ${two(start.hour)}:${two(start.minute)} – ${two(end.hour)}:${two(end.minute)}';
    } catch (_) {
      return _formatDateTime(fromIso);
    }
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'created':
      case 'matched':
      case 'live_end':
        return AppTheme.primary;
      case 'live_start':
      case 'completed':
      case 'paid':
      case 'paied':
        return AppTheme.verified;
      case 'pending_auth':
      case 'pending_settlement':
        return AppTheme.warning;
      case 'disputed':
        return AppTheme.danger;
      case 'canceled':
      case 'timeout':
      case 'expired':
        return AppTheme.inkMuted;
      default:
        return AppTheme.inkSecondary;
    }
  }

  IconData _getStatusIcon(String status) {
    switch (status) {
      case 'created':
        return Icons.radio_button_checked_rounded;
      case 'matched':
        return Icons.event_available_rounded;
      case 'live_start':
        return Icons.videocam_rounded;
      case 'live_end':
        return Icons.check_circle_outline_rounded;
      case 'pending_auth':
      case 'pending_settlement':
        return Icons.schedule_rounded;
      case 'completed':
      case 'paid':
      case 'paied':
        return Icons.verified_rounded;
      case 'disputed':
        return Icons.gavel_rounded;
      case 'canceled':
      case 'timeout':
      case 'expired':
        return Icons.cancel_outlined;
      default:
        return Icons.info_outline_rounded;
    }
  }

  String _getStatusLabel(String status) {
    switch (status) {
      case 'created':
        return 'Open';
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
      case 'paied':
        return 'Completed';
      case 'disputed':
        return 'Disputed';
      case 'canceled':
        return 'Canceled';
      case 'timeout':
      case 'expired':
        return 'Expired';
      default:
        return status;
    }
  }
}
