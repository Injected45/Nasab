import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../domain/permissions.dart';
import '../models/app_role.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'person_form_screen.dart';
import 'tree_screen.dart';

void openPerson(BuildContext context, int id) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => PersonDetailScreen(personId: id)),
  );
}

class PersonDetailScreen extends StatelessWidget {
  const PersonDetailScreen({super.key, required this.personId});
  final int personId;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final g = store.genealogy;
    final p = g.byId(personId);
    if (p == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(
          child: EmptyHint('هذا السجل لم يعد موجوداً (ربما تم دمجه).'),
        ),
      );
    }
    final groups = g.childrenByBatn(p.id);
    final sensitive = store.showSensitive;
    final edit = canModify(store.role, p, g);
    final fullNasab = g.nasabOf(p.id);

    return Scaffold(
      floatingActionButton: edit.ok
          ? FloatingActionButton.extended(
              heroTag: 'edit',
              backgroundColor: AppColors.gold500,
              foregroundColor: AppColors.emerald950,
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => PersonFormScreen(editing: p)),
              ),
              icon: const Icon(Icons.edit_rounded),
              label: Text(edit.direct ? 'تعديل' : 'اقتراح تعديل'),
            )
          : null,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 250,
            backgroundColor: AppColors.emerald900,
            foregroundColor: Colors.white,
            title: Text(g.nameOf(p)),
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.parallax,
              background: Container(
                decoration: const BoxDecoration(
                  gradient: AppColors.heroGradient,
                  border: Border(
                    bottom: BorderSide(color: AppColors.gold500, width: 2),
                  ),
                ),
                child: SafeArea(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      PersonAvatar(p, size: 84, highlighted: true),
                      const SizedBox(height: 10),
                      Text(
                        g.nameOf(p),
                        style: AppTheme.brand(context, size: 28),
                      ),
                      if (p.nickname != null)
                        Text(
                          p.nickname!,
                          style: const TextStyle(color: Color(0xFFD6EBE2)),
                        ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        children: [
                          PillBadge(
                            p.isAlive
                                ? 'على قيد الحياة'
                                : (p.gender == Gender.female
                                      ? 'رحمها الله'
                                      : 'رحمه الله'),
                            tone: p.isAlive ? BadgeTone.green : BadgeTone.gold,
                          ),
                          PillBadge(
                            'المرحلة ${p.stage}',
                            tone: BadgeTone.neutral,
                          ),
                          VerificationBadge(p.verification),
                          if (p.isLocked)
                            const PillBadge(
                              'مقفل للإدارة العليا',
                              tone: BadgeTone.neutral,
                              icon: Icons.lock_rounded,
                            ),
                        ],
                      ),
                      const SizedBox(height: 18),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              if (store.role == AppRole.superAdmin)
                IconButton(
                  tooltip: 'حذف الاسم',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => _confirmDelete(context, store, p),
                ),
              IconButton(
                tooltip: store.isPinned(p.id) ? 'إلغاء التثبيت' : 'تعيين كمحدد',
                icon: Icon(
                  store.isPinned(p.id)
                      ? Icons.push_pin_rounded
                      : Icons.push_pin_outlined,
                ),
                onPressed: () {
                  if (store.isPinned(p.id)) {
                    store.unselect();
                    showToast(context, 'تم إلغاء تثبيت ${g.nameOf(p)}.');
                  } else {
                    store.select(p.id);
                    showToast(context, 'تم تعيين ${g.nameOf(p)} كشخص محدد.');
                  }
                },
              ),
            ],
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            sliver: SliverList.list(
              children: [
                SectionCard(
                  title: 'سلسلة النسب',
                  icon: Icons.format_quote_rounded,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fullNasab,
                        style: AppTheme.brand(
                          context,
                          size: 18,
                          color: AppColors.emerald900,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: g.numberedNasab(p)),
                            );
                            if (!context.mounted) return;
                            showToast(
                              context,
                              'تم نسخ النسب مرقّمًا إلى آدم عليه السلام.',
                            );
                          },
                          icon: const Icon(
                            Icons.format_list_numbered_rounded,
                            size: 18,
                          ),
                          label: const Text('نسخ النسب مرقّمًا'),
                        ),
                      ),
                      if (p.fatherId == null &&
                          store.role == AppRole.superAdmin)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: OutlinedButton.icon(
                            onPressed: () => _addFather(context, store, p),
                            icon: const Icon(
                              Icons.arrow_upward_rounded,
                              size: 18,
                            ),
                            label: const Text('إضافة الأب الأعلى'),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: 'البيانات الأساسية',
                  icon: Icons.badge_outlined,
                  child: Column(
                    children: [
                      InfoRow(
                        icon: Icons.cake_outlined,
                        label: 'الميلاد',
                        value:
                            '${Person.formatYear(p.birthYear)} • ${p.birthPlace ?? '—'}',
                      ),
                      if (!p.isAlive)
                        InfoRow(
                          icon: Icons.nights_stay_outlined,
                          label: 'الوفاة',
                          value: Person.formatYear(p.deathYear),
                        ),
                      InfoRow(
                        icon: Icons.home_outlined,
                        label: 'الإقامة',
                        value: p.currentPlace ?? '—',
                        masked: !sensitive && p.isAlive,
                      ),
                      if (p.burialPlace != null)
                        InfoRow(
                          icon: Icons.place_outlined,
                          label: 'المدفن',
                          value: p.burialPlace!,
                        ),
                      InfoRow(
                        icon: Icons.phone_outlined,
                        label: 'الهاتف',
                        value: p.phone ?? '—',
                        masked: !sensitive,
                      ),
                      if (p.nationalId != null)
                        InfoRow(
                          icon: Icons.credit_card_outlined,
                          label: 'الرقم الوطني',
                          value: p.nationalId!,
                          masked: !sensitive,
                        ),
                      InfoRow(
                        icon: Icons.fact_check_outlined,
                        label: 'مصدر التوثيق',
                        value: p.verificationSource ?? '—',
                      ),
                      InfoRow(
                        icon: Icons.layers_outlined,
                        label: 'الجيل',
                        value: '${g.generationDepth(p.id)} من الجذر',
                      ),
                    ],
                  ),
                ),
                if (p.bio != null && p.bio!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SectionCard(
                    title: 'نبذة',
                    icon: Icons.history_edu_rounded,
                    child: Text(
                      p.bio!,
                      style: const TextStyle(
                        height: 1.7,
                        color: AppColors.ink700,
                      ),
                    ),
                  ),
                ],
                if (p.audioTitle != null) ...[
                  const SizedBox(height: 12),
                  _AudioCard(
                    title: p.audioTitle!,
                    duration: p.audioDuration ?? '00:00',
                  ),
                ],
                const SizedBox(height: 12),
                SectionCard(
                  title: 'تفريعات الذرية حسب البطون',
                  icon: Icons.call_split_rounded,
                  trailing: TextButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PersonFormScreen(fatherId: p.id),
                      ),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('ابن'),
                  ),
                  child: groups.isEmpty
                      ? const EmptyHint(
                          'لا توجد ذرية مسجلة مباشرة تحت هذا الاسم في البيانات الحالية.',
                        )
                      : Column(
                          children: [for (final b in groups) BatnBox(group: b)],
                        ),
                ),
                if (!edit.ok) ...[
                  const SizedBox(height: 12),
                  EmptyHint(edit.reason!, icon: Icons.lock_outline_rounded),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _addFather(
  BuildContext context,
  FamilyStore store,
  Person p,
) async {
  final name = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('أبو ${store.genealogy.nameOf(p)}'),
      content: TextField(
        controller: name,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'اسم الأب'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('إضافة'),
        ),
      ],
    ),
  );
  final text = name.text;
  name.dispose();
  if (ok != true || !context.mounted) return;
  final result = store.addFatherOf(p.id, text);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(result.message),
        duration: const Duration(milliseconds: 2600),
      ),
    );
}

