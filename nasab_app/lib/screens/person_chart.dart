import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:provider/provider.dart';

import '../domain/genealogy.dart';
import '../models/marriage.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../state/ui_memory.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'person_detail_screen.dart';

/// A one-person family chart, drawn like a printed nasab poster: the person
/// on top, and under him one clear branch per relation (grandparents, wives,
/// children, grandchildren, uncles and aunts, siblings), each name in its own
/// coloured box. Tap a name to centre the chart on that person; long-press to
/// open his card.
class PersonChartView extends StatelessWidget {
  const PersonChartView({super.key, required this.person, this.onCenter});
  final Person person;

  /// Called when a name is tapped to centre the chart on him. Without it the
  /// tap selects him in the whole app.
  final void Function(Person)? onCenter;

  // Box colours, borrowed from the printed chart.
  static const _sons = _Tone(Color(0xFFFFE28A), Color(0xFFE5B72E));
  static const _daughters = _Tone(Color(0xFFA9D2FF), Color(0xFF4C8FE0));
  static const _wives = _Tone(Color(0xFFC3F28F), Color(0xFF6CBF3A));
  static const _uncles = _Tone(Color(0xFFFFA3CF), Color(0xFFE0488F));
  static const _grand = _Tone(Color(0xFFFFB0B0), Color(0xFFE0605F));
  static const _paternal = _Tone(Color(0xFFD9C8FF), Color(0xFF8D6BD9));
  static const _maternal = _Tone(Color(0xFFFFF0A6), Color(0xFFD9B72B));
  static const _siblings = _Tone(Color(0xFFB7EBD6), Color(0xFF3FAE86));

  @override
  Widget build(BuildContext context) {
    final store = context.read<FamilyStore>();
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);
    final p = person;
    final f = p.gender == Gender.female;

    // Nobody above كعب is drawn (owner, 2026-12-19).
    Person? shown(int? id) => id == null || g.isAboveKaab(id) ? null : g.byId(id);
    final father = shown(p.fatherId);
    final grandfather = shown(father?.fatherId);
    final mother = g.marriageById(p.marriageId);
    final fatherMother = g.marriageById(father?.marriageId);

    // A woman's children belong to her husband's tree: they are found through
    // the marriages that link back to her (wifeId); a man's through fatherId.
    List<Marriage> asWife(Person x) =>
        x.gender == Gender.female ? g.marriagesOfWife(x.id) : const [];
    List<Person> kidsOf(Person x) => g.kidsOf(x);

    final children = kidsOf(p);
    final marriages = g.marriagesOf(p.id); // as a husband
    final husbands = asWife(p); // as a wife
    final daughters = children
        .where((c) => c.gender == Gender.female && asWife(c).isNotEmpty)
        .toList();
    final siblings = father == null
        ? <Person>[]
        : g.childrenOf(father.id).where((x) => x.id != p.id).toList();
    final uncles = grandfather == null
        ? <Person>[]
        : g
              .childrenOf(grandfather.id)
              .where((x) => x.id != father!.id)
              .toList();
    final paternalUncles = uncles
        .where((x) => x.gender == Gender.male)
        .toList();
    final paternalAunts = uncles
        .where((x) => x.gender == Gender.female)
        .toList();
    final grandchildren = [
      for (final c in children)
        if (kidsOf(c).isNotEmpty) (c, kidsOf(c)),
    ];

    // Children grouped by their mother (a man's wives) or by their father
    // (a woman's husbands).
    final childGroups = f
        ? [
            for (final m in husbands)
              (g.nasabOf(m.husbandId, limit: 3), g.childrenOfMarriage(m)),
            if (children.any((c) => c.motherId == p.id))
              (
                'الأب غير مسجَّل',
                children.where((c) => c.motherId == p.id).toList(),
              ),
          ]
        : [
            for (final b in g.childrenByBatn(p.id))
              (
                b.marriage == null
                    ? 'بلا بطن محدد'
                    : 'من ${b.marriage!.wifeName}',
                b.children,
              ),
          ];

    void center(Person x) => (onCenter ?? (Person y) => store.select(y.id))(x);

    Widget person_(Person x, _Tone tone, {String? text}) => _Box(
      text: text ?? g.nameOf(x),
      tone: tone,
      onTap: () => center(x),
      onLongPress: () => openPerson(context, x.id),
    );

    Widget childBox(Person x) =>
        person_(x, x.gender == Gender.female ? _daughters : _sons);

    // The mother's side: when her marriage links to her own record she is a
    // tappable name, and her father and mother follow from her record.
    final motherPerson = g.motherOf(p);
    final maternalGrandfather = g.byId(motherPerson?.fatherId);
    final maternalGrandmother = g.marriageById(motherPerson?.marriageId);

    final ancestorsBoxes = <Widget>[
      if (father != null)
        _Labeled(f ? 'أبوها' : 'أبوه', person_(father, _paternal)),
      if (motherPerson != null)
        _Labeled(
          f ? 'أمها' : 'أمه',
          person_(
            motherPerson,
            _maternal,
            text: g.nasabOf(motherPerson.id, limit: 2),
          ),
        )
      else if (mother != null)
        _Labeled(
          f ? 'أمها' : 'أمه',
          _Box(text: mother.wifeName, tone: _maternal),
        ),
      if (grandfather != null)
        _Labeled(
          f ? 'جدها لأبيها' : 'جده لأبيه',
          person_(grandfather, _paternal),
        ),
      if (fatherMother != null)
        _Labeled(
          f ? 'جدتها لأبيها' : 'جدته لأبيه',
          _Box(text: fatherMother.wifeName, tone: _maternal),
        ),
      if (maternalGrandfather != null)
        _Labeled(
          f ? 'جدها لأمها' : 'جده لأمه',
          person_(maternalGrandfather, _paternal),
        ),
      if (maternalGrandmother != null)
        _Labeled(
          f ? 'جدتها لأمها' : 'جدته لأمه',
          _Box(text: maternalGrandmother.wifeName, tone: _maternal),
        ),
    ];

    final link = _prophetLink(context, g, p, store, onCenter);

