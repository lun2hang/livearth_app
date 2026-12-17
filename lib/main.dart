import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:dio/dio.dart'; // 导入 Dio 以处理异常
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'api/dio_client.dart';
import 'models/task.dart';
import 'models/supply.dart';
import 'models/order.dart';
import 'models/user_profile.dart';
import 'models/stripe_model.dart';
import 'profile_screen.dart'; // 导入新的用户中心页面
import 'search_screen.dart'; // 导入搜索页面
import 'publish_task_screen.dart'; // 导入需求发布页
import 'publish_supply_screen.dart'; // 导入供给发布页
import 'task_detail_screen.dart'; // 导入需求详情页
import 'supply_detail_screen.dart'; // 导入供给详情页
import 'order_list_screen.dart'; // 导入订单列表页
import 'call_screen.dart'; // 导入通话页面
import 'chat_screen.dart'; // 导入 ChatScreen 以使用 RtmManager
import 'services/stripe_payment_service.dart';
import 'services/location_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await StripePaymentService.init();
  runApp(const MyApp());
}

// ---------------------------------------------------------------------------
// 1. Mock API 接口层 (占位符)
// 已替换为真实网络请求 (FastAPI)
// ---------------------------------------------------------------------------
class MockAPI {
  // 获取用户定位参数 (lat, lng) 供后端计算真实距离
  static Future<Map<String, dynamic>> _getUserLocationParams() async {
    const storage = FlutterSecureStorage();
    String? lat = await storage.read(key: 'latitude');
    String? lng = await storage.read(key: 'longitude');

    if (lat == null || lng == null) {
      try {
        bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
        if (serviceEnabled) {
          Position pos = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.medium,
            timeLimit: const Duration(seconds: 2),
          );
          lat = pos.latitude.toString();
          lng = pos.longitude.toString();
          await storage.write(key: 'latitude', value: lat);
          await storage.write(key: 'longitude', value: lng);
        }
      } catch (_) {}
    }

