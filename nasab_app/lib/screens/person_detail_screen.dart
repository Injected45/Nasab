import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/permissions.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'person_form_screen.dart';
import 'tree_screen.dart';

void openPerson(BuildContext context, int id) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => PersonDetailScreen(personId: id)));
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
        body: const Center(child: EmptyHint('هذا السجل لم يعد موجوداً (ربما تم دمجه).')),
      );
    }
    final chain = g.ancestorsOf(p.id);
    final groups = g.childrenByBatn(p.id);
    final sensitive = store.showSensitive;
    final edit = canModify(store.role, p, g);
    final fullNasab = chain.map((e) => e.firstName).join(' بن ');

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
            title: Text(p.firstName),
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.parallax,
              background: Container(
                decoration: const BoxDecoration(
                  gradient: AppColors.heroGradient,
                  border: Border(bottom: BorderSide(color: AppColors.gold500, width: 2)),
                ),
                child: SafeArea(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      PersonAvatar(p, size: 84, highlighted: true),
                      const SizedBox(height: 10),
                      Text(p.firstName, style: AppTheme.brand(context, size: 28)),
                      if (p.nickname != null)
                        Text(p.nickname!, style: const TextStyle(color: Color(0xFFD6EBE2))),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        children: [
                          PillBadge(p.isAlive ? 'على قيد الحياة' : 'رحمه الله', tone: p.isAlive ? BadgeTone.green : BadgeTone.gold),
                          VerificationBadge(p.verification),
                          if (p.isLocked) const PillBadge('مقفل للإدارة العليا', tone: BadgeTone.neutral, icon: Icons.lock_rounded),
                        ],
                      ),
                      const SizedBox(height: 18),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'تعيين كمحدد',
                icon: Icon(store.selectedId == p.id ? Icons.push_pin_rounded : Icons.push_pin_outlined),
                onPressed: () {
                  store.select(p.id);
                  showToast(context, 'تم تعيين ${p.firstName} كشخص محدد.');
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
                  child: Text(fullNasab, style: AppTheme.brand(context, size: 18, color: AppColors.emerald900)),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: 'البيانات الأساسية',
                  icon: Icons.badge_outlined,
                  child: Column(
                    children: [
                      InfoRow(icon: Icons.cake_outlined, label: 'الميلاد', value: '${Person.formatYear(p.birthYear)} • ${p.birthPlace ?? '—'}'),
                      if (!p.isAlive)
                        InfoRow(icon: Icons.nights_stay_outlined, label: 'الوفاة', value: Person.formatYear(p.deathYear)),
                      InfoRow(icon: Icons.home_outlined, label: 'الإقامة', value: p.currentPlace ?? '—', masked: !sensitive && p.isAlive),
                      if (p.burialPlace != null)
                        InfoRow(icon: Icons.place_outlined, label: 'المدفن', value: p.burialPlace!),
                      InfoRow(icon: Icons.phone_outlined, label: 'الهاتف', value: p.phone ?? '—', masked: !sensitive),
                      InfoRow(icon: Icons.fact_check_outlined, label: 'مصدر التوثيق', value: p.verificationSource ?? '—'),
                      InfoRow(icon: Icons.layers_outlined, label: 'الجيل', value: '${g.generationDepth(p.id)} من الجذر'),
                    ],
                  ),
                ),
                if (p.bio != null && p.bio!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SectionCard(
                    title: 'نبذة',
                    icon: Icons.history_edu_rounded,
                    child: Text(p.bio!, style: const TextStyle(height: 1.7, color: AppColors.ink700)),
                  ),
                ],
                if (p.audioTitle != null) ...[
                  const SizedBox(height: 12),
                  _AudioCard(title: p.audioTitle!, duration: p.audioDuration ?? '00:00'),
                ],
                const SizedBox(height: 12),
                SectionCard(
                  title: 'تفريعات الذرية حسب البطون',
                  icon: Icons.call_split_rounded,
                  trailing: TextButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => PersonFormScreen(fatherId: p.id)),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('ابن'),
                  ),
                  child: groups.isEmpty
                      ? const EmptyHint('لا توجد ذرية مسجلة مباشرة تحت هذا الاسم في البيانات الحالية.')
                      : Column(children: [for (final b in groups) BatnBox(group: b)]),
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

  String _fmt(int s) => '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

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
            style: IconButton.styleFrom(backgroundColor: AppColors.gold500, foregroundColor: AppColors.emerald950),
            onPressed: _toggle,
            icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('مروية صوتية', style: TextStyle(color: AppColors.gold400, fontSize: 11.5, fontWeight: FontWeight.w700)),
                Text(widget.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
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
                Text('${_fmt(_elapsed)} / ${widget.duration}', style: const TextStyle(color: Color(0xFFD6EBE2), fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