    final sections = <Widget>[
      if (ancestorsBoxes.isNotEmpty)
        _Branch(title: f ? 'أجدادها' : 'أجداده', child: _boxes(ancestorsBoxes)),
      if (marriages.isNotEmpty)
        _Branch(
          title: 'زوجاته',
          child: _boxes([
            for (final m in marriages) _Box(text: m.wifeName, tone: _wives),
          ]),
        ),
      if (husbands.isNotEmpty)
        _Branch(
          title: husbands.length > 1 ? 'أزواجها' : 'زوجها',
          child: _boxes([
            for (final m in husbands)
              person_(
                g.byId(m.husbandId)!,
                _paternal,
                text: g.nasabOf(m.husbandId, limit: 3),
              ),
          ]),
        ),
      if (children.isNotEmpty)
        _Branch(
          title: f ? 'أولادها' : 'أولاده',
          child: _childrenByMother(
            childGroups,
            showHeaders:
                childGroups.length > 1 ||
                (!f && childGroups.length == 1 && marriages.length > 1),
            box: childBox,
          ),
        ),
      if (daughters.isNotEmpty)
        _Branch(
          title: 'بناته وأزواجهن',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final d in daughters)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      _Labeled(
                        '${d.fatherLink.trimLeft()}${g.nameOf(p, asFather: true)}',
                        person_(d, _daughters),
                      ),
                      for (final m in asWife(d))
                        _Labeled(
                          'زوجها',
                          person_(
                            g.byId(m.husbandId)!,
                            _paternal,
                            text: g.nasabOf(m.husbandId, limit: 3),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      if (grandchildren.isNotEmpty)
        _Branch(
          title: f ? 'أحفادها' : 'أحفاده',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (c, kids) in grandchildren)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SubHeader('من ${g.nameOf(c)}'),
                      const SizedBox(height: 6),
                      _boxes([for (final k in kids) person_(k, _grand)]),
                    ],
                  ),
                ),
            ],
          ),
        ),
      if (siblings.isNotEmpty)
        _Branch(
          title: f ? 'إخوتها' : 'إخوته',
          child: _boxes([for (final s in siblings) person_(s, _siblings)]),
        ),
      if (paternalUncles.isNotEmpty || paternalAunts.isNotEmpty)
        _Branch(
          title: f ? 'أعمامها وعماتها' : 'أعمامه وعماته',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (paternalUncles.isNotEmpty) ...[
                const _SubHeader('الذكور'),
                const SizedBox(height: 6),
                _boxes([for (final u in paternalUncles) person_(u, _uncles)]),
              ],
              if (paternalUncles.isNotEmpty && paternalAunts.isNotEmpty)
                const SizedBox(height: 12),
              if (paternalAunts.isNotEmpty) ...[
                const _SubHeader('الإناث'),
                const SizedBox(height: 6),
                _boxes([for (final u in paternalAunts) person_(u, _maternal)]),
              ],
            ],
          ),
        ),
    ];

    final facts = <String>[
      if (p.birthYear != null || p.birthPlace != null)
        '${f ? 'ولادتها' : 'ولادته'}: ${[if (p.birthYear != null) Person.formatYear(p.birthYear), p.birthPlace].whereType<String>().join(' • ')}',
      if (!p.isAlive && p.deathYear != null)
        '${f ? 'وفاتها' : 'وفاته'}: ${Person.formatYear(p.deathYear)}',
      if (p.burialPlace != null) '${f ? 'مدفنها' : 'مدفنه'}: ${p.burialPlace}',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RootBox(
          name: g.nameOf(p),
          nasab: g.shownNasabOf(p.id, limit: 5).substring(g.nameOf(p).length).trim(),
          nickname: p.nickname,
          onOpen: () => openPerson(context, p.id),
        ),
        if (link != null)
          Padding(padding: const EdgeInsets.only(top: 12), child: link),
        if (sections.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: EmptyHint('لا توجد فروع مسجلة لهذا الاسم بعد.'),
          )
        else ...[
          // the trunk that leaves the root box
          Center(
            child: Container(width: 2, height: 16, color: AppColors.gold500),
          ),
          for (final s in sections) s,
        ],
        if (facts.isNotEmpty || (p.bio != null && p.bio!.isNotEmpty)) ...[
          const SizedBox(height: 12),
          SectionCard(
            title: 'معلومات',
            icon: Icons.history_edu_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final line in facts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '✦ $line',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        height: 1.6,
                      ),
                    ),
                  ),
                if (p.bio != null && p.bio!.isNotEmpty)
                  Text(
                    p.bio!,
                    style: const TextStyle(
                      height: 1.7,
                      color: AppColors.ink700,
                    ),
                  ),
              ],
            ),
          ),
        ],
        const Padding(
          padding: EdgeInsets.only(top: 10),
          child: Text(
            'اضغط على أي اسم لعرض مخططه، واضغط مطولاً لفتح بطاقته.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.ink500, fontSize: 11.5),
          ),
        ),
      ],
    );
  }

  static const _prophetTone = _Tone(Color(0xFFFFE9A8), Color(0xFFB88A28));

  /// How this person is connected to the Prophet ﷺ: the chain of parents (father
  /// or mother) up to him, and where the two nasabs meet. Null for people with
  /// no connection in the tree, and for the Prophet himself.
  static Widget? _prophetLink(
    BuildContext context,
    Genealogy g,
    Person p,
    FamilyStore store,
    void Function(Person)? onCenter,
  ) {
    final prophet = g.prophet;
    if (prophet == null || g.isProphet(p)) return null;
    final f = p.gender == Gender.female;
    final path = g.pathToProphet(p);
    final k = g.kinship(p.id, prophet.id);
    final meet = (k != null && k.common.id != prophet.id) ? k.common : null;
    if (path == null && meet == null) return null;

    String caption() {
      if (path == null) {
        final r = k!.relationAr;
        return r.startsWith('قريب')
            ? ''
            : '${f ? 'قرابتها' : 'قرابته'} بالنبي ﷺ: $r';
      }
      final viaMother = [for (final s in path) s.$2];
      if (path.length == 1) return f ? 'ابنة النبي ﷺ' : 'ابن النبي ﷺ';
      if (viaMother.length == 2 && viaMother[0] && !viaMother[1]) {
        return f ? 'حفيدته من ابنته' : 'حفيده من ابنته (سِبطه)';
      }
      if (viaMother.every((m) => !m)) {
        return 'من ذريته من جهة الآباء (${path.length} أجيال)';
      }
      return 'من ذريته عبر ${path.length} حلقة (من جهة الأب والأم)';
    }

    // The whole line, one name per box, hung on a single trunk like the rest of
    // the chart: the person first, then each parent in turn up to the Prophet.
    final chain = <Widget>[];
    if (path != null) {
      final steps = <(Person, bool)>[(p, false), ...path];
      for (var i = 0; i < steps.length; i++) {
        final (x, viaMother) = steps[i];
        final prev = i == 0 ? null : steps[i - 1].$1;
        final prevViaMother = i > 1 && steps[i - 1].$2;
        // Only the mother's side is labelled; fathers are the default.
        final edge = prev == null
            ? null
            : viaMother
            ? (prev.gender == Gender.female ? 'أمها' : 'أمه')
            : (prevViaMother
                  ? (prev.gender == Gender.female ? 'أبوها' : 'أبوه')
                  : null);
        final isProphet = g.isProphet(x);
        chain.add(
          _TrunkRow(
            number: i == 0 ? null : i,
            first: i == 0,
            last: i == steps.length - 1,
            edge: edge,
            child: _Box(
              text: g.nameOf(x),
              subtitle: x.nickname,
              tone: i == 0
                  ? _sons
                  : (isProphet
                        ? _prophetTone
                        : (viaMother ? _maternal : _paternal)),
              onTap: i == 0 ? null : () => (onCenter ?? (Person y) => store.select(y.id))(x),
              onLongPress: () => openPerson(context, x.id),
            ),
          ),
        );
      }
    }

    final c = caption();
    return SectionCard(
      title: f ? 'صلتها بالنبي ﷺ' : 'صلته بالنبي ﷺ',
      icon: Icons.link_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (c.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                c,
                style: AppTheme.naskh(size: 18, color: AppColors.emerald800),
              ),
            ),
          ...chain,
          if (meet != null)
            Padding(
              padding: EdgeInsets.only(top: chain.isEmpty ? 0 : 10),
              child: Text(
                '${f ? 'ويلتقي نسبها' : 'ويلتقي نسبه'} بنسب النبي ﷺ في الجد ${g.shownNasabOf(meet.id, limit: 2)}.',
                style: AppTheme.naskh(
                  size: 16.5,
                  weight: FontWeight.w400,
                  color: AppColors.ink700,
                  height: 1.7,
                ),
              ),
            ),
        ],
      ),
    );
  }

  static Widget _boxes(List<Widget> boxes) =>
      Wrap(spacing: 8, runSpacing: 8, children: boxes);

  /// Children grouped by mother (the batn): «من خديجة ...» then her children.
  /// With a single group the heading is dropped, since it adds nothing.
  static Widget _childrenByMother(
    List<(String, List<Person>)> groups, {
    required bool showHeaders,
    required Widget Function(Person) box,
  }) {
    if (!showHeaders) {
      return _boxes([
        for (final (_, kids) in groups)
          for (final c in kids) box(c),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (title, kids) in groups)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SubHeader(title),
                const SizedBox(height: 6),
                _boxes([for (final c in kids) box(c)]),
              ],
            ),
          ),
      ],
    );
  }
}

class _Tone {
  const _Tone(this.fill, this.edge);
  final Color fill;
  final Color edge;
}

/// The person at the top of the chart: dark plate with a gold edge.
class _RootBox extends StatelessWidget {
  const _RootBox({
    required this.name,
    required this.nasab,
    this.nickname,
    required this.onOpen,
  });
  final String name;
  final String nasab;
  final String? nickname;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFF101713),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppColors.gold500, width: 2.5),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          children: [
            Text(
              name,
              textAlign: TextAlign.center,
              style: AppTheme.brand(context, size: 30, color: Colors.white),
            ),
            if (nasab.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  nasab,
                  textAlign: TextAlign.center,
                  style: AppTheme.naskh(
                    size: 17,
                    color: Colors.white,
                    height: 1.7,
                  ),
                ),
              ),
            if (nickname != null && nickname!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  nickname!,
                  style: AppTheme.naskh(size: 15, color: AppColors.gold400),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One relation branch: a black title plate hung on the gold trunk line.
class _Branch extends StatelessWidget {
  const _Branch({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsetsDirectional.only(start: 14),
      decoration: const BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: AppColors.gold500, width: 2),
        ),
      ),
      padding: const EdgeInsetsDirectional.only(start: 12, top: 4, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 12, height: 2, color: AppColors.gold500),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF101713),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.gold500, width: 2),
                ),
                child: Text(
                  title,
                  style: AppTheme.naskh(size: 19, color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _SubHeader extends StatelessWidget {
  const _SubHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    decoration: BoxDecoration(
      color: const Color(0xFFE9E0FF),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFF8D6BD9)),
    ),
    child: Text(text, style: AppTheme.naskh(size: 16)),
  );
}

class _Labeled extends StatelessWidget {
  const _Labeled(this.label, this.box);
  final String label;
  final Widget box;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        style: const TextStyle(
          color: AppColors.ink500,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 2),
      box,
    ],
  );
}

/// After a name opens its branches the new names appear BELOW it, often off the
/// screen. Scrolls DOWN, once the opening animation has made room (about 14
/// frames), until the END of what opened (the last branch and the «رجوع» button)
/// is on screen, so the page rises by itself instead of the reader scrolling
/// after every press. It never scrolls up. Counts frames rather than using a
/// timer, so nothing is left pending when a screen closes.
void _showEndOf(GlobalKey key, [int frames = 0]) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (frames < 14) {
      WidgetsBinding.instance.scheduleFrame();
      _showEndOf(key, frames + 1);
      return;
    }
    final c = key.currentContext;
    if (c == null || !c.mounted) return;
    final box = c.findRenderObject();
    final scrollable = Scrollable.maybeOf(c);
    if (box is! RenderBox || !box.attached || scrollable == null) return;
    final target = RenderAbstractViewport.of(
      box,
    ).getOffsetToReveal(box, 1.0).offset;
    final position = scrollable.position;
    if (target <= position.pixels + 1) return;
    position.animateTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  });
}

/// One link of a long chain: a numbered dot on a gold trunk, with the name box
/// hung beside it. The trunk runs through every row, so the line reads as one
/// continuous sequence (child at the top, then each parent below).

