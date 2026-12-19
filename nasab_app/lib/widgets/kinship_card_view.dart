part of 'family_card_view.dart';

/// The kinship card (owner, 2026-12-19: «أريد أن تظهر نتيجة صلة القرابة بحجم
/// شاشة الهاتف 16 برو ماكس ويمكن تصديرها بنفس طريقة بطاقة الأسرة»): one result
/// of the kinship calculator. The sentence on top, then the common ancestor
/// and under him the line down to each of the two, every name of it. Same
/// frame, size and sharing as [FamilyCardView].
class KinshipCardView extends StatelessWidget {
  const KinshipCardView({
    super.key,
    required this.relation,
    required this.a,
    required this.b,
    required this.genealogy,
    this.height = 956,
    this.onOpen,
  });

  /// What [a] is to [b]: one of the ties of their kinship report.
  final Relationship relation;
  final Person a;
  final Person b;
  final Genealogy genealogy;
  final double height;

  /// Called when a name on the card is tapped (see [FamilyCardView.onOpen]).
  final ValueChanged<Person>? onOpen;

  @override
  Widget build(BuildContext context) {
    final r = relation;
    final columns = _KinshipTree.columnsFor(r);
    return _Sheet(
      height: height,
      onOpen: onOpen,
      child: _Shell(
        height: height,
        header: _KinshipHeader(relation: r, a: a, b: b, g: genealogy),
        stats: [
          // Husband and wife are said in the sentence alone: no steps between.
          if (r.direct && !r.marriage)
            ('الدرجات بينهما', r.stepsA + r.stepsB, _father)
          else if (!r.marriage) ...[
            ('درجات الأول', r.stepsA, a.gender == Gender.female ? _daughter : _son),
            ('درجات الثاني', r.stepsB, b.gender == Gender.female ? _daughter : _son),
          ],
        ],
        femaleMain: a.gender == Gender.female,
        body: _FittedTree(
          (k, _, sp, v) => _KinshipTree(r, a, b, genealogy, k: k, sp: sp, columns: columns[v]).layout,
          variants: columns.length,
          minK: _KinshipTree.minK,
        ),
      ),
    );
  }
}

/// «فلان هو … بالنسبة إلى فلان»: the calculator's sentence, the tie itself
/// large and in gold. Three names each, so two people of one name are told
/// apart. A long tie wraps; nothing is cut.
class _KinshipHeader extends StatelessWidget {
  const _KinshipHeader({required this.relation, required this.a, required this.b, required this.g});
  final Relationship relation;
  final Person a;
  final Person b;
  final Genealogy g;

  /// Three names, and none above كعب (owner, 2026-12-19): his son is written
  /// with him alone. A line that does not pass through him is as recorded.
  String _nasab(Person p) => g.nasabOf(p.id, limit: math.min(3, g.ancestorsUpToKaab(p.id).length));

  @override
  Widget build(BuildContext context) {
    final term = relation.term;
    Widget who(String text) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        maxLines: 1,
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Color(0xFFE9F3EE), height: 1.4),
      ),
    );
    return Column(
      children: [
        const _BrandRow('بطاقة القرابة'),
        const SizedBox(height: 12),
        who('${_nasab(a)} ${a.gender == Gender.female ? 'هي' : 'هو'}'),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(
            term,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: term.length <= 22 ? 32 : (term.length <= 44 ? 25 : 21),
              fontWeight: FontWeight.w700,
              height: 1.3,
              color: _goldLight,
              shadows: const [
                Shadow(color: Color(0xAA000000), blurRadius: 8, offset: Offset(0, 3)),
                Shadow(color: Color(0x66E2B652), blurRadius: 14),
              ],
            ),
          ),
        ),
        who('بالنسبة إلى ${_nasab(b)}'),
        if (relation.viaWomen.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'تمرّ هذه الصلة عبر: ${relation.viaWomen.map(g.nameOf).join('، ')}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: Color(0xFFCFE6DC), height: 1.4),
            ),
          ),
      ],
    );
  }
}

/// Lays out one tie. The common ancestor stands on top (with his wife beside
/// him when the tie runs through both); the first person's line comes down on
/// the right and the second's on the left, generation beside generation. In a
/// direct line there is one line only, from the ancestor down.
///
/// The two lines may be of any length (measured on the real tree: up to 84
/// names, or 5 against 39), so a long one is also tried in rows of several
/// names, read from right to left and joined one to the next; [_FittedTree]
/// keeps whichever makes the names larger.
class _KinshipTree {
  _KinshipTree(
    this.r,
    this.a,
    this.b,
    Genealogy g, {
    required this.k,
    required double sp,
    required this.columns,
  }) : layout = _TreeLayout._(FamilyCard(main: a, branches: const []), g, k, _TreeLayout.width, sp) {
    layout.self = null;
    // The rows of a very long line also draw closer together, down to what its
    // links need, so that the room goes to the names.
    _gap = math.max((14.0 * k).clamp(4.5, 7.0), 9.0 * math.min(k, _chipMost)) * sp;
    _drop = math.max(12.0, 20.0 * k) * sp;
    if (r.marriage) {
      _wedding();
    } else if (r.direct) {
      _direct();
    } else {
      _twoLines();
    }
  }

