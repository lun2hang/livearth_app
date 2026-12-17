import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geocoding/geocoding.dart';
import 'user_profile_screen.dart'; // 导入用户Profile视图
import 'stripe_wallet_screen.dart'; // 导入 Stripe 支付与收款设置
import 'models/task.dart';
import 'main.dart'; // 导入 MockAPI

class TaskDetailScreen extends StatefulWidget {
  final Task task;

  const TaskDetailScreen({super.key, required this.task});

  @override
  State<TaskDetailScreen> createState() => _TaskDetailScreenState();
}

class _TaskDetailScreenState extends State<TaskDetailScreen> {
  bool _isOwner = false;
  bool _isLoading = false;
  late Task _task = widget.task;
  String _displayAddress = '';

  @override
  void initState() {
    super.initState();
    _checkOwner();
    _fetchDetail();
    _resolveAddress();
  }

  Future<void> _fetchDetail() async {
    final detailedTask = await MockAPI.fetchTaskDetail(_task.id);
    if (detailedTask != null && mounted) {
      setState(() {
        _task = detailedTask;
      });
      _checkOwner();
      _resolveAddress();
    }
  }

  Future<void> _resolveAddress() async {
    // 优先使用格式化地址或选定地址名
    if (_task.formattedAddress != null && _task.formattedAddress!.isNotEmpty) {
      if (_task.addressText != null &&
          _task.addressText!.isNotEmpty &&
          _task.addressText != _task.formattedAddress) {
        if (mounted) {
          setState(() {
            _displayAddress = "${_task.addressText}, ${_task.formattedAddress}";
          });
        }
        return;
      }
      if (mounted) {
        setState(() {
          _displayAddress = _task.formattedAddress!;
        });
      }
      return;
    }

    if (_task.addressText != null && _task.addressText!.isNotEmpty) {
      if (mounted) {
        setState(() {
          _displayAddress = _task.addressText!;
        });
      }
      return;
    }

    // 如果未存文字，则动态对经纬度进行逆地理编码，拼装为美式地址顺序：[地名/街道], [城市], [州/省], [国家]
    try {
      List<Placemark> placemarks = await placemarkFromCoordinates(_task.lat, _task.lng);
      if (placemarks.isNotEmpty && mounted) {
        final p = placemarks.first;
        final parts = [
          p.name ?? p.street, // 地名/街道
          p.locality ?? p.subLocality, // 城市
          p.administrativeArea, // 州/省
          p.country, // 国家
        ].where((e) => e != null && e.isNotEmpty).toList();

        if (parts.isNotEmpty) {
          setState(() {
            _displayAddress = parts.join(', ');
          });
          return;
        }
      }
    } catch (e) {
      print("解析地址失败: $e");
    }

    if (mounted) {
      setState(() {
        _displayAddress = "位置坐标: ${_task.lat.toStringAsFixed(4)}, ${_task.lng.toStringAsFixed(4)}";
      });
    }
  }

  Future<void> _checkOwner() async {
    const storage = FlutterSecureStorage();
    final currentUserId = await storage.read(key: 'user_id');
    if (mounted && currentUserId != null) {
      setState(() {
        _isOwner = currentUserId == _task.userId;
      });
    }
  }