class _TrunkRow extends StatelessWidget {
  const _TrunkRow({
    super.key,
    required this.child,
    this.arrows = false,
    this.number,
    this.edge,
    this.first = false,
    this.last = false,
  });
  final Widget child;
  final bool arrows;
  final int? number;
  final String? edge;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    const gold = AppColors.gold500;
    const dotTop = 8.0;
    const dotSize = 24.0;
    const centre = dotTop + dotSize / 2;
    // No IntrinsicHeight: the content sets the height and the trunk is drawn
    // behind it, so long or wrapping names can never overflow.
    return Stack(
      children: [
        PositionedDirectional(
          start: 14,
          top: first ? centre : 0,
          bottom: 0,
          width: 2,
          child: last
              ? Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    width: 2,
                    height: centre,
                    color: first ? Colors.transparent : gold,
                  ),
                )
              : const ColoredBox(color: gold),
        ),
        PositionedDirectional(
          start: 3,
          top: dotTop,
          width: dotSize,
          height: dotSize,
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: first ? AppColors.emerald800 : Colors.white,
              border: Border.all(color: gold, width: 2),
            ),
            child: number == null
                ? Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: gold,
                    ),
                  )
                : Text(
                    '$number',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink900,
                    ),
                  ),
          ),
        ),
        // An arrow on the trunk after every link, pointing to the next one down.
        if (arrows && !last)
          PositionedDirectional(
            start: 5,
            bottom: 0,
            width: 20,
            height: 20,
            child: Container(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
              ),
              child: const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 20,
                color: gold,
              ),
            ),
          ),
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: 38,
            top: 4,
            bottom: (arrows && !last) ? 22 : 4,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (edge != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    edge!,
                    style: AppTheme.naskh(size: 14.5, color: AppColors.ink500),
                  ),
                ),
              child,
            ],
          ),
        ),
      ],
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    required this.text,
    required this.tone,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.maxWidth = 260,
    this.minHeight = 0,
    this.minWidth = 64,
    this.fill = false,
  });

  /// Takes the whole row; the [trailing] opener sits at the end of the box
  /// (instead of under the name), so every opener lines up on the same edge.
  final bool fill;
  final double minWidth;
  final double maxWidth;
  final double minHeight;
  final Widget? trailing;
  final String text;
  final String? subtitle;
  final _Tone tone;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: tone.fill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: tone.edge, width: 1.6),
      ),
      elevation: 1.5,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: minWidth,
            maxWidth: maxWidth,
            minHeight: minHeight,
          ),
          child: fill
              ? Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 8, 8),
                  child: Row(
                    children: [
                      // Balances the opener so the name stays centred.
                      if (trailing != null) const SizedBox(width: 64),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              text,
                              textAlign: TextAlign.center,
                              style: AppTheme.naskh(
                                size: 18,
                                color: AppColors.ink900,
                                height: 1.5,
                              ),
                            ),
                            if (subtitle != null && subtitle!.isNotEmpty)
                              Text(
                                subtitle!,
                                textAlign: TextAlign.center,
                                style: AppTheme.naskh(
                                  size: 14.5,
                                  weight: FontWeight.w400,
                                  color: AppColors.ink700,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (trailing != null)
                        SizedBox(
                          width: 64,
                          child: FittedBox(fit: BoxFit.scaleDown, child: trailing),
                        ),
                    ],
                  ),
                )
              : Align(
            widthFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: AppTheme.naskh(
                      size: 18,
                      color: AppColors.ink900,
                      height: 1.5,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      textAlign: TextAlign.center,
                      style: AppTheme.naskh(
                        size: 14.5,
                        weight: FontWeight.w400,
                        color: AppColors.ink700,
                      ),
                    ),
                  ?trailing,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The line as ONE connected chain: from كعب (or the first ancestor of a line
/// that does not pass through him) down
/// through the Prophet ﷺ (a station on the way) and on, through his daughter
/// and the mothers where the line goes that way, to the selected person.
class FullChainView extends StatefulWidget {
  const FullChainView({
    super.key,
    required this.person,
    this.foldAbove = false,
  });
  final Person person;

  /// Start the page AT [person]: his ancestors stay folded behind «صعود».
  final bool foldAbove;

  @override
  State<FullChainView> createState() => _FullChainViewState();
}

/// «8 أسماء», «36 اسمًا»: the noun follows the number.
String _namesCount(int n) => switch (n % 100) {
  _ when n == 1 => 'اسم واحد',
  _ when n == 2 => 'اسمان',
  >= 3 && <= 10 => '$n أسماء',
  >= 11 => '$n اسمًا',
  _ => '$n اسم',
};

class _FullChainViewState extends State<FullChainView> {
  final _startKey = GlobalKey();
  final _stationKey = GlobalKey();
  final _endKey = GlobalKey();

  /// The chain opens AT محمد الملقب برعاص: his ancestors (up to كعب)
  /// stay folded above him until «صعود» is pressed.
  late bool _showAbove = UiMemory.isOpen('chainAbove:${widget.person.id}');

  void _setAbove(bool v) {
    setState(() => _showAbove = v);
    UiMemory.setOpen('chainAbove:${widget.person.id}', v);
  }

  /// Jumps to a link that may be among the folded ancestors: unfolds first.
  void _reveal(GlobalKey key) {
    if (key.currentContext == null && !_showAbove) {
      _setAbove(true);
      WidgetsBinding.instance.addPostFrameCallback((_) => _jump(key));
    } else {
      _jump(key);
    }
  }

  /// Back to the very top of the tree page.
  void _toTop() {
    final scrollable = Scrollable.maybeOf(context);
    scrollable?.position.animateTo(
      0,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeInOut,
    );
  }

  void _jump(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.15,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);
    final person = widget.person;
    final prophet = g.prophet;
    final path = (prophet == null || g.isProphet(person))
        ? null
        : g.pathToProphet(person);
    final viaProphet = prophet != null && (path != null || g.isProphet(person));

    // كعب ... down to the Prophet ﷺ (or to the person himself when his line
    // does not meet the Prophet through parents).
    final top = g
        .ancestorsUpToKaab((viaProphet ? prophet : person).id)
        .reversed
        .toList();
    if (top.isEmpty) return const SizedBox.shrink();

    // Then from the Prophet down to the person: (person, mother of the next?).
    final down = <(Person, bool)>[];
    if (path != null) {
      final up = [(person, false), ...path]; // person -> ... -> Prophet
      for (var i = up.length - 2; i >= 0; i--) {
        down.add((up[i].$1, up[i].$2));
      }
    }

    final links =
        <(Person, String?, bool)>[]; // (person, edge label, via mother)
    for (final x in top) {
      links.add((x, null, false));
    }
    var above = prophet;
    for (var i = 0; i < down.length; i++) {
      final (x, viaMother) = down[i];
      final aboveIsMother = i > 0 && down[i - 1].$2;
      final edge = aboveIsMother
          ? (x.gender == Gender.female ? 'بنتها' : 'ابنها')
          : (x.gender == Gender.female && above?.gender == Gender.male
                ? 'بنته'
                : null);
      links.add((x, edge, viaMother));
      above = x;
    }

    final root = top.first;
    final who = (person.nickname == null || person.nickname!.isEmpty)
        ? g.nameOf(person)
        : '${g.nameOf(person)} (${person.nickname})';
    final firstDown = top.length; // Fatima, when the line goes through her
    // The chain starts AT the chosen name (كعب / النبي ﷺ / برعاص); everything
    // above him is folded behind the «صعود» button.
    final anchorAt = links.length - 1;
    final folded = widget.foldAbove && anchorAt > 0 && !_showAbove;
    final startAt = folded ? anchorAt : 0;
    final anchorName = person.nickname == 'برعاص' ? 'برعاص' : g.nameOf(person);
    final rows = <Widget>[];
    for (var i = startAt; i < links.length; i++) {
      final (x, edge, viaMother) = links[i];
      final isProphet = viaProphet && g.isProphet(x);
      final isEnd = x.id == person.id;
      rows.add(
        _TrunkRow(
          key: i == 0
              ? _startKey
              : (isProphet
                    ? _stationKey
                    : (i == links.length - 1 ? _endKey : null)),
          first: i == startAt,
          last: i == links.length - 1,
          arrows: true,
          edge: edge,
          number: (viaProphet && i >= firstDown) ? i - firstDown + 1 : null,
          child: _ChainNode(
            key: ValueKey(x.id),
            person: x,
            nextOnChain: i + 1 < links.length ? links[i + 1].$1.id : null,
            uniform: true,
            openFirst: i == links.length - 1,
            onUp: isProphet
                ? _toTop
                : ((x.nickname == 'برعاص' && viaProphet)
                      ? () => _reveal(_stationKey)
                      : null),
            tone: isProphet
                ? PersonChartView._prophetTone
                : (isEnd
                      ? PersonChartView._sons
                      : (viaMother
                            ? PersonChartView._maternal
                            : PersonChartView._paternal)),
          ),
        ),
      );
    }

    return SectionCard(
      title: viaProphet
          ? 'سلسلة النسب من ${g.nameOf(root)} إلى $who'
          : (links.length == 1 ? 'ذرية $who' : 'نسبه من ${g.nameOf(root)}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.foldAbove && anchorAt > 0)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FilledButton.tonalIcon(
                  key: const Key('chain-above'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.gold100,
                    foregroundColor: AppColors.ink900,
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () {
                    final wasFolded = folded;
                    _setAbove(wasFolded);
                    if (!wasFolded) _toTop();
                  },
                  icon: Icon(
                    folded
                        ? Icons.keyboard_double_arrow_up_rounded
                        : Icons.unfold_less_rounded,
                  ),
                  label: Text(
                    folded
                        ? 'صعود: أجداد $anchorName حتى ${g.nameOf(root)} (${_namesCount(anchorAt)})'
                        : 'طي ما فوق $anchorName',
                    style: AppTheme.naskh(size: 16),
                  ),
                ),
              ),
            ),
          ...rows,
        ],
      ),
    );
  }
}

/// One name on the chain. Pressing it opens its branches right under it (and
/// pressing a branch opens that one's own), so every name is a real tree
/// node; a name without branches opens its card instead. The chain itself is
/// never cut by pressing a name.
class _ChainNode extends StatefulWidget {
  const _ChainNode({
    super.key,
    required this.person,
    required this.tone,
    this.nextOnChain,
    this.uniform = false,
    this.leaf = false,
    this.openFirst = false,
    this.onUp,
  });

  /// Pressing a banner anywhere but on its number goes one level up (to the
  /// Prophet's container, or to the top of the page).
  final VoidCallback? onUp;

  /// The name the page starts at: the first time it is shown it opens his
  /// branches already (closing him is remembered).
  final bool openFirst;

  /// A name that only opens its card: used for the brother the chain goes on
  /// through, whose branches are the chain itself.
  final bool leaf;

  /// On the main chain every name box has the same minimum size.
  final bool uniform;
  final Person person;

  /// The link right below this one on the chain. It is already on screen, so it
  /// is left out of this name's branches (no name is ever shown twice).
  final int? nextOnChain;
  final _Tone tone;

  @override
  State<_ChainNode> createState() => _ChainNodeState();
}

class _ChainNodeState extends State<_ChainNode> {
  late bool _open = UiMemory.isOpen('n:${widget.person.id}') || _seedOpen();
  final _headKey = GlobalKey();
  final _bodyKey = GlobalKey();

  bool _seedOpen() {
    if (!UiMemory.enabled ||
        !widget.openFirst ||
        UiMemory.getInt('seed:${widget.person.id}') != null) {
      return false;
    }
    UiMemory.setValue('seed:${widget.person.id}', 1);
    UiMemory.setOpen('n:${widget.person.id}', true);
    return true;
  }

