import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/theme/app_colors.dart';
import '../services/backend_api.dart';
import '../services/captain_account_api.dart';

/// Work-system screen: choose subscription vs commission, buy a package,
/// and see any outstanding debt.
class CaptainAccountScreen extends StatefulWidget {
  const CaptainAccountScreen({super.key});

  @override
  State<CaptainAccountScreen> createState() => _CaptainAccountScreenState();
}

class _CaptainAccountScreenState extends State<CaptainAccountScreen> {
  final _api = CaptainAccountApi(BackendApi());
  final _picker = ImagePicker();

  bool _loading = true;
  String? _error;
  bool _busy = false;

  Map<String, dynamic> _account = {};
  List<Map<String, dynamic>> _plans = [];

  // Transfer details the admin publishes in settings/payment.
  String _instapayNumber = '';
  String _vodafoneNumber = '';

  static const _planLabels = {
    'DAILY':   'باقة يومية',
    'WEEKLY':  'باقة أسبوعية',
    'MONTHLY': 'باقة شهرية',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        _api.getAccount(),
        _api.getPlans(),
        FirebaseFirestore.instance.doc('settings/payment').get(),
      ]);

      final account = results[0] as Map<String, dynamic>;
      final plans   = results[1] as Map<String, dynamic>;
      final payment = (results[2] as DocumentSnapshot<Map<String, dynamic>>).data() ?? {};

      if (!mounted) return;
      setState(() {
        _account = account;
        _plans = ((plans['plans'] as List?) ?? []).cast<Map<String, dynamic>>();
        _instapayNumber = '${payment['instapayNumber'] ?? ''}';
        _vodafoneNumber = '${payment['vodafoneCashNumber'] ?? ''}';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر تحميل بيانات الحساب';
        _loading = false;
      });
    }
  }

  Future<void> _chooseModel(String model) async {
    setState(() => _busy = true);
    try {
      await _api.chooseModel(model);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ نظام العمل ✅')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_arabicError(e)),
          backgroundColor: AppColors.error,
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Picks a receipt, uploads it, then files the package request for review.
  Future<void> _buyPlan(Map<String, dynamic> plan) async {
    final method = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('اختر طريقة التحويل',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          ),
          ListTile(
            leading: const Icon(Icons.account_balance),
            title: const Text('InstaPay'),
            subtitle: Text(_instapayNumber.isEmpty ? '—' : _instapayNumber),
            onTap: () => Navigator.pop(ctx, 'INSTAPAY'),
          ),
          ListTile(
            leading: const Icon(Icons.phone_android),
            title: const Text('فودافون كاش'),
            subtitle: Text(_vodafoneNumber.isEmpty ? '—' : _vodafoneNumber),
            onTap: () => Navigator.pop(ctx, 'VODAFONE_CASH'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (method == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الاشتراك'),
        content: Text(
          'حوّل مبلغ ${plan['amount']} جنيه إلى الرقم '
          '${method == 'INSTAPAY' ? _instapayNumber : _vodafoneNumber}، '
          'ثم ارفع صورة الإيصال. سيتم تفعيل الباقة بعد مراجعة الإدارة.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('رفع الإيصال'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final picked = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 70);
    if (picked == null || !mounted) return;

    setState(() => _busy = true);
    try {
      // Upload the transfer receipt via the backend (nginx serves /files/),
      // not Firebase Storage (which requires a paid Blaze plan).
      final url = await BackendApi()
          .uploadFile('/v1/uploads', File(picked.path), key: 'subscription_proof');

      await _api.requestSubscription(
        plan: '${plan['plan']}',
        proofUrl: url,
        paymentMethod: method,
      );

      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إرسال طلب الاشتراك للمراجعة ✅')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_arabicError(e)),
          backgroundColor: AppColors.error,
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Backend errors are already Arabic; strip the transport wrapper.
  String _arabicError(Object e) {
    final msg = e.toString().replaceAll('Exception: ', '').trim();
    return msg.isEmpty || msg.contains('SocketException')
        ? 'تعذر الاتصال بالخادم'
        : msg;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.lightGray,
      appBar: AppBar(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        title: const Text('نظام العمل', style: TextStyle(fontWeight: FontWeight.w800)),
        centerTitle: true,
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _errorView()
              : RefreshIndicator(onRefresh: _load, child: _body()),
    );
  }

  Widget _errorView() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!, style: const TextStyle(color: Colors.grey)),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: _load, child: const Text('إعادة المحاولة')),
        ]),
      );

  Widget _body() {
    final model   = _account['earningModel']?.toString();
    final canWork = _account['canWork'] == true;
    final reason  = _account['reason']?.toString();
    final debt    = (_account['debtBalance'] as num?)?.toDouble() ?? 0;
    final maxDebt = (_account['maxDebt'] as num?)?.toDouble() ?? 0;
    final sub     = _account['subscription'] as Map<String, dynamic>?;
    final pending = _account['pendingSubscription'] as Map<String, dynamic>?;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!canWork && reason != null) _banner(reason, AppColors.error, Icons.block),
        if (canWork) _banner('يمكنك استقبال الرحلات الآن', AppColors.success, Icons.check_circle),

        const SizedBox(height: 16),
        const Text('اختر نظام العمل',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        const Text(
          'يمكنك تغيير النظام لاحقًا فقط إذا لم تكن عليك مديونية.',
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
        const SizedBox(height: 10),

        _modelCard(
          value: 'SUBSCRIPTION',
          selected: model == 'SUBSCRIPTION',
          title: 'الاشتراك بالباقات',
          desc: 'تدفع اشتراكًا ثابتًا وتحتفظ بكامل قيمة كل رحلة بدون أي عمولة.',
          icon: Icons.card_membership,
        ),
        const SizedBox(height: 10),
        _modelCard(
          value: 'COMMISSION',
          selected: model == 'COMMISSION',
          title: 'العمولة',
          desc: 'بدون اشتراك، وتخصم الشركة نسبة من كل رحلة. عمولة الرحلات '
              'النقدية تُسجَّل كمديونية عليك.',
          icon: Icons.percent,
        ),

        if (model == 'SUBSCRIPTION') ...[
          const SizedBox(height: 22),
          const Text('الباقات', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          if (sub != null) _activeSubCard(sub),
          if (pending != null) _pendingSubCard(pending),
          if (pending == null) ..._plans.map(_planCard),
        ],

        if (model == 'COMMISSION') ...[
          const SizedBox(height: 22),
          const Text('المديونية', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          _debtCard(debt, maxDebt),
        ],

        const SizedBox(height: 24),
      ],
    );
  }

  Widget _banner(String text, Color color, IconData icon) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.35)),
        ),
        child: Row(children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
        ]),
      );

  Widget _modelCard({
    required String value,
    required bool selected,
    required String title,
    required String desc,
    required IconData icon,
  }) {
    return InkWell(
      onTap: _busy || selected ? null : () => _chooseModel(value),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.primary : const Color(0xFFE5E7EB),
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(children: [
          Icon(icon, color: selected ? AppColors.primary : Colors.grey, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
              const SizedBox(height: 4),
              Text(desc,
                  style: const TextStyle(fontSize: 12, color: Colors.grey, height: 1.4)),
            ]),
          ),
          if (selected)
            const Icon(Icons.check_circle, color: AppColors.primary, size: 22),
        ]),
      ),
    );
  }

  Widget _planCard(Map<String, dynamic> plan) {
    final label = _planLabels['${plan['plan']}'] ?? '${plan['plan']}';
    final amount = (plan['amount'] as num?)?.toDouble() ?? 0;
    final days = (plan['days'] as num?)?.toInt() ?? 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
            const SizedBox(height: 4),
            Text('$days يوم', style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ]),
        ),
        Text('${amount.toStringAsFixed(0)} ج',
            style: const TextStyle(
                fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.primary)),
        const SizedBox(width: 12),
        ElevatedButton(
          onPressed: _busy ? null : () => _buyPlan(plan),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
          ),
          child: const Text('اشترك'),
        ),
      ]),
    );
  }

  Widget _activeSubCard(Map<String, dynamic> sub) {
    final expires = DateTime.tryParse('${sub['expiresAt']}')?.toLocal();
    final daysLeft = expires != null
        ? expires.difference(DateTime.now()).inDays
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.successLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.success),
      ),
      child: Row(children: [
        const Icon(Icons.verified, color: AppColors.success),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${_planLabels['${sub['plan']}'] ?? sub['plan']} — نشطة',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
            const SizedBox(height: 4),
            Text(
              daysLeft != null
                  ? 'متبقٍ $daysLeft يوم'
                  : 'نشطة',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _pendingSubCard(Map<String, dynamic> pending) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.warningLight,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.warning),
        ),
        child: Row(children: [
          const Icon(Icons.hourglass_top, color: Color(0xFF9A6B00)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${_planLabels['${pending['plan']}'] ?? pending['plan']} '
              '(${pending['amount']} ج) قيد مراجعة الإدارة',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ]),
      );

  Widget _debtCard(double debt, double maxDebt) {
    final blocked = maxDebt > 0 && debt >= maxDebt;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: blocked ? AppColors.error : const Color(0xFFE5E7EB)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('المستحق عليك',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const Spacer(),
          Text('${debt.toStringAsFixed(0)} ج',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: blocked ? AppColors.error : AppColors.darkGray,
              )),
        ]),
        if (maxDebt > 0) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (debt / maxDebt).clamp(0, 1).toDouble(),
              minHeight: 8,
              backgroundColor: const Color(0xFFF3F4F6),
              valueColor: AlwaysStoppedAnimation(
                  blocked ? AppColors.error : AppColors.primary),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'الحد الأقصى ${maxDebt.toStringAsFixed(0)} ج — '
            'سلّم المديونية للإدارة لمواصلة العمل.',
            style: const TextStyle(fontSize: 11, color: Colors.grey, height: 1.5),
          ),
        ],
      ]),
    );
  }
}
