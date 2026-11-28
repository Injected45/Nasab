import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/family_event.dart';
import '../state/family_store.dart';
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
    final places = g.locations().length;
    final living = store.persons.where((p) => p.isAlive).length;

    return ListView(
      padding: const EdgeInsets.only(bottom: 100),
      children: [
        PageHeader(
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
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_search.text.trim().isNotEmpty) ...[
                SectionCard(
                  title: 'نتائج البحث',
                  icon: Icons.manage_search_rounded,
                  trailing: PillBadge('${results.length}'),
                  child: results.isEmpty
                      ? const EmptyHint('لا توجد نتائج مطابقة.')
                      : Column(
                          children: [
                            for (final p in results)
                              ListTile(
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
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 12),
              ],
              GridView.count(
                crossAxisCount: 2,
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.75,
                children: [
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
                ],
              ),
              const SizedBox(height: 12),
              _SelectedCard(onOpenTree: widget.onOpenTree),
              const SizedBox(height: 12),
              SectionCard(
                title: 'المناسبات الاجتماعية والإشعارات',
                icon: Icons.campaign_rounded,
                trailing: IconButton.filledTonal(
                  tooltip: 'نشر إشعار',
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () => _postEvent(context),
                ),
                child: Column(
                  children: [
                    if (store.events.isEmpty)
                      const EmptyHint('لا توجد إشعارات حالياً.'),
                    for (final ev in store.events) _EventTile(ev),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _postEvent(BuildContext context) async {
    final title = TextEditingController();
    final details = TextEditingController();
    var type = EventType.gathering;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('نشر إشعار اجتماعي'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<EventType>(
                showSelectedIcon: false,
                segments: [
                  for (final t in EventType.values)
                    ButtonSegment(value: t, label: Text(t.label)),
                ],
                selected: {type},
                onSelectionChanged: (s) => setLocal(() => type = s.first),
              ),
              const SizedBox(height: 12),
              TextField(
                inputFormatters: kWesternDigits,
                controller: title,
                decoration: const InputDecoration(labelText: 'العنوان'),
              ),
              const SizedBox(height: 8),
              TextField(
                inputFormatters: kWesternDigits,
                controller: details,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'التفاصيل'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('نشر'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && context.mounted) {
      if (title.text.trim().isEmpty) {
        showToast(context, 'يرجى كتابة عنوان للإشعار.');
      } else {
        context.read<FamilyStore>().postEvent(
          type: type,
          title: title.text.trim(),
          details: details.text.trim(),
        );
        showToast(context, 'تم إرسال إشعار لأعضاء العائلة.');
      }
    }
    title.dispose();
    details.dispose();
  }
}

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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.emerald100,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: AppColors.emerald800),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.emerald900,
                    height: 1.1,
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(fontSize: 12, color: AppColors.ink500),
                  overflow: TextOverflow.ellipsis,
                ),
                if (sub != null)
                  Text(
                    sub!,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.gold600,
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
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
    final chain = store.genealogy.ancestorsOf(p.id);
    final nasab = store.genealogy.nasabOf(p.id, limit: 5);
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
    return Container(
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}
