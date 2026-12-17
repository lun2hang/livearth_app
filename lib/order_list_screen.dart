import 'package:flutter/material.dart';
import 'models/order.dart';
import 'main.dart';
import 'order_detail_screen.dart';
import 'chat_screen.dart'; // 导入 RtmManager

class OrderListScreen extends StatefulWidget {
  const OrderListScreen({super.key});

  @override
  State<OrderListScreen> createState() => _OrderListScreenState();
}

class _OrderListScreenState extends State<OrderListScreen> {
  List<OrderWithDetails> _orders = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final orders = await MockAPI.fetchUserOrders();
    if (mounted) {
      setState(() {
        _orders = orders;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的订单'),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 1,
      ),
      backgroundColor: Colors.grey[100],
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _orders.isEmpty
              ? const Center(child: Text("暂无订单记录", style: TextStyle(color: Colors.grey)))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _orders.length,
                  itemBuilder: (context, index) {
                    final order = _orders[index];
                    return _buildOrderCard(order);
                  },
                ),
    );
  }

  Widget _buildOrderCard(OrderWithDetails order) {
    // 根据是否有 taskId 判断是需求订单还是供给订单
    final isTaskOrder = order.taskId != null;
    final title = isTaskOrder ? "需求订单 #${order.taskId}" : "供给订单 #${order.supplyId}";
    final icon = isTaskOrder ? Icons.lightbulb_outline : Icons.camera_roll_outlined;
    final color = isTaskOrder ? Colors.blue : Colors.orange;

    return Stack(
      children: [
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.grey.shade200)),
          child: ListTile(
            onTap: () async {
              final result = await Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => OrderDetailScreen(order: order)),
              );
              if (result == true) {
                _loadData(); // 刷新列表
              }
            },
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, color: color),
            ),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.attach_money, size: 16, color: Colors.red),
                    Text(order.amount.toStringAsFixed(2), style: const TextStyle(fontSize: 13, color: Colors.red, fontWeight: FontWeight.bold)),
                    const SizedBox(width: 12),
                    Icon(_getStatusIcon(order.status), size: 16, color: _getStatusColor(order.status)),
                    const SizedBox(width: 4),
                    Text(_getStatusLabel(order.status), style: TextStyle(fontSize: 13, color: _getStatusColor(order.status), fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 4),
                Text("消费者: ${order.consumer.nickname ?? order.consumer.username}", style: TextStyle(fontSize: 12, color: Colors.grey[700])),
                Text("供给者: ${order.provider.nickname ?? order.provider.username}", style: TextStyle(fontSize: 12, color: Colors.grey[700])),
                Text("开始时间: ${_formatTime(order.startTime ?? order.createdAt)}", style: TextStyle(fontSize: 12, color: Colors.grey[600])),
              ],
            ),
            isThreeLine: true,
          ),
        ),
        // 右上角红点
        Positioned(
          right: 12,
          top: 12,
          child: ValueListenableBuilder<Map<String, int>>(
            valueListenable: RtmManager().unreadCountsNotifier,
            builder: (context, counts, child) {
              final count = counts[order.id.toString()] ?? 0;
              if (count == 0) return const SizedBox.shrink();
              return Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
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
      return "${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}";
    } catch (e) {
      return iso;
    }
  }

  String _getStatusLabel(String status) {
    switch (status) {
      case 'matched':
        return '已匹配';
      case 'live_start':
        return '通话中';
      case 'live_end':
        return '待重连/确认';
      case 'pending_settlement':
        return '待结算(24h)';
      case 'paid':
      case 'paied':
        return '已结算';
      case 'disputed':
        return '申诉止付中';
      case 'canceled':
        return '已取消';
      case 'timeout':
        return '已超时';
      default:
        return status;
    }
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'created':
      case 'matched':
      case 'live_start':
        return Colors.blue;
      case 'paid':
      case 'paied':
      case 'completed':
        return Colors.green;
      case 'pending_settlement':
        return Colors.orange;
      case 'canceled':
        return Colors.grey;
      case 'timeout':
      case 'disputed':
        return Colors.red;
      default:
        return Colors.orange;
    }
  }

  IconData _getStatusIcon(String status) {
    switch (status) {
      case 'created':
      case 'matched':
        return Icons.check_circle_outline;
      case 'live_start':
        return Icons.videocam;
      case 'pending_settlement':
        return Icons.hourglass_bottom;
      case 'paid':
      case 'paied':
      case 'completed':
        return Icons.task_alt;
      case 'disputed':
        return Icons.gavel_outlined;
      case 'canceled':
        return Icons.cancel_outlined;
      case 'timeout':
        return Icons.timer_off_outlined;
      default:
        return Icons.info_outline;
    }
  }
}