  final Relationship r;
  final Person a;
  final Person b;
  final double k;

  /// Names to a row in the first person's line and in the second's.
  final (int, int) columns;
  final _TreeLayout layout;

  static const _w = _TreeLayout.width;

  /// The tightest: a line of 84 names in rows still keeps the card's width.
  static const minK = 0.28;

  /// The chips stop growing here, so that they never outgrow the two persons
  /// and the ancestor; what room is left goes between the rows.
  static const _chipMost = 1.2;

  /// Names this large need no rearranging: below it, a line drawn as one
  /// straight column is kept rather than broken into rows.
  static const _largeEnough = 0.85;

  static const _colGap = 11.0, _gutter = 18.0;

  /// A side never gets narrower than the box of the person at its end.
  static const _leastSide = 118.0;

  late final double _gap, _drop;
  double get _chipH => 34.0 * math.min(k, _chipMost);
  double get _cardH => (78.0 * k).clamp(46.0, 100.0);

  /// With few names the boxes of the two persons and the ancestor are drawn
  /// larger, writing and all, rather than left half empty.
  double get _zoom => (k / 1.2).clamp(1.0, 1.28);
  Genealogy get _g => layout.g;

  /// The names between the ancestor and the person, from the top down.
  static List<Person> _between(List<Person> path) =>
      path.length <= 2 ? const [] : path.sublist(1, path.length - 1).reversed.toList();

  /// The arrangements worth trying for [r], the plainest first.
  static List<(int, int)> columnsFor(Relationship r) {
    if (r.marriage) return const [(1, 1)];
    final na = _between(r.pathA).length, nb = _between(r.pathB).length;
    if (r.direct) {
      return [for (var c = 1; c <= math.max(1, math.min(8, na + nb)); c++) (c, c)];
    }
    return [
      for (var sum = 2; sum <= 6; sum++)
        for (var ca = 1; ca < sum; ca++)
          if (ca <= math.max(1, na) && sum - ca <= math.max(1, nb)) (ca, sum - ca),
    ];
  }

  static _Tone _elder(Person p) => p.gender == Gender.female ? _mother : _father;
  static _Tone _end(Person p) => p.gender == Gender.female ? _daughter : _son;

  String _name(Person p) => p.nickname == 'برعاص' ? '${_g.nameOf(p)} برعاص' : _g.nameOf(p);

  void _box(Rect rect, Person p, String role, _Tone tone, {bool big = false, double? zoom}) {
    final z = zoom ?? _zoom;
    layout._put(
      rect,
      FittedBox(
        child: SizedBox(
          width: rect.width / z,
          height: rect.height / z,
          child: _PersonCard(
            tone: tone,
            role: role,
            name: _name(p),
            big: big,
            large: !big,
            showMedal: rect.width >= 140,
            deceased: !p.isAlive,
          ),
        ),
      ),
      p,
    );
  }

  /// The ancestor and his wife side by side, joined by the rings; returns
  /// where the line to their descendants leaves.
  Offset _couple(Person x, String roleX, Person y, String roleY) {
    const cw = 170.0;
    final man = x.gender == Gender.female ? y : x;
    final right = Rect.fromLTWH(_w - cw, 0, cw, _cardH);
    final left = Rect.fromLTWH(0, 0, cw, _cardH);
    _box(man.id == x.id ? right : left, x, roleX, _elder(x));
    _box(man.id == x.id ? left : right, y, roleY, _elder(y));
    layout.lines.add([left.centerRight, right.centerLeft]);
    final rings = Offset(_w / 2, _cardH / 2);
    layout.rings.add(rings);
    return rings + const Offset(0, 15);
  }

  /// Husband and wife: nothing else to draw, so the two are large, he above
  /// and she below, joined by the rings.
  void _wedding() {
    const cw = 320.0, ch = 124.0, zoom = 1.4;
    final between = 64.0 * layout.sp;
    final wife = a.gender == Gender.female ? a : b;
    final husband = wife.id == a.id ? b : a;
    final top = Rect.fromLTWH((_w - cw) / 2, 0, cw, ch);
    final bottom = top.translate(0, ch + between);
    _box(top, husband, 'الزوج', _elder(husband), big: true, zoom: zoom);
    _box(bottom, wife, 'الزوجة', _elder(wife), big: true, zoom: zoom);
    layout.lines.add([top.bottomCenter, bottom.topCenter]);
    layout.rings.add((top.bottomCenter + bottom.topCenter) / 2);
    layout.height = bottom.bottom;
  }