Future<void> _confirmDelete(
  BuildContext context,
  FamilyStore store,
  Person p,
) async {
  final descendants = store.branchIds(p.id).length - 1;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('حذف «${store.genealogy.nameOf(p)}»؟'),
      content: Text(
        descendants == 0
            ? 'سيتم حذف هذا الاسم وكل بياناته نهائياً. لا يمكن التراجع.'
            : 'سيتم حذف هذا الاسم وكل بياناته، وكذلك ذريته ($descendants) وبياناتهم نهائياً. لا يمكن التراجع.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('حذف'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  final result = store.deletePerson(p.id);
  if (result.ok) navigator.pop();
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(result.message),
        duration: const Duration(milliseconds: 2600),
      ),
    );
}

/// Oral-history narration card. Plays a simulated timeline (no audio files
/// are bundled with the data yet).
class _AudioCard extends StatefulWidget {
  const _AudioCard({required this.title, required this.duration});
  final String title;
  final String duration;

  @override
  State<_AudioCard> createState() => _AudioCardState();
}

class _AudioCardState extends State<_AudioCard> {
  Timer? _timer;
  int _elapsed = 0;

  int get _total {
    final parts = widget.duration.split(':').map(int.tryParse).toList();
    if (parts.length != 2 || parts.contains(null)) return 60;
    return parts[0]! * 60 + parts[1]!;
  }

  String _fmt(int s) =>
      '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  void _toggle() {
    if (_timer != null) {
      _timer!.cancel();
      setState(() => _timer = null);
      return;
    }
    if (_elapsed >= _total) _elapsed = 0;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _elapsed++);
      if (_elapsed >= _total) {
        t.cancel();
        setState(() => _timer = null);
      }
    });
    setState(() {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playing = _timer != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.gold500.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          IconButton.filled(
            iconSize: 30,
            style: IconButton.styleFrom(
              backgroundColor: AppColors.gold500,
              foregroundColor: AppColors.emerald950,
            ),
            onPressed: _toggle,
            icon: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'مروية صوتية',
                  style: TextStyle(
                    color: AppColors.gold400,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  widget.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: _total == 0 ? 0 : _elapsed / _total,
                    minHeight: 5,
                    backgroundColor: Colors.white24,
                    color: AppColors.gold400,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_fmt(_elapsed)} / ${widget.duration}',
                  style: const TextStyle(
                    color: Color(0xFFD6EBE2),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
