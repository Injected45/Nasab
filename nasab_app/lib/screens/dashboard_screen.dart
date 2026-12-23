import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/permissions.dart';
import '../models/family_event.dart';
import '../state/family_store.dart';
import '../state/outbox.dart' show isLocalId;
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/digits.dart';
import '../widgets/page_header.dart';
import '../widgets/person_picker.dart' show personLineage;
import 'person_detail_screen.dart';
import 'person_form_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.onOpenTree});
  final VoidCallback onOpenTree;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final g = store.genealogy;
    final results = g.search(_search.text);
    final batnCount = store.marriages.length;
    // Server aggregate; «غير محدد» (no place recorded) is not a place.
    final places = store.knownPlaceCount;
    final living = store.persons.where((p) => p.isAlive).length;
    final searching = _search.text.trim().isNotEmpty;

    return RefreshIndicator(
      onRefresh: store.refresh,
      child: CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverList.list(children: [PageHeader(
          title: 'نسب برعاص',
          subtitle: 'الأنساب • البطون • الذاكرة العائلية',
          bottom: TextField(
            inputFormatters: kWesternDigits,
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'ابحث بالاسم أو اللقب أو المدينة...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(_search.clear),
                    ),
            ),
          ),
        )]),
        // One letter matches nearly everyone: the rows are made as they are
        // reached, or every key pressed would stop the app for a moment.
        if (searching)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            sliver: results.isEmpty
                ? const SliverToBoxAdapter(
                    child: SectionCard(
                      title: 'نتائج البحث',
                      icon: Icons.manage_search_rounded,
                      trailing: PillBadge('0'),
                      child: EmptyHint('لا توجد نتائج مطابقة.'),
                    ),
                  )
                : SliverSectionCard(
                  title: 'نتائج البحث',
                  icon: Icons.manage_search_rounded,
                  trailing: PillBadge('${results.length}'),
                  itemCount: results.length,
                  itemBuilder: (_, i) {
                    final p = results[i];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: PersonAvatar(p, size: 40),
                      title: Text(
                        store.genealogy.nameOf(p),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      // the line of fathers tells two people of the
                      // same name apart
                      subtitle: Text(
                        [
                          personLineage(store.genealogy, p),
                          p.currentPlace,
                        ].whereType<String>().join('\n'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '#${p.id}',
                            style: const TextStyle(
                              color: AppColors.ink500,
                            ),
                          ),
                          const Icon(Icons.chevron_left_rounded),
                        ],
                      ),
                      onTap: () {
                        store.select(p.id);
                        setState(_search.clear);
                        openPerson(context, p.id);
                      },
                    );
                  },
                ),
          ),
        SliverList.list(children: [Padding(
          padding: EdgeInsets.fromLTRB(16, searching ? 12 : 16, 16, 116),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Two by two. A tile is as tall as its words (a grid of fixed
              // heights cut them off with the phone's font enlarged), and the
              // two of a row stay equal.
              _StatRow(
                _StatTile(
                  icon: Icons.groups_rounded,
                  value: '${store.persons.length}',
                  label: 'فرد مسجل',
                  sub: '$living على قيد الحياة',
                ),
                _StatTile(
                  icon: Icons.stacked_line_chart_rounded,
                  value: '${g.maxDepth + 1}',
                  label: 'جيل في العمود',
                ),
              ),
              const SizedBox(height: 10),
              _StatRow(
                _StatTile(
                  icon: Icons.diversity_3_rounded,
                  value: '$batnCount',
                  label: 'بطن / زواج',
                ),
                _StatTile(
                  icon: Icons.place_rounded,
                  value: '$places',
                  label: 'موطن للفروع',
                ),
              ),
              const SizedBox(height: 12),
              _SelectedCard(onOpenTree: widget.onOpenTree),
              const SizedBox(height: 12),
              const FamilyEventsCard(),
            ],
          ),
        )]),
      ],
      ),
    );
  }

}

/// «المناسبات الاجتماعية والإشعارات»: on the home page, and in «الإدارة» of
/// an app without one (owner, 2026-12-23).
class FamilyEventsCard extends StatelessWidget {
  const FamilyEventsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    return SectionCard(
      title: 'المناسبات الاجتماعية والإشعارات',
      icon: Icons.campaign_rounded,
      trailing: store.role.canDirectEdit
          ? IconButton.filledTonal(
              tooltip: 'نشر إشعار',
              icon: const Icon(Icons.add_rounded),
              onPressed: () => _postEvent(context),
            )
          : null,
      child: Column(
        children: [
          if (store.events.isEmpty) const EmptyHint('لا توجد إشعارات حالياً.'),
          for (final ev in store.events) _EventTile(ev),
        ],
      ),
    );
  }

  Future<void> _postEvent(BuildContext context) async {
    final draft = await showDialog<_EventDraft>(context: context, builder: (_) => const _EventDialog());
    if (draft == null || !context.mounted) return;
    if (draft.title.isEmpty) {
      showToast(context, 'يرجى كتابة عنوان للإشعار.');
      return;
    }
    final r = await context.read<FamilyStore>().postEvent(
      type: draft.type,
      title: draft.title,
      details: draft.details,
      date: draft.date,
    );
    if (context.mounted) showToast(context, r.message);
  }
}

