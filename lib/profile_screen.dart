import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:geolocator/geolocator.dart';
import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'login_screen.dart'; // 导入新的登录页面
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'api/dio_client.dart';
import 'history_screen.dart'; // 导入历史记录页面
import 'stripe_wallet_screen.dart'; // 导入 Stripe 支付与收款设置页面
import 'main.dart'; // 导入 MockAPI
import 'models/order.dart';
import 'models/stripe_model.dart';
import 'chat_screen.dart'; // 导入 RtmManager
import 'call_screen.dart'; // 导入 CallScreen 清理已进入直播间缓存
import 'services/location_service.dart';
import 'theme/app_theme.dart';
import 'l10n/app_lang.dart';

/// 用户中心页面 (支持独立 push 与底部 Tab 嵌入)
class ProfileScreen extends StatefulWidget {
  final GoogleSignInAccount? user;
  final bool embedded;
  final VoidCallback? onStateChanged;

  const ProfileScreen({
    super.key,
    this.user,
    this.embedded = false,
    this.onStateChanged,
  });

  @override
  State<ProfileScreen> createState() => ProfileScreenState();
}

class ProfileScreenState extends State<ProfileScreen> {
  // 统一的用户信息状态
  String? _userId;
  String? _username;
  String? _email;
  String? _avatarUrl;
  String? _location;
  
  bool _isUploadingAvatar = false;
  StripeStatusResponse? _stripeStatus;
  double _totalEarnedUsd = 0.0;
  double _inEscrowUsd = 0.0;
  int _completedJobs = 0;

  final GoogleSignIn _googleSignIn = GoogleSignIn();
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  // 判断是否登录
  bool get _isLoggedIn => _username != null || _email != null;

  @override
  void initState() {
    super.initState();
    _initUserState();
  }

  Future<void> _loadDashboardMetrics() async {
    if (!_isLoggedIn || _userId == null) return;
    try {
      final results = await Future.wait([
        MockAPI.fetchStripeStatus(),
        MockAPI.fetchUserOrders(),
      ]);
      final stripeStatus = results[0] as StripeStatusResponse?;
      final orders = results[1] as List<OrderWithDetails>;

      double earned = 0.0;
      double escrow = 0.0;
      int completed = 0;

      for (final o in orders) {
        if (o.provider.id != _userId) continue;
        final netUsd = o.providerPayoutCents > 0
            ? o.providerPayoutCents / 100.0
            : o.amount * 0.95;
        if (o.status == 'completed' || o.status == 'paid') {
          earned += netUsd;
          completed += 1;
        } else if (o.status == 'pending_settlement' ||
            o.status == 'live_end' ||
            o.status == 'live_start' ||
            o.status == 'matched') {
          escrow += netUsd;
        }
      }

      if (mounted) {
        setState(() {
          _stripeStatus = stripeStatus;
          _totalEarnedUsd = earned;
          _inEscrowUsd = escrow;
          _completedJobs = completed;
        });
      }
    } catch (_) {}
  }

  Future<void> _initUserState() async {
    // 1. 优先检查构造函数传入的 Google 用户 (通常为 null)
    if (widget.user != null) {
      await _authenticateWithGoogle(widget.user!);
      return;
    }

    // 2. 检查本地安全存储 (Livearth 登录)
    final token = await _storage.read(key: 'access_token');
    if (token != null) {
      final userId = await _storage.read(key: 'user_id');
      final username = await _storage.read(key: 'username');
      final email = await _storage.read(key: 'email');
      final avatar = await _storage.read(key: 'avatar');
      final location = await _storage.read(key: 'location');
      
      if (mounted) {
        setState(() {
          _userId = userId;
          _username = username;
          _email = email;
          _avatarUrl = avatar;
          _location = location;
        });
        _loadDashboardMetrics();
      }
      return;
    }

    // 3. 尝试 Google 静默登录
    _googleSignIn.signInSilently().then((user) {
      if (mounted && user != null) {
        _authenticateWithGoogle(user);
      } else {
        // 4. 尝试 Facebook 静默登录 (如果 Google 未登录)
        FacebookAuth.instance.accessToken.then((accessToken) {
          if (mounted && accessToken != null) _authenticateWithFacebook(accessToken);
        });
      }
    });
  }

