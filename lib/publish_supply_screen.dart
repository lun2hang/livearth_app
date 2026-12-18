import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'date_time_picker.dart'; // 导入时间选择器
import 'models/supply.dart';
import 'main.dart'; // 导入 MockAPI
import 'location_picker_screen.dart'; // 导入地点选择器
import 'stripe_wallet_screen.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'l10n/app_lang.dart';

class PublishSupplyScreen extends StatefulWidget {
  const PublishSupplyScreen({super.key});

  @override
  State<PublishSupplyScreen> createState() => _PublishSupplyScreenState();
}

class _PublishSupplyScreenState extends State<PublishSupplyScreen> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();
  final TextEditingController _priceController = TextEditingController();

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
    _priceController.dispose();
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
              title: Text(context.tr('从相册选择', 'Choose from Photos')),
              onTap: () {
                Navigator.of(context).pop();
                _pickAndCropImage(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: Text(context.tr('拍照', 'Take Photo')),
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
        aspectRatio: const CropAspectRatio(ratioX: 16, ratioY: 9),
        maxWidth: 800,
        maxHeight: 450,
        compressFormat: ImageCompressFormat.jpg,
        compressQuality: 80,
        uiSettings: [
          AndroidUiSettings(toolbarTitle: AppLang.tr('裁剪封面', 'Crop Cover'), toolbarColor: Colors.orange, toolbarWidgetColor: Colors.white, initAspectRatio: CropAspectRatioPreset.ratio16x9, lockAspectRatio: true),
          IOSUiSettings(title: AppLang.tr('裁剪封面', 'Crop Cover'), aspectRatioLockEnabled: true, resetAspectRatioEnabled: false),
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

    final price = double.tryParse(_priceController.text.trim()) ?? 0.0;
    if (price < 1.0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('服务价格最低为 \$1.00 USD', 'Minimum price is \$1.00 USD'))),
      );
      return;
    }

    setState(() => _isPublishing = true);

    // 1. 发布供给前校验 Stripe Connect 收款账户是否已完成认证
    final stripeStatus = await MockAPI.fetchStripeStatus();
    if (mounted && stripeStatus != null && !stripeStatus.stripeConnectOnboarded) {
      setState(() => _isPublishing = false);
      final goOnboard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.tr('需要设置收款账户', 'Payout Account Required')),
          content: Text(
            ctx.tr(
              '发布供给前请先完成 Stripe Connect 收款账户认证，以确保订单完成后能正常接收美元结算。',
              'Please complete Stripe Connect payout setup before publishing so you can receive USD payouts.',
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

    const storage = FlutterSecureStorage();
    final userId = await storage.read(key: 'user_id') ?? "user_current";

    // 2. 组装 Supply 数据 (快捷默认 1 小时内有效)
    final nowUtc = DateTime.now().toUtc();
    final newSupply = Supply(
      id: 0,
      userId: userId,
      title: _titleController.text.isEmpty ? AppLang.tr("未命名供给", "Untitled Stream") : _titleController.text,
      description: _bodyController.text,
      lat: _selectedLocation?.lat ?? 35.6595,
      lng: _selectedLocation?.lng ?? 139.7005,
      addressText: _selectedLocation?.addressText,
      placeId: _selectedLocation?.placeId,
      formattedAddress: _selectedLocation?.formattedAddress,
      rating: 5.0,
      price: price,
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
    final (ok, errMsg) = await MockAPI.publishSupply(newSupply, coverFile: _coverImage);

    if (mounted) {
      setState(() => _isPublishing = false);
      if (ok) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('供给发布成功', 'Live stream published!'))));
        Navigator.pop(context);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errMsg ?? context.tr('发布供给失败，请重试', 'Failed to publish stream.')), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('发布验看服务', 'Offer Local Inspection')),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 1,
      ),
      backgroundColor: Colors.white,
      // 点击空白处收起键盘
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
                            Text(context.tr("添加封面图 (选填)", "Add Cover Photo (Optional)"), style: TextStyle(color: Colors.grey[500])),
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

              // 标题输入
              TextField(
                controller: _titleController,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  hintText: context.tr('能覆盖哪片区域的现场验看？（如：曼哈顿看房代签到）', 'Area & inspections you cover (e.g. Manhattan apt checks)'),
                  hintStyle: TextStyle(color: Colors.grey[400], fontWeight: FontWeight.normal),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const Divider(),

              // 价格输入 (左对齐，去除货币符号)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4.0),
                child: Row(
                  children: [
                    Icon(Icons.attach_money, color: Colors.orange[600]),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _priceController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: const TextStyle(fontSize: 16),
                        decoration: InputDecoration(
                          hintText: context.tr('服务价格 (USD，最低 \$1.00)', 'Price in USD (min \$1.00)'),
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

              // POI 地点选择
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
                      Icon(Icons.location_on, color: Colors.orange[600]), // 橙色图标
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _selectedLocation?.addressText ?? context.tr("添加地点", "Add Location"),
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

              // 时效选项 (默认 1 小时内有效)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: Row(
                  children: [
                    Text(context.tr("有效时间：", "Valid:"), style: const TextStyle(fontSize: 16)),
                    const SizedBox(width: 8),
                    _buildDurationOption(0, context.tr("1小时内有效", "Next 1 Hour")),
                    const SizedBox(width: 12),
                    _buildDurationOption(1, context.tr("预约未来时间", "Schedule")),
                  ],
                ),
              ),

              // 自定义时间选择器 (最短 15 分钟)
              if (_selectedDurationType == 1) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    _buildTimeBox(context.tr("开始", "Start"), _startTime, (newTime) {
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
                    _buildTimeBox(context.tr("结束", "End"), _endTime, (newTime) {
                      setState(() {
                        _endTime = newTime;
                      });
                    }, minimumDate: _startTime.add(const Duration(minutes: 15))),
                  ],
                ),
                const SizedBox(height: 8),
              ],

              const Divider(),

              // 正文输入
              TextField(
                controller: _bodyController,
                maxLines: 5,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: context.tr('介绍你的本地优势、可核查项目与响应时间...', 'Share your local area, checks supported, and availability...'),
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
              backgroundColor: Colors.orange,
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
                : Text(context.tr('发布供给', 'Publish Stream'), style: const TextStyle(fontSize: 16)),
          ),
        ),
      ),
    );
  }

  // 辅助方法：构建互斥选项按钮 (橙色主题)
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
          color: isSelected ? Colors.orange.withOpacity(0.1) : Colors.grey[100],
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? Colors.orange : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.orange : Colors.black54,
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
          DateTime initial = time;
          if (minimumDate != null && initial.isBefore(minimumDate!)) {
            initial = minimumDate!;
          }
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
                context.tr(
                  "${time.month}月${time.day}日 ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}",
                  "${time.month}/${time.day} ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}",
                ),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}