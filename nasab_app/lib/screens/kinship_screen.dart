import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/kinship.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/page_header.dart';
import '../widgets/person_picker.dart';
import 'kinship_card_screen.dart';
import 'person_detail_screen.dart';

class KinshipScreen extends StatefulWidget {
  const KinshipScreen({super.key, this.onBack});
  final VoidCallback? onBack;

  @override
  State<KinshipScreen> createState() => _KinshipScreenState();
}

class _KinshipScreenState extends State<KinshipScreen> {
  int? _a;
  int? _b;

  /// When the two are related both through fathers and through mothers: which
  /// side the user chose (null = the closest tie, as found).
  bool? _viaMother;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final g = store.genealogy;
    // Start from the selected person and the Prophet ﷺ (when he is in the tree);
    // also falls back gracefully if a chosen person was merged away.
    if (g.byId(_a) == null) _a = store.selected?.id ?? store.persons.first.id;
    if (g.byId(_b) == null) {
      final prophet = g.prophet;
      _b = (prophet != null && prophet.id != _a)
          ? prophet.id
          : store.persons.last.id;
    }
    final a = g.byId(_a)!;
    final b = g.byId(_b)!;
    final report = g.kinshipReport(a.id, b.id);
    // Related by the father's line AND by the mother's line (both of the family):
    // the user picks which side to read; by default the closest tie, as found.
    final both = report.hasBothSides;
    final closest = report.relations.firstOrNull;
    final side = both ? (_viaMother ?? (closest?.viaMother ?? false)) : null;
    final main = report.relations.isEmpty
        ? null
        : (side == null
              ? report.relations.first
              : (side ? report.byMother : report.byFather).first);
    final locations = g.locations();
    final maxCount = locations.values.fold(1, (m, v) => v > m ? v : m);

    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        PageHeader(
          title: 'القرابة والخريطة',
          subtitle: '«كيف أرتبط بفلان؟»',
          onBack: widget.onBack,
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionCard(
                title: 'حاسبة صلة القرابة',
                icon: Icons.connect_without_contact_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PersonField(
                      label: 'الشخص الأول',
                      persons: store.persons,
                      value: _a,
                      onChanged: (v) => setState(() {
                        _a = v;
                        _viaMother = null;
                      }),
                    ),
                    Center(
                      child: IconButton(
                        tooltip: 'تبديل',
                        icon: const Icon(
                          Icons.swap_vert_rounded,
                          color: AppColors.gold600,
                        ),
                        onPressed: () => setState(() {
                          final t = _a;
                          _a = _b;
                          _b = t;
                          _viaMother = null;
                        }),
                      ),
                    ),
                    PersonField(
                      label: 'الشخص الثاني',
                      persons: store.persons,
                      value: _b,
                      onChanged: (v) => setState(() {
                        _b = v;
                        _viaMother = null;
                      }),
                    ),
                    const SizedBox(height: 14),
                    if (report.relations.isEmpty)
                      const EmptyHint(
                        'لا توجد صلة نسب بينهما في الأسماء المسجَّلة حاليًا.',
                      )
                    else ...[
                      if (both)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: SegmentedButton<bool>(
                            key: const Key('kin-side'),
                            showSelectedIcon: false,
                            segments: const [
                              ButtonSegment(value: false, label: Text('من جهة الأب')),
                              ButtonSegment(value: true, label: Text('من جهة الأم')),
                            ],
                            selected: {side!},
                            onSelectionChanged: (s) => setState(() => _viaMother = s.first),
                          ),
                        ),
                      // The closest tie first and in full; any further ties (through
                      // another line of the family) are folded underneath.
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _KinshipResultView(
                          result: main!,
                          a: a,
                          b: b,
                        ),
                      ),
                      if (report.relations.length > 1)
                        Theme(
                          data: Theme.of(
                            context,
                          ).copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            childrenPadding: EdgeInsets.zero,
                            title: Text(
                              'صلات أخرى بينهما من جهة ثانية (${report.relations.length - 1})',
                              style: const TextStyle(
                                color: AppColors.ink700,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            children: [
                              for (final r in report.relations.where((r) => !identical(r, main)))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: _KinshipResultView(
                                    result: r,
                                    a: a,
                                    b: b,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      const Text(
                        'النتيجة مبنية على الآباء والأمهات المسجَّلين في الشجرة فقط؛ '
                        'الأم التي لم تُسجَّل ببطاقتها لا تظهر الصلة من جهتها.',
                        style: TextStyle(
                          color: AppColors.ink500,
                          fontSize: 12,
                          height: 1.6,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'خريطة انتشار الفروع والمواطن',
                icon: Icons.map_rounded,
                trailing: PillBadge('${locations.length} مواطن'),
                child: Column(
                  children: [
                    for (final e in locations.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.location_on_rounded,
                              size: 18,
                              color: AppColors.gold600,
                            ),
                            const SizedBox(width: 6),
                            SizedBox(
                              width: 110,
                              child: Text(
                                e.key,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: e.value / maxCount,
                                  minHeight: 10,
                                  backgroundColor: AppColors.sand100,
                                  color: AppColors.emerald700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 54,
                              child: Text(
                                '${e.value} مسجل',
                                style: const TextStyle(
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
            ],
          ),
        ),
      ],
    );
  }
}

class _KinshipResultView extends StatelessWidget {
  const _KinshipResultView({
    required this.result,
    required this.a,
    required this.b,
  });
  final Relationship result;
  final Person a;
  final Person b;

  @override
  Widget build(BuildContext context) {
    final g = context.read<FamilyStore>().genealogy;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.gold500.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text:
                      '${g.shownNasabOf(a.id, limit: 2)} ${a.gender == Gender.female ? 'هي' : 'هو'} ',
                ),
                TextSpan(
                  text: result.term,
                  style: const TextStyle(
                    color: AppColors.gold600,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                TextSpan(text: ' بالنسبة إلى ${g.shownNasabOf(b.id, limit: 2)}'),
              ],
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          // The result as an image the size of a phone screen, to look at and to
          // share (owner, 2026-12-19). There is none of a person and himself, nor
          // of a tie that names someone above كعب.
          if (hasKinshipCard(g, a, b, result)) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () => openKinshipCard(context, a.id, b.id, result),
              icon: const Icon(Icons.account_tree_rounded, size: 18),
              label: const Text('عرض بطاقة القرابة'),
            ),
          ],
          // marriage is said in the sentence alone: no common ancestor, no routes
          if (!result.marriage) ...[
            const SizedBox(height: 12),
            InkWell(
              onTap: () => openPerson(context, result.common.id),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: AppColors.heroGradient,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    PersonAvatar(result.common, size: 36, highlighted: true),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          result.direct
                              ? 'الأصل'
                              : (result.common.gender == Gender.female
                                    ? 'أقرب جدة مشتركة'
                                    : 'أقرب جد مشترك'),
                          style: TextStyle(
                            color: AppColors.gold400,
                            fontSize: 11,
                          ),
                        ),
                        Text(
                          g.nameOf(result.common),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        if (result.spouse != null)
                          Text(
                            '${result.spouse!.gender == Gender.female ? 'وزوجته' : 'وزوجها'} ${g.nameOf(result.spouse!)}',
                            style: const TextStyle(
                              color: AppColors.gold400,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (result.viaWomen.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'تمرّ هذه الصلة عبر: ${result.viaWomen.map(g.nameOf).join('، ')}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.ink700,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Path(
                    label: 'الأول (${result.stepsA} درجة)',
                    path: result.pathA,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Path(
                    label: 'الثاني (${result.stepsB} درجة)',
                    path: result.pathB,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Path extends StatelessWidget {
  const _Path({required this.label, required this.path});
  final String label;
  final List<Person> path;

  @override
  Widget build(BuildContext context) {
    final g = context.read<FamilyStore>().genealogy;
    // Show from the person up, dropping the shared ancestor (shown above).
    final steps = path.length > 1 ? path.sublist(0, path.length - 1) : path;
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppColors.ink500,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        for (var i = steps.length - 1; i >= 0; i--) ...[
          const Icon(
            Icons.arrow_downward_rounded,
            size: 14,
            color: AppColors.gold500,
          ),
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 2),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            decoration: BoxDecoration(
              color: i == 0 ? AppColors.emerald100 : AppColors.sand50,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              g.nameOf(steps[i]),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