  // 核心修改：实现五层模型，用 Google Token 换取系统 JWT
  Future<void> _authenticateWithGoogle(GoogleSignInAccount googleUser) async {
    try {
      // [第一层] Flutter 层: 获取 Google ID Token
      final googleAuth = await googleUser.authentication;
      final idToken = googleAuth.idToken;

      if (idToken == null) {
        throw Exception(AppLang.tr("无法获取 Google ID Token", "Failed to get Google ID Token"));
      }

      // [第二层] 验证层: 调用后端验证接口
      final dio = DioClient().dio;
      final response = await dio.post('/auth/social-login', data: {
        'provider': 'google',
        'token': idToken,
      });

      // [第四层] 发放层: 获取并存储系统 JWT
      final accessToken = response.data['access_token'];
      await _storage.write(key: 'access_token', value: accessToken);

      // [第五层] 业务层: 更新本地状态
      // 直接使用 Google 的信息进行显示，无需调用 /users/me
      final username = googleUser.displayName;
      final email = googleUser.email;
      final avatar = googleUser.photoUrl;

      final systemUserId = response.data['user_id'];

      // 持久化与更新 UI
      await _storage.write(key: 'user_id', value: systemUserId);
      if (username != null) await _storage.write(key: 'username', value: username);
      await _storage.write(key: 'email', value: email);
      if (avatar != null) await _storage.write(key: 'avatar', value: avatar);

      if (mounted) {
        setState(() {
          _userId = systemUserId;
          _username = username;
          _email = email;
          _avatarUrl = avatar;
        });
      }

      // 登录成功后，立即初始化 RTM 以获取未读消息
      await _initRtmAfterLogin();
      widget.onStateChanged?.call();
    } catch (e) {
      print("Google 登录后端验证失败: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr("登录失败: $e", "Sign in failed: $e"))),
        );
      }
      // 验证失败，断开 Google 连接以允许重试
      await _googleSignIn.disconnect();
    }
  }

  // 新增：Facebook 登录逻辑 (参考 Google 逻辑)
  Future<void> _authenticateWithFacebook(AccessToken accessToken) async {
    try {
      // [第二层] 验证层: 调用后端验证接口
      final dio = DioClient().dio;
      final response = await dio.post('/auth/social-login', data: {
        'provider': 'facebook',
        'token': accessToken.token,
      });

      // [第四层] 发放层: 获取并存储系统 JWT
      final jwt = response.data['access_token'];
      await _storage.write(key: 'access_token', value: jwt);

      // [第五层] 业务层: 获取 Facebook 用户信息
      final userData = await FacebookAuth.instance.getUserData();
      
      final username = userData['name'];
      final email = userData['email'];
      final avatar = userData['picture']?['data']?['url'];

      final systemUserId = response.data['user_id'];

      // 持久化与更新 UI
      await _storage.write(key: 'user_id', value: systemUserId);
      if (username != null) await _storage.write(key: 'username', value: username);
      if (email != null) await _storage.write(key: 'email', value: email);
      if (avatar != null) await _storage.write(key: 'avatar', value: avatar);

      if (mounted) {
        setState(() {
          _userId = systemUserId;
          _username = username;
          _email = email;
          _avatarUrl = avatar;
        });
      }

      // 登录成功后，立即初始化 RTM 以获取未读消息
      await _initRtmAfterLogin();
      widget.onStateChanged?.call();
    } catch (e) {
      print("Facebook 登录后端验证失败: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr("登录失败: $e", "Sign in failed: $e"))),
        );
      }
      await FacebookAuth.instance.logOut();
    }
  }

  // 新增：Apple 登录逻辑
  Future<void> _authenticateWithApple(AuthorizationCredentialAppleID credential) async {
    try {
      // [第二层] 验证层: 调用后端验证接口
      final dio = DioClient().dio;
      final response = await dio.post('/auth/social-login', data: {
        'provider': 'apple',
        'token': credential.identityToken, // Apple 的 JWT
      });

      // [第四层] 发放层: 获取并存储系统 JWT
      final accessToken = response.data['access_token'];
      await _storage.write(key: 'access_token', value: accessToken);

      // [第五层] 业务层: 更新本地状态
      // 注意：Apple 仅在首次登录返回 email 和 name，后续为 null
      final email = credential.email;
      final familyName = credential.familyName;
      final givenName = credential.givenName;
      String? username;
      if (familyName != null || givenName != null) {
        username = "${familyName ?? ''}${givenName ?? ''}";
      }

      final systemUserId = response.data['user_id'];

      await _storage.write(key: 'user_id', value: systemUserId);
      if (username != null) await _storage.write(key: 'username', value: username);
      if (email != null) await _storage.write(key: 'email', value: email);

      if (mounted) {
        setState(() {
          _userId = systemUserId;
          if (username != null) _username = username;
          if (email != null) _email = email;
        });
      }

      // 登录成功后，立即初始化 RTM 以获取未读消息
      await _initRtmAfterLogin();
      widget.onStateChanged?.call();
    } catch (e) {
      print("Apple 登录后端验证失败: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr("登录失败: $e", "Sign in failed: $e"))),
        );
      }
    }
  }

  Future<void> _handleSignOut() async {
    // 1. 登出 RTM 服务 (断开连接并清理内存状态)
    await RtmManager().logout();
    CallScreen.clearEnteredCache();

    // 清除本地存储
    await _storage.deleteAll();
    // 断开连接
    await _googleSignIn.disconnect();
    await FacebookAuth.instance.logOut();
    
    setState(() {
      _userId = null;
      _username = null;
      _email = null;
      _avatarUrl = null;
      _location = null;
      _stripeStatus = null;
      _totalEarnedUsd = 0.0;
      _inEscrowUsd = 0.0;
      _completedJobs = 0;
    });
    widget.onStateChanged?.call();
  }

  // 登录后初始化 RTM (复用 MainScreen 中的逻辑)
  Future<void> _initRtmAfterLogin() async {
    try {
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
      print("登录后 RTM 初始化失败: $e");
    }
  }

  // 处理功能按钮点击
  Future<void> _handleGridItemTap(String title, Future<List<dynamic>> Function() fetcher) async {
    // 1. 如果未登录，跳转登录页面
    if (!_isLoggedIn) {
      final result = await Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const LoginScreen()),
      );
      
      // 处理登录返回结果
      if (result != null) {
        if (result is GoogleSignInAccount) {
          await _authenticateWithGoogle(result);
        } else if (result is AccessToken) {
          await _authenticateWithFacebook(result);
        } else if (result is AuthorizationCredentialAppleID) {
          await _authenticateWithApple(result);
        } else if (result is Map) {
          setState(() {
            _userId = result['user_id'];
            _username = result['username'];
            _email = result['email'];
            _avatarUrl = result['avatar'];
          });
        }
      } else {
        return; // 用户取消登录，不进行跳转
      }
    }

    // 2. 已登录，跳转到历史页面
    if (mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => HistoryScreen(title: title, onLoad: fetcher),
        ),
      );
    }
  }

  // 获取当前定位
  Future<void> _getLocation() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw AppLang.tr('请在系统设置中开启位置服务', 'Please enable Location Services in system settings');
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          throw AppLang.tr('位置权限被拒绝', 'Location permission denied');
        }
      }

      if (permission == LocationPermission.deniedForever) {
        throw AppLang.tr('位置权限被永久拒绝，请前往设置开启', 'Location permission permanently denied. Enable it in Settings.');
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('正在定位...', 'Locating...'))),
        );
      }

      // 获取经纬度
      Position position = await Geolocator.getCurrentPosition();
      
      // 保存经纬度供 API 使用
      await _storage.write(key: 'latitude', value: position.latitude.toString());
      await _storage.write(key: 'longitude', value: position.longitude.toString());

      // 逆地理编码 (原生优先，失败自动降级到 Google Geocoding / Nominatim)
      final locationText = await LocationService.resolveCityText(
        position.latitude,
        position.longitude,
      );
      
      await _storage.write(key: 'location', value: locationText);
      if (mounted) setState(() => _location = locationText);
      widget.onStateChanged?.call();
    } catch (e) {
      print("定位失败: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('定位失败: $e', 'Location failed: $e'))),
        );
      }
    }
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
                _pickAndUploadImage(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: Text(context.tr('拍照', 'Take Photo')),
              onTap: () {
                Navigator.of(context).pop();
                _pickAndUploadImage(ImageSource.camera);
              },
            ),
          ],
        ),
      ),
    );
  }

  // 选择、裁剪并上传头像
  Future<void> _pickAndUploadImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(source: source);
      if (pickedFile == null) return;

      // 使用 image_cropper 强制裁剪为 1:1 正方形并压缩到 80% 质量
      final croppedFile = await ImageCropper().cropImage(
        sourcePath: pickedFile.path,
        aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
        maxWidth: 400, // 缩小到 400x400，完全满足移动端高清头像需求，且极致省流
        maxHeight: 400,
        compressFormat: ImageCompressFormat.jpg, // 强制保存为 JPG 格式，剔除透明通道，极大减小体积
        compressQuality: 80,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: AppLang.tr('裁剪头像', 'Crop Avatar'),
            toolbarColor: Colors.black,
            toolbarWidgetColor: Colors.white,
            initAspectRatio: CropAspectRatioPreset.square,
            lockAspectRatio: true,
          ),
          IOSUiSettings(
            title: AppLang.tr('裁剪头像', 'Crop Avatar'),
            aspectRatioLockEnabled: true,
            resetAspectRatioEnabled: false,
          ),
        ],
      );

      if (croppedFile == null) return;

      setState(() {
        _isUploadingAvatar = true;
      });

      // 使用 Dio 多部分请求上传头像
      final dio = DioClient().dio;
      final formData = FormData.fromMap({
        "file": await MultipartFile.fromFile(croppedFile.path, filename: 'avatar.jpg'),
      });

      final response = await dio.post('/users/me/avatar', data: formData);

      // 更新本地状态
      if (response.statusCode == 200 && response.data['status'] == 'success') {
        final newAvatarUrl = response.data['avatar_url'];
        await _storage.write(key: 'avatar', value: newAvatarUrl);
        
        if (mounted) {
          setState(() {
            _avatarUrl = newAvatarUrl;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.tr("头像上传成功", "Avatar updated"))),
          );
        }
      }
    } catch (e) {
      print("上传头像失败: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr("头像上传失败，请重试", "Failed to upload avatar. Please retry."))),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isUploadingAvatar = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(context.tr('我的', 'Profile')),
              backgroundColor: AppTheme.cardBg,
              surfaceTintColor: AppTheme.cardBg,
              elevation: 0,
            ),
      backgroundColor: AppTheme.canvasBg,
      body: SafeArea(
        top: widget.embedded,
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, widget.embedded ? 14 : 16, 16, widget.embedded ? 120 : 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.embedded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                  child: Text(
                    context.tr('我的', 'Profile'),
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.inkPrimary,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),

              // [区域 1] 顶部紧凑用户 Bento 卡片
              Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: _isLoggedIn ? 18 : 24,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.cardBg,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppTheme.cardBorder),
                  boxShadow: AppTheme.softCardShadow,
                ),
                child: _isLoggedIn
                    ? Row(
                        children: [
                          GestureDetector(
                            onTap: _showImageSourceDialog,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(2.5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: AppTheme.cardBorder, width: 2),
                                  ),
                                  child: CircleAvatar(
                                    backgroundColor: AppTheme.canvasBg,
                                    backgroundImage: _avatarUrl != null ? NetworkImage(_avatarUrl!) : null,
                                    radius: 32,
                                    child: _avatarUrl == null
                                        ? const Icon(Icons.person_rounded, size: 32, color: AppTheme.inkMuted)
                                        : null,
                                  ),
                                ),
                                Positioned(
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    padding: const EdgeInsets.all(5),
                                    decoration: BoxDecoration(
                                      color: AppTheme.inkPrimary,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.white, width: 1.8),
                                    ),
                                    child: const Icon(Icons.camera_alt_rounded, size: 11, color: Colors.white),
                                  ),
                                ),
                                if (_isUploadingAvatar)
                                  Container(
                                    width: 68,
                                    height: 68,
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.45),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Center(
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _username ?? 'No Nickname',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.inkPrimary,
                                  ),
                                ),
                                if (_email != null && _email!.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    _email!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5, color: AppTheme.inkSecondary),
                                  ),
                                ],
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: (_stripeStatus?.stripeConnectOnboarded == true
                                            ? AppTheme.successGreen
                                            : AppTheme.watchBlue)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _stripeStatus?.stripeConnectOnboarded == true
                                            ? Icons.verified_rounded
                                            : Icons.person_rounded,
                                        size: 12,
                                        color: _stripeStatus?.stripeConnectOnboarded == true
                                            ? AppTheme.successGreen
                                            : AppTheme.watchBlue,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        _stripeStatus?.stripeConnectOnboarded == true
                                            ? 'Verified Inspector'
                                            : 'LocalEyes Member',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: _stripeStatus?.stripeConnectOnboarded == true
                                              ? AppTheme.successGreen
                                              : AppTheme.watchBlue,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppTheme.watchBlue.withValues(alpha: 0.1),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.person_outline_rounded, size: 36, color: AppTheme.watchBlue),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Welcome to LocalEyes',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.inkPrimary),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Independent local eyes before you sign or wire · Stripe escrow',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13, color: AppTheme.inkSecondary),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.watchBlue,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 13),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            onPressed: () async {
                              final result = await Navigator.push(
                                context,
                                MaterialPageRoute(builder: (context) => const LoginScreen()),
                              );
                              if (result != null) {
                                if (result is GoogleSignInAccount) {
                                  await _authenticateWithGoogle(result);
                                } else if (result is AccessToken) {
                                  await _authenticateWithFacebook(result);
                                } else if (result is AuthorizationCredentialAppleID) {
                                  await _authenticateWithApple(result);
                                } else if (result is Map) {
                                  setState(() {
                                    _userId = result['user_id'];
                                    _username = result['username'];
                                    _email = result['email'];
                                    _avatarUrl = result['avatar'];
                                  });
                                  await _initRtmAfterLogin();
                                  await _loadDashboardMetrics();
                                  widget.onStateChanged?.call();
                                }
                              }
                            },
                            child: const Text(
                              'Sign In / Sign Up',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 12),

              // [区域 2] 赚钱者核心区：Earnings & Wallet 就绪状态卡
              if (_isLoggedIn) ...[
                _buildEarningsWalletCard(),
                const SizedBox(height: 12),
              ],

              // [区域 3] 定位 Bento 卡片
              Material(
                color: AppTheme.cardBg,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  onTap: _getLocation,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.cardBorder),
                      boxShadow: AppTheme.softCardShadow,
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppTheme.canvasBg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.my_location_rounded, color: AppTheme.inkPrimary, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Current Location',
                                style: TextStyle(fontSize: 12, color: AppTheme.inkSecondary),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _location ?? 'Tap to locate your city',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.inkPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.refresh_rounded, size: 18, color: AppTheme.inkMuted),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // [区域 4] 发单 & 接单对称双入口
              GridView.count(
                shrinkWrap: true,
                crossAxisCount: 2,
                childAspectRatio: 1.75,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                children: [
                  _buildGridItem(
                    context,
                    Icons.assignment_outlined,
                    'My Requests',
                    AppTheme.inkPrimary,
                    () => _handleGridItemTap(
                      'My Requests',
                      MockAPI.fetchUserTasks,
                    ),
                  ),
                  _buildGridItem(
                    context,
                    Icons.verified_user_outlined,
                    'My Inspections',
                    AppTheme.inkPrimary,
                    () => _handleGridItemTap(
                      'My Inspections',
                      () async {
                        final orders = await MockAPI.fetchUserOrders();
                        return orders.where((o) => o.provider.id == _userId).toList();
                      },
                    ),
                  ),
                ],
              ),

              if (_isLoggedIn) ...[
                const SizedBox(height: 18),
                Center(
                  child: TextButton.icon(
                    onPressed: _handleSignOut,
                    icon: const Icon(Icons.logout_rounded, size: 16, color: AppTheme.inkMuted),
                    label: const Text(
                      'Sign Out',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.inkMuted,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEarningsWalletCard() {
    final hasCard = _stripeStatus?.hasPaymentMethod == true;
    final hasPayout = _stripeStatus?.stripeConnectOnboarded == true;

    return Material(
      color: AppTheme.cardBg,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const StripeWalletScreen()),
          );
          if (mounted) _loadDashboardMetrics();
        },
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppTheme.cardBorder),
            boxShadow: AppTheme.softCardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.canvasBg,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.account_balance_wallet_rounded,
                      color: AppTheme.inkPrimary,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'Earnings & Wallet',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                  const Spacer(),
                  const Text(
                    'Manage',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.watchBlue,
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, size: 18, color: AppTheme.watchBlue),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                decoration: BoxDecoration(
                  color: AppTheme.canvasBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    _buildMetricColumn(
                      value: '\$${_totalEarnedUsd.toStringAsFixed(0)}',
                      label: 'Total Earned',
                      valueColor: AppTheme.verified,
                    ),
                    Container(width: 1, height: 28, color: AppTheme.cardBorder),
                    _buildMetricColumn(
                      value: '\$${_inEscrowUsd.toStringAsFixed(0)}',
                      label: 'In Escrow',
                      valueColor: AppTheme.warning,
                    ),
                    Container(width: 1, height: 28, color: AppTheme.cardBorder),
                    _buildMetricColumn(
                      value: '$_completedJobs',
                      label: 'Jobs Done',
                      valueColor: AppTheme.inkPrimary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildStatusPill(
                      label: hasCard ? 'Card Linked' : 'Add Pay Card',
                      ok: hasCard,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildStatusPill(
                      label: hasPayout ? 'Payouts Verified' : 'Set Up Payouts',
                      ok: hasPayout,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetricColumn({
    required String value,
    required String label,
    required Color valueColor,
  }) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: valueColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppTheme.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusPill({required String label, required bool ok}) {
    final color = ok ? AppTheme.verified : AppTheme.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 构建 Bento 功能卡片
  Widget _buildGridItem(
    BuildContext context,
    IconData icon,
    String label,
    Color tint,
    VoidCallback onTap, {
    bool showBadge = false,
  }) {
    return Material(
      color: AppTheme.cardBg,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.cardBorder),
            boxShadow: AppTheme.softCardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: showBadge
                        ? ValueListenableBuilder<Map<String, int>>(
                            valueListenable: RtmManager().unreadCountsNotifier,
                            builder: (context, counts, child) {
                              final total = counts.values.fold(0, (sum, c) => sum + c);
                              return Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Icon(icon, color: tint, size: 20),
                                  if (total > 0)
                                    Positioned(
                                      right: -3,
                                      top: -3,
                                      child: Container(
                                        width: 8,
                                        height: 8,
                                        decoration: const BoxDecoration(color: AppTheme.liveRed, shape: BoxShape.circle),
                                      ),
                                    ),
                                ],
                              );
                            },
                          )
                        : Icon(icon, color: tint, size: 20),
                  ),
                  const Spacer(),
                  const Icon(Icons.arrow_forward_ios_rounded, size: 13, color: AppTheme.inkMuted),
                ],
              ),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.inkPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
