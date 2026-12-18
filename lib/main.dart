import 'dart:io';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart'; // 导入 Dio 以处理异常
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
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
import 'messages_screen.dart'; // 导入消息（聊天）列表页
import 'call_screen.dart'; // 导入通话页面
import 'chat_screen.dart'; // 导入 ChatScreen 以使用 RtmManager
import 'services/stripe_payment_service.dart';
import 'services/location_service.dart';
import 'services/map_marker_helper.dart';
import 'theme/app_theme.dart';
import 'l10n/app_lang.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppLang.init();
  runApp(const MyApp());
  // Stripe SDK 初始化放到首帧渲染之后异步执行，避免阻塞启动页造成“首屏 -> 启动图 -> 首屏”闪烁
  StripePaymentService.init();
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
      return <dynamic>[AppLang.tr("加载失败，请检查网络连接", "Failed to load. Check your network.")];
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
      return (false, _extractErrorMessage(e, AppLang.tr('发布需求失败，请稍后重试', 'Failed to post request. Please try again.')));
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
      return (false, _extractErrorMessage(e, AppLang.tr('发布供给失败，请稍后重试', 'Failed to publish stream. Please try again.')));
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
      return (false, _extractErrorMessage(e, AppLang.tr('接单失败，请重试', 'Failed to accept request. Please try again.')));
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
        errorMessage: _extractErrorMessage(e, AppLang.tr('预订失败，请重试', 'Booking failed. Please try again.')),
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
      return (false, null, _extractErrorMessage(e, AppLang.tr('取消失败，请重试', 'Cancellation failed. Please try again.')));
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
      return (false, _extractErrorMessage(e, AppLang.tr('确认结算失败，请重试', 'Confirmation failed. Please try again.')));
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
      return (false, _extractErrorMessage(e, AppLang.tr('提交申诉失败，请重试', 'Failed to submit dispute. Please try again.')));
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
    return AppLangScope(
      notifier: AppLang.localeNotifier,
      child: ValueListenableBuilder<Locale>(
        valueListenable: AppLang.localeNotifier,
        builder: (context, locale, _) {
          return MaterialApp(
            title: 'LocalEyes',
            locale: locale,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.buildTheme(),
            home: const MainScreen(),
          );
        },
      ),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  // --- 底部 5 槽位导航状态（除中间 + 号外的 4 个 Tab）---
  // 0 = 发现, 1 = 订单(待开播/待结算), 2 = 消息(聊天), 3 = 我的
  int _currentTabIndex = 0;
  final GlobalKey<OrderListScreenState> _ordersKey = GlobalKey<OrderListScreenState>();
  final GlobalKey<MessagesScreenState> _messagesKey = GlobalKey<MessagesScreenState>();
  final GlobalKey<ProfileScreenState> _profileKey = GlobalKey<ProfileScreenState>();

  // --- 核心角色状态 ---
  // true = 我要看 (消费者：发布需求，浏览供给流)
  // false = 我要播 (供给者：发布供给，浏览需求流)
  bool _isConsumerMode = true;

  // 信息流数据
  List<dynamic> _feedItems = [];
  bool _isLoading = false;
  OrderWithDetails? _pendingOrder; // 最早的未进入过直播间的待处理订单
  String? _currentUserId;

  // 首页地图状态
  GoogleMapController? _mapController;
  LatLng? _userLatLng;
  bool _hasLocationPermission = false;
  bool _isMapExpanded = true;
  Set<Marker> _mapMarkers = {};
  int _markerBuildVersion = 0;

  @override
  void initState() {
    super.initState();
    AppLang.localeNotifier.addListener(_onLocaleChanged);
    // 启动时检查 Token 有效性 (如果过期，会自动清除本地存储)
    DioClient().checkTokenValidity();
    _loadStoredLocation(); // 先加载缓存位置让地图立刻定位
    _initLocation(); // 启动时自动获取最新位置
    _loadCurrentUser();
    _loadFeedData(); // 初始化加载数据
    _initGlobalRTM(); // 尝试启动全局 RTM
  }

  void _onLocaleChanged() {
    if (mounted) {
      _rebuildMapMarkers();
    }
  }

  @override
  void dispose() {
    AppLang.localeNotifier.removeListener(_onLocaleChanged);
    _mapController?.dispose();
    super.dispose();
  }

  Future<void> _loadStoredLocation() async {
    const storage = FlutterSecureStorage();
    final latStr = await storage.read(key: 'latitude');
    final lngStr = await storage.read(key: 'longitude');
    final lat = double.tryParse(latStr ?? '');
    final lng = double.tryParse(lngStr ?? '');
    if (lat != null && lng != null && mounted) {
      setState(() {
        _userLatLng = LatLng(lat, lng);
      });
      _rebuildMapMarkers();
      _fitMapToMarkers();
    }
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

  // 自动获取位置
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

      if (mounted) {
        setState(() => _hasLocationPermission = true);
      }

      Position position = await Geolocator.getCurrentPosition();

      final newLatLng = LatLng(position.latitude, position.longitude);
      if (mounted) {
        setState(() => _userLatLng = newLatLng);
      }

      const storage = FlutterSecureStorage();
      await storage.write(key: 'latitude', value: position.latitude.toString());
      await storage.write(key: 'longitude', value: position.longitude.toString());

      // 逆地理编码 (三级降级策略，避免 iOS 模拟器只显示经纬度)
      final locationText = await LocationService.resolveCityText(
        position.latitude,
        position.longitude,
      );
      await storage.write(key: 'location', value: locationText);

      // 获取位置后刷新列表、Marker 与地图视角
      await _loadFeedData();
      _fitMapToMarkers();
    } catch (e) {
      print("自动定位失败: $e");
    }
  }

  // 切换顶部角色胶囊 (我要看 / 我要播)
  void _setRole(bool isConsumer) {
    if (_isLoading || _isConsumerMode == isConsumer) return;
    HapticFeedback.selectionClick();
    setState(() {
      _isConsumerMode = isConsumer;
    });
    print("UI交互: 切换角色 -> ${_isConsumerMode ? '消费者(我要看)' : '供给者(我要播)'}");
    _loadFeedData();
  }

  // 切换底部导航 Tab
  void _onTabSelected(int index) {
    if (_currentTabIndex != index) {
      HapticFeedback.selectionClick();
      setState(() => _currentTabIndex = index);
    }
    if (index == 0) {
      _checkPendingOrders();
    } else if (index == 1) {
      _ordersKey.currentState?.reload();
    } else if (index == 2) {
      _messagesKey.currentState?.reload();
    }
  }

  // 个人中心登录/登出/定位更新后的全局联动刷新
  void _onProfileStateChanged() {
    _loadCurrentUser();
    _loadStoredLocation();
    _loadFeedData();
    _initGlobalRTM();
    _ordersKey.currentState?.reload();
    _messagesKey.currentState?.reload();
  }

  // 加载首页 Feed 流 + 待开播提醒
  Future<void> _loadFeedData() async {
    setState(() => _isLoading = true);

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
      await _rebuildMapMarkers();
      _fitMapToMarkers();
    }
  }

  String _formatDistance(double? distanceKm, String? fallback) {
    if (distanceKm != null) {
      return distanceKm < 1.0
          ? '${(distanceKm * 1000).round()}m'
          : '${distanceKm.toStringAsFixed(1)} km';
    }
    if (fallback != null && fallback.trim().isNotEmpty) {
      return fallback.trim();
    }
    return AppLang.tr('附近', 'Nearby');
  }

  String _formatPriceShort(double value) {
    if (value == value.roundToDouble()) {
      return '\$${value.toInt()}';
    }
    return '\$${value.toStringAsFixed(1)}';
  }

  /// 异步生成高颜值自定义 Canvas 气泡 Marker（自己脉冲点 + 价格胶囊）
  Future<void> _rebuildMapMarkers() async {
    final int version = ++_markerBuildVersion;
    final Set<Marker> markers = {};

    if (_userLatLng != null) {
      final selfIcon = await MapMarkerHelper.createSelfMarker();
      markers.add(
        Marker(
          markerId: const MarkerId('self_location'),
          position: _userLatLng!,
          icon: selfIcon,
          anchor: const Offset(0.5, 0.4),
          infoWindow: InfoWindow(title: AppLang.tr('我的位置', 'My Location')),
          zIndexInt: 3,
        ),
      );
    }

    for (final item in _feedItems) {
      if (item is Supply) {
        final distText = _formatDistance(item.distanceKm, item.addressText);
        final icon = await MapMarkerHelper.createPricePillMarker(
          price: item.price,
          isSupply: true,
        );
        markers.add(
          Marker(
            markerId: MarkerId('supply_${item.id}'),
            position: LatLng(item.lat, item.lng),
            icon: icon,
            anchor: const Offset(0.5, 1.0),
            infoWindow: InfoWindow(
              title: item.title,
              snippet: '\$${item.price.toStringAsFixed(2)} · $distText',
              onTap: () => _openSupplyDetail(item),
            ),
          ),
        );
      } else if (item is Task) {
        final distText = _formatDistance(item.distanceKm, item.addressText);
        final icon = await MapMarkerHelper.createPricePillMarker(
          price: item.budget,
          isSupply: false,
        );
        markers.add(
          Marker(
            markerId: MarkerId('task_${item.id}'),
            position: LatLng(item.lat, item.lng),
            icon: icon,
            anchor: const Offset(0.5, 1.0),
            infoWindow: InfoWindow(
              title: item.title,
              snippet: '\$${item.budget.toStringAsFixed(2)} · $distText',
              onTap: () => _openTaskDetail(item),
            ),
          ),
        );
      }
    }

    if (mounted && version == _markerBuildVersion) {
      setState(() => _mapMarkers = markers);
    }
  }

  void _openSupplyDetail(Supply item) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SupplyDetailScreen(supply: item)),
    ).then((result) {
      if (result == true) {
        _handleItemChange(item.id, 'canceled');
      } else {
        _loadFeedData();
      }
    });
  }

  void _openTaskDetail(Task item) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TaskDetailScreen(task: item)),
    ).then((result) {
      if (result == true) {
        _handleItemChange(item.id, 'canceled');
      } else {
        _loadFeedData();
      }
    });
  }

  /// 自动缩放地图视野以同时包含自己和列表点位
  Future<void> _fitMapToMarkers() async {
    if (_mapController == null) return;

    final List<LatLng> points = [];
    if (_userLatLng != null) {
      points.add(_userLatLng!);
    }
    for (final item in _feedItems) {
      if (item is Supply) {
        points.add(LatLng(item.lat, item.lng));
      } else if (item is Task) {
        points.add(LatLng(item.lat, item.lng));
      }
    }

    if (points.isEmpty) return;

    if (points.length == 1) {
      await _mapController!.animateCamera(
        CameraUpdate.newLatLngZoom(points.first, 13.0),
      );
      return;
    }

    double minLat = points.first.latitude;
    double maxLat = points.first.latitude;
    double minLng = points.first.longitude;
    double maxLng = points.first.longitude;

    for (final p in points) {
      minLat = math.min(minLat, p.latitude);
      maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude);
      maxLng = math.max(maxLng, p.longitude);
    }

    if ((maxLat - minLat).abs() < 0.0005 && (maxLng - minLng).abs() < 0.0005) {
      await _mapController!.animateCamera(
        CameraUpdate.newLatLngZoom(points.first, 14.0),
      );
      return;
    }

    final bounds = LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );
    try {
      await _mapController!.animateCamera(
        CameraUpdate.newLatLngBounds(bounds, 52.0),
      );
    } catch (_) {
      await _mapController!.animateCamera(
        CameraUpdate.newLatLngZoom(
          LatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2),
          11.0,
        ),
      );
    }
  }

  // 检查待开播订单（只要用户进入过直播间一次即取消底部提醒）
  Future<void> _checkPendingOrders() async {
    const storage = FlutterSecureStorage();
    if (await storage.read(key: 'access_token') == null) {
      if (mounted) setState(() => _pendingOrder = null);
      return;
    }

    final orders = await MockAPI.fetchUserOrders();
    final enteredOrderIds = await CallScreen.getEnteredOrderIds();

    final pending = orders.where((o) {
      if (o.status != 'matched' && o.status != 'live_start') return false;
      if (enteredOrderIds.contains(o.id)) return false;

      if (o.startTime != null) {
        try {
          String timeStr = o.startTime!;
          if (!timeStr.endsWith('Z')) timeStr += 'Z';
          final startTime = DateTime.parse(timeStr);
          if (DateTime.now().toUtc().isAfter(startTime.add(const Duration(hours: 2)))) {
            return false;
          }
        } catch (_) {}
      }
      return true;
    }).toList();

    if (pending.isNotEmpty) {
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

  // 点击搜索
  void _onSearchTap() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SearchScreen(isConsumerMode: _isConsumerMode),
      ),
    );
  }

  // 点击中间 + 号 (发布需求或发布供给)
  Future<void> _onAddTap() async {
    HapticFeedback.mediumImpact();
    const storage = FlutterSecureStorage();
    final token = await storage.read(key: 'access_token');

    if (token == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('请先登录以发布内容', 'Please sign in to publish'))),
        );
        _onTabSelected(3); // 切换到「我的」Tab 登录
      }
      return;
    }

    if (!mounted) return;
    if (_isConsumerMode) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const PublishTaskScreen()),
      ).then((_) {
        _loadFeedData();
        _ordersKey.currentState?.reload();
      });
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const PublishSupplyScreen()),
      ).then((_) {
        _loadFeedData();
        _ordersKey.currentState?.reload();
      });
    }
  }

  // 本地更新列表项状态
  void _handleItemChange(int id, String newStatus) {
    final index = _feedItems.indexWhere(
      (e) => (e is Supply && e.id == id) || (e is Task && e.id == id),
    );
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
            addressText: item.addressText,
            placeId: item.placeId,
            formattedAddress: item.formattedAddress,
            distanceKm: item.distanceKm,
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
            addressText: item.addressText,
            placeId: item.placeId,
            formattedAddress: item.formattedAddress,
            distanceKm: item.distanceKm,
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
      _rebuildMapMarkers();
    }
  }

  // ---------------------------------------------------------------------------
  // UI 构建（方案 2：清新轻潮 Bento + 底部 5 槽位悬浮胶囊 Dock）
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final double bottomSafe = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: AppTheme.canvasBg,
      body: Stack(
        children: [
          IndexedStack(
            index: _currentTabIndex,
            children: [
              _buildExploreTab(),
              OrderListScreen(
                key: _ordersKey,
                embedded: true,
                onRequestLogin: () => _onTabSelected(3),
              ),
              MessagesScreen(
                key: _messagesKey,
                onRequestLogin: () => _onTabSelected(3),
              ),
              ProfileScreen(
                key: _profileKey,
                embedded: true,
                onStateChanged: _onProfileStateChanged,
              ),
            ],
          ),

          // 待开播悬浮胶囊条（仅在发现页且存在未进入直播间的订单时显示）
          if (_currentTabIndex == 0 && _pendingOrder != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: bottomSafe + 86,
              child: _buildPendingOrderPill(),
            ),

          // 底部 5 槽位悬浮白胶囊 Dock：[发现] [订单] [+] [消息] [我的]
          Positioned(
            left: 16,
            right: 16,
            bottom: bottomSafe + 10,
            child: _buildFloatingDock(),
          ),
        ],
      ),
    );
  }

  // Tab 0：发现页（固定顶部栏 + 固定搜索框，下方地图与双列 Bento 瀑布流联动上滑）
  Widget _buildExploreTab() {
    final primaryColor = AppTheme.rolePrimary(_isConsumerMode);
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          _buildFixedHeaderAndSearch(primaryColor),
          Expanded(
            child: _buildFeedScrollArea(primaryColor),
          ),
        ],
      ),
    );
  }

  // 固定顶部：Livearth 品牌 + 角色双态胶囊 + 悬浮白搜索栏
  Widget _buildFixedHeaderAndSearch(Color primaryColor) {
    return Container(
      color: AppTheme.canvasBg,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Column(
        children: [
          Row(
            children: [
              // 品牌标识 (取景框 + 绿色在场认证点)
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      gradient: AppTheme.roleGradient(_isConsumerMode),
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: [
                        BoxShadow(
                          color: primaryColor.withValues(alpha: 0.28),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.center_focus_strong_rounded, color: Colors.white, size: 18),
                  ),
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: AppTheme.successGreen,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppTheme.canvasBg, width: 1.8),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 9),
              const Text(
                'LocalEyes',
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.inkPrimary,
                  letterSpacing: -0.6,
                ),
              ),
              const Spacer(),
              // 顶部角色切换胶囊 (我要看 / 我要播)
              _buildRoleSegmentedPill(),
            ],
          ),
          const SizedBox(height: 12),
          // 悬浮圆角白底搜索栏（固定不动）
          GestureDetector(
            onTap: _onSearchTap,
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppTheme.cardBorder),
                boxShadow: AppTheme.softCardShadow,
              ),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, color: primaryColor, size: 21),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _isConsumerMode
                          ? context.tr('搜地址/商圈，找当地人实时验房验车...', 'Search address for live apt or car checks...')
                          : context.tr('搜附近待核验的看房、验车或巡检需求...', 'Search nearby verification requests...'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.inkSecondary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _isConsumerMode ? context.tr('验看员', 'Locals') : context.tr('验看单', 'Tasks'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: primaryColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoleSegmentedPill() {
    return Container(
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFECEAE3),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildRoleSegmentButton(
            label: context.tr('找人验看', 'Hire Eyes'),
            icon: Icons.verified_user_rounded,
            selected: _isConsumerMode,
            activeColor: AppTheme.watchBlue,
            onTap: () => _setRole(true),
          ),
          _buildRoleSegmentButton(
            label: context.tr('接单赚钱', 'Earn Local'),
            icon: Icons.videocam_rounded,
            selected: !_isConsumerMode,
            activeColor: AppTheme.streamCoral,
            onTap: () => _setRole(false),
          ),
        ],
      ),
    );
  }

  Widget _buildRoleSegmentButton({
    required String label,
    required IconData icon,
    required bool selected,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(15),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: activeColor.withValues(alpha: 0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: selected ? Colors.white : AppTheme.inkSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : AppTheme.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 组件：地图 + 双列 Bento 信息流联动滚动（上滑列表时地图推出屏幕，搜索框不动）
  Widget _buildFeedScrollArea(Color primaryColor) {
    final validItems = _feedItems.where((e) => e is Supply || e is Task).toList();
    final String? errorMsg =
        (_feedItems.isNotEmpty && _feedItems.first is String) ? _feedItems.first.toString() : null;

    return RefreshIndicator(
      color: primaryColor,
      onRefresh: _loadFeedData,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // 1. 地图 Bento 卡片（随上滑推出屏幕）
          SliverToBoxAdapter(
            child: _buildFeedMapSection(primaryColor, validItems.length),
          ),

          // 2. 列表分区标题
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
              child: Row(
                children: [
                  Text(
                    _isConsumerMode ? context.tr('附近可预约验看员', 'Verified Locals Nearby') : context.tr('附近待验看需求', 'Open Verification Requests'),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.inkPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${validItems.length}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: primaryColor,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Icon(Icons.near_me_rounded, size: 13, color: AppTheme.inkSecondary),
                  const SizedBox(width: 3),
                  Text(
                    context.tr('按距离优先', 'Nearest first'),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.inkSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 3. 列表内容（Loading / 空状态 / 2 列 Bento 网格）
          if (_isLoading)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: CircularProgressIndicator(color: primaryColor),
              ),
            )
          else if (validItems.isEmpty)
            SliverToBoxAdapter(
              child: _buildEmptyFeedCard(primaryColor, errorMsg),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                _pendingOrder != null ? 190 : 120,
              ),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 0.74,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final item = validItems[index];
                    if (item is Supply) {
                      return _buildSupplyBentoCard(item);
                    }
                    return _buildTaskBentoCard(item as Task);
                  },
                  childCount: validItems.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // 组件：高颜值圆角马卡龙地图卡片
  Widget _buildFeedMapSection(Color primaryColor, int itemCount) {
    final initialTarget = _userLatLng ??
        (_feedItems.whereType<Supply>().isNotEmpty
            ? LatLng(_feedItems.whereType<Supply>().first.lat, _feedItems.whereType<Supply>().first.lng)
            : _feedItems.whereType<Task>().isNotEmpty
                ? LatLng(_feedItems.whereType<Task>().first.lat, _feedItems.whereType<Task>().first.lng)
                : const LatLng(35.6595, 139.7005));

    if (!_isMapExpanded) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
        child: InkWell(
          onTap: () {
            setState(() => _isMapExpanded = true);
            WidgetsBinding.instance.addPostFrameCallback((_) => _fitMapToMarkers());
          },
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppTheme.cardBorder),
              boxShadow: AppTheme.softCardShadow,
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.map_rounded, size: 17, color: primaryColor),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    context.tr(
                      '展开实景地图（当前 $itemCount 个${_isConsumerMode ? '验看员' : '验看单'}点位）',
                      'Expand Live Map ($itemCount ${_isConsumerMode ? 'locals' : 'requests'} nearby)',
                    ),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down_rounded, color: AppTheme.inkSecondary),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
      child: Container(
        height: 220,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: AppTheme.softCardShadow,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            children: [
              GoogleMap(
                initialCameraPosition: CameraPosition(
                  target: initialTarget,
                  zoom: 12.0,
                ),
                style: AppTheme.pastelMapStyle,
                markers: _mapMarkers,
                onMapCreated: (controller) {
                  _mapController = controller;
                  Future.delayed(const Duration(milliseconds: 300), () {
                    if (mounted) _fitMapToMarkers();
                  });
                },
                myLocationEnabled: _hasLocationPermission,
                myLocationButtonEnabled: false,
                zoomControlsEnabled: false,
                mapToolbarEnabled: false,
                compassEnabled: false,
                gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                  Factory<OneSequenceGestureRecognizer>(
                    () => EagerGestureRecognizer(),
                  ),
                },
              ),
              // 左上角轻潮图例胶囊
              Positioned(
                top: 10,
                left: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: const [
                      BoxShadow(color: Color(0x18000000), blurRadius: 8, offset: Offset(0, 2)),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.circle, size: 8, color: AppTheme.watchBlue),
                      const SizedBox(width: 4),
                      const Text(
                        'You',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.inkPrimary),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.circle,
                        size: 8,
                        color: _isConsumerMode ? AppTheme.streamCoral : AppTheme.watchBlue,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${_isConsumerMode ? context.tr('可预约验看', 'Locals') : context.tr('待验看需求', 'Requests')} · $itemCount',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.inkPrimary),
                      ),
                    ],
                  ),
                ),
              ),
              // 右上角圆角悬浮控制按钮
              Positioned(
                top: 10,
                right: 10,
                child: Column(
                  children: [
                    _buildMapControlButton(
                      icon: Icons.fit_screen_rounded,
                      tooltip: context.tr('查看全部点位', 'Fit all pins'),
                      onTap: _fitMapToMarkers,
                    ),
                    const SizedBox(height: 7),
                    if (_userLatLng != null) ...[
                      _buildMapControlButton(
                        icon: Icons.my_location_rounded,
                        tooltip: context.tr('回到我的位置', 'My location'),
                        color: AppTheme.watchBlue,
                        onTap: () {
                          _mapController?.animateCamera(
                            CameraUpdate.newLatLngZoom(_userLatLng!, 14.0),
                          );
                        },
                      ),
                      const SizedBox(height: 7),
                    ],
                    _buildMapControlButton(
                      icon: Icons.keyboard_arrow_up_rounded,
                      tooltip: context.tr('收起地图', 'Collapse map'),
                      onTap: () => setState(() => _isMapExpanded = false),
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

  Widget _buildMapControlButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color color = AppTheme.inkPrimary,
  }) {
    return Material(
      color: Colors.white.withValues(alpha: 0.94),
      elevation: 2,
      shadowColor: const Color(0x22000000),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: Padding(
            padding: const EdgeInsets.all(7.0),
            child: Icon(icon, size: 17, color: color),
          ),
        ),
      ),
    );
  }

  // 双列 Bento 卡片：供给 (Supply)
  Widget _buildSupplyBentoCard(Supply item) {
    final distText = _formatDistance(item.distanceKm, item.addressText);
    return GestureDetector(
      onTap: () => _openSupplyDetail(item),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.cardBorder),
          boxShadow: AppTheme.softCardShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 上半部分：大图视觉封面 + 距离毛玻璃胶囊 + LIVE 角标
            Expanded(
              flex: 11,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _buildCoverImage(
                    url: item.coverImageUrl,
                    isSupply: true,
                  ),
                  // 顶部轻暗角增强胶囊可读性
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: Row(
                      children: [
                        _buildFrostedPill(
                          icon: Icons.location_on_rounded,
                          iconColor: AppTheme.watchBlue,
                          text: distText,
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.successGreen,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.verified_rounded, size: 9, color: Colors.white),
                              SizedBox(width: 3),
                              Text(
                                'LIVE',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // 下半部分：标题 + 发布者评分 + 珊瑚橙价格胶囊
            Expanded(
              flex: 8,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.inkPrimary,
                        height: 1.25,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        _buildMiniAvatar(item.avatar, item.nickname, AppTheme.streamCoral),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Row(
                            children: [
                              const Icon(Icons.star_rounded, size: 13, color: Color(0xFFF59E0B)),
                              const SizedBox(width: 2),
                              Flexible(
                                child: Text(
                                  item.rating.toStringAsFixed(1),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.inkSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppTheme.streamCoral,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _formatPriceShort(item.price),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 双列 Bento 卡片：需求 (Task)
  Widget _buildTaskBentoCard(Task item) {
    final distText = _formatDistance(item.distanceKm, item.addressText);
    return GestureDetector(
      onTap: () => _openTaskDetail(item),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.cardBorder),
          boxShadow: AppTheme.softCardShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 11,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _buildCoverImage(
                    url: item.coverImageUrl,
                    isSupply: false,
                  ),
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: Row(
                      children: [
                        _buildFrostedPill(
                          icon: Icons.location_on_rounded,
                          iconColor: AppTheme.watchBlue,
                          text: distText,
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.watchBlue,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            context.tr('待验看', 'VERIFY'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 8,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.inkPrimary,
                        height: 1.25,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        _buildMiniAvatar(item.avatar, item.nickname, AppTheme.watchBlue),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            item.nickname ?? context.tr('匿名观众', 'Viewer'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: AppTheme.inkSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppTheme.watchBlue,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _formatPriceShort(item.budget),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCoverImage({String? url, required bool isSupply}) {
    final fallback = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isSupply
              ? const [Color(0xFFFFEFE8), Color(0xFFFFD8C7)]
              : const [Color(0xFFEAF1FF), Color(0xFFD2E2FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.78),
            shape: BoxShape.circle,
          ),
          child: Icon(
            isSupply ? Icons.videocam_rounded : Icons.explore_rounded,
            color: isSupply ? AppTheme.streamCoral : AppTheme.watchBlue,
            size: 24,
          ),
        ),
      ),
    );

    if (url == null || url.isEmpty) {
      return fallback;
    }

    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return fallback;
      },
    );
  }

  Widget _buildFrostedPill({
    required IconData icon,
    required Color iconColor,
    required String text,
  }) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 96),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(11),
          boxShadow: const [
            BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 11, color: iconColor),
            const SizedBox(width: 2),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.inkPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniAvatar(String? avatarUrl, String? nickname, Color accentColor) {
    if (avatarUrl != null && avatarUrl.isNotEmpty) {
      return CircleAvatar(
        radius: 10,
        backgroundColor: accentColor.withValues(alpha: 0.14),
        backgroundImage: NetworkImage(avatarUrl),
      );
    }
    final initial = (nickname != null && nickname.trim().isNotEmpty)
        ? nickname.trim().substring(0, 1).toUpperCase()
        : 'L';
    return CircleAvatar(
      radius: 10,
      backgroundColor: accentColor.withValues(alpha: 0.14),
      child: Text(
        initial,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: accentColor),
      ),
    );
  }

  Widget _buildEmptyFeedCard(Color primaryColor, String? errorMsg) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.cardBorder),
        boxShadow: AppTheme.softCardShadow,
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: primaryColor.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              errorMsg != null ? Icons.wifi_off_rounded : Icons.explore_off_rounded,
              color: primaryColor,
              size: 28,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            errorMsg ??
                (_isConsumerMode
                    ? context.tr('附近暂时没有可预约的当地验看员', 'No verified locals nearby yet')
                    : context.tr('附近暂时没有待接单的验看需求', 'No open verification requests nearby yet')),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppTheme.inkPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            context.tr('下拉刷新或点击底部「+」发布第一条现场验看单', 'Pull to refresh or tap "+" to post a live check'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, color: AppTheme.inkSecondary),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _loadFeedData,
            style: FilledButton.styleFrom(
              backgroundColor: primaryColor,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: Text(context.tr('重新加载', 'Reload')),
          ),
        ],
      ),
    );
  }

  // 悬浮待开播提醒胶囊（点击进入直播间一次后即永久取消该订单的底部提醒）
  Widget _buildPendingOrderPill() {
    String timeDisplay = context.tr("即将开始", "Starting soon");
    if (_pendingOrder != null) {
      var rawTime = _pendingOrder!.startTime ?? _pendingOrder!.createdAt;
      if (!rawTime.endsWith('Z')) rawTime += 'Z';
      try {
        final localTime = DateTime.parse(rawTime).toLocal();
        timeDisplay =
            "${localTime.month.toString().padLeft(2, '0')}-${localTime.day.toString().padLeft(2, '0')} ${localTime.hour.toString().padLeft(2, '0')}:${localTime.minute.toString().padLeft(2, '0')}";
      } catch (_) {
        timeDisplay = rawTime;
      }
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.successGreen.withValues(alpha: 0.35), width: 1.5),
        boxShadow: AppTheme.floatingDockShadow,
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppTheme.successGreen.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(Icons.videocam_rounded, color: AppTheme.successGreen, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.tr('您有一个即将开始的直播', 'Upcoming live session'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppTheme.inkPrimary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  context.tr('开始时间: $timeDisplay', 'Starts at $timeDisplay'),
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.successGreen,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // 立即进入直播间按钮
          Material(
            color: AppTheme.successGreen,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                final targetOrder = _pendingOrder!;
                CallScreen.markOrderEntered(targetOrder.id);
                setState(() => _pendingOrder = null);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => CallScreen(
                      orderId: targetOrder.id,
                      isProvider: targetOrder.provider.id == _currentUserId,
                    ),
                  ),
                ).then((_) => _checkPendingOrders());
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.call_rounded, color: Colors.white, size: 15),
                    const SizedBox(width: 4),
                    Text(
                      context.tr('进入', 'Join'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => _onTabSelected(1),
            child: Text(
              context.tr('订单', 'Orders'),
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
                color: AppTheme.inkSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 底部 5 槽位悬浮白胶囊 Dock：[1. 发现] [2. 订单] [+] [4. 消息] [5. 我的]
  Widget _buildFloatingDock() {
    final primaryColor = AppTheme.rolePrimary(_isConsumerMode);

    return Container(
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(33),
        border: Border.all(color: AppTheme.cardBorder),
        boxShadow: AppTheme.floatingDockShadow,
      ),
      child: Row(
        children: [
          // 槽位 1：发现
          Expanded(
            child: _buildDockTabItem(
              index: 0,
              icon: Icons.explore_outlined,
              activeIcon: Icons.explore_rounded,
              label: context.tr('发现', 'Explore'),
              activeColor: primaryColor,
            ),
          ),
          // 槽位 2：订单 (待开播/待结算)
          Expanded(
            child: _buildDockTabItem(
              index: 1,
              icon: Icons.receipt_long_outlined,
              activeIcon: Icons.receipt_long_rounded,
              label: context.tr('订单', 'Orders'),
              activeColor: primaryColor,
              showDot: _pendingOrder != null,
            ),
          ),
          // 槽位 3（居中）：渐变大圆「+」发布按钮
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: GestureDetector(
              onTap: _onAddTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  gradient: AppTheme.roleGradient(_isConsumerMode),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: primaryColor.withValues(alpha: 0.38),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(Icons.add_rounded, color: Colors.white, size: 30),
              ),
            ),
          ),
          // 槽位 4：消息 (聊天) + RTM 实时未读徽标
          Expanded(
            child: ValueListenableBuilder<Map<String, int>>(
              valueListenable: RtmManager().unreadCountsNotifier,
              builder: (context, counts, _) {
                final totalUnread = counts.values.fold(0, (sum, c) => sum + c);
                return _buildDockTabItem(
                  index: 2,
                  icon: Icons.chat_bubble_outline_rounded,
                  activeIcon: Icons.chat_bubble_rounded,
                  label: context.tr('消息', 'Chats'),
                  activeColor: primaryColor,
                  badgeCount: totalUnread,
                );
              },
            ),
          ),
          // 槽位 5：我的
          Expanded(
            child: _buildDockTabItem(
              index: 3,
              icon: Icons.person_outline_rounded,
              activeIcon: Icons.person_rounded,
              label: context.tr('我的', 'Me'),
              activeColor: primaryColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDockTabItem({
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required Color activeColor,
    bool showDot = false,
    int badgeCount = 0,
  }) {
    final bool isSelected = _currentTabIndex == index;
    final Color color = isSelected ? activeColor : AppTheme.inkSecondary;

    return InkWell(
      onTap: () => _onTabSelected(index),
      borderRadius: BorderRadius.circular(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(
                isSelected ? activeIcon : icon,
                color: color,
                size: 24,
              ),
              if (badgeCount > 0)
                Positioned(
                  right: -8,
                  top: -5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    constraints: const BoxConstraints(minWidth: 16),
                    decoration: BoxDecoration(
                      color: AppTheme.liveRed,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Text(
                      badgeCount > 99 ? '99+' : '$badgeCount',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                )
              else if (showDot)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: AppTheme.successGreen,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              color: color,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}