  /// The ancestor both lines go up to; returns where the lines leave.
  Offset _top(String role, {String? mateRole}) {
    final mate = r.spouse;
    if (mate != null) {
      return _couple(r.common, role, mate, mateRole ?? (mate.gender == Gender.female ? 'الزوجة' : 'الزوج'));
    }
    final cw = 236.0 * _zoom;
    _box(Rect.fromLTWH((_w - cw) / 2, 0, cw, _cardH), r.common, role, _elder(r.common), big: true);
    return Offset(_w / 2, _cardH);
  }

  void _direct() {
    final from = _top('الأصل');
    final first = r.stepsB == 0;
    final path = first ? r.pathA : r.pathB;
    final names = _between(path);
    final cw = _chipWidth(_w, columns.$1, names.length);
    layout.nameSize = _size([if (names.isNotEmpty) cw]);
    layout.height = _line(
      x0: 0,
      width: _w,
      top: _cardH + _drop,
      from: from,
      turnY: _cardH + _drop / 2,
      perRow: columns.$1,
      names: names,
      person: path.first,
      role: first ? 'الشخص الأول' : 'الشخص الثاني',
    );
  }

  void _twoLines() {
    String parent(Person p) => p.gender == Gender.female ? 'الأم' : 'الأب';
    // Brothers and sisters meet at their own father (and mother), no grandfather.
    final from = r.stepsA == 1 && r.stepsB == 1
        ? _top(parent(r.common), mateRole: r.spouse == null ? null : parent(r.spouse!))
        : _top(r.common.gender == Gender.female ? 'أقرب جدة مشتركة' : 'أقرب جد مشترك');
    final na = _between(r.pathA), nb = _between(r.pathB);
    final (ca, cb) = columns;
    final room = _w - _gutter;
    final wa = (room * ca / (ca + cb)).clamp(_leastSide, room - _leastSide);
    final wb = room - wa;
    layout.nameSize = _size([
      if (na.isNotEmpty) _chipWidth(wa, ca, na.length),
      if (nb.isNotEmpty) _chipWidth(wb, cb, nb.length),
    ]);
    final top = _cardH + _drop * 1.6;
    final fork = Offset(_w / 2, _cardH + _drop * 0.7);
    layout.lines.add([from, fork]);
    layout.dots.add(fork);
    double side(double x0, double width, int perRow, List<Person> names, Person person, String role) => _line(
      x0: x0,
      width: width,
      top: top,
      from: fork,
      turnY: fork.dy,
      perRow: perRow,
      names: names,
      person: person,
      role: role,
    );
    layout.height = math.max(
      side(_w - wa, wa, ca, na, a, 'الشخص الأول'),
      side(0, wb, cb, nb, b, 'الشخص الثاني'),
    );
  }

  /// How large names come out in chips this wide (1 = a chip 34 high, and
  /// wide enough for an ordinary name at that height).
  double _size(List<double> chips) =>
      chips.fold(math.min(k, _largeEnough), (s, cw) => math.min(s, cw / 100));

  static double _chipWidth(double width, int perRow, int count) {
    final n = math.max(1, math.min(perRow, count));
    return math.min(240.0, (width - (n - 1) * _colGap) / n);
  }

  /// One line from [from] down: the names between, then the person's own box.
  /// The first link turns towards it at [turnY]. Returns the bottom.
  double _line({
    required double x0,
    required double width,
    required double top,
    required Offset from,
    required double turnY,
    required int perRow,
    required List<Person> names,
    required Person person,
    required String role,
  }) {
    var at = from;
    var y = top;

    /// From the bottom of the last box down to the top of the next.
    void join(Offset to, double turn) => layout.lines.add(
      (at.dx - to.dx).abs() < 0.5 ? [at, to] : [at, Offset(at.dx, turn), Offset(to.dx, turn), to],
    );

    if (names.isNotEmpty) {
      final n = math.min(perRow, names.length);
      final cw = _chipWidth(width, n, names.length);
      final right = x0 + (width + n * cw + (n - 1) * _colGap) / 2;
      late Rect chip;
      for (var i = 0; i < names.length; i++) {
        final row = i ~/ n, col = i % n;
        final before = i == 0 ? null : chip;
        chip = Rect.fromLTWH(right - (col + 1) * cw - col * _colGap, top + row * (_chipH + _gap), cw, _chipH);
        final p = names[i];
        layout._put(chip, _ChildChip(_name(p), _elder(p), deceased: !p.isAlive, medal: p.firstName), p);
        if (before == null) {
          join(chip.topCenter, turnY);
        } else if (col == 0) {
          join(chip.topCenter, chip.top - _gap / 2);
        } else {
          layout.lines.add([before.centerLeft, chip.centerRight]);
        }
        at = chip.bottomCenter;
      }
      y = chip.bottom + math.max(_gap, 10);
    }
    final bw = math.min(width, 200.0 * _zoom);
    final box = Rect.fromLTWH(x0 + (width - bw) / 2, y, bw, _cardH);
    join(box.topCenter, names.isEmpty ? turnY : (at.dy + box.top) / 2);
    _box(box, person, role, _end(person));
    return box.bottom;
  }
}