  Future<void> _handleCancel() async {
    // 弹窗确认
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(Icons.warning_amber_rounded, size: 48, color: Colors.orange),
            SizedBox(height: 16),
            Text('取消后无法恢复，您确定要取消这个需求吗？', textAlign: TextAlign.center),
          ],
        ),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('再想想'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('确定取消'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isLoading = true);
    final success = await MockAPI.cancelEntry(_task.id, 'task');
    setState(() => _isLoading = false);

    if (mounted) {
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('取消成功')));
        Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('取消失败，请重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('需求详情'),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 1,
      ),
      backgroundColor: Colors.grey[100],
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 封面图展示
            if (_task.coverImageUrl != null && _task.coverImageUrl!.isNotEmpty) ...[
              Container(
                width: double.infinity,
                height: 240,
                decoration: BoxDecoration(
                  color: Colors.grey[200],
                  borderRadius: BorderRadius.circular(12),
                  image: DecorationImage(
                    image: NetworkImage(_task.coverImageUrl!),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // 标题卡片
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
                  Text(
                    _task.title,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  // 位置信息 (位于标题正下方，全页唯一)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.location_on_outlined, size: 16, color: Colors.blue),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          _displayAddress.isNotEmpty ? _displayAddress : "正在解析位置...",
                          style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                        ),
                      ),
                      if (_task.distanceKm != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          "${_task.distanceKm} km",
                          style: const TextStyle(fontSize: 13, color: Colors.blue, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      // 缩小后的发布者信息 (点击跳转至个人主页)
                      GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => UserProfileScreen(
                                userId: _task.userId,
                                initialNickname: _task.nickname,
                                initialAvatar: _task.avatar,
                              ),
                            ),
                          );
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              backgroundImage: _task.avatar != null && _task.avatar!.isNotEmpty
                                  ? NetworkImage(_task.avatar!)
                                  : null,
                              radius: 12,
                              backgroundColor: Colors.grey[200],
                              child: _task.avatar == null || _task.avatar!.isEmpty
                                  ? const Icon(Icons.person, size: 16, color: Colors.grey)
                                  : null,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _task.nickname ?? "匿名用户",
                              style: TextStyle(fontSize: 13, color: Colors.grey[700], decoration: TextDecoration.underline),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.blue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          "\$${_task.budget.toStringAsFixed(2)}",
                          style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold),
                        ),
                      ),
                      Text(
                        _task.status,
                        style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            
            // 描述信息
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
                  const Text("详情", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text(
                    _task.description?.isNotEmpty == true ? _task.description! : "暂无描述",
                    style: const TextStyle(fontSize: 14, color: Colors.black87, height: 1.5),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 其他信息 (时间、ID)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  _buildInfoRow(Icons.lightbulb_outline, "ID", "${_task.id}"),
                  const Divider(height: 24),
                  _buildInfoRow(Icons.access_time, "发布时间", _formatTime(_task.createdAt)),
                  const Divider(height: 24),
                  _buildInfoRow(Icons.timer_outlined, "有效期", "${_formatTime(_task.validFrom)}\n至 ${_formatTime(_task.validTo)}"),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _isOwner
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: _buildProviderButton(),
              ),
            ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _isOwner ? _buildOwnerFab() : null,
    );
  }

  Widget? _buildOwnerFab() {
    if (['created', 'matched'].contains(_task.status)) {
      return SizedBox(
        width: MediaQuery.of(context).size.width / 3,
        child: ElevatedButton(
          onPressed: _isLoading ? null : _handleCancel,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.grey[300],
            foregroundColor: Colors.black87,
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          child: _isLoading
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('取消需求', style: TextStyle(fontSize: 16)),
        ),
      );
    }
    return null;
  }

  Widget _buildProviderButton() {
    return ElevatedButton(
      onPressed: _isLoading
          ? null
          : () async {
              setState(() => _isLoading = true);
              // 先检查当前供给者的 Stripe Connect 收款账户绑定状态
              final stripeStatus = await MockAPI.fetchStripeStatus();
              if (mounted && stripeStatus != null && !stripeStatus.stripeConnectOnboarded) {
                setState(() => _isLoading = false);
                final goOnboard = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('需要设置收款账户'),
                    content: const Text('根据合规要求，接单前请先设置您的 Stripe Connect 收款账户，以确保服务完成后能正常接收美元结算。'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('稍后再说'),
                      ),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.white),
                        child: const Text('去设置收款账户'),
                      ),
                    ],
                  ),
                );
                if (goOnboard == true && mounted) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const StripeWalletScreen()),
                  );
                }
                return;
              }

              final (success, errMsg) = await MockAPI.acceptTask(_task.id);
              if (mounted) {
                setState(() => _isLoading = false);
                if (success) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('接单成功！买家资金已预授权冻结'), backgroundColor: Colors.green),
                  );
                  Navigator.pop(context);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(errMsg ?? '接单失败，请重试'), backgroundColor: Colors.red),
                  );
                }
              }
            },
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        minimumSize: const Size(double.infinity, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      child: _isLoading
          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
          : const Text('立即接单', style: TextStyle(fontSize: 16)),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Colors.grey),
        const SizedBox(width: 8),
        Text(label, style: const TextStyle(color: Colors.grey)),
        const Spacer(),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.w500),
          textAlign: TextAlign.right,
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
