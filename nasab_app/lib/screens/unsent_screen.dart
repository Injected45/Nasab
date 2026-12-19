import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/repositories/family_repository.dart';
import '../domain/genealogy.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../state/outbox.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

void openUnsent(BuildContext context) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => const UnsentScreen()));
}

/// What was saved without a connection and is not in the shared tree yet. Most
/// of it leaves by itself; what the server refused waits here for the user,
/// and after a conflict both values are shown so he can choose.
class UnsentScreen extends StatelessWidget {
  const UnsentScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final ops = store.unsent;
    return Scaffold(
      appBar: AppBar(title: const Text('تعديلات لم تُرسل بعد')),
      body: ops.isEmpty
          ? const Center(child: EmptyHint('لا توجد تعديلات بانتظار الإرسال.', icon: Icons.cloud_done_outlined))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Text(
                  store.offline
                      ? 'محفوظة على هذا الجهاز، وتُرسل تلقائيًا عند عودة الاتصال.'
                      : 'محفوظة على هذا الجهاز، ويجري إرسالها.',
                  style: const TextStyle(color: AppColors.ink700),
                ),
                const SizedBox(height: 12),
                for (final op in ops) ...[_UnsentTile(op, key: ValueKey(op.key)), const SizedBox(height: 10)],
                if (store.unsentCount > 0)
                  OutlinedButton.icon(
                    key: const Key('send-now'),
                    onPressed: store.syncing ? null : () => _sendNow(context, store),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('إرسال الآن'),
                  ),
              ],
            ),
    );
  }

  Future<void> _sendNow(BuildContext context, FamilyStore store) async {
    await store.refresh();
    if (context.mounted && store.offline) showToast(context, 'لا يوجد اتصال بالخادم بعد.');
  }
}

class _UnsentTile extends StatelessWidget {
  const _UnsentTile(this.op, {super.key});
  final PendingOp op;

  static String _name(FamilyStore store, Object? id) {
    if (id is! int) return '—';
    final known = store.genealogy.byId(id)?.firstName;
    if (known != null) return known;
    // Added here and refused, so not in the tree: the name it was given.
    final added = store.unsent.where((o) => o.kind == OpKind.createPerson && o.id == id).firstOrNull;
    return added?.fields['first_name'] as String? ?? 'سجل غير موجود';
  }

  String _subject(FamilyStore store) {
    final f = op.fields;
    final Genealogy g = store.genealogy;
    switch (op.kind) {
      case OpKind.createPerson:
        final parent = f['father_id'] ?? f['mother_id'];
        final link = f['gender'] == Gender.female.name ? 'بنت' : 'ابن';
        return 'إضافة «${f['first_name']}»${parent == null ? '' : ' $link ${_name(store, parent)}'}';
      case OpKind.updatePerson:
        return 'تعديل «${_name(store, op.id)}»';
      case OpKind.addMarriage:
        return 'إضافة الزوجة «${f['wife_name']}» إلى ${_name(store, f['husband_id'])}';
      case OpKind.updateMarriage:
        return 'تعديل الزوجة «${g.marriageById(op.id)?.wifeName ?? f['wife_name'] ?? '—'}»';
    }
  }

  static String _show(FamilyStore store, String field, Object? v) {
    if (v == null || v == '') return '—';
    return switch (field) {
      'father_id' || 'mother_id' || 'wife_id' => _name(store, v),
      'marriage_id' => store.genealogy.marriageById(v as int)?.wifeName ?? '—',
      'is_alive' => v == true ? 'حي' : 'متوفى',
      'gender' => v == Gender.female.name ? 'أنثى' : 'ذكر',
      'verification' => Verification.fromApi(v as String).label,
      _ => '$v',
    };
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    const small = TextStyle(color: AppColors.ink500, fontSize: 13);
    final conflict = op.current != null;
    final edit = op.kind == OpKind.updatePerson || op.kind == OpKind.updateMarriage;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF8),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: op.refused ? AppColors.danger : AppColors.gold500.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(_subject(store), style: const TextStyle(fontWeight: FontWeight.w800))),
              const SizedBox(width: 8),
              PillBadge(
                op.refused ? 'يحتاج مراجعتك' : 'بانتظار الإرسال',
                tone: op.refused ? BadgeTone.danger : BadgeTone.gold,
              ),
            ],
          ),
          if (op.review && !op.refused)
            const Padding(padding: EdgeInsets.only(top: 4), child: Text('يُرسل للمراجعة المركزية.', style: small)),
          if (edit)
            for (final e in op.fields.entries)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ActivityItem.fieldLabels[e.key] ?? e.key, style: small),
                    if (conflict) Text('الحالي: ${_show(store, e.key, op.current![e.key])}'),
                    Text(conflict ? 'تعديلك: ${_show(store, e.key, e.value)}' : _show(store, e.key, e.value)),
                  ],
                ),
              ),
          if (op.refused)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(op.error!, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700)),
            ),
          Wrap(
            spacing: 8,
            children: [
              if (op.refused)
                TextButton(
                  onPressed: () => store.retryUnsent(op.key),
                  child: Text(conflict ? 'حفظ تعديلي' : 'إعادة المحاولة'),
                ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () => _discard(context, store),
                child: Text(conflict ? 'تجاهل تعديلي' : 'حذف'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _discard(BuildContext context, FamilyStore store) async {
    final others = store.unsentWith(op.key) - 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف هذا التعديل؟'),
        content: Text(
          others > 0
              ? 'لن يُرسل إلى الشجرة، ويُحذف معه ما أضفته مرتبطًا به (العدد: $others).'
              : 'لن يُرسل إلى الشجرة.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok == true) await store.discardUnsent(op.key);
  }
}
