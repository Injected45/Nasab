import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_exception.dart';
import '../data/repositories/family_repository.dart';
import '../models/me.dart';
import '../state/auth_store.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../update/build_info.dart';
import '../widgets/common.dart';
import '../widgets/logo.dart';
import '../widgets/page_header.dart';
import '../widgets/person_picker.dart';
import 'users_screen.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, this.visit = 0, this.onBack});

  /// Back arrow in the header (returns to the home tab).
  final VoidCallback? onBack;

  /// Changes each time the tab is opened; the screen then reloads its
  /// requests and settings (they change while the user is elsewhere).
  final int visit;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  int? _dupId;
  int? _targetId;
  late Future<List<ChangeRequestItem>> _requests;
  late Future<bool> _hideSensitive;

  FamilyRepository get _repo => context.read<FamilyRepository>();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant AdminScreen old) {
    super.didUpdateWidget(old);
    if (old.visit != widget.visit) setState(_reload);
  }

  void _reload() {
    final me = context.read<AuthStore>().me;
    final approver = me?.capabilities.approve ?? false;
    _requests = _repo.changeRequests(status: approver ? RequestStatus.pending : null, mine: !approver);
    _hideSensitive = _repo.hideSensitiveForMembers();
  }

  Future<void> _refresh() async {
    setState(_reload);
    await context.read<FamilyStore>().refresh();
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<AuthStore>().me;
    final store = context.watch<FamilyStore>();
    if (me == null) return const SizedBox.shrink();
    final caps = me.capabilities;
    final isAdmin = caps.approve;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          PageHeader(title: 'الإدارة والحساب', subtitle: 'الصلاحيات • الخصوصية • الاعتماد • النسخ', onBack: widget.onBack),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _AccountCard(me: me),
                const SizedBox(height: 12),
                SectionCard(
                  title: 'صلاحياتك',
                  icon: Icons.admin_panel_settings_rounded,
                  child: Column(
                    children: [
                      _Capability('النطاق', me.scopeLabel),
                      _Capability('تعديل مباشر', caps.directEdit ? 'نعم' : 'لا (عبر الاعتماد)', ok: caps.directEdit),
                      _Capability('تعديل الأصول المقفلة', caps.editLocked ? 'نعم' : 'لا', ok: caps.editLocked),
                      _Capability('اعتماد الطلبات', caps.approve ? 'نعم' : 'لا', ok: caps.approve),
                      _Capability('دمج التكرارات', caps.merge ? 'نعم' : 'لا', ok: caps.merge),
                      _Capability('رؤية البيانات الحساسة', caps.viewSensitive ? 'نعم' : 'حسب إعداد الخصوصية', ok: caps.viewSensitive),
                    ],
                  ),
                ),
                if (isAdmin) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.manage_accounts_rounded, color: AppColors.emerald800),
                      title: const Text('إدارة المستخدمين', style: TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: const Text('دعوة الأعضاء وتحديد الأدوار وفروع المشرفين'),
                      trailing: const Icon(Icons.chevron_left_rounded),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const UsersScreen())),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SectionCard(
                  title: 'الخصوصية',
                  icon: Icons.privacy_tip_outlined,
                  child: FutureBuilder<bool>(
                    future: _hideSensitive,
                    builder: (context, snap) {
                      if (!snap.hasData) {
                        return snap.hasError ? const EmptyHint('تعذر تحميل الإعداد.') : const LinearProgressIndicator(minHeight: 2);
                      }
                      return SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('إخفاء الهواتف وأماكن إقامة الأحياء عن أعضاء العائلة', style: TextStyle(fontSize: 14)),
                        subtitle: isAdmin ? null : const Text('يغيّره المدير الأعلى فقط', style: TextStyle(fontSize: 12)),
                        value: snap.data!,
                        onChanged: !isAdmin
                            ? null
                            : (v) async {
                                final r = await store.run(() async {
                                  await _repo.setHideSensitiveForMembers(v);
                                  return v ? 'تم إخفاء البيانات الحساسة.' : 'أصبحت البيانات الحساسة متاحة للأعضاء.';
                                });
                                if (!context.mounted) return;
                                showToast(context, r.message);
                                setState(() {
                                  _hideSensitive = _repo.hideSensitiveForMembers();
                                });
                              },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                _RequestsCard(
                  future: _requests,
                  approver: isAdmin,
                  onChanged: _refresh,
                ),
                if (caps.merge) ...[
                  const SizedBox(height: 12),
                  _mergeCard(store),
                ],
                const SizedBox(height: 12),
                SectionCard(
                  title: 'التصدير والنسخ الاحتياطي',
                  icon: Icons.ios_share_rounded,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        caps.viewSensitive ? 'يتضمن الملف البيانات الحساسة.' : 'تُحجب البيانات الحساسة في الملف حسب صلاحيتك.',
                        style: const TextStyle(color: AppColors.ink500, fontSize: 12.5),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => _export('json'),
                              icon: const Icon(Icons.data_object_rounded),
                              label: const Text('JSON'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: AppColors.gold500, foregroundColor: AppColors.emerald950),
                              onPressed: () => _export('gedcom'),
                              icon: const Icon(Icons.family_restroom_rounded),
                              label: const Text('GEDCOM'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        const NasabLogo(size: 88),
                        const SizedBox(height: 8),
                        Text('نسب برعاص', style: AppTheme.brand(context, size: 28, color: AppColors.emerald900)),
                        const SizedBox(height: 8),
                        const Text(
                          'تطبيق مخصص لحفظ النسب الأبوي، وتقسيم الذرية حسب البطون، وحاسبة القرابة، وخريطة المواطن، والمرويات الصوتية، بنظام صلاحيات دقيق وحوكمة واضحة بدون أي سجلات مالية.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.ink500, height: 1.7, fontSize: 13),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          kAppVersion.isEmpty ? 'نسخة التطوير' : 'الإصدار $kAppVersion',
                          key: const Key('app-version'),
                          style: AppTheme.naskh(size: 14, weight: FontWeight.w800, color: AppColors.emerald800),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mergeCard(FamilyStore store) {
    return SectionCard(
      title: 'أداة دمج السجلات المكررة',
      icon: Icons.merge_type_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PersonField(
            label: 'السجل المكرر (سيُحذف بعد النقل)',
            persons: store.persons,
            value: _dupId,
            onChanged: (v) => setState(() => _dupId = v),
          ),
          const SizedBox(height: 10),
          PersonField(
            label: 'السجل الأساسي المعتمد',
            persons: store.persons,
            value: _targetId,
            excludeId: _dupId,
            onChanged: (v) => setState(() => _targetId = v),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: _dupId == null || _targetId == null ? null : () => _confirmMerge(store),
            icon: const Icon(Icons.call_merge_rounded),
            label: const Text('تنفيذ الدمج ونقل التفرعات'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmMerge(FamilyStore store) async {
    final g = store.genealogy;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الدمج'),
        content: Text(
          'سيتم نقل ذرية «${g.byId(_dupId)?.firstName}» وبطونه إلى «${g.byId(_targetId)?.firstName}» ثم إخفاء السجل المكرر مع حفظ تاريخه.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('دمج'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final dup = _dupId!;
    final target = _targetId!;
    final r = await store.run(() async {
      await _repo.merge(dup, target);
      return 'تم دمج السجل المكرر ونقل كافة التفرعات بنجاح.';
    });
    if (!mounted) return;
    showToast(context, r.message);
    if (r.ok) setState(() => _dupId = null);
  }

  /// Queues a server export, polls until ready (≤ 60 s), then opens it.
  Future<void> _export(String format) async {
    final progress = ValueNotifier<String>('جارٍ تجهيز الملف…');
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(child: ValueListenableBuilder(valueListenable: progress, builder: (_, v, _) => Text(v))),
          ],
        ),
      ),
    );
    String message;
    try {
      var job = await _repo.startExport(format);
      for (var i = 0; i < 30 && !job.done && !job.failed; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        job = await _repo.exportStatus(job.id);
      }
      if (job.done && job.downloadUrl != null) {
        progress.value = 'جارٍ فتح الملف…';
        final opened = await launchUrl(Uri.parse(job.downloadUrl!), mode: LaunchMode.externalApplication);
        message = opened ? 'تم تجهيز نسخة (${format.toUpperCase()}) للتنزيل.' : 'تعذر فتح رابط التنزيل.';
      } else {
        message = job.error ?? 'استغرق التجهيز وقتاً أطول من المتوقع، حاول لاحقاً.';
      }
    } on ApiException catch (e) {
      message = e.message;
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    showToast(context, message);
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.me});
  final Me me;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'حسابي',
      icon: Icons.person_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: AppColors.emerald800,
                child: Text(me.name.characters.first, style: const TextStyle(color: AppColors.gold400, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(me.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    Text(me.phone, textDirection: TextDirection.ltr, style: const TextStyle(color: AppColors.ink500, fontSize: 12.5)),
                  ],
                ),
              ),
              PillBadge(me.roleLabel, tone: BadgeTone.green),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _changePassword(context),
                  icon: const Icon(Icons.key_rounded),
                  label: const Text('كلمة المرور'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                  onPressed: () => _logout(context),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('تسجيل الخروج'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _logout(BuildContext context) async {
    final store = context.read<FamilyStore>();
    final auth = context.read<AuthStore>();
    final unsent = store.unsentCount + store.refusedCount;
    if (unsent > 0 || store.offline) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('تسجيل الخروج؟'),
          content: Text([
            if (unsent > 0)
              'لديك تعديلات لم تُرسل بعد ($unsent). تبقى محفوظة على هذا الجهاز وتُرسل عند دخولك بالحساب نفسه.',
            if (store.offline) 'لا يوجد اتصال الآن، ولن تستطيع الدخول من جديد إلا بالإنترنت.',
          ].join('\n\n')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تسجيل الخروج')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await auth.logout();
    await store.clear();
  }

  Future<void> _changePassword(BuildContext context) async {
    final current = TextEditingController();
    final next = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تغيير كلمة المرور'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: current, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور الحالية')),
            const SizedBox(height: 8),
            TextField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة (8 أحرف على الأقل)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await context.read<AuthStore>().changePassword(current.text, next.text);
      if (context.mounted) showToast(context, 'تم تغيير كلمة المرور.');
    } on ApiException catch (e) {
      if (context.mounted) {
        showToast(context, e.fieldError('current_password') ?? e.fieldError('password') ?? e.message);
      }
    }
  }
}

/// Approvers: the pending queue with approve/reject and a field diff.
/// Everyone else: their own requests and their status.
class _RequestsCard extends StatelessWidget {
  const _RequestsCard({required this.future, required this.approver, required this.onChanged});
  final Future<List<ChangeRequestItem>> future;
  final bool approver;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ChangeRequestItem>>(
      future: future,
      builder: (context, snap) {
        final items = snap.data ?? const <ChangeRequestItem>[];
        return SectionCard(
          title: approver ? 'طلبات بانتظار الاعتماد المركزي' : 'طلباتي',
          icon: Icons.pending_actions_rounded,
          trailing: snap.hasData
              ? PillBadge('${items.length}', tone: items.isEmpty ? BadgeTone.neutral : BadgeTone.danger)
              : null,
          child: switch (snap.connectionState) {
            ConnectionState.done when snap.hasError => const EmptyHint('تعذر تحميل الطلبات.', icon: Icons.cloud_off_rounded),
            ConnectionState.done when items.isEmpty =>
              EmptyHint(approver ? 'لا توجد طلبات معلقة.' : 'لم تقدّم أي طلبات بعد.', icon: Icons.inbox_outlined),
            ConnectionState.done => Column(children: [for (final r in items) _RequestTile(r, approver: approver, onChanged: onChanged)]),
            _ => const LinearProgressIndicator(minHeight: 2),
          },
        );
      },
    );
  }
}

class _RequestTile extends StatelessWidget {
  const _RequestTile(this.r, {required this.approver, required this.onChanged});
  final ChangeRequestItem r;
  final bool approver;
  final Future<void> Function() onChanged;

  static const _labels = {
    'first_name': 'الاسم',
    'nickname': 'الكنية',
    'gender': 'الجنس',
    'is_alive': 'الحالة',
    'father_id': 'الأب',
    'marriage_id': 'البطن',
    'birth_year': 'سنة الميلاد',
    'death_year': 'سنة الوفاة',
    'birth_place': 'مكان الميلاد',
    'current_place': 'الإقامة',
    'burial_place': 'المدفن',
    'verification': 'التوثيق',
    'verification_source': 'مصدر التوثيق',
    'bio': 'النبذة',
    'phone': 'الهاتف',
  };

  String _show(BuildContext context, String key, dynamic v) {
    if (v == null || v == '') return '—';
    if (key == 'father_id') return context.read<FamilyStore>().genealogy.byId(v as int)?.firstName ?? '#$v';
    if (key == 'is_alive') return v == true ? 'حي' : 'متوفى';
    return '$v';
  }

  @override
  Widget build(BuildContext context) {
    final g = context.read<FamilyStore>().genealogy;
    final subject = r.kind == RequestKind.add
        ? 'إضافة «${r.payload['first_name']}» ابن ${g.byId(r.payload['father_id'] as int?)?.firstName ?? '—'}'
        : 'تعديل «${g.byId(r.personId)?.firstName ?? '#${r.personId}'}»';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF8),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold500.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(subject, style: const TextStyle(fontWeight: FontWeight.w800))),
              PillBadge(
                r.status.label,
                tone: switch (r.status) {
                  RequestStatus.pending => BadgeTone.gold,
                  RequestStatus.approved => BadgeTone.green,
                  RequestStatus.rejected => BadgeTone.danger,
                },
              ),
            ],
          ),
          Text('مقدم الطلب: ${r.requesterName}', style: const TextStyle(color: AppColors.ink500, fontSize: 12)),
          if (r.kind == RequestKind.edit) ...[
            const SizedBox(height: 6),
            for (final e in r.payload.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '${_labels[e.key] ?? e.key}: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (r.current != null)
                      TextSpan(
                        text: '${_show(context, e.key, r.current![e.key])} ← ',
                        style: const TextStyle(color: AppColors.ink500, decoration: TextDecoration.lineThrough),
                      ),
                    TextSpan(text: _show(context, e.key, e.value), style: const TextStyle(color: AppColors.emerald800)),
                  ]),
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
          ],
          if (r.reviewNote != null) Text('ملاحظة: ${r.reviewNote}', style: const TextStyle(fontSize: 12, color: AppColors.danger)),
          if (approver && r.status == RequestStatus.pending) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.gold500, foregroundColor: AppColors.emerald950),
                    onPressed: () => _approve(context),
                    child: const Text('اعتماد ونشر'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: () => _reject(context), child: const Text('رفض')),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _approve(BuildContext context) async {
    try {
      final (_, warning) = await context.read<FamilyRepository>().approve(r.id);
      if (context.mounted) showToast(context, warning ?? 'تم اعتماد الطلب وإضافته للشجرة.');
      await onChanged();
    } on ApiException catch (e) {
      if (context.mounted) showToast(context, e.fieldErrors.values.firstOrNull?.firstOrNull ?? e.message);
    }
  }

  Future<void> _reject(BuildContext context) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('رفض الطلب'),
        content: TextField(controller: note, decoration: const InputDecoration(labelText: 'سبب الرفض (اختياري)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('رفض')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await context.read<FamilyRepository>().reject(r.id, note: note.text.trim().isEmpty ? null : note.text.trim());
      if (context.mounted) showToast(context, 'تم رفض الطلب.');
      await onChanged();
    } on ApiException catch (e) {
      if (context.mounted) showToast(context, e.message);
    }
  }
}

class _Capability extends StatelessWidget {
  const _Capability(this.label, this.value, {this.ok});
  final String label;
  final String value;
  final bool? ok;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            ok == null ? Icons.radar_rounded : (ok! ? Icons.check_circle_rounded : Icons.cancel_rounded),
            size: 18,
            color: ok == null ? AppColors.gold600 : (ok! ? AppColors.emerald700 : AppColors.danger),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: const TextStyle(color: AppColors.ink700, fontSize: 13))),
          Flexible(child: Text(value, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
        ],
      ),
    );
  }
}
