import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'models/stripe_model.dart';
import 'services/stripe_payment_service.dart';
import 'main.dart'; // 导入 MockAPI
import 'l10n/app_lang.dart';

class StripeWalletScreen extends StatefulWidget {
  const StripeWalletScreen({super.key});

  @override
  State<StripeWalletScreen> createState() => _StripeWalletScreenState();
}

class _StripeWalletScreenState extends State<StripeWalletScreen> with WidgetsBindingObserver {
  StripeStatusResponse? _status;
  bool _isLoading = true;
  bool _isActionLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 从外部浏览器完成 Stripe Connect 认证切回 App 时自动刷新最新状态
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _loadStatus();
    }
  }

  Future<void> _loadStatus() async {
    final status = await MockAPI.fetchStripeStatus();
    if (mounted) {
      setState(() {
        _status = status;
        _isLoading = false;
      });
    }
  }

  Future<void> _handleSetupPaymentCard() async {
    setState(() => _isActionLoading = true);
    final result = await StripePaymentService.setupPaymentCard();
    if (mounted) {
      setState(() => _isActionLoading = false);
      if (!result.canceled && result.message != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.message!),
            backgroundColor: result.success ? Colors.green : Colors.red,
          ),
        );
      }
      if (result.success) {
        await _loadStatus();
      }
    }
  }

  Future<void> _handleConnectPayoutOnboarding() async {
    setState(() => _isActionLoading = true);
    final res = await MockAPI.createStripeConnectAccountLink();
    if (mounted) setState(() => _isActionLoading = false);

    if (!mounted) return;
    if (res != null && res.url.isNotEmpty) {
      final uri = Uri.parse(res.url);
      try {
        final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (!launched && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.tr('无法打开认证链接，请检查浏览器配置', 'Unable to open verification link.'))),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.tr('打开页面失败: $e', 'Failed to open link: $e'))),
          );
        }
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('生成收款账户链接失败，请确认 Stripe Connect 已开启', 'Failed to create onboarding link. Check Stripe Connect status.'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasCard = _status?.hasPaymentMethod == true;
    final formattedCard = _status?.formattedCard;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('支付与收款设置 (USD)', 'Payments & Payouts (USD)')),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 1,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: context.tr('刷新状态', 'Refresh'),
            onPressed: _loadStatus,
          ),
        ],
      ),
      backgroundColor: Colors.grey[100],
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadStatus,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. 付款方式 (Consumer Payment Card)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.03),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.blue.withOpacity(0.1),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.credit_card_outlined, color: Colors.blue, size: 20),
                              ),
                              const SizedBox(width: 12),
                              Text(context.tr('付款方式', 'Payment Method'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                              const Spacer(),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: hasCard ? Colors.green.withOpacity(0.1) : Colors.grey.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  hasCard ? context.tr('已绑定', 'Connected') : context.tr('未绑定', 'Not Linked'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: hasCard ? Colors.green : Colors.grey[700],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (formattedCard != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade50,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.verified_user, size: 16, color: Colors.blue),
                                  const SizedBox(width: 8),
                                  Text(
                                    context.tr('默认卡片：$formattedCard', 'Default card: $formattedCard'),
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.blue),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          Text(
                            context.tr(
                              '用于发布需求与预订供给时的美元（USD）预授权冻结与服务结算。服务达标结束后进入 24 小时冷静期，确认无争议后自动扣款。',
                              'Used for USD pre-authorization holds when posting requests or booking live streams. Funds auto-capture after the 24h cooling-off period.',
                            ),
                            style: TextStyle(fontSize: 13, color: Colors.grey[600], height: 1.4),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: _isActionLoading ? null : _handleSetupPaymentCard,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.blue,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              child: _isActionLoading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : Text(
                                      hasCard ? context.tr('更换支付卡', 'Update Card') : context.tr('绑定支付卡', 'Add Payment Card'),
                                      style: const TextStyle(fontSize: 15),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 2. 收款账户 (Provider Stripe Connect)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.03),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.orange.withOpacity(0.1),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.account_balance_wallet_outlined, color: Colors.orange, size: 20),
                              ),
                              const SizedBox(width: 12),
                              Text(context.tr('收款账户', 'Payout Account'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                              const Spacer(),
                              _buildConnectStatusBadge(),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            context.tr(
                              '用于接收服务完成结算及违约赔付（平台收取 5% 服务费）。由 Stripe Express 安全托管身份认证与美元结算。',
                              'Receive USD payouts for completed streams and cancellation compensation (5% platform fee). Secured by Stripe Connect.',
                            ),
                            style: TextStyle(fontSize: 13, color: Colors.grey[600], height: 1.4),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: _isActionLoading ? null : _handleConnectPayoutOnboarding,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.orange,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              child: Text(
                                _status?.stripeConnectOnboarded == true
                                    ? context.tr('管理收款账户', 'Manage Payout Account')
                                    : context.tr('设置收款账户', 'Set Up Payout Account'),
                                style: const TextStyle(fontSize: 15),
                              ),
                            ),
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

  Widget _buildConnectStatusBadge() {
    if (_status?.stripeConnectOnboarded == true) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: Colors.green.withOpacity(0.1), borderRadius: BorderRadius.circular(20)),
        child: Text(context.tr('已认证', 'Verified'), style: const TextStyle(color: Colors.green, fontSize: 12, fontWeight: FontWeight.bold)),
      );
    }
    if (_status?.hasConnectAccount == true) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: Colors.amber.withOpacity(0.1), borderRadius: BorderRadius.circular(20)),
        child: Text(context.tr('待完成认证', 'Action Needed'), style: TextStyle(color: Colors.amber[800], fontSize: 12, fontWeight: FontWeight.bold)),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: Colors.grey.withOpacity(0.1), borderRadius: BorderRadius.circular(20)),
      child: Text(context.tr('未绑定', 'Not Linked'), style: TextStyle(color: Colors.grey[700], fontSize: 12)),
    );
  }
}