  /// The nickname without any «رضي الله عنه/عنها», so every box looks alike.
  static String? _plainNick(String? n) {
    if (n == null) return null;
    final t = n.replaceAll(RegExp(r'\s*رضي الله عنه\S*'), '').trim();
    return t.isEmpty ? null : t;
  }

  @override
  Widget build(BuildContext context) {
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);
    final p = widget.person;
    // All the children together, brothers and sisters in one group; the one the
    // chain carries on through is a plain name there (its branches are the chain).
    final next = widget.nextOnChain;
    final kids = g.kidsOf(p);
    final totalKids = kids.length;
    final hasBranches = !widget.leaf && kids.any((k) => k.id != next);
    final open = _open && hasBranches;
    // A woman on the chain is written with her husband: «فاطمة الزهراء» then
    // «زوجة الإمام علي بن أبي طالب».
    final husband = p.gender == Gender.female
        ? g.byId(g.marriagesOfWife(p.id).firstOrNull?.husbandId)
        : null;
    final nick = _plainNick(p.nickname);
    final boxText = husband == null
        ? g.nameOf(p)
        : (nick == null ? g.nameOf(p) : '${g.nameOf(p)} $nick');
    final isImam =
        husband != null &&
        husband.firstName == 'علي' &&
        (g.byId(husband.fatherId)?.firstName.startsWith('أبو طالب') ?? false);
    final boxSub = husband == null
        ? nick
        : 'زوجة ${isImam ? 'الإمام ' : ''}${g.nasabOf(husband.id, limit: 2)}';
    final VoidCallback tap = !hasBranches
        ? () => openPerson(context, p.id)
        : () {
            if (_open) {
              _forgetBelow(
                g,
                p.id,
              ); // closing: everything under it starts fresh
            }
            final opening = !_open;
            setState(() => _open = !_open);
            UiMemory.setOpen('n:${p.id}', _open);
            if (opening) _showEndOf(_bodyKey);
          };
    void closeAndScroll() {
      tap();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _headKey.currentContext;
        if (c == null || !c.mounted) return;
        Scrollable.ensureVisible(
          c,
          alignment: 0.2,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
        );
      });
    }

    Widget? expander(Color color, {bool big = false}) => !hasBranches
        ? null
        : big
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                open
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 34,
                color: color,
              ),
              Text(
                '$totalKids',
                style: AppTheme.naskh(
                  size: 24,
                  weight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          )
        // A small pill, filled when open, so an opener reads as a button and
        // an open name is told apart from a closed one at a glance.
        : AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: open ? color : Colors.white.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: color, width: 1.4),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: open ? Colors.white : color,
                  ),
                ),
                Text(
                  '$totalKids',
                  style: AppTheme.naskh(
                    size: 16,
                    weight: FontWeight.w800,
                    color: open ? Colors.white : color,
                  ),
                ),
              ],
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KeyedSubtree(
          key: _headKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
        if (g.isProphet(p))
          _OrnateBanner(
            text: g.nameOf(p),
            trailing: expander(AppColors.gold400, big: true),
            onTap: widget.onUp,
            onExpand: tap,
            onLongPress: () => openPerson(context, p.id),
          )
        else if (p.nickname == 'برعاص')
          _OrnateBanner(
            text: '${p.firstName} الملقب ${p.nickname}',
            subtitle: 'الجد الجامع للأشراف البراعصة',
            ground: _BannerGround.emerald,
            trailing: expander(AppColors.gold400, big: true),
            onTap: widget.onUp,
            onExpand: tap,
            onLongPress: () => openPerson(context, p.id),
          )
        else if (p.id == g.kaab?.id)
          // Nobody above him to go up to: the whole banner opens his branches.
          _OrnateBanner(
            text: boxText,
            subtitle: boxSub,
            ground: _BannerGround.garnet,
            trailing: expander(AppColors.gold400, big: true),
            onTap: tap,
            onExpand: tap,
            onLongPress: () => openPerson(context, p.id),
          )
        else
          _Box(
            text: boxText,
            subtitle: boxSub,
            tone: widget.tone,
            fill: widget.uniform,
            maxWidth: widget.uniform ? double.infinity : 260,
            minWidth: widget.uniform ? double.infinity : 190,
            minHeight: widget.uniform ? 64 : 76,
            trailing: expander(
              widget.uniform ? const Color(0xFF5B3FA8) : AppColors.ink700,
            ),
            onTap: tap,
            onLongPress: () => openPerson(context, p.id),
          ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: !open
              ? const SizedBox(width: double.infinity)
              : Column(
                  key: _bodyKey,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (g.isProphet(p))
                      _ProphetSections(prophet: p, nextOnChain: next)
                    else if (p.nickname == 'برعاص')
                      // Its own fold bar steps back one name at a time.
                      _BranchPlates(father: p, onClose: closeAndScroll)
                    else
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 4),
                        child: _kidsBlock(g, kids, next),
                      ),
                    // A long list of branches is closed from its own end, with
                    // no need to scroll back up to the name.
                    if (totalKids >= 4 && p.nickname != 'برعاص')
                      _closeBar(p, closeAndScroll),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _closeBar(Person p, VoidCallback close) => Padding(
    padding: const EdgeInsetsDirectional.only(start: 4, top: 2, bottom: 4),
    child: TextButton.icon(
      key: Key('close-${p.id}'),
      style: TextButton.styleFrom(
        foregroundColor: AppColors.ink700,
        backgroundColor: AppColors.gold100,
        shape: const StadiumBorder(),
        visualDensity: VisualDensity.compact,
      ),
      onPressed: close,
      icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
      label: Text('طي ${p.firstName}', style: AppTheme.naskh(size: 15)),
    ),
  );

  /// A name's branches: sons on the right and daughters on the left when both
  /// are there, otherwise one plain list. The child the chain carries on
  /// through is shown only as a pointer to its row below.
  Widget _kidsBlock(Genealogy g, List<Person> kids, int? next) {
    Widget one(Person k) => _ChainNode(
      key: ValueKey(k.id),
      person: k,
      leaf: k.id == next,
      tone: g.isProphet(k)
          ? PersonChartView._prophetTone
          : (k.gender == Gender.female
                ? PersonChartView._daughters
                : PersonChartView._sons),
    );
    // Every branch leaves the gold line sideways through a short stub, so the
    // children read as real branches of this name.
    Widget stubbed(Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(width: 12, height: 2, color: AppColors.gold400),
          Flexible(child: child),
        ],
      ),
    );
    Widget trunk(List<Widget> items) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 10, top: 4),
      child: Container(
        padding: const EdgeInsetsDirectional.only(start: 0),
        decoration: const BoxDecoration(
          border: BorderDirectional(
            start: BorderSide(color: AppColors.gold400, width: 2),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: items,
        ),
      ),
    );
    final males = kids.where((k) => k.gender != Gender.female).toList();
    final females = kids.where((k) => k.gender == Gender.female).toList();
    if (males.isEmpty || females.isEmpty) {
      return trunk([for (final k in kids) stubbed(one(k))]);
    }
    Widget group(String label, List<Person> xs) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        stubbed(_SubHeader(label)),
        trunk([for (final k in xs) stubbed(one(k))]),
      ],
    );
    return trunk([group('الذكور', males), group('الإناث', females)]);
  }
}

/// The colour of a banner: one for each of the three names the tree starts at.
enum _BannerGround {
  /// محمد ﷺ
  lapis(Color(0xFF06192A), Color(0xFF0B2F52), Color(0xFF0E5560)),

  /// محمد الملقب برعاص
  emerald(Color(0xFF04211A), Color(0xFF0A3D2E), Color(0xFF12714F)),

  /// كعب
  garnet(Color(0xFF26070F), Color(0xFF4A0F1E), Color(0xFF7A1D33));

  const _BannerGround(this.night, this.edge, this.middle);

  /// The medallion behind the name.
  final Color night;
  final Color edge;
  final Color middle;
}

/// One of the three great names (كعب, the Prophet ﷺ, برعاص) in a long
/// Andalusian-style cartouche: a pointed (ogee) niche in its own colour, a lattice of interlaced lines with rosettes, beaded
/// gold frames, and the name large and gold inside a cusped medallion.
class _OrnateBanner extends StatelessWidget {
  const _OrnateBanner({
    required this.text,
    this.subtitle,
    this.ground = _BannerGround.lapis,
    this.trailing,
    this.onTap,
    this.onExpand,
    this.onLongPress,
  });
  final String text;
  final _BannerGround ground;
  final VoidCallback? onExpand;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  static const _gold = Color(0xFFF0CB69);

