import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/repositories/family_repository.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'person_detail_screen.dart';

/// Super admin: when one account signed in and last used the app, and what it
/// added and changed, as of the last sync.
class UserActivityScreen extends StatelessWidget {
  const UserActivityScreen({super.key, required this.user});
  final UserAccount user;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final user = store.users.where((u) => u.id == this.user.id).firstOrNull ?? this.user;
    final activity = store.activityOf(user.id);
    final items = activity.items;
    return Scaffold(
      appBar: AppBar(title: Text(user.name)),
      body: RefreshIndicator(
        onRefresh: store.refreshLists,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _Times(user),
            const SizedBox(height: 14),
            if (items.isEmpty)
              const EmptyHint('لا توجد إضافات أو تعديلات بعد.')
            else ...[
              Text(
                'الإضافات: ${activity.added} • التعديلات: ${activity.edited} • بانتظار المراجعة: ${activity.pending}',
                style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.emerald800),
              ),
              if (activity.truncated)
                Text('تظهر أحدث ${items.length} عملية فقط.', style: const TextStyle(fontSize: 12, color: AppColors.ink500)),
              const SizedBox(height: 8),
              for (final item in items) _ActivityTile(item),
            ],
          ],
        ),
      ),
    );
  }
}

/// «2026/12/3 - 09:05».
String formatMoment(DateTime at) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '${at.year}/${at.month}/${at.day} - ${two(at.hour)}:${two(at.minute)}';
}

class _Times extends StatelessWidget {
  const _Times(this.user);
  final UserAccount user;

  @override
  Widget build(BuildContext context) {
    String at(DateTime? t) => t == null ? 'لم يدخل بعد' : formatMoment(t);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('آخر فتح للتطبيق: ${at(user.lastSeenAt ?? user.lastLoginAt)}', style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text('آخر تسجيل دخول: ${at(user.lastLoginAt)}', style: const TextStyle(color: AppColors.ink500)),
            if (user.firstLoginAt case final first?)
              Text('أول دخول للتطبيق: ${formatMoment(first)}', style: const TextStyle(color: AppColors.ink500)),
          ],
        ),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile(this.item);
  final ActivityItem item;

  @override
  Widget build(BuildContext context) {
    final id = item.personId;
    // A record that was merged or deleted since has no page to open.
    final opens = id != null && context.read<FamilyStore>().genealogy.byId(id) != null;
    final who = item.personName ?? item.detail;
    final changed = item.changedLabels;
    return Card(
      child: ListTile(
        title: Text(who == null ? item.actionLabel : '${item.actionLabel} — $who', style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (changed.isNotEmpty) Text('تغيير: ${changed.join('، ')}'),
            if (item.status != null)
              Text(
                item.status!.label,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: item.status == RequestStatus.rejected ? AppColors.danger : AppColors.emerald800,
                ),
              ),
            if (item.note != null) Text(item.note!),
            if (item.createdAt != null) Text(formatMoment(item.createdAt!), style: const TextStyle(fontSize: 12, color: AppColors.ink500)),
          ],
        ),
        trailing: opens ? const Icon(Icons.chevron_left_rounded) : null,
        onTap: opens ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => PersonDetailScreen(personId: id))) : null,
      ),
    );
  }
}