    if (lat != null && lng != null) {
      return {'user_lat': lat, 'user_lng': lng};
    }
    return {};
  }

  // 获取任务/供给列表
  static Future<List<dynamic>> fetchFeedItems({required bool isConsumer}) async {
    final dio = DioClient().dio;
    
    final Map<String, dynamic> queryParams = {'is_consumer': isConsumer};
    final locParams = await _getUserLocationParams();
    queryParams.addAll(locParams);

    try {
      // 统一调用 /feed 接口，通过 query 参数区分角色
      final response = await dio.get(
        '/feed',
        queryParameters: queryParams,
      );
      final List<dynamic> data = response.data;

      if (isConsumer) {
        // 消费者模式下：看到的是“供给列表” (Supply)
        return data
            .map<dynamic>((json) => Supply.fromJson(json))
            .toList();
      } else {
        // 供给者模式下：看到的是“需求列表” (Task)
        return data
            .map<dynamic>((json) => Task.fromJson(json))
            .toList();
      }
    } catch (e) {
      print("API 请求失败: $e");
      return <dynamic>["加载失败，请检查网络连接"];
    }
  }

  static String _extractErrorMessage(Object e, String fallback) {
    if (e is DioException && e.response?.data != null) {
      final data = e.response!.data;
      if (data is Map && data['detail'] != null) {
        return data['detail'].toString();
      }
      return data.toString();
    }
    return fallback;
  }

  // 发布需求 (返回成功状态和错误原因)
  static Future<(bool, String?)> publishTask(Task task, {File? coverFile}) async {
    final dio = DioClient().dio;
    try {
      final formData = FormData.fromMap({
        'item_data': jsonEncode(task.toJson()),
        if (coverFile != null)
          'cover_file': await MultipartFile.fromFile(coverFile.path, filename: 'cover.jpg'),
      });

      final response = await dio.post(
        '/create',
        data: formData,
        queryParameters: {'is_consumer': true},
      );
      print("API响应 (Task): ${response.data}");
      return (true, null);
    } catch (e) {
      print("API调用: 发布需求失败 -> $e");
      return (false, _extractErrorMessage(e, '发布需求失败，请稍后重试'));
    }
  }

  // 发布供给 (返回成功状态和错误原因)
  static Future<(bool, String?)> publishSupply(Supply supply, {File? coverFile}) async {
    final dio = DioClient().dio;
    try {
      final formData = FormData.fromMap({
        'item_data': jsonEncode(supply.toJson()),
        if (coverFile != null)
          'cover_file': await MultipartFile.fromFile(coverFile.path, filename: 'cover.jpg'),
      });

      final response = await dio.post(
        '/create',
        data: formData,
        queryParameters: {'is_consumer': false},
      );
      print("API响应 (Supply): ${response.data}");
      return (true, null);
    } catch (e) {
      print("API调用: 发布供给失败 -> $e");
      return (false, _extractErrorMessage(e, '发布供给失败，请稍后重试'));
    }
  }

  // 搜索功能
  static Future<List<dynamic>> search(String query, bool isConsumer) async {
    final dio = DioClient().dio;
    
    final Map<String, dynamic> queryParams = {
      'q': query,
      'is_consumer': isConsumer,
    };
    final locParams = await _getUserLocationParams();
    queryParams.addAll(locParams);

    try {
      final response = await dio.get(
        '/search',
        queryParameters: queryParams,
      );
      // 后端返回结构: {"query": "...", "target": "...", "results": [...]}
      final List<dynamic> data = response.data['results'];

      if (isConsumer) {
        return data.map<dynamic>((json) => Supply.fromJson(json)).toList();
      } else {
        return data.map<dynamic>((json) => Task.fromJson(json)).toList();
      }
    } catch (e) {
      print("API调用: 搜索失败 -> $e");
      return <dynamic>[];
    }
  }

  // 获取单个需求详情
  static Future<Task?> fetchTaskDetail(int taskId) async {
    final dio = DioClient().dio;
    final locParams = await _getUserLocationParams();
    try {
      final response = await dio.get('/task/$taskId', queryParameters: locParams);
      return Task.fromJson(response.data);
    } catch (e) {
      print("API调用: 获取需求详情失败 -> $e");
      return null;
    }
  }

  // 获取单个供给详情
  static Future<Supply?> fetchSupplyDetail(int supplyId) async {
    final dio = DioClient().dio;
    final locParams = await _getUserLocationParams();
    try {
      final response = await dio.get('/supply/$supplyId', queryParameters: locParams);
      return Supply.fromJson(response.data);
    } catch (e) {
      print("API调用: 获取供给详情失败 -> $e");
      return null;
    }
  }

  // 获取单个订单详情
  static Future<OrderWithDetails?> fetchOrderDetail(int orderId) async {
    final dio = DioClient().dio;
    try {
      final response = await dio.get('/orders/$orderId');
      return OrderWithDetails.fromJson(response.data);
    } catch (e) {
      print("API调用: 获取订单详情失败 -> $e");
      return null;
    }
  }

  // 获取对外只读的用户公开 Profile (包含历史发布数与成功成交数)
  static Future<UserProfilePublic?> fetchUserProfile(String userId) async {
    final dio = DioClient().dio;
    try {
      final response = await dio.get('/users/$userId/profile');
      return UserProfilePublic.fromJson(response.data);
    } catch (e) {
      print("API调用: 获取用户Profile失败 -> $e");
      return null;
    }
  }

  // --- Stripe 支付与收款 API ---

  // 获取当前用户的 Stripe 状态 (是否绑卡、是否绑定 Connect 收款账户、KYC 认证状态)
  static Future<StripeStatusResponse?> fetchStripeStatus() async {
    final dio = DioClient().dio;
    try {
      final response = await dio.get('/stripe/connect/status');
      return StripeStatusResponse.fromJson(response.data);
    } catch (e) {
      print("API调用: 获取Stripe状态失败 -> $e");
      return null;
    }
  }

  // 消费者创建 SetupIntent (获取 client_secret + ephemeral_key)
  static Future<SetupIntentResponse?> createStripeSetupIntent() async {
    final dio = DioClient().dio;
    try {
      final response = await dio.post('/stripe/setup-intent');
      return SetupIntentResponse.fromJson(response.data);
    } catch (e) {
      print("API调用: 创建Stripe SetupIntent失败 -> $e");
      return null;
    }
  }

  // 绑卡完成后同步默认支付卡到后端
  static Future<bool> syncStripePaymentMethods({String? paymentMethodId}) async {
    final dio = DioClient().dio;
    try {
      await dio.post('/stripe/payment-methods/sync', data: {
        if (paymentMethodId != null) 'payment_method_id': paymentMethodId,
      });
      return true;
    } catch (e) {
      print("API调用: 同步Stripe默认卡失败 -> $e");
      return false;
    }
  }

  // 供给者创建/获取 Stripe Connect Express Onboarding 引导链接
  static Future<ConnectAccountLinkResponse?> createStripeConnectAccountLink() async {
    final dio = DioClient().dio;
    try {
      final response = await dio.post('/stripe/connect/account-link');
      return ConnectAccountLinkResponse.fromJson(response.data);
    } catch (e) {
      print("API调用: 创建Stripe Connect Account Link失败 -> $e");
      return null;
    }
  }

  // 获取当前用户的发布需求历史 (Task)
  static Future<List<Task>> fetchUserTasks() async {
    final dio = DioClient().dio;
    try {
      final response = await dio.get('/history/task');
      final List<dynamic> data = response.data;
      return data.map((json) => Task.fromJson(json)).toList();
    } catch (e) {
      print("API调用: 获取需求历史失败 -> $e");
      return [];
    }
  }

  // 获取当前用户的发布供给历史 (Supply)
  static Future<List<Supply>> fetchUserSupplies() async {
    final dio = DioClient().dio;
    try {
      // 假设后端有对应的 /history/supply 接口，如果只有 task 接口，请根据实际情况调整
      final response = await dio.get('/history/supply');
      final List<dynamic> data = response.data;
      return data.map((json) => Supply.fromJson(json)).toList();
    } catch (e) {
      print("API调用: 获取供给历史失败 -> $e");
      return [];
    }
  }

  // 接单 (供给者接受需求 - 方案 2A 静默预授权)
  static Future<(bool, String?)> acceptTask(int taskId) async {
    final dio = DioClient().dio;
    try {
      final response = await dio.post('/orders/task/$taskId/accept');
      print("API响应 (Accept Task): ${response.data}");
      return (true, null);
    } catch (e) {
      print("API调用: 接单失败 -> $e");
      return (false, _extractErrorMessage(e, '接单失败，请重试'));
    }
  }

  // 预订供给 (返回是否需要拉起 PaymentSheet 预授权)
  static Future<BookSupplyResponse> bookSupply(int supplyId) async {
    final dio = DioClient().dio;
    try {
      final response = await dio.post('/orders/supply/$supplyId/book');
      print("API响应 (Book Supply): ${response.data}");
      return BookSupplyResponse.fromJson(response.data as Map<String, dynamic>);
    } catch (e) {
      print("API调用: 预订失败 -> $e");
      return BookSupplyResponse(
        success: false,
        errorMessage: _extractErrorMessage(e, '预订失败，请重试'),
      );
    }
  }

  // Supply 预订 PaymentSheet 授权成功后确认订单
  static Future<bool> confirmBookingAuth(int orderId) async {
    final dio = DioClient().dio;
    try {
      await dio.post('/orders/$orderId/confirm-auth');
      return true;
    } catch (e) {
      print("API调用: 确认预授权失败 -> $e");
      return false;
    }
  }

  // Supply 预订 PaymentSheet 取消后立即释放锁单
  static Future<void> abortBooking(int orderId) async {
    final dio = DioClient().dio;
    try {
      await dio.post('/orders/$orderId/abort-booking');
    } catch (e) {
      print("API调用: 释放锁单失败 -> $e");
    }
  }

  // 获取取消订单的违约金预估
  static Future<CancelPreviewResponse?> fetchCancelPreview(int orderId) async {
    final dio = DioClient().dio;
    try {
      final response = await dio.get('/orders/$orderId/cancel-preview');
      return CancelPreviewResponse.fromJson(response.data as Map<String, dynamic>);
    } catch (e) {
      print("API调用: 获取取消违约金预估失败 -> $e");
      return null;
    }
  }

  // 取消发布 (Task/Supply/Order)
  static Future<(bool, Map<String, dynamic>?, String?)> cancelEntryDetailed(int id, String type) async {
    final dio = DioClient().dio;
    try {
      final response = await dio.post('/cancel', data: {'id': id, 'type': type});
      print("API响应 (Cancel): ${response.data}");
      return (true, response.data is Map<String, dynamic> ? response.data as Map<String, dynamic> : null, null);
    } catch (e) {
      print("API调用: 取消失败 -> $e");
      return (false, null, _extractErrorMessage(e, '取消失败，请重试'));
    }
  }

  // 兼容旧调用的取消方法
  static Future<bool> cancelEntry(int id, String type) async {
    final (ok, _, _) = await cancelEntryDetailed(id, type);
    return ok;
  }

  // 消费者主动确认服务完成并立刻结算 (Capture + Transfer)
  static Future<(bool, String?)> confirmOrderCompletion(int orderId) async {
    final dio = DioClient().dio;
    try {
      await dio.post('/orders/$orderId/confirm');
      return (true, null);
    } catch (e) {
      print("API调用: 确认完成失败 -> $e");
      return (false, _extractErrorMessage(e, '确认结算失败，请重试'));
    }
  }

  // 消费者在 24h 冷静期内发起止付申诉
  static Future<(bool, String?)> disputeOrder(int orderId, String reason) async {
    final dio = DioClient().dio;
    try {
      await dio.post('/orders/$orderId/dispute', data: {'reason': reason});
      return (true, null);
    } catch (e) {
      print("API调用: 申诉止付失败 -> $e");
      return (false, _extractErrorMessage(e, '提交申诉失败，请重试'));
    }
  }

  // 获取当前用户的订单列表
  static Future<List<OrderWithDetails>> fetchUserOrders() async {
    final dio = DioClient().dio;
    try {
      final response = await dio.get('/orders');
      final List<dynamic> data = response.data;
      return data.map((json) => OrderWithDetails.fromJson(json)).toList();
    } catch (e) {
      print("API调用: 获取订单列表失败 -> $e");
      return [];
    }
  }
}