  @override
  Widget build(BuildContext context) {
    // Gold-gradient lettering.
    Widget gilded(String s, double size, FontWeight weight) => ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFF3C4), _gold, Color(0xFFC9972B)],
      ).createShader(r),
      child: Text(
        s,
        textAlign: TextAlign.center,
        style: AppTheme.naskh(
          size: size,
          weight: weight,
          color: Colors.white,
          height: 1.4,
        ),
      ),
    );
    return SizedBox(
      width: double.infinity,
      height: 240,
      child: ClipPath(
        clipper: const _NicheClipper(),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: CustomPaint(
              painter: _AndalusianPainter(ground, MediaQuery.devicePixelRatioOf(context)),
              child: LayoutBuilder(
                builder: (context, c) => Stack(
                  children: [
                    // The name: large, in the exact centre of the cartouche.
                    Center(
                      child: SizedBox(
                        width: c.maxWidth * 0.78,
                        height: c.maxHeight * 0.5,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              flex: subtitle == null ? 1 : 3,
                              child: FittedBox(
                                fit: BoxFit.contain,
                                child: gilded(text, 100, FontWeight.w700),
                              ),
                            ),
                            if (subtitle != null)
                              Flexible(
                                flex: 2,
                                child: FittedBox(
                                  fit: BoxFit.contain,
                                  child: gilded(subtitle!, 60, FontWeight.w400),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (trailing != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: c.maxHeight * 0.68,
                        height: c.maxHeight * 0.2,
                        child: Center(
                          child: InkResponse(
                            key: const Key('banner-expand'),
                            onTap: onExpand,
                            radius: 44,
                            // A dark pill with a gold rim, so the arrow and the
                            // number read clearly on the lattice.
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xE6061712),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: _gold, width: 1.6),
                              ),
                              child: trailing,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A long niche: straight sides and a pointed ogee arch at the top and bottom.
Path _niche(Rect r, double a) {
  final w = r.width, h = r.height, l = r.left, t = r.top;
  return Path()
    ..moveTo(l, t + h - a)
    ..lineTo(l, t + a)
    ..cubicTo(l, t + a * 0.42, l + w * 0.3, t + a * 0.5, l + w / 2, t)
    ..cubicTo(l + w * 0.7, t + a * 0.5, l + w, t + a * 0.42, l + w, t + a)
    ..lineTo(l + w, t + h - a)
    ..cubicTo(
      l + w,
      t + h - a * 0.42,
      l + w * 0.7,
      t + h - a * 0.5,
      l + w / 2,
      t + h,
    )
    ..cubicTo(l + w * 0.3, t + h - a * 0.5, l, t + h - a * 0.42, l, t + h - a)
    ..close();
}

class _NicheClipper extends CustomClipper<Path> {
  const _NicheClipper();
  @override
  Path getClip(Size size) =>
      _niche(Offset.zero & size, _AndalusianPainter.arch);
  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _AndalusianPainter extends CustomPainter {
  const _AndalusianPainter(this.ground, this.pixelRatio);
  final _BannerGround ground;
  final double pixelRatio;

  /// The ornament is made of hundreds of small shapes. They are drawn once, at
  /// the screen's own resolution, and the picture is used from then on: drawing
  /// them again in every frame doubled the cost of scrolling past a banner.
  static final _pictures = <(_BannerGround, Size, double), ui.Image>{};

  /// The three banners, upright and with the phone turned.
  static const _kept = 6;

  ui.Image _picture(Size size) {
    final key = (ground, size, pixelRatio);
    final ready = _pictures.remove(key);
    if (ready != null) return _pictures[key] = ready; // the last used stay
    while (_pictures.length >= _kept) {
      _pictures.remove(_pictures.keys.first)!.dispose();
    }
    final recorder = ui.PictureRecorder();
    _draw(Canvas(recorder)..scale(pixelRatio), size);
    final drawing = recorder.endRecording();
    final image = drawing.toImageSync((size.width * pixelRatio).ceil(), (size.height * pixelRatio).ceil());
    drawing.dispose();
    return _pictures[key] = image;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.drawImageRect(
      _picture(size),
      Offset.zero & (size * pixelRatio),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  static const arch = 36.0;
  static const _gold = Color(0xFFF0CB69);
  static const _goldDeep = Color(0xFFC9972B);
  static const _clay = Color(0xFFC1553B);
  Color get _night => ground.night;

  /// Eight-petalled rosette.
  static Path _rosette(Offset c, double r) {
    final p = Path();
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final tip = c + Offset(math.cos(a), math.sin(a)) * r;
      final l = c + Offset(math.cos(a - 0.5), math.sin(a - 0.5)) * r * 0.62;
      final rr = c + Offset(math.cos(a + 0.5), math.sin(a + 0.5)) * r * 0.62;
      p
        ..moveTo(c.dx, c.dy)
        ..quadraticBezierTo(l.dx, l.dy, tip.dx, tip.dy)
        ..quadraticBezierTo(rr.dx, rr.dy, c.dx, c.dy);
    }
    return p;
  }

  /// Eight-pointed star (two squares).
  static Path _star(Offset c, double r) {
    final path = Path();
    for (final turn in [0.0, math.pi / 4]) {
      for (var i = 0; i < 4; i++) {
        final a = turn + i * math.pi / 2;
        final p = c + Offset(math.cos(a), math.sin(a)) * r;
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      path.close();
    }
    return path;
  }

  void _draw(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final outer = _niche(Offset.zero & size, arch);
    canvas.save();
    canvas.clipPath(outer);

    // Ground: the banner's colour, lighter towards the middle.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [ground.edge, ground.middle, ground.edge],
        ).createShader(Offset.zero & size),
    );

    // Lattice of interlaced diagonals, kept inside the inner frame.
    canvas.save();
    canvas.clipPath(_niche(Rect.fromLTWH(13, 11, w - 26, h - 22), arch));
    const s = 30.0;
    final dark = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..color = _night.withValues(alpha: 0.75);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = _gold.withValues(alpha: 0.7);
    for (var k = -h; k < w + h; k += s) {
      for (final paint in [dark, line]) {
        canvas.drawLine(Offset(k, 0), Offset(k + h, h), paint);
        canvas.drawLine(Offset(k, h), Offset(k + h, 0), paint);
      }
    }
    // Rosettes where the lines cross, little clay stars in the diamonds between.
    final petal = Paint()..color = _goldDeep;
    final petalLine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = _gold;
    final clay = Paint()..color = _clay;
    const half = s / 2;
    for (var j = 0; j * half < h + s; j++) {
      for (var i = 0; i * half < w + s; i++) {
        if ((i + j).isOdd) continue;
        final c = Offset(i * half, j * half);
        if (i.isEven && j.isEven) {
          canvas.drawPath(_rosette(c, 8.5), petal);
          canvas.drawPath(_rosette(c, 8.5), petalLine);
          canvas.drawCircle(c, 2.2, clay);
        } else {
          canvas.drawPath(_star(c, 4.2), clay);
        }
      }
    }
    canvas.restore();

    // Central medallion that carries the name.
    final med = Rect.fromCenter(
      center: Offset(w / 2, h / 2),
      width: w * 0.88,
      height: h * 0.72,
    );
    final medPath = Path()..addOval(med);
    canvas.drawShadow(medPath, Colors.black, 6, true);
    canvas.drawPath(medPath, Paint()..color = _night.withValues(alpha: 0.94));
    canvas.drawPath(
      medPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = _gold,
    );
    canvas.drawPath(
      Path()..addOval(med.deflate(6)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = _gold.withValues(alpha: 0.7),
    );
    // Beads around the medallion.
    for (var i = 0; i < 28; i++) {
      final a = i * 2 * math.pi / 28;
      final p =
          med.center +
          Offset(math.cos(a) * med.width / 2, math.sin(a) * med.height / 2);
      canvas.drawCircle(p, 2.4, Paint()..color = _gold);
    }
    // Rosettes at the two ends of the medallion and finials at the tips.
    for (final p in [Offset(med.left, h / 2), Offset(med.right, h / 2)]) {
      canvas.drawCircle(p, 12, Paint()..color = _night);
      canvas.drawPath(_rosette(p, 11), petal);
      canvas.drawPath(_rosette(p, 11), petalLine);
      canvas.drawCircle(p, 3, clay);
    }
    for (final p in [Offset(w / 2, 25), Offset(w / 2, h - 25)]) {
      canvas.drawCircle(p, 11, Paint()..color = _night);
      canvas.drawPath(_star(p, 10), Paint()..color = _gold);
      canvas.drawCircle(p, 3.2, clay);
    }
    canvas.restore();

    // Gold frames: heavy outer line, fine inner line, and a beaded line between.
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = _goldDeep,
    );
    canvas.drawPath(
      _niche(Rect.fromLTWH(4, 3.5, w - 8, h - 7), arch),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = _gold,
    );
    final beads = _niche(Rect.fromLTWH(8.5, 7.5, w - 17, h - 15), arch);
    for (final m in beads.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 11) {
        canvas.drawCircle(
          m.getTangentForOffset(d)!.position,
          1.9,
          Paint()..color = _gold,
        );
      }
    }
    canvas.drawPath(
      _niche(Rect.fromLTWH(13, 11, w - 26, h - 22), arch),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = _gold,
    );
  }

  @override
  bool shouldRepaint(covariant _AndalusianPainter old) => old.ground != ground || old.pixelRatio != pixelRatio;
}

/// What opens under the Prophet's container: his family in four branches, set
/// out like the printed chart (أولاده مع أحفاده، زوجاته، أجداده مع أعمامه،
/// إخوته من الرضاعة), each one a black plate on the gold trunk that opens on tap.
class _ProphetSections extends StatefulWidget {
  const _ProphetSections({required this.prophet, this.nextOnChain});
  final Person prophet;

  /// The link below the Prophet on the chain; it is marked among his children.
  final int? nextOnChain;

  @override
  State<_ProphetSections> createState() => _ProphetSectionsState();
}

class _ProphetSectionsState extends State<_ProphetSections> {
  late final _open = <int>{
    for (var i = 0; i < 4; i++)
      if (UiMemory.isOpen('ps:${widget.prophet.id}:$i')) i,
  };

  /// «إخوته من الرضاعة: من X: أ، ب وج؛ ومن Y: ...» as written in his biography.
  static List<(String, List<String>)> _foster(String? bio) {
    final line = RegExp(r'إخوته من الرضاعة:\s*([^\n]+)').firstMatch(bio ?? '');
    if (line == null) return const [];
    final groups = <(String, List<String>)>[];
    for (final part in line.group(1)!.split('؛')) {
      final m = RegExp(
        r'^\s*(?:و)?(من [^:]+):\s*(.+?)\.?\s*$',
      ).firstMatch(part);
      if (m == null) continue;
      final names = <String>[];
      final items = m.group(2)!.split('،');
      for (var i = 0; i < items.length; i++) {
        var t = items[i].trim();
        if (i > 0 && t.startsWith('و')) t = t.substring(1).trim();
        names.addAll(
          t.contains(' بن ')
              ? [t]
              : t.split(RegExp(r'\s+و(?=\S)')).map((e) => e.trim()),
        );
      }
      if (names.isNotEmpty) groups.add((m.group(1)!.trim(), names));
    }
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);
    final p = widget.prophet;

    // One height for every name box in this tree (the wives, whose lines are
    // long, share a taller one), so every branch reads as one even grid.
    const boxH = 92.0;
    const wifeH = 132.0;
    Widget person(
      Person x,
      _Tone tone, {
      String? text,
      String? subtitle,
      double maxWidth = 260,
      double minHeight = 0,
    }) => _Box(
      text: text ?? g.nameOf(x),
      subtitle: subtitle ?? x.nickname,
      tone: tone,
      maxWidth: maxWidth,
      minHeight: minHeight,
      onTap: () => openPerson(context, x.id),
      onLongPress: () => openPerson(context, x.id),
    );
    Widget plain(
      String text,
      _Tone tone, {
      String? subtitle,
      double maxWidth = double.infinity,
      double minHeight = boxH,
    }) => _Box(
      text: text,
      subtitle: subtitle,
      tone: tone,
      maxWidth: maxWidth,
      minHeight: minHeight,
    );
    // One colour per sex everywhere in this tree: sons and men yellow, daughters
    // and women blue.
    _Tone toneOf(Person x) => x.gender == Gender.female
        ? PersonChartView._daughters
        : PersonChartView._sons;
    const rdWoman = 'رضي الله عنها';
    // «رضي الله عنه» for a man, «رضي الله عنها» for a woman, after any nickname.
    String rdSub(Person x) {
      final rd = x.gender == Gender.female ? rdWoman : 'رضي الله عنه';
      final n = x.nickname;
      if (n == null || n.isEmpty) return rd;
      return n.contains('رضي الله') ? n : '$n $rd';
    }

    Widget column(List<Widget> items) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final w in items)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: w),
      ],
    );
    // Equal boxes: two to a row, all the same width and height.
    Widget grid(List<Widget> items, {int cols = 2}) => LayoutBuilder(
      builder: (context, c) {
        const gap = 8.0;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final i in items) SizedBox(width: w, child: i)],
        );
      },
    );
    Widget uncleBox(Person u) =>
        person(u, toneOf(u), maxWidth: double.infinity, minHeight: boxH);
    Widget sub(String title, Widget body) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [_SubHeader(title), const SizedBox(height: 6), body],
    );

    // 1 — children, and under them the grandchildren by each child.
    final kids = g.kidsOf(p);
    final grandGroups = [
      for (final c in kids)
        if (g.kidsOf(c).isNotEmpty) (c, g.kidsOf(c)),
    ];
    Widget childBox(Person c) => person(
      c,
      toneOf(c),
      subtitle: rdSub(c),
      minHeight: boxH,
      maxWidth: double.infinity,
    );
    String batnTitle(BatnGroup b) {
      final w = b.marriage?.wifeName;
      if (w == null) return 'ذرية غير مصنفة ببطن';
      final short = w.contains(' بنت') ? w.substring(0, w.indexOf(' بنت')) : w;
      final named = w.contains('القبطية') ? '$short القبطية' : short;
      return 'من أم المؤمنين $named';
    }

    Widget sexColumn(
      String label,
      List<Person> xs,
      Widget Function(Person) box,
    ) => xs.isEmpty
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  label,
                  style: AppTheme.naskh(size: 15, color: AppColors.ink500),
                ),
              ),
              column([for (final c in xs) box(c)]),
            ],
          );

    // Grandchildren are for display: no branches open under them.
    Widget grandBox(Person k) => person(
      k,
      toneOf(k),
      subtitle: rdSub(k),
      maxWidth: double.infinity,
      minHeight: boxH,
    );

    final children = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Grouped by mother: each wife's children, daughters and sons side by side.
        for (final b in g.childrenByBatn(p.id))
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: sub(
              batnTitle(b),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: sexColumn(
                      'الذكور',
                      b.children
                          .where((c) => c.gender != Gender.female)
                          .toList(),
                      childBox,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: sexColumn(
                      'الإناث',
                      b.children
                          .where((c) => c.gender == Gender.female)
                          .toList(),
                      childBox,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (grandGroups.isNotEmpty) ...[
          const SizedBox(height: 6),
          const _MiniPlate('أحفاده'),
          const SizedBox(height: 10),
          for (final (c, grand) in grandGroups)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: sub(
                'من ${g.nameOf(c)} ${c.gender == Gender.female ? rdWoman : 'رضي الله عنه'}',
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: sexColumn(
                        'الذكور',
                        grand.where((k) => k.gender != Gender.female).toList(),
                        grandBox,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: sexColumn(
                        'الإناث',
                        grand.where((k) => k.gender == Gender.female).toList(),
                        grandBox,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );

    // 2 — wives.
    final wives = g.marriagesOf(p.id);

    // 3 — grandparents (father's and mother's side) and the uncles and aunts.
    final father = g.byId(p.fatherId);
    final grandfather = g.byId(father?.fatherId);
    final fatherMother = g.marriageById(father?.marriageId);
    final motherPerson = g.motherOf(p);
    final bio = p.bio ?? '';
    String? fromBio(String label) =>
        RegExp('$label:\\s*([^،\\n.]+)').firstMatch(bio)?.group(1)?.trim();
    final maternalGrandfather = g.byId(motherPerson?.fatherId);
    final mm = g.marriageById(p.marriageId);
    final maternalGrandfatherText =
        fromBio('جده لأمه') ??
        (mm == null || !mm.wifeName.contains('بنت ')
            ? null
            : mm.wifeName.substring(mm.wifeName.indexOf('بنت ') + 4));
    final maternalGrandmother =
        g.marriageById(motherPerson?.marriageId)?.wifeName ??
        fromBio('جدته لأمه');
    final uncles = grandfather == null
        ? <Person>[]
        : g
              .childrenOf(grandfather.id)
              .where((x) => x.id != father?.id)
              .toList();
    final unclesM = uncles.where((x) => x.gender == Gender.male).toList();
    final aunts = uncles.where((x) => x.gender == Gender.female).toList();

    Widget labelled(String label, Widget box) => _Labeled(label, box);
    final fathers = <Widget>[
      if (grandfather != null)
        labelled(
          'جده لأبيه',
          person(
            grandfather,
            PersonChartView._sons,
            text: g.nasabOf(grandfather.id, limit: 2),
            maxWidth: double.infinity,
            minHeight: boxH,
          ),
        ),
      if (maternalGrandfather != null)
        labelled(
          'جده لأمه',
          person(
            maternalGrandfather,
            PersonChartView._sons,
            text: g.nasabOf(maternalGrandfather.id, limit: 2),
            maxWidth: double.infinity,
            minHeight: boxH,
          ),
        )
      else if (maternalGrandfatherText != null)
        labelled(
          'جده لأمه',
          plain(maternalGrandfatherText, PersonChartView._sons),
        ),
    ];
    final mothers = <Widget>[
      if (fatherMother != null)
        labelled(
          'جدته لأبيه',
          plain(fatherMother.wifeName, PersonChartView._daughters),
        ),
      if (maternalGrandmother != null)
        labelled(
          'جدته لأمه',
          plain(maternalGrandmother, PersonChartView._daughters),
        ),
    ];
    final ancestors = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (fathers.isNotEmpty || mothers.isNotEmpty)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: column(fathers)),
              const SizedBox(width: 8),
              Expanded(child: column(mothers)),
            ],
          ),
        if (uncles.isNotEmpty) ...[
          const SizedBox(height: 6),
          const _MiniPlate('أعمامه وعماته'),
          const SizedBox(height: 10),
          if (unclesM.isNotEmpty)
            sub('الذكور', grid([for (final u in unclesM) uncleBox(u)])),
          if (unclesM.isNotEmpty && aunts.isNotEmpty)
            const SizedBox(height: 12),
          if (aunts.isNotEmpty)
            sub('الإناث', grid([for (final u in aunts) uncleBox(u)])),
        ],
      ],
    );
    final ancestorCount = fathers.length + mothers.length + uncles.length;

    // 4 — foster brothers, read from his biography.
    final foster = _foster(p.bio);
    final fosterCount = foster.fold<int>(0, (n, e) => n + e.$2.length);
    final fosterBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (title, names) in foster)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: sub(
              title,
              grid([
                for (final n in names) plain(n, PersonChartView._siblings),
              ]),
            ),
          ),
      ],
    );

    final sections = <(String, int, Widget)>[
      if (kids.isNotEmpty) ('أولاده', kids.length, children),
      if (wives.isNotEmpty)
        (
          'زوجاته',
          wives.length,
          column([
            for (final m in wives)
              plain(
                'أم المؤمنين ${m.wifeName}',
                PersonChartView._wives,
                subtitle: rdWoman,
                minHeight: wifeH,
              ),
          ]),
        ),
      if (ancestorCount > 0) ('أجداده', ancestorCount, ancestors),
      if (foster.isNotEmpty) ('إخوته من الرضاعة', fosterCount, fosterBody),
    ];

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < sections.length; i++)
            Container(
              margin: const EdgeInsetsDirectional.only(start: 14),
              padding: const EdgeInsetsDirectional.only(
                start: 12,
                top: 4,
                bottom: 8,
              ),
              decoration: const BoxDecoration(
                border: BorderDirectional(
                  start: BorderSide(color: AppColors.gold500, width: 2),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(width: 12, height: 2, color: AppColors.gold500),
                      Flexible(
                        child: _SectionPlate(
                          title: sections[i].$1,
                          count: sections[i].$2,
                          open: _open.contains(i),
                          onTap: () {
                            setState(
                              () => _open.contains(i)
                                  ? _open.remove(i)
                                  : _open.add(i),
                            );
                            UiMemory.setOpen(
                              'ps:${widget.prophet.id}:$i',
                              _open.contains(i),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_open.contains(i))
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: sections[i].$3,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A black plate with a gold edge: one of the four branches, tap to open it.
class _SectionPlate extends StatelessWidget {
  const _SectionPlate({
    required this.title,
    required this.count,
    required this.open,
    required this.onTap,
  });
  final String title;
  final int count;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF2A2A26), Color(0xFF050505)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.gold500, width: 2.2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x55000000),
                blurRadius: 5,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  title,
                  style: AppTheme.naskh(
                    size: 22,
                    color: const Color(0xFFFFF3C4),
                    height: 1.4,
                  ),
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 10),
                Text(
                  '$count',
                  style: AppTheme.naskh(size: 17, color: AppColors.gold400),
                ),
                Icon(
                  open
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 22,
                  color: AppColors.gold400,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A smaller black plate for a sub-branch (أحفاده، أعمامه) inside a branch.
class _MiniPlate extends StatelessWidget {
  const _MiniPlate(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2A2A26), Color(0xFF050505)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold500, width: 1.8),
      ),
      child: Text(
        text,
        style: AppTheme.naskh(
          size: 18,
          color: const Color(0xFFFFF3C4),
          height: 1.4,
        ),
      ),
    ),
  );
}

/// Muhammad Bar'as divides into his sons' branches: an arrow leaves him,
/// splits, and ends on one plate per son («فرع حسين» ...), all four side by
/// side. Pressing a plate opens the tree under that son.
class _BranchPlates extends StatefulWidget {
  const _BranchPlates({required this.father, this.onClose});
  final Person father;

  /// Closes the father himself (used by the fold bar when no branch is open).
  final VoidCallback? onClose;

  @override
  State<_BranchPlates> createState() => _BranchPlatesState();
}

class _BranchPlatesState extends State<_BranchPlates> {
  late int? _selected = UiMemory.selection('bp:${widget.father.id}');
  late List<int> _path = [
    for (final s in (UiMemory.getString('bx:${widget.father.id}') ?? '').split(
      ',',
    ))
      if (int.tryParse(s) != null) int.parse(s),
  ];

  /// The foot of the plates (the «رجوع» button): kept in view as names open.
  final _endKey = GlobalKey();

  void _setPath(List<int> p) {
    if (p.length > _path.length) _showEndOf(_endKey);
    setState(() => _path = p);
    UiMemory.setValue('bx:${widget.father.id}', p.isEmpty ? null : p.join(','));
  }

  @override
  Widget build(BuildContext context) {
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);
    final sons = g.kidsOf(widget.father);
    if (sons.isEmpty) return const SizedBox.shrink();
    final chosen = sons.where((s) => s.id == _selected).firstOrNull;
    final grand = chosen == null ? const <Person>[] : g.kidsOf(chosen);
    return LayoutBuilder(
      builder: (context, c) {
        const gap = 6.0;
        final n = sons.length;
        final cell = (c.maxWidth - gap * (n - 1)) / n;
        // One large lettering size for all four: the biggest the longest name allows.
        var nameSize = 34.0;
        for (final s in sons) {
          final tp = TextPainter(
            text: TextSpan(
              text: s.firstName,
              style: AppTheme.naskh(size: 34, height: 1.3),
            ),
            textDirection: TextDirection.rtl,
          )..layout();
          final fit = (cell - 14) / tp.width;
          if (fit < 1 && 34 * fit < nameSize) nameSize = 34 * fit;
        }
        // Centres of the plates, first son on the right (the text direction).
        final centres = [
          for (var i = 0; i < n; i++)
            c.maxWidth - (cell / 2 + i * (cell + gap)),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The arrow that leaves Bar'as and splits to every branch.
            SizedBox(
              height: 44,
              child: CustomPaint(
                painter: _SplitArrowPainter(c.maxWidth / 2, [
                  for (var i = 0; i < n; i++)
                    if (chosen == null || sons[i].id == chosen.id) centres[i],
                ]),
              ),
            ),
            Row(
              textDirection: TextDirection.rtl,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < n; i++) ...[
                  if (i > 0) const SizedBox(width: gap),
                  SizedBox(
                    width: cell,
                    child: (chosen != null && sons[i].id != chosen.id)
                        // Once one branch is open the other brothers are hidden.
                        ? const SizedBox.shrink()
                        : _BranchChip(
                            name: sons[i].firstName,
                            fontSize: nameSize,
                            count: g.kidsOf(sons[i]).length,
                            selected: sons[i].id == _selected,
                            onTap: () {
                              if (g.kidsOf(sons[i]).isEmpty) {
                                openPerson(context, sons[i].id);
                              } else if (sons[i].id == _selected &&
                                  _validPath(g, sons[i], _path).isNotEmpty) {
                                // Names are open under this branch: fold only
                                // the last stage opened, not the whole branch.
                                final v = _validPath(g, sons[i], _path);
                                _setPath(v.sublist(0, v.length - 1));
                              } else {
                                if (sons[i].id == _selected) {
                                  _forgetBelow(g, sons[i].id);
                                }
                                _path = [];
                                UiMemory.setValue(
                                  'bx:${widget.father.id}',
                                  null,
                                );
                                setState(
                                  () => _selected = sons[i].id == _selected
                                      ? null
                                      : sons[i].id,
                                );
                                UiMemory.setSelection(
                                  'bp:${widget.father.id}',
                                  _selected,
                                );
                                if (_selected != null) {
                                  _showEndOf(_endKey);
                                }
                              }
                            },
                            onLongPress: () => openPerson(context, sons[i].id),
                          ),
                  ),
                ],
              ],
            ),
            if (chosen != null && grand.isNotEmpty)
              // An arrow runs down from the chosen plate and branches to every
              // name; pressing a name that has sons opens them in turn.
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: _ArrowTree(
                  origin: chosen,
                  path: _path,
                  onPath: _setPath,
                  trunkInset: c.maxWidth - centres[sons.indexOf(chosen)],
                ),
              ),
            _foldBar(g, sons, chosen),
          ],
        );
      },
    );
  }

  /// The fold button at the foot: named after the name you land on (the one
  /// whose sons are showing; he closes), one step at a time, never straight to
  /// the father.
  Widget _foldBar(Genealogy g, List<Person> sons, Person? chosen) {
    final String label;
    final VoidCallback? action;
    if (chosen == null) {
      if (widget.onClose == null) return const SizedBox.shrink();
      label = 'طي ${widget.father.firstName}';
      action = widget.onClose;
    } else {
      final v = _validPath(g, chosen, _path);
      // The name you land on: the one whose sons are showing now (he closes,
      // and you are back on him).
      final landing = v.isEmpty ? chosen : (g.byId(v.last) ?? chosen);
      label = 'رجوع إلى ${landing.firstName}';
      if (v.isEmpty) {
        action = () {
          _forgetBelow(g, chosen.id);
          _path = [];
          UiMemory.setValue('bx:${widget.father.id}', null);
          setState(() => _selected = null);
          UiMemory.setSelection('bp:${widget.father.id}', null);
        };
      } else {
        action = () => _setPath(v.sublist(0, v.length - 1));
      }
    }
    return Padding(
      key: _endKey,
      padding: const EdgeInsetsDirectional.only(start: 4, top: 6, bottom: 4),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: Key('step-back-${widget.father.id}'),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.ink700,
            backgroundColor: AppColors.gold100,
            shape: const StadiumBorder(),
            visualDensity: VisualDensity.compact,
          ),
          onPressed: action,
          icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
          label: Text(label, style: AppTheme.naskh(size: 15)),
        ),
      ),
    );
  }
}

