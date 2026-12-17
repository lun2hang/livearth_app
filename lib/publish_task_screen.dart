import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'date_time_picker.dart'; // 导入时间选择器
import 'models/task.dart';
import 'main.dart'; // 导入 MockAPI
import 'location_picker_screen.dart'; // 导入地点选择器
import 'services/stripe_payment_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PublishTaskScreen extends StatefulWidget {
  const PublishTaskScreen({super.key});

  @override
  State<PublishTaskScreen> createState() => _PublishTaskScreenState();
}

class _PublishTaskScreenState extends State<PublishTaskScreen> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();
  final TextEditingController _budgetController = TextEditingController();

  // 0: 1小时内有效 (默认), 1: 预约未来时间
  int _selectedDurationType = 0;
  
  // 封面与状态
  File? _coverImage;
  bool _isPublishing = false;
  SelectedLocation? _selectedLocation;

  // 时间状态管理 (预约模式默认 1 小时后开始，持续 30 分钟)
  DateTime _startTime = DateTime.now().add(const Duration(hours: 1));
  late DateTime _endTime = _startTime.add(const Duration(minutes: 30));

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    _budgetController.dispose();
    super.dispose();
  }
  
  // 显示图片来源选择弹窗
  Future<void> _showImageSourceDialog() async {
    await showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('从相册选择'),
              onTap: () {
                Navigator.of(context).pop();
                _pickAndCropImage(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('拍照'),
              onTap: () {
                Navigator.of(context).pop();
                _pickAndCropImage(ImageSource.camera);
              },
            ),
          ],
        ),
      ),
    );
  }

  // 选择、裁剪封面
  Future<void> _pickAndCropImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(source: source);
      if (pickedFile == null) return;

      final croppedFile = await ImageCropper().cropImage(
        sourcePath: pickedFile.path,
        aspectRatio: const CropAspectRatio(ratioX: 16, ratioY: 9), // 采用 16:9 更适合信息流封面
        maxWidth: 800,
        maxHeight: 450,
        compressFormat: ImageCompressFormat.jpg,
        compressQuality: 80,
        uiSettings: [
          AndroidUiSettings(toolbarTitle: '裁剪封面', toolbarColor: Colors.blue, toolbarWidgetColor: Colors.white, initAspectRatio: CropAspectRatioPreset.ratio16x9, lockAspectRatio: true),
          IOSUiSettings(title: '裁剪封面', aspectRatioLockEnabled: true, resetAspectRatioEnabled: false),
        ],
      );

      if (croppedFile == null) return;
      setState(() => _coverImage = File(croppedFile.path));
    } catch (e) {
      print("选择封面失败: $e");
    }
  }

  Future<void> _handlePublish() async {
    if (_isPublishing) return;

    final budget = double.tryParse(_budgetController.text.trim()) ?? 0.0;
    if (budget < 1.0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('需求预算最低为 \$1.00 USD')),
      );
      return;
    }

    setState(() => _isPublishing = true);

    // 1. 方案 2A: 发布需求前校验是否已绑定支付卡，未绑卡则引导用原生 PaymentSheet 绑卡
    final stripeStatus = await MockAPI.fetchStripeStatus();
    if (mounted && stripeStatus != null && !stripeStatus.hasPaymentMethod) {
      setState(() => _isPublishing = false);
      final goBind = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('需要先绑定支付卡'),
          content: const Text('发布需求前需先绑定一张可用支付卡（发布时不会扣费，仅在供给者接单时预授权冻结金额）。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('稍后再说'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blue, foregroundColor: Colors.white),
              child: const Text('立即绑卡'),
            ),
          ],
        ),
      );
      if (goBind != true || !mounted) return;

      setState(() => _isPublishing = true);
      final bindRes = await StripePaymentService.setupPaymentCard();
      if (!mounted) return;
      if (!bindRes.success) {
        setState(() => _isPublishing = false);
        if (!bindRes.canceled && bindRes.message != null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(bindRes.message!)));
        }
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('绑卡成功，正在发布需求...')));
    }

    const storage = FlutterSecureStorage();
    final userId = await storage.read(key: 'user_id') ?? "user_current";

    // 2. 组装 Task 数据 (快捷默认 1 小时内有效)
    final nowUtc = DateTime.now().toUtc();
    final newTask = Task(
      id: 0,
      userId: userId,
      title: _titleController.text.isEmpty ? "未命名需求" : _titleController.text,
      description: _bodyController.text,
      lat: _selectedLocation?.lat ?? 35.6595,
      lng: _selectedLocation?.lng ?? 139.7005,
      addressText: _selectedLocation?.addressText,
      placeId: _selectedLocation?.placeId,
      formattedAddress: _selectedLocation?.formattedAddress,
      budget: budget,
      status: "created",
      createdAt: nowUtc.toIso8601String(),
      validFrom: _selectedDurationType == 0
          ? nowUtc.toIso8601String()
          : _startTime.toUtc().toIso8601String(),
      validTo: _selectedDurationType == 0
          ? nowUtc.add(const Duration(hours: 1)).toIso8601String()
          : _endTime.toUtc().toIso8601String(),
    );

    // 3. 调用后端创建接口
    final (ok, errMsg) = await MockAPI.publishTask(newTask, coverFile: _coverImage);

    if (mounted) {
      setState(() => _isPublishing = false);
      if (ok) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('需求发布成功')));
        Navigator.pop(context);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errMsg ?? '发布需求失败，请重试'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('发布需求'),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 1,
      ),
      backgroundColor: Colors.white, // 内容社区通常背景是白色
      // [需求 4] 点击空白处收起键盘，以便预览页面和点击底部按钮
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 封面图片区域
              GestureDetector(
                onTap: _showImageSourceDialog,
                child: Container(
                  width: double.infinity,
                  height: 180,
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    borderRadius: BorderRadius.circular(12),
                    image: _coverImage != null
                        ? DecorationImage(image: FileImage(_coverImage!), fit: BoxFit.cover)
                        : null,
                  ),
                  child: _coverImage == null
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add_a_photo, size: 40, color: Colors.grey[400]),
                            const SizedBox(height: 8),
                            Text("添加封面图 (选填)", style: TextStyle(color: Colors.grey[500])),
                          ],
                        )
                      : const Align(
                          alignment: Alignment.topRight,
                          child: Padding(
                            padding: EdgeInsets.all(8.0),
                            child: CircleAvatar(backgroundColor: Colors.black54, radius: 16, child: Icon(Icons.edit, size: 16, color: Colors.white)),
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 16),

              // [需求 1] 顶部输入title，输入框高度是1行
              TextField(
                controller: _titleController,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  hintText: '想看什么？',
                  hintStyle: TextStyle(color: Colors.grey[400], fontWeight: FontWeight.normal),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const Divider(),

              // 预算输入 (左对齐，去除货币符号)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4.0),
                child: Row(
                  children: [
                    Icon(Icons.attach_money, color: Colors.blue[600]),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _budgetController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: const TextStyle(fontSize: 16),
                        decoration: InputDecoration(
                          hintText: '悬赏预算 (USD，最低 \$1.00)',
                          hintStyle: TextStyle(color: Colors.grey[400]),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 8.0),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(),

              // [需求 2] POI 地点选择
              InkWell(
                onTap: () async {
                  final result = await Navigator.push<SelectedLocation>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => LocationPickerScreen(
                        initialLat: _selectedLocation?.lat,
                        initialLng: _selectedLocation?.lng,
                      ),
                    ),
                  );
                  if (result != null) {
                    setState(() {
                      _selectedLocation = result;
                    });
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12.0),
                  child: Row(
                    children: [
                      Icon(Icons.location_on, color: Colors.blue[600]),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _selectedLocation?.addressText ?? "添加地点",
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: _selectedLocation != null ? FontWeight.bold : FontWeight.normal,
                                color: _selectedLocation != null ? Colors.black : Colors.grey[400],
                              ),
                            ),
                            if (_selectedLocation != null)
                              Text(
                                _selectedLocation!.formattedAddress ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                              ),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey),
                    ],
                  ),
                ),
              ),
              const Divider(),

              // [需求 3] 2个互斥的选项，默认选中 1 小时内有效
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: Row(
                  children: [
                    const Text("有效时间：", style: TextStyle(fontSize: 16)),
                    const SizedBox(width: 8),
                    _buildDurationOption(0, "1小时内有效"),
                    const SizedBox(width: 12),
                    _buildDurationOption(1, "预约未来时间"),
                  ],
                ),
              ),
              
              // [需求 1 & 2] 如果选中"预约未来时间"，显示开始和结束时间选择器 (最短 15 分钟)
              if (_selectedDurationType == 1) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    _buildTimeBox("开始", _startTime, (newTime) {
                      setState(() {
                        _startTime = newTime;
                        final minEndTime = _startTime.add(const Duration(minutes: 15));
                        if (_endTime.isBefore(minEndTime)) {
                          _endTime = _startTime.add(const Duration(minutes: 30));
                        }
                      });
                    }, minimumDate: DateTime.now()),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Icon(Icons.arrow_forward, color: Colors.grey, size: 20),
                    ),
                    _buildTimeBox("结束", _endTime, (newTime) {
                      setState(() {
                        _endTime = newTime;
                      });
                    }, minimumDate: _startTime.add(const Duration(minutes: 15))),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              
              const Divider(),

              // [需求 4] 正文输入区，输入框高度是5行
              TextField(
                controller: _bodyController,
                maxLines: 5,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: '补充现场细节或具体要求...',
                  hintStyle: TextStyle(color: Colors.grey[400]),
                  border: InputBorder.none,
                ),
              ),
            ],
          ),
        ),
      ),
      // 底部固定按钮区域
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: ElevatedButton(
            onPressed: _handlePublish,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: _isPublishing
                ? const SizedBox(
                    height: 24,
                    width: 24,
                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                  )
                : const Text('发布需求', style: TextStyle(fontSize: 16)),
          ),
        ),
      ),
    );
  }

  // 辅助方法：构建互斥选项按钮
  Widget _buildDurationOption(int value, String label) {
    final isSelected = _selectedDurationType == value;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedDurationType = value;
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? Colors.blue.withOpacity(0.1) : Colors.grey[100],
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? Colors.blue : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.blue : Colors.black54,
            fontSize: 14,
          ),
        ),
      ),
    );
  }

  // 辅助方法：构建时间显示框
  Widget _buildTimeBox(String label, DateTime time, Function(DateTime) onTimeChanged, {DateTime? minimumDate}) {
    return Expanded(
      child: InkWell(
        onTap: () async {
          // 确保 initialDateTime 不早于 minimumDate，防止崩溃
          DateTime initial = time;
          if (minimumDate != null && initial.isBefore(minimumDate!)) {
            initial = minimumDate!;
          }

          // 调用新的时间选择器
          final picked = await showDateTimePicker(
            context: context,
            initialDateTime: initial,
            minimumDate: minimumDate,
          );
          if (picked != null) {
            onTimeChanged(picked);
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.grey[100],
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
              const SizedBox(height: 4),
              Text(
                "${time.month}月${time.day}日 ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}",
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}