// ---------------------------------------------------------------------------
// 2. 应用程序入口
// ---------------------------------------------------------------------------
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Livearth',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
        // 简单的样式调整
        scaffoldBackgroundColor: Colors.grey[100],
      ),
      home: const MainScreen(),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  // --- 核心状态 ---
  // true = 消费者 (发布需求，看供给流)
  // false = 供给者 (发布供给，看需求流)
  bool _isConsumerMode = true; 
  
  // 信息流数据
  List<dynamic> _feedItems = [];
  bool _isLoading = false;
  OrderWithDetails? _pendingOrder; // 最早的待处理订单
  String? _currentUserId;

  @override
  void initState() {
    super.initState();
    // 启动时检查 Token 有效性 (如果过期，会自动清除本地存储)
    DioClient().checkTokenValidity();
    _initLocation(); // 启动时自动获取位置
    _loadCurrentUser();
    _loadFeedData(); // 初始化加载数据
    _initGlobalRTM(); // 尝试启动全局 RTM
  }

  // --- 逻辑方法 ---

  Future<void> _loadCurrentUser() async {
    const storage = FlutterSecureStorage();
    final uid = await storage.read(key: 'user_id');
    if (mounted) setState(() => _currentUserId = uid);
  }

  // 初始化全局 RTM 连接
  Future<void> _initGlobalRTM() async {
    const storage = FlutterSecureStorage();
    final token = await storage.read(key: 'access_token');
    if (token == null) {
      print("ℹ️ [RTM] 用户尚未登录，跳过启动全局 RTM");
      return;
    }

    try {
      // 获取全局 RTM Token (无需 orderId)
      final data = await DioClient().getRtmToken();
      if (data != null) {
        final String appId = (data['app_id'] ?? "").toString().trim();
        // 兼容后端可能返回 'token' 或 'rtm_token'
        final String rtmToken = (data['token'] ?? data['rtm_token'] ?? "").toString().trim();
        final String uid = (data['uid'] ?? "").toString().trim();
        
        if (appId.isNotEmpty && rtmToken.isNotEmpty && uid.isNotEmpty) {
          await RtmManager().init(appId, rtmToken, uid);
        }
      }
    } catch (e) {
      print("全局 RTM 初始化跳过: $e");
    }
  }

  // 0. 自动获取位置
  Future<void> _initLocation() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) return;
      }

      if (permission == LocationPermission.deniedForever) return;

      // 获取经纬度
      Position position = await Geolocator.getCurrentPosition();
      
      const storage = FlutterSecureStorage();
      await storage.write(key: 'latitude', value: position.latitude.toString());
      await storage.write(key: 'longitude', value: position.longitude.toString());

      // 逆地理编码 (与 ProfileScreen 共用三级降级策略，避免 iOS 模拟器只显示经纬度)
      final locationText = await LocationService.resolveCityText(
        position.latitude,
        position.longitude,
      );
      await storage.write(key: 'location', value: locationText);

      // 获取位置后刷新列表，以便按距离排序
      _loadFeedData();
    } catch (e) {
      print("自动定位失败: $e");
    }
  }

  // 1. 切换角色
  void _toggleRole() {
    if (_isLoading) return; // 防止在加载时重复切换
    setState(() {
      _isConsumerMode = !_isConsumerMode;
    });
    print("UI交互: 切换角色 -> ${_isConsumerMode ? '消费者' : '供给者'}");
    // 状态改变后，触发数据重新加载
    _loadFeedData();
  }

  // 2. 加载数据 (调用 Mock API)
  Future<void> _loadFeedData() async {
    setState(() => _isLoading = true);
    
    // 并行请求：获取Feed流 + 检查待处理订单
    final results = await Future.wait([
      MockAPI.fetchFeedItems(isConsumer: _isConsumerMode),
      _checkPendingOrders(),
    ]);
    
    final items = results[0] as List<dynamic>;
    
    if (mounted) {
      setState(() {
        _feedItems = items;
        _isLoading = false;
      });
    }
  }

  // 新增：检查是否有状态为 created 的订单
  Future<void> _checkPendingOrders() async {
    // 简单检查是否登录
    const storage = FlutterSecureStorage();
    if (await storage.read(key: 'access_token') == null) {
      if (mounted) setState(() => _pendingOrder = null);
      return;
    }

    final orders = await MockAPI.fetchUserOrders();
    // 筛选待处理订单：后端生成的订单状态为 'matched'，通话中为 'live_start'
    final pending = orders.where((o) {
      if (o.status != 'matched' && o.status != 'live_start') return false;
      
      // 增加本地超时校验：如果当前时间超过开始时间，视为超时，不显示提醒
      if (o.startTime != null) {
        try {
          String timeStr = o.startTime!;
          if (!timeStr.endsWith('Z')) timeStr += 'Z'; // 强制视为 UTC
          final startTime = DateTime.parse(timeStr);
          // 增加宽限期（例如2小时），避免订单到达开始时间时入口立刻消失
          if (DateTime.now().toUtc().isAfter(startTime.add(const Duration(hours: 2)))) { 
            return false;
          }
        } catch (_) {}
      }
      return true;
    }).toList();
    
    if (pending.isNotEmpty) {
      // 按开始时间排序，取最早的一条 (如果 startTime 为空则回退到 createdAt)
      pending.sort((a, b) {
        final timeA = a.startTime ?? a.createdAt;
        final timeB = b.startTime ?? b.createdAt;
        return timeA.compareTo(timeB);
      });
      if (mounted) setState(() => _pendingOrder = pending.first);
    } else {
      if (mounted && _pendingOrder != null) setState(() => _pendingOrder = null);
    }
  }

  // 3. 点击搜索
  void _onSearchTap() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SearchScreen(isConsumerMode: _isConsumerMode),
      ),
    );
  }

  // 4. 点击加号 (发布)
  Future<void> _onAddTap() async {
    // 1. 检查是否已登录
    const storage = FlutterSecureStorage();
    final token = await storage.read(key: 'access_token');
    
    if (token == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先登录以发布内容')),
        );
        _onProfileTap(); // 跳转到个人中心进行登录
      }
      return;
    }

    if (_isConsumerMode) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const PublishTaskScreen()),
      ).then((_) => _loadFeedData()); // 发布后刷新列表
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const PublishSupplyScreen()),
      ).then((_) => _loadFeedData());
    }
  }

  // 5. 点击个人主页
  void _onProfileTap() {
    print("UI交互: 跳转到个人主页");
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const ProfileScreen()),
    ).then((_) {
      _checkPendingOrders(); // 刷新订单提醒
      _loadCurrentUser();    // 刷新用户ID
      _initGlobalRTM();      // 尝试登录 RTM (如果刚才在个人中心登录了)
    });
  }

  // 新增：本地更新列表项状态，避免重新加载网络请求
  void _handleItemChange(int id, String newStatus) {
    final index = _feedItems.indexWhere((e) => (e is Supply && e.id == id) || (e is Task && e.id == id));
    if (index != -1) {
      setState(() {
        final item = _feedItems[index];
        if (item is Supply) {
          _feedItems[index] = Supply(
            id: item.id,
            userId: item.userId,
            title: item.title,
            description: item.description,
            lat: item.lat,
            lng: item.lng,
            rating: item.rating,
            price: item.price,
            status: newStatus,
            createdAt: item.createdAt,
            validFrom: item.validFrom,
            validTo: item.validTo,
            nickname: item.nickname,
            avatar: item.avatar,
            coverImageUrl: item.coverImageUrl,
          );
        } else if (item is Task) {
          _feedItems[index] = Task(
            id: item.id,
            userId: item.userId,
            title: item.title,
            description: item.description,
            lat: item.lat,
            lng: item.lng,
            budget: item.budget,
            status: newStatus,
            createdAt: item.createdAt,
            validFrom: item.validFrom,
            validTo: item.validTo,
            nickname: item.nickname,
            avatar: item.avatar,
            coverImageUrl: item.coverImageUrl,
          );
        }
      });
    }
  }

  // --- UI 构建 ---

  @override
  Widget build(BuildContext context) {
    // 根据角色定义颜色，方便调试区分
    final primaryColor = _isConsumerMode ? Colors.blue : Colors.orange;
    final roleText = _isConsumerMode ? "我是消费者 (看世界)" : "我是供给者 (直播现场)";

    return Scaffold(
      // 使用 SafeArea 确保在 iPhone 刘海屏上显示正常
      body: SafeArea(
        child: Column(
          children: [
            // [区域 1] 顶部搜索框
            _buildSearchBar(primaryColor),

            // [区域 2] 中间信息流 (类似今日头条)
            Expanded(
              child: _buildFeedList(),
            ),

            // [区域 2.5] 待处理订单提醒条 (固定在底部栏上方)
            if (_pendingOrder != null) _buildPendingOrderBar(),
          ],
        ),
      ),
      
      // [区域 3] 底部横条 (自定义 BottomAppBar)
      bottomNavigationBar: _buildBottomBar(primaryColor, roleText),
    );
  }

  // 组件：待处理订单提醒条
  Widget _buildPendingOrderBar() {
    // 格式化时间显示
    String timeDisplay = "未知时间";
    if (_pendingOrder != null) {
      var rawTime = _pendingOrder!.startTime ?? _pendingOrder!.createdAt;
      if (!rawTime.endsWith('Z')) rawTime += 'Z'; // 强制视为 UTC
      try {
        final localTime = DateTime.parse(rawTime).toLocal(); // 转为本地时间
        // 格式化: MM-dd HH:mm
        timeDisplay = "${localTime.month.toString().padLeft(2, '0')}-${localTime.day.toString().padLeft(2, '0')} ${localTime.hour.toString().padLeft(2, '0')}:${localTime.minute.toString().padLeft(2, '0')}";
      } catch (_) {
        timeDisplay = rawTime;
      }
    }

    return Container(
      width: double.infinity,
      color: Colors.green.shade50,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Icon(Icons.video_call, color: Colors.green),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "您有一个即将开始的订单",
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 14),
                ),
                Text(
                  "开始时间: $timeDisplay",
                  style: TextStyle(fontSize: 12, color: Colors.green[700]),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.call, color: Colors.green),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => CallScreen(
                      orderId: _pendingOrder!.id,
                      isProvider: _pendingOrder!.provider.id == _currentUserId,
                    )),
                  );
                },
              ),
              TextButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => const OrderListScreen()),
                  ).then((_) => _checkPendingOrders()); // 从订单列表返回时刷新
                },
                child: const Text("查看", style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 组件：顶部搜索框
  Widget _buildSearchBar(Color primaryColor) {
    return Container(
      padding: const EdgeInsets.all(16.0),
      color: Colors.white,
      child: GestureDetector(
        onTap: _onSearchTap,
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            color: Colors.grey[200],
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: Row(
            children: [
              const SizedBox(width: 12),
              Icon(Icons.search, color: Colors.grey[600]),
              const SizedBox(width: 8),
              Text(
                // 搜索提示词随角色变化
                _isConsumerMode ? "搜索感兴趣的地点或供给..." : "搜索附近的任务需求...",
                style: TextStyle(color: Colors.grey[600], fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 组件：中间信息流列表
  Widget _buildFeedList() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: _loadFeedData,
      child: ListView.builder(
        padding: const EdgeInsets.only(top: 8, bottom: 80), // 底部留白给 FAB
        itemCount: _feedItems.length,
        itemBuilder: (context, index) {
          final item = _feedItems[index];

          // -------------------------------------------------------
          // 针对 Supply (供给) 的新样式
          // -------------------------------------------------------
          if (item is Supply) {
            return GestureDetector(
              onTap: () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => SupplyDetailScreen(supply: item))).then((result) {
                  if (result == true) {
                    _handleItemChange(item.id, 'canceled');
                  } else {
                    _loadFeedData();
                  }
                });
              },
              child: Container(
                height: 135, // 增加高度以容纳4行信息
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 5,
                      offset: const Offset(0, 2),
                    )
                  ],
                ),
                child: Row(
                  children: [
                    // 左侧：图片/视频占位符
                    Container(
                      width: 110,
                      height: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(8),
                        image: item.coverImageUrl != null && item.coverImageUrl!.isNotEmpty
                            ? DecorationImage(
                                image: NetworkImage(item.coverImageUrl!),
                                fit: BoxFit.cover,
                              )
                            : null,
                      ),
                      child: item.coverImageUrl != null && item.coverImageUrl!.isNotEmpty
                          ? null
                          : const Icon(Icons.videocam, color: Colors.white, size: 32),
                    ),
                    const SizedBox(width: 12),
                    // 右侧：信息内容
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly, // 均匀分布三行
                        children: [
                          // 第一行：【提供】标题
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                          // 第二行：描述 (尝试获取 description，若无则显示默认文案)
                          Text(
                            (item as dynamic).toJson()['description'] ?? "暂无详细描述信息...",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                          ),
                          // 第三行：发布者昵称
                          Text(
                            "供给者: ${item.nickname ?? '匿名用户'}",
                            style: TextStyle(fontSize: 12, color: Colors.blueGrey[600]),
                          ),
                          // 第三行：图标展示价格，评分，距离，时间
                          Row(
                            children: [
                              // 价格 (USD)
                              const Icon(Icons.attach_money, size: 12, color: Colors.orange),
                              Text(item.price.toStringAsFixed(2), style: const TextStyle(fontSize: 12, color: Colors.orange, fontWeight: FontWeight.bold)),
                              const SizedBox(width: 8),
                              // 评分
                              const Icon(Icons.star, size: 12, color: Colors.amber),
                              Text("${item.rating}", style: TextStyle(fontSize: 12, color: Colors.grey[700])),
                              const SizedBox(width: 8),
                              // 距离
                              Icon(Icons.location_on, size: 12, color: Colors.blue),
                              const SizedBox(width: 2),
                              Text(
                                item.distanceKm != null
                                    ? (item.distanceKm! < 1.0
                                        ? "${(item.distanceKm! * 1000).round()}m"
                                        : "${item.distanceKm!.toStringAsFixed(1)}km")
                                    : (item.addressText ?? "附近"),
                                style: const TextStyle(fontSize: 12, color: Colors.blue, fontWeight: FontWeight.w500),
                              ),
                              const Spacer(),
                              // 时间
                              Text("刚刚", style: TextStyle(fontSize: 12, color: Colors.grey[400])),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          // -------------------------------------------------------
          // 针对 Task (需求) 的新样式
          // -------------------------------------------------------
          if (item is Task) {
            return GestureDetector(
              onTap: () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => TaskDetailScreen(task: item))).then((result) {
                  if (result == true) {
                    _handleItemChange(item.id, 'canceled');
                  } else {
                    _loadFeedData();
                  }
                });
              },
              child: Container(
                height: 135, // 增加高度以容纳4行信息
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 5,
                      offset: const Offset(0, 2),
                    )
                  ],
                ),
                child: Row(
                  children: [
                    // 左侧：图片/视频占位符
                    Container(
                      width: 110,
                      height: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(8),
                        image: item.coverImageUrl != null && item.coverImageUrl!.isNotEmpty
                            ? DecorationImage(
                                image: NetworkImage(item.coverImageUrl!),
                                fit: BoxFit.cover,
                              )
                            : null,
                      ),
                      child: item.coverImageUrl != null && item.coverImageUrl!.isNotEmpty
                          ? null
                          : const Icon(Icons.videocam, color: Colors.white, size: 32),
                    ),
                    const SizedBox(width: 12),
                    // 右侧：信息内容
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          // 第一行：标题 (加粗)
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                          // 第二行：详情 (描述)
                          Text(
                            (item as dynamic).toJson()['description'] ?? "暂无详细需求描述...",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                          ),
                          // 第三行：发布者昵称
                          Text(
                            "需求者: ${item.nickname ?? '匿名用户'}",
                            style: TextStyle(fontSize: 12, color: Colors.blueGrey[600]),
                          ),
                          // 第三行：价格 距离 时间
                          Row(
                            children: [
                              // 价格 (预算 USD)
                              const Icon(Icons.attach_money, size: 12, color: Colors.red),
                              Text(item.budget.toStringAsFixed(2), style: const TextStyle(fontSize: 12, color: Colors.red, fontWeight: FontWeight.bold)),
                              const SizedBox(width: 8),
                              // 距离
                              Icon(Icons.location_on, size: 12, color: Colors.blue),
                              const SizedBox(width: 2),
                              Text(
                                item.distanceKm != null
                                    ? (item.distanceKm! < 1.0
                                        ? "${(item.distanceKm! * 1000).round()}m"
                                        : "${item.distanceKm!.toStringAsFixed(1)}km")
                                    : (item.addressText ?? "附近"),
                                style: const TextStyle(fontSize: 12, color: Colors.blue, fontWeight: FontWeight.w500),
                              ),
                              const Spacer(),
                              // 时间
                              Text("刚刚", style: TextStyle(fontSize: 12, color: Colors.grey[400])),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          // -------------------------------------------------------
          // 其他未知类型的兜底样式
          // -------------------------------------------------------
          String displayTitle = "";
          displayTitle = item.toString();

          // 模拟卡片高度，确保一屏展示 5-6 条
          return GestureDetector(
            onTap: () {
              // 未知类型点击暂无操作
            },
            child: Container(
              height: 110, // 固定高度模拟
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 5,
                    offset: const Offset(0, 2),
                  )
                ],
              ),
              child: Row(
                children: [
                  // 左侧：图片/视频占位符
                  Container(
                    width: 120,
                    height: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.videocam, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  // 右侧：信息内容
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(Icons.location_on, size: 14, color: Colors.grey[500]),
                            const SizedBox(width: 4),
                            Text("500m", style: TextStyle(fontSize: 12, color: Colors.grey[500])),
                            const Spacer(),
                            Text(
                              "刚刚",
                              style: TextStyle(fontSize: 12, color: Colors.grey[400]),
                            ),
                          ],
                        )
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // 组件：底部导航栏
  Widget _buildBottomBar(Color primaryColor, String roleText) {
    return BottomAppBar(
      color: Colors.white,
      child: SizedBox(
        height: 60.0,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // 左下角：角色切换按钮
            InkWell(
              onTap: _toggleRole,
              borderRadius: BorderRadius.circular(30),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _isConsumerMode ? Icons.remove_red_eye : Icons.video_camera_front,
                      color: primaryColor,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _isConsumerMode ? "我要看" : "我要播",
                      style: TextStyle(
                        fontSize: 10, 
                        color: primaryColor,
                        fontWeight: FontWeight.bold
                      ),
                    )
                  ],
                ),
              ),
            ),
            
            // 中间的加号按钮 (不再悬浮，而是平级排列)
            GestureDetector(
              onTap: _onAddTap,
              child: Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: primaryColor,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: primaryColor.withOpacity(0.3),
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(Icons.add, color: Colors.white, size: 30),
              ),
            ),

            // 右下角：个人主页按钮
            InkWell(
              onTap: _onProfileTap,
              borderRadius: BorderRadius.circular(30),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // 增加红点监听
                    ValueListenableBuilder<Map<String, int>>(
                      valueListenable: RtmManager().unreadCountsNotifier,
                      builder: (context, counts, child) {
                        final total = counts.values.fold(0, (sum, c) => sum + c);
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            const Icon(Icons.person_outline, color: Colors.grey),
                            if (total > 0)
                              Positioned(
                                right: -2,
                                top: -2,
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      "我的",
                      style: TextStyle(fontSize: 10, color: Colors.grey),
                    )
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}