/// One of the four plates in the row: «فرع» over the son's name.
class _BranchChip extends StatelessWidget {
  const _BranchChip({
    super.key,
    this.wide = false,
    this.colors = const [Color(0xFF17895F), Color(0xFF0A4A35)],
    this.subtitle,
    required this.name,
    required this.fontSize,
    required this.count,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });
  final bool wide;
  final List<Color> colors;
  final String? subtitle;
  final String name;
  final double fontSize;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Ink(
          width: wide ? double.infinity : null,
          height: wide ? 86 : 78,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? const Color(0xFFF0CB69) : AppColors.gold500,
              width: selected ? 3 : 2,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x55000000),
                blurRadius: 5,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    name,
                    style: AppTheme.naskh(
                      size: fontSize,
                      color: const Color(0xFFFFF3C4),
                      height: 1.3,
                    ),
                  ),
                ),
              ),
              // The whole line is always shown: the font shrinks to the plate's width.
              if (subtitle != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    subtitle!,
                    maxLines: 1,
                    style: AppTheme.naskh(
                      size: 14,
                      weight: FontWeight.w400,
                      color: Colors.white70,
                      height: 1.2,
                    ),
                  ),
                ),
              if (count > 0)
                Text(
                  '$count',
                  style: AppTheme.naskh(
                    size: 13,
                    color: AppColors.gold400,
                    height: 1.1,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A gold arrow from the top centre that runs down, splits sideways and drops
/// an arrowhead onto each plate.
class _SplitArrowPainter extends CustomPainter {
  const _SplitArrowPainter(this.centreX, this.targets);
  final double centreX;
  final List<double> targets;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = AppColors.gold500
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = AppColors.gold500;
    const split = 18.0;
    final bottom = size.height;
    final minX = targets.reduce(math.min);
    final maxX = targets.reduce(math.max);
    // stem from Bar'as, then the bar across
    canvas.drawLine(Offset(centreX, 0), Offset(centreX, split), line);
    canvas.drawLine(
      Offset(math.min(minX, centreX), split),
      Offset(math.max(maxX, centreX), split),
      line,
    );
    // a drop with an arrowhead to every branch
    for (final x in targets) {
      canvas.drawLine(Offset(x, split), Offset(x, bottom - 8), line);
      canvas.drawPath(
        Path()
          ..moveTo(x - 6, bottom - 10)
          ..lineTo(x + 6, bottom - 10)
          ..lineTo(x, bottom - 1)
          ..close(),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SplitArrowPainter old) =>
      old.centreX != centreX || old.targets.length != targets.length;
}

/// One line of an arrow branch: the gold trunk (continuing from the plate
/// above) with a short arrow pointing at this row's plate.
class _ArrowBranchRow extends StatelessWidget {
  const _ArrowBranchRow({
    required this.trunkInset,
    required this.last,
    required this.child,
    this.arrow = 30,
    this.showArrow = true,
  });

  /// Distance of the trunk from the start edge (the chosen plate's centre).
  final double trunkInset;
  final bool last;
  final double arrow;
  final bool showArrow;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _TrunkArrowPainter(
              trunkFromStart: trunkInset,
              arrow: arrow,
              showArrow: showArrow,
              last: last,
              rtl: Directionality.of(context) == TextDirection.rtl,
            ),
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: trunkInset + arrow,
            bottom: 8,
          ),
          child: child,
        ),
      ],
    );
  }
}

