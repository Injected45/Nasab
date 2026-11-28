import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../domain/exporters.dart';
import '../models/app_role.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/logo.dart';
import '../widgets/page_header.dart';
import '../widgets/person_picker.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, this.onBack});
  final VoidCallback? onBack;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  int _dupId = 10;
  int _targetId = 4;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final role = store.role;
    final g = store.genealogy;
    if (g.byId(_dupId) == null) _dupId = store.persons.last.id;
    if (g.byId(_targetId) == null) _targetId = store.persons.first.id;

    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        PageHeader(
          title: 'الإدارة والصلاحيات',
          subtitle: 'RBAC • الخصوصية • الاعتماد • النسخ',
          onBack: widget.onBack,
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionCard(
                title: 'الدور الحالي (اختبار الصلاحيات)',
                icon: Icons.admin_panel_settings_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<AppRole>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: AppRole.superAdmin,
                          label: Text('الإدارة العليا'),
                        ),
                        ButtonSegment(
                          value: AppRole.branchSupervisor,
                          label: Text('مشرف فرع'),
                        ),
                        ButtonSegment(
                          value: AppRole.member,
                          label: Text('عضو'),
                        ),
                      ],
                      selected: {role},
                      onSelectionChanged: (s) => store.setRole(s.first),
                    ),
                    const SizedBox(height: 12),
                    _Capability('النطاق', role.scopeLabel),
                    _Capability(
                      'تعديل مباشر',
                      role.canDirectEdit ? 'نعم' : 'لا (عبر الاعتماد)',
                      ok: role.canDirectEdit,
                    ),
                    _Capability(
                      'تعديل الأصول المقفلة',
                      role.canEditLocked ? 'نعم' : 'لا',
                      ok: role.canEditLocked,
                    ),
                    _Capability(
                      'اعتماد الطلبات',
                      role.canApprove ? 'نعم' : 'لا',
                      ok: role.canApprove,
                    ),
                    _Capability(
                      'دمج التكرارات',
                      role.canMerge ? 'نعم' : 'لا',
                      ok: role.canMerge,
                    ),
                    _Capability(
                      'رؤية البيانات الحساسة',
                      store.showSensitive ? 'نعم' : 'لا',
                      ok: store.showSensitive,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'الخصوصية',
                icon: Icons.privacy_tip_outlined,
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'إخفاء الهواتف والبيانات الحساسة عن عضو العائلة',
                    style: TextStyle(fontSize: 14),
                  ),
                  value: store.hideSensitiveForMembers,
                  onChanged: (_) => store.toggleHideSensitive(),
                ),
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'طلبات بانتظار الاعتماد المركزي',
                icon: Icons.pending_actions_rounded,
                trailing: PillBadge(
                  '${store.pending.length}',
                  tone: store.pending.isEmpty
                      ? BadgeTone.neutral
                      : BadgeTone.danger,
                ),
                child: store.pending.isEmpty
                    ? const EmptyHint(
                        'لا توجد طلبات معلقة.',
                        icon: Icons.inbox_outlined,
                      )
                    : Column(
                        children: [
                          for (final req in store.pending)
                            Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFDF8),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppColors.gold500.withValues(
                                    alpha: 0.6,
                                  ),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      PersonAvatar(req.record, size: 36),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              g.nameOf(req.record),
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            Text(
                                              '${req.kind == RequestKind.add ? 'إضافة' : 'تعديل'} • ${req.record.sonOrDaughter} ${g.byId(req.record.fatherId) == null ? '—' : g.nameOf(g.byId(req.record.fatherId)!, asFather: true)} • مقدم الطلب: ${req.by}',
                                              style: const TextStyle(
                                                color: AppColors.ink500,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (role.canApprove) ...[
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: FilledButton(
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  AppColors.gold500,
                                              foregroundColor:
                                                  AppColors.emerald950,
                                            ),
                                            onPressed: () => showToast(
                                              context,
                                              store.approve(req.id).message,
                                            ),
                                            child: const Text('اعتماد ونشر'),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        OutlinedButton(
                                          onPressed: () => showToast(
                                            context,
                                            store.reject(req.id).message,
                                          ),
                                          child: const Text('رفض'),
                                        ),
                                      ],
                                    ),
                                  ] else
                                    const Padding(
                                      padding: EdgeInsets.only(top: 6),
                                      child: Text(
                                        'الاعتماد متاح للإدارة العليا فقط.',
                                        style: TextStyle(
                                          color: AppColors.ink500,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 12),
              SectionCard(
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
                      onChanged: (v) => setState(() => _targetId = v),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.danger,
                      ),
                      onPressed: () => _confirmMerge(context, store),
                      icon: const Icon(Icons.call_merge_rounded),
                      label: const Text('تنفيذ الدمج ونقل التفرعات'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'التصدير والنسخ الاحتياطي',
                icon: Icons.ios_share_rounded,
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _showExport(
                          context,
                          'JSON',
                          exportJson(
                            store.persons,
                            includeSensitive: store.showSensitive,
                          ),
                        ),
                        icon: const Icon(Icons.data_object_rounded),
                        label: const Text('JSON'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.gold500,
                          foregroundColor: AppColors.emerald950,
                        ),
                        onPressed: () => _showExport(
                          context,
                          'GEDCOM',
                          exportGedcom(store.persons, store.marriages),
                        ),
                        icon: const Icon(Icons.family_restroom_rounded),
                        label: const Text('GEDCOM'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'البيانات',
                icon: Icons.restore_rounded,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                  ),
                  onPressed: () => _confirmReset(context, store),
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('استعادة البيانات الأولية'),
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
                      Text(
                        'نسب برعاص',
                        style: AppTheme.brand(
                          context,
                          size: 28,
                          color: AppColors.emerald900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'تطبيق مخصص لحفظ النسب الأبوي، وتقسيم الذرية حسب البطون، وحاسبة القرابة، وخريطة المواطن، والمرويات الصوتية، بنظام صلاحيات دقيق وحوكمة واضحة بدون أي سجلات مالية.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.ink500,
                          height: 1.7,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _confirmMerge(BuildContext context, FamilyStore store) async {
    final g = store.genealogy;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الدمج'),
        content: Text(
          'سيتم نقل ذرية «${g.nameOf(g.byId(_dupId)!)}» إلى «${g.nameOf(g.byId(_targetId)!)}» ثم حذف السجل المكرر. لا يمكن التراجع.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('دمج'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      showToast(context, store.merge(_dupId, _targetId).message);
    }
  }

  Future<void> _confirmReset(BuildContext context, FamilyStore store) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('استعادة البيانات الأولية؟'),
        content: const Text(
          'سيتم حذف كل التعديلات والطلبات المحلية والعودة للبيانات الأصلية.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('استعادة'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      store.resetToSeed();
      showToast(context, 'تمت استعادة البيانات الأولية.');
    }
  }

  void _showExport(BuildContext context, String format, String content) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.sand50,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        builder: (ctx, controller) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'تصدير $format',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: content));
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                        showToast(
                          context,
                          'تم نسخ نسخة ($format) إلى الحافظة.',
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('نسخ'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.emerald950,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  padding: const EdgeInsets.all(12),
                  child: SingleChildScrollView(
                    controller: controller,
                    child: SelectableText(
                      content,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        color: Color(0xFFD6EBE2),
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
            ok == null
                ? Icons.radar_rounded
                : (ok! ? Icons.check_circle_rounded : Icons.cancel_rounded),
            size: 18,
            color: ok == null
                ? AppColors.gold600
                : (ok! ? AppColors.emerald700 : AppColors.danger),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppColors.ink700, fontSize: 13),
            ),
          ),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