/// Two tiles side by side, of one height: the taller one's.
class _StatRow extends StatelessWidget {
  const _StatRow(this.start, this.end);
  final Widget start;
  final Widget end;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: start),
          const SizedBox(width: 10),
          Expanded(child: end),
        ],
      ),
    );
  }
}

/// The icon and the number on the first line, the words under them across the
/// whole tile, so they have room even with the phone's font enlarged.
class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.value,
    required this.label,
    this.sub,
  });
  final IconData icon;
  final String value;
  final String label;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.emerald100,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 22, color: AppColors.emerald800),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    value,
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: AppColors.emerald900,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.ink700,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (sub != null)
            Text(
              sub!,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.gold600,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }
}

class _SelectedCard extends StatelessWidget {
  const _SelectedCard({required this.onOpenTree});
  final VoidCallback onOpenTree;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final p = store.selected!;
    final chain = store.genealogy.ancestorsUpToKaab(p.id);
    final nasab = store.genealogy.shownNasabOf(p.id, limit: 5);
    // Only where this account may add (a viewer, or a name outside his branch, may not).
    final canAdd = canAddChild(store.role, p, store.genealogy, branchRootId: store.branchRootId).ok;
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.gold100, Colors.white],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFECD496)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PersonAvatar(p, size: 52, highlighted: true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'الشخص المحدد',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.gold600,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      store.genealogy.nameOf(p),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (p.nickname != null)
                      Text(
                        p.nickname!,
                        style: const TextStyle(
                          color: AppColors.ink500,
                          fontSize: 12.5,
                        ),
                      ),
                  ],
                ),
              ),
              VerificationBadge(p.verification),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            chain.length > 5 ? '$nasab …' : nasab,
            style: AppTheme.brand(
              context,
              size: 17,
              color: AppColors.emerald900,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => openPerson(context, p.id),
                  icon: const Icon(Icons.badge_rounded),
                  label: const Text('البطاقة'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onOpenTree,
                  icon: const Icon(Icons.account_tree_rounded),
                  label: const Text('في الشجرة'),
                ),
              ),
            ],
          ),
          if (canAdd) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PersonFormScreen(fatherId: p.id),
                  ),
                ),
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('إضافة فرد'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile(this.ev);
  final FamilyEvent ev;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (ev.type) {
      EventType.newBirth => (Icons.child_care_rounded, AppColors.emerald700),
      EventType.gathering => (Icons.handshake_rounded, AppColors.gold600),
      EventType.deathNotice => (Icons.local_florist_rounded, AppColors.ink700),
    };
    final tile = Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.sand50,
        borderRadius: BorderRadius.circular(14),
        border: BorderDirectional(start: BorderSide(color: color, width: 3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        ev.title,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    PillBadge(ev.date),
                  ],
                ),
                if (ev.details.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    ev.details,
                    style: const TextStyle(
                      color: AppColors.ink500,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                if (ev.authorName != null) ...[
                  const SizedBox(height: 4),
                  Text('بواسطة ${ev.authorName}', style: const TextStyle(color: AppColors.ink500, fontSize: 11)),
                ],
                if (isLocalId(ev.id)) ...[
                  const SizedBox(height: 4),
                  const PillBadge('لم يُرسل بعد', tone: BadgeTone.gold, icon: Icons.cloud_upload_outlined),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    if (!ev.canDelete) return tile;
    return GestureDetector(
      onLongPress: () async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('حذف الإشعار؟'),
            content: Text(ev.title),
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
        if (ok != true || !context.mounted) return;
        final r = await context.read<FamilyStore>().removeEvent(ev.id);
        if (context.mounted) showToast(context, r.message);
      },
      child: tile,
    );
  }
}

typedef _EventDraft = ({EventType type, String title, String details, DateTime? date});

/// Owns its text controllers so they outlive the closing animation.
class _EventDialog extends StatefulWidget {
  const _EventDialog();

  @override
  State<_EventDialog> createState() => _EventDialogState();
}

class _EventDialogState extends State<_EventDialog> {
  final _title = TextEditingController();
  final _details = TextEditingController();
  EventType _type = EventType.gathering;
  DateTime? _date;

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('نشر إشعار اجتماعي'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<EventType>(
              showSelectedIcon: false,
              segments: [for (final t in EventType.values) ButtonSegment(value: t, label: Text(t.label))],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              inputFormatters: kWesternDigits,
              controller: _title,
              decoration: const InputDecoration(labelText: 'العنوان'),
            ),
            const SizedBox(height: 8),
            TextField(
              inputFormatters: kWesternDigits,
              controller: _details,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'التفاصيل'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date ?? DateTime.now(),
                  firstDate: DateTime(1900),
                  lastDate: DateTime(DateTime.now().year + 5),
                );
                if (picked != null) setState(() => _date = picked);
              },
              icon: const Icon(Icons.event_rounded),
              label: Text(_date == null ? 'تاريخ المناسبة (اختياري)' : '${_date!.year}/${_date!.month}/${_date!.day}'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () => Navigator.pop<_EventDraft>(
            context,
            (type: _type, title: _title.text.trim(), details: _details.text.trim(), date: _date),
          ),
          child: const Text('نشر'),
        ),
      ],
    );
  }
}