class _TrunkArrowPainter extends CustomPainter {
  const _TrunkArrowPainter({
    required this.trunkFromStart,
    required this.arrow,
    required this.showArrow,
    required this.last,
    required this.rtl,
  });
  final double trunkFromStart;
  final double arrow;
  final bool showArrow;
  final bool last;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = AppColors.gold500
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = AppColors.gold500;
    final dir = rtl ? -1.0 : 1.0;
    final x = rtl ? size.width - trunkFromStart : trunkFromStart;
    final cy = (size.height - 8) / 2;
    canvas.drawLine(Offset(x, 0), Offset(x, last ? cy : size.height), line);
    if (!showArrow) return;
    final tip = x + dir * arrow;
    canvas.drawLine(Offset(x, cy), Offset(tip - dir * 8, cy), line);
    canvas.drawPath(
      Path()
        ..moveTo(tip, cy)
        ..lineTo(tip - dir * 10, cy - 6)
        ..lineTo(tip - dir * 10, cy + 6)
        ..close(),
      fill,
    );
  }

  @override
  bool shouldRepaint(covariant _TrunkArrowPainter old) =>
      old.trunkFromStart != trunkFromStart ||
      old.showArrow != showArrow ||
      old.last != last ||
      old.rtl != rtl;
}

/// «مرزوقة بنت عبدالرسول محمود المبروك…» → «مرزوقة عبدالرسول»: the wife's name and
/// her father's, so a batn heading stays short.
String shortWife(String w) {
  final i = w.indexOf(' بنت ');
  if (i < 0) return w;
  final father = w.substring(i + 5).trim().split(RegExp(r'\s+')).first;
  return '${w.substring(0, i)} $father';
}

