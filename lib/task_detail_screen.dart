import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api/dio_client.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geocoding/geocoding.dart';
import 'user_profile_screen.dart'; // 导入用户Profile视图
import 'stripe_wallet_screen.dart'; // 导入 Stripe 支付与收款设置
import 'models/task.dart';
import 'main.dart'; // 导入 MockAPI
import 'l10n/app_lang.dart';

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
        _displayAddress = "${AppLang.tr('位置坐标', 'Coords')}: ${_task.lat.toStringAsFixed(4)}, ${_task.lng.toStringAsFixed(4)}";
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
          children: [
            const Icon(Icons.warning_amber_rounded, size: 48, color: Colors.orange),
            const SizedBox(height: 16),
            Text(
              ctx.tr('取消后无法恢复，您确定要取消这个需求吗？', 'This cannot be undone. Are you sure you want to cancel this request?'),
              textAlign: TextAlign.center,
            ),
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
    final success = await MockAPI.cancelEntry(_task.id, 'task');
    setState(() => _isLoading = false);

    if (mounted) {
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('取消成功', 'Canceled'))));
        Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('取消失败，请重试', 'Cancellation failed. Please retry.'))));
      }
    }
  }

  Future<void> _copyShareLink() async {
    final shareUrl = '${DioClient.shareBaseUrl}/share/task/${_task.id}';
    await Clipboard.setData(ClipboardData(text: shareUrl));
    HapticFeedback.lightImpact();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Share link copied! Paste anywhere to share.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('需求详情', 'Request Details')),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 1,
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share_rounded),
            tooltip: 'Copy share link',
            onPressed: _copyShareLink,
          ),
        ],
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
                          _displayAddress.isNotEmpty ? _displayAddress : context.tr("正在解析位置...", "Resolving location..."),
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
                              _task.nickname ?? context.tr("匿名用户", "Anonymous"),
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
                  Text(context.tr("详情", "Details"), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text(
                    _task.description?.isNotEmpty == true ? _task.description! : context.tr("暂无描述", "No description"),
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
                  _buildInfoRow(Icons.access_time, context.tr("发布时间", "Posted At"), _formatTime(_task.createdAt)),
                  const Divider(height: 24),
                  _buildInfoRow(
                    Icons.timer_outlined,
                    context.tr("有效期", "Schedule"),
                    "${_formatTime(_task.validFrom)}\n${context.tr('至', 'to')} ${_formatTime(_task.validTo)}",
                  ),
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
              : Text(context.tr('取消需求', 'Cancel Request'), style: const TextStyle(fontSize: 16)),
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
                    title: Text(ctx.tr('需要设置收款账户', 'Payout Account Required')),
                    content: Text(
                      ctx.tr(
                        '根据合规要求，接单前请先设置您的 Stripe Connect 收款账户，以确保服务完成后能正常接收美元结算。',
                        'Before accepting requests, please set up your Stripe Connect payout account so you can receive USD payouts upon completion.',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(ctx.tr('稍后再说', 'Later')),
                      ),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.orange, foregroundColor: Colors.white),
                        child: Text(ctx.tr('去设置收款账户', 'Set Up Payouts')),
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
                    SnackBar(
                      content: Text(context.tr('接单成功！买家资金已预授权冻结', 'Request accepted! Viewer funds pre-authorized.')),
                      backgroundColor: Colors.green,
                    ),
                  );
                  Navigator.pop(context);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(errMsg ?? context.tr('接单失败，请重试', 'Failed to accept request.')), backgroundColor: Colors.red),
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
          : Text(context.tr('立即接单', 'Accept Request'), style: const TextStyle(fontSize: 16)),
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