/// The family link of a plate: «أمه مريم بنت عبدالجواد» when his mother is herself
/// in the tree, and «زوجة محمد بن أبوفراج» for a woman whose husband is.
String? kinLine(Genealogy g, Person node) {
  // a child shown right under his mother needs no «أمه ...» line
  final mother = node.motherId != null ? null : g.motherOf(node);
  if (mother != null) {
    final grand = g.byId(mother.fatherId);
    final who = node.gender == Gender.female ? 'أمها' : 'أمه';
    // Short on purpose: «أمه مرزوقة عبدالرسول» (her name and her father's), never her whole lineage.
    return '$who ${mother.firstName}${grand == null ? '' : ' ${grand.firstName}'}';
  }
  if (node.gender == Gender.female) {
    final husband = g.byId(g.marriagesOfWife(node.id).firstOrNull?.husbandId);
    if (husband != null) {
      final hf = g.byId(husband.fatherId);
      return 'زوجة ${husband.firstName}${hf == null ? '' : ' ${hf.firstName}'}';
    }
  }
  return null;
}

/// Forget what was opened under [id] (the people below him, and his own chosen
/// son or sections), so pressing him again shows all his sons plainly and the
/// way down is taken level by level, not jumped straight to an old spot.
void _forgetBelow(Genealogy g, int id) {
  UiMemory.setSelection('bp:$id', null);
  UiMemory.setValue('bx:$id', null);
  for (var i = 0; i < 4; i++) {
    UiMemory.setOpen('ps:$id:$i', false);
  }
  final self = g.byId(id);
  if (self == null) return;
  for (final k in g.kidsOf(self)) {
    UiMemory.setOpen('n:${k.id}', false);
    _forgetBelow(g, k.id);
  }
}

/// Plate colours by depth: every generation has its own colour, so a branch and
/// the sons under it are never alike. The first plates (Bar'as's sons) are
/// green; each level below takes the next colour in this list.
List<Color> _levelColors(int level) {
  const palette = [
    [Color(0xFF3F7BC4), Color(0xFF16386A)], // blue
    [Color(0xFFB5405A), Color(0xFF6B1730)], // ruby
    [Color(0xFF8A5BC0), Color(0xFF47276F)], // violet
    [Color(0xFFC77D2B), Color(0xFF7A4510)], // amber
    [Color(0xFF2AA3A3), Color(0xFF0E5555)], // teal
    [Color(0xFF6D7F8F), Color(0xFF2E3A45)], // slate
  ];
  return palette[level % palette.length];
}

/// A daughter's plate keeps her level's colour in a softer, lighter shade, so
/// she is told apart from the sons without looking like another colour.
List<Color> _shaded(List<Color> c, bool female) => female
    ? [for (final x in c) Color.lerp(x, Colors.white, 0.3)!]
    : c;

/// The line of descent under one of Bar'as's sons, hung on an arrow trunk.
///
/// [path] is the chain of names opened so far (each the son of the one before,
/// the first a son of [origin]). Pressing a son who has sons opens them and hides
/// his brothers; pressing him again, or any name of the path, goes back up.
/// A long line never runs out of width: only the last [window] generations are
/// drawn, and the names above them are folded into a strip of tappable chips,
/// so the first row you see hangs straight from the origin.
class _ArrowTree extends StatelessWidget {
  const _ArrowTree({
    required this.origin,
    required this.path,
    required this.trunkInset,
    required this.onPath,
  });
  final Person origin;
  final List<int> path;
  final double trunkInset;
  final void Function(List<int> path) onPath;

  static const window = 4;

  @override
  Widget build(BuildContext context) {
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);

    // Keep only the part of the path that is still a real line of descent.
    final valid = <Person>[];
    var cur = origin;
    for (final id in path) {
      final next = g.kidsOf(cur).where((k) => k.id == id).firstOrNull;
      if (next == null) break;
      valid.add(next);
      cur = next;
    }
    final k = valid.length;
    final start = math.max(0, k + 1 - window);
    List<int> ids(int count) => [for (final p in valid.take(count)) p.id];

    final rows = <Widget>[];
    if (start > 0) {
      rows.add(
        _ArrowBranchRow(
          trunkInset: trunkInset,
          last: false,
          child: _PathStrip(
            names: [for (final p in valid.take(start)) p.firstName],
            onTap: (i) => onPath(ids(i + 1)),
          ),
        ),
      );
    }
    for (var j = start; j <= k; j++) {
      final parent = j == 0 ? origin : valid[j - 1];
      final selected = j < k ? valid[j] : null;
      final kids = g.kidsOf(parent);
      final level = j - start;
      final inset = trunkInset + (level == 0 ? 0 : 44 + 18.0 * (level - 1));
      // A father with several wives: each group of sons is headed by its mother.
      final byMother = (selected == null && parent.gender != Gender.female)
          ? g.childrenByBatn(parent.id)
          : const <BatnGroup>[];
      final headed = byMother.where((b) => b.marriage != null).length > 1;
      // Sons in the order of their mothers (wife by wife) when the groups are headed.
      final shown = selected != null
          ? [selected]
          : (headed ? [for (final b in byMother) ...b.children] : kids);
      String? labelBefore(Person node) {
        if (!headed) return null;
        for (final b in byMother) {
          if (b.children.isNotEmpty && b.children.first.id == node.id) {
            return b.marriage == null ? null : 'من ${shortWife(b.marriage!.wifeName)}';
          }
        }
        return null;
      }

      // Sons and daughters are told apart by a small heading at each level.
      final mixed =
          shown.any((c) => c.gender == Gender.female) &&
          shown.any((c) => c.gender != Gender.female);
      for (var i = 0; i < shown.length; i++) {
        final node = shown[i];
        final hasKids = g.kidsOf(node).isNotEmpty;
        final label = labelBefore(node);
        final prev = i > 0 ? shown[i - 1] : null;
        if (selected == null &&
            mixed &&
            (prev == null ||
                (prev.gender == Gender.female) !=
                    (node.gender == Gender.female))) {
          rows.add(
            _ArrowBranchRow(
              trunkInset: inset,
              arrow: level == 0 ? 30 : 12,
              showArrow: false,
              last: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  node.gender == Gender.female ? 'البنات' : 'الأبناء',
                  style: AppTheme.naskh(
                    size: 15,
                    weight: FontWeight.w800,
                    color: node.gender == Gender.female
                        ? const Color(0xFFB5405A)
                        : AppColors.emerald800,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          );
        }
        if (label != null) {
          rows.add(
            _ArrowBranchRow(
              trunkInset: inset,
              arrow: level == 0 ? 30 : 12,
              showArrow: false,
              last: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: AppTheme.naskh(
                      size: 17,
                      color: AppColors.gold600,
                      height: 1.3,
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        rows.add(
          _ArrowBranchRow(
            trunkInset: inset,
            arrow: level == 0 ? 30 : 12,
            last: i == shown.length - 1,
            child: _BranchChip(
              key: ValueKey(node.id),
              name: node.firstName,
              fontSize: level == 0 ? 32 : 28,
              subtitle: kinLine(g, node),
              count: g.kidsOf(node).length,
              selected: selected != null,
              wide: true,
              colors: _shaded(_levelColors(j), node.gender == Gender.female),
              onTap: () {
                if (!hasKids) {
                  openPerson(context, node.id);
                } else if (selected != null) {
                  onPath(ids(j)); // back up: close him and what is under him
                } else {
                  onPath([...ids(j), node.id]); // down: open him
                }
              },
              onLongPress: () => openPerson(context, node.id),
            ),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

/// The part of [path] that is still a real line of descent from [origin].
List<int> _validPath(Genealogy g, Person origin, List<int> path) {
  final out = <int>[];
  var cur = origin;
  for (final id in path) {
    final next = g.kidsOf(cur).where((k) => k.id == id).firstOrNull;
    if (next == null) break;
    out.add(id);
    cur = next;
  }
  return out;
}

/// The folded part of a long line: «أمحمد › علي › الحاج عبد» as small chips; a
/// press on one goes back up to him.
class _PathStrip extends StatelessWidget {
  const _PathStrip({required this.names, required this.onTap});
  final List<String> names;
  final void Function(int index) onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.gold100,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold500),
      ),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Icon(Icons.north_rounded, size: 16, color: AppColors.gold600),
          for (var i = 0; i < names.length; i++) ...[
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onTap(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  names[i],
                  style: AppTheme.naskh(
                    size: 17,
                    color: AppColors.ink900,
                    height: 1.3,
                  ),
                ),
              ),
            ),
            if (i < names.length - 1)
              const Icon(
                Icons.chevron_left_rounded,
                size: 16,
                color: AppColors.gold600,
              ),
          ],
        ],
      ),
    );
  }
}
