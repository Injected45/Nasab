import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domain/family_card.dart';
import '../domain/genealogy.dart';
import '../domain/kinship.dart';
import '../models/person.dart';
import 'gem.dart';
import 'logo.dart';

part 'kinship_card_view.dart';

/// The family card: one person, his wives (or her husbands) and their children,
/// drawn as a shareable image the size of an iPhone 16 Pro Max screen
/// (440 × 956 points; 1320 × 2868 pixels at ×3). The size is fixed and the
/// phone's font setting is ignored, so the image is the same on every device.
class FamilyCardView extends StatelessWidget {
  const FamilyCardView({
    super.key,
    required this.card,
    required this.genealogy,
    this.height = 956,
    this.onOpen,
    this.onWife,
  });

  final FamilyCard card;
  final Genealogy genealogy;

  /// Called when a name on the card is tapped (on screen; never in the image).
  /// A wife who is a daughter of the family hands over her father, so that her
  /// own family opens (owner, 2026-12-26).
  final ValueChanged<Person>? onOpen;

  /// Called when a wife from outside the family is tapped: what is written
  /// about her (owner, 2026-12-26).
  final ValueChanged<WifeRef>? onWife;

  /// The card's height for its fixed width of 440. The shared image is always
  /// [size] (1320 × 2868); on screen the card takes the phone's proportions so
  /// its frame reaches the edges of the screen and the tree fills the room
  /// (owner, 2026-12-10: «نهاية إطار البطاقة على عرض الجهاز … على حسب عرض
  /// الهاتف»).
  final double height;

  static const size = Size(440, 956);

  /// The heights a screen may ask for: shorter cards shrink a large tree,
  /// taller ones leave it room.
  static const minHeight = 640.0, maxHeight = 1150.0;
  static const pixelRatio = 3.0;

  @override
  Widget build(BuildContext context) =>
      _Sheet(height: height, onOpen: onOpen, onWife: onWife, child: _Card(card: card, g: genealogy, height: height));
}

/// What every card is drawn on: the fixed width, right to left, the cards'
/// font, and no effect of the phone's font setting.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.height, required this.onOpen, this.onWife, required this.child});
  final double height;
  final ValueChanged<Person>? onOpen;
  final ValueChanged<WifeRef>? onWife;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.maybeOf(context) ?? const MediaQueryData();
    return MediaQuery(
      data: mq.copyWith(textScaler: TextScaler.noScaling),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: DefaultTextStyle(
          style: const TextStyle(fontFamily: 'Amiri', color: Colors.white),
          child: SizedBox(
            width: FamilyCardView.size.width,
            height: height,
            child: _OpenScope(onOpen: onOpen, onWife: onWife, child: child),
          ),
        ),
      ),
    );
  }
}

/// The upward card (owner, 2026-12-10): the person's line from محمد الملقب
/// برعاص down to him, each generation with its brothers, and beside each father
/// the mother of the next. Same frame, size and sharing as [FamilyCardView].
class AncestryCardView extends StatelessWidget {
  const AncestryCardView({
    super.key,
    required this.card,
    required this.genealogy,
    this.height = 956,
    this.onOpen,
    this.onWife,
  });

  final AncestryCard card;
  final Genealogy genealogy;
  final double height;

  /// Called when a name on the card is tapped (see [FamilyCardView.onOpen]).
  final ValueChanged<Person>? onOpen;

  /// See [FamilyCardView.onWife].
  final ValueChanged<WifeRef>? onWife;

  @override
  Widget build(BuildContext context) => _Sheet(
    height: height,
    onOpen: onOpen,
    onWife: onWife,
    child: _AncestryCard(card: card, g: genealogy, height: height),
  );
}

/// Who a tapped name is handed to (owner, 2026-12-10: «أفتح بطاقة أي شخص من
/// داخل البطاقة … وأتحرك بين البطاقات وبين الأسر بدون الخروج»).
class _OpenScope extends InheritedWidget {
  const _OpenScope({required this.onOpen, this.onWife, required super.child});
  final ValueChanged<Person>? onOpen;
  final ValueChanged<WifeRef>? onWife;

  @override
  bool updateShouldNotify(_OpenScope old) => old.onOpen != onOpen || old.onWife != onWife;
}

// ---------------------------------------------------------------------------
// Colours

class _Tone {
  const _Tone(this.hi, this.lo, this.label);
  final Color hi;
  final Color lo;
  final String label;
}

const _father = _Tone(Color(0xFF1B9468), Color(0xFF062E1E), 'الأب');
const _mother = _Tone(Color(0xFF8A5CC8), Color(0xFF2A0F4C), 'الأم');
const _son = _Tone(Color(0xFF3683D6), Color(0xFF0A2A57), 'الذكور');
const _daughter = _Tone(Color(0xFFE0759C), Color(0xFF731B42), 'الإناث');

/// A deceased person whose line ended, on any box ([EndedGem]).
const _ended = _Tone(Color(0xFFFF1717), Color(0xFFA80008), '');
const _neutral = _Tone(Color(0xFF8A8172), Color(0xFF2B2720), '');

const _gold = Color(0xFFE2B652);
const _goldLight = Color(0xFFFFF1B8);
const _rim = [
  Color(0xFFFCEDB0),
  Color(0xFFC9952B),
  Color(0xFFF6D77F),
  Color(0xFF8E600F),
  Color(0xFFEBC662),
];
const _rimStops = [0.0, 0.32, 0.55, 0.8, 1.0];
const _bgTop = Color(0xFF052319);
const _bgBottom = Color(0xFF0B4733);

// ---------------------------------------------------------------------------
// The card

class _Card extends StatelessWidget {
  const _Card({required this.card, required this.g, required this.height});
  final FamilyCard card;
  final Genealogy g;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = card.main;
    return _Shell(
      height: height,
      header: _Header(person: p, g: g, title: _cardTitle(g, p, 'أسرة'), badge: 'بطاقة الأسرة'),
      stats: [
        if (card.spouseCount > 0)
          (card.mainIsFemale ? 'الأزواج' : 'الزوجات', card.spouseCount, card.mainIsFemale ? _father : _mother),
        if (card.sonCount > 0) ('الذكور', card.sonCount, _son),
        if (card.daughterCount > 0) ('الإناث', card.daughterCount, _daughter),
      ],
      femaleMain: p.gender == Gender.female,
      body: _FittedTree(
        (k, w, sp, v) => _TreeLayout.build(card, g, k: k, w: w, sp: sp, v: v),
        widths: const [392, 460, 540],
        variants: 8,
      ),
    );
  }
}

/// A card's title: «أسرة فلان» / «نسب فلان»; for برعاص himself it is always
/// «نسب محمد الملقب برعاص», on both cards (owner, 2026-12-10: «ليس أسرة محمد
/// الملقب برعاص بل نسب محمد الملقب برعاص»).
String _cardTitle(Genealogy g, Person p, String word) =>
    p.nickname == 'برعاص' ? 'نسب ${g.nameOf(p)} الملقب برعاص' : '$word ${g.nameOf(p)}';

/// The upward card's content: from برعاص (or the Prophet ﷺ) down to the person.
class _AncestryCard extends StatelessWidget {
  const _AncestryCard({required this.card, required this.g, required this.height});
  final AncestryCard card;
  final Genealogy g;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = card.main;
    final own = card.levels.last.siblings.length;
    final parentRow = card.levels.length >= 2 ? card.levels[card.levels.length - 2] : null;
    final uncles = parentRow?.siblings.length ?? 0;
    final her = p.gender == Gender.female;
    // Through a mother on the line (الحسن, son of فاطمة) they are his maternal uncles and aunts.
    final unclesLabel = parentRow?.person.gender == Gender.female
        ? (her ? 'أخوالها وخالاتها' : 'أخواله وخالاته')
        : (her ? 'أعمامها' : 'أعمامه');
    return _Shell(
      height: height,
      header: _Header(person: p, g: g, title: _cardTitle(g, p, 'نسب'), badge: 'بطاقة النسب'),
      stats: [
        (card.toProphet ? 'الأجيال حتى رسول الله $kSalla' : 'الأجيال حتى برعاص', card.generations, _father),
        if (own > 0) (her ? 'إخوتها' : 'إخوته', own, _son),
        if (uncles > 0) (unclesLabel, uncles, _son),
      ],
      femaleMain: p.gender == Gender.female,
      body: _FittedTree(
        (k, w, sp, _) => _TreeLayout.ancestry(card, g, k: k, w: w, sp: sp),
        widths: const [392, 440, 490, 550, 620, 700, 790],
      ),
    );
  }
}

/// A tree laid out at the largest roominess that still fits the room the card
/// gives it (owner, 2026-12-10: «تزيد حجم الشجرة وتعيد التوزيع بحجم يتناسب مع
/// عرض وحجم البطاقة»). A large tree is first drawn a little tighter (down to
/// minK) so it keeps the card's whole width, and only then shrunk.
///
/// The upward card may also be laid out wider than the card ([widths]), with
/// more names to a row, and then shrunk to the card's width: a long line is
/// shrunk less that way, so its boxes and names come out larger (owner,
/// 2026-12-10: «زيد حجم الحاويات وحجم الخط بداخلها … بحيث لا تخرج عن إطار
/// البطاقة»). The width kept is the one whose names end up largest.
///
/// A small tree whose boxes are already at their largest is spread out
/// instead (owner, 2026-12-10: «تكبر وتصغر حسب العدد وحسب مساحة البطاقة …
/// توزيع ذكي»): the generations move apart until it fills most of the room,
/// rather than sitting in the middle of an empty card.
///
/// The family card also tries other arrangements ([variants], see
/// [_TreeLayout.v]): two columns of names under a heading, and the wife with
/// the most children across the whole width (owner, 2026-12-10: «إعادة انتشار
/// وتوزيع الحاويات … تستغل كامل المساحة … دون الخروج عن حدود البطاقة»). The
/// usual arrangement is kept unless another makes the names clearly larger.
class _FittedTree extends StatelessWidget {
  const _FittedTree(
    this.build_, {
    this.widths = const [_TreeLayout.width],
    this.variants = 1,
    this.minK = _TreeLayout.minK,
  });
  final _TreeLayout Function(double k, double w, double spread, int variant) build_;
  final List<double> widths;
  final int variants;

  /// The tightest a tree is drawn before the whole of it is shrunk.
  final double minK;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _TreeLayout? chosen;
      var best = -1.0;
      for (var v = 0; v < variants; v++) {
        for (final w in widths) {
          final across = math.min(1.0, box.maxWidth / w);
          bool fits(_TreeLayout l) => l.height * across <= box.maxHeight;
          // The largest roominess that fits (the height grows with it).
          var layout = build_(_TreeLayout.maxK, w, 1, v);
          if (!fits(layout)) {
            var lo = minK, hi = _TreeLayout.maxK;
            layout = build_(lo, w, 1, v);
            if (fits(layout)) {
              for (var step = 0; step < 7; step++) {
                final mid = (lo + hi) / 2;
                final l = build_(mid, w, 1, v);
                if (fits(l)) {
                  lo = mid;
                  layout = l;
                } else {
                  hi = mid;
                }
              }
            }
          }
          // How large its names come out on the card.
          final size = layout.nameSize * math.min(across, box.maxHeight / layout.height);
          if (size > best * 1.03) {
            best = size;
            chosen = layout;
          }
        }
      }
      var layout = chosen!;
      final scope = context.dependOnInheritedWidgetOfExactType<_OpenScope>();
      final open = scope?.onOpen, onWife = scope?.onWife;
      // How much of the room a tree should fill before it stops spreading.
      const fill = 0.82;
      final across = math.min(1.0, box.maxWidth / layout.w);
      if (layout.k >= _TreeLayout.maxK - 0.001 && layout.height * across < fill * box.maxHeight) {
        for (var sp = _TreeLayout.maxSpread; sp > 1.001; sp -= 0.1) {
          final spread = build_(layout.k, layout.w, sp, layout.v);
          if (spread.height * across <= fill * box.maxHeight) {
            layout = spread;
            break;
          }
        }
      }
      return FittedBox(
        fit: BoxFit.scaleDown,
        // A small tree sits in the middle of the page, a large one is shrunk to fit.
        alignment: const Alignment(0, -0.25),
        child: SizedBox(
          width: layout.w,
          height: layout.height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: CustomPaint(painter: _LinkPainter(layout))),
              for (final it in layout.items)
                Positioned.fromRect(
                  rect: it.rect,
                  child: switch (it) {
                    _Placed(wife: final WifeRef wife) when onWife != null => GestureDetector(
                      key: ValueKey('card-wife-${wife.marriage?.id ?? 'p${wife.record?.id}'}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onWife(wife),
                      child: it.child,
                    ),
                    _Placed(who: final Person who) when open != null && who.id != layout.self => GestureDetector(
                      key: ValueKey('card-open-${who.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => open(who),
                      child: it.child,
                    ),
                    _ => it.child,
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// The frame, background, header, figures and legend every card shares.
class _Shell extends StatelessWidget {
  const _Shell({
    required this.height,
    required this.header,
    required this.stats,
    required this.body,
    required this.femaleMain,
  });
  final double height;
  final Widget header;
  final List<(String, int, _Tone)> stats;
  final Widget body;
  final bool femaleMain;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_bgTop, _bgBottom, _bgTop],
          stops: [0, 0.55, 1],
        ),
      ),
      child: Stack(
        children: [
          // Soft light behind the tree and the faint emblem.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, 0.05),
                  radius: 0.85,
                  colors: [const Color(0xFF1C7A57).withValues(alpha: 0.45), Colors.transparent],
                ),
              ),
            ),
          ),
          Positioned(
            left: 70,
            right: 70,
            // A little above the middle, whatever the card's height (330 of 956).
            top: height * 0.476 - 125,
            child: Opacity(
              opacity: 0.06,
              // The emblem is a ring on a square photo: clip it round so no square shows.
              child: Center(
                child: ClipOval(
                  child: Image.asset(NasabLogo.asset, width: 250, height: 250, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
          // Double gold frame.
          Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _FramePainter()))),
          Positioned(
            left: 24,
            right: 24,
            top: 28,
            bottom: 24,
            child: Column(
              children: [
                header,
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [for (final s in stats) _StatPill(s.$1, s.$2, s.$3)],
                ),
                const SizedBox(height: 18),
                Expanded(child: body),
                const SizedBox(height: 10),
                _Footer(femaleMain: femaleMain),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The emblem and the app's name, and opposite them which card this is.
class _BrandRow extends StatelessWidget {
  const _BrandRow(this.badge);
  final String badge;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: const LinearGradient(colors: _rim, stops: _rimStops),
          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 8, offset: Offset(0, 3))],
        ),
        child: const NasabLogo(size: 40),
      ),
      const SizedBox(width: 10),
      const Text(
        'نسب برعاص',
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: _gold, height: 1.2),
      ),
      const Spacer(),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _gold.withValues(alpha: 0.8), width: 1.2),
          color: const Color(0x22000000),
        ),
        child: Text(
          badge,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _goldLight, height: 1.4),
        ),
      ),
    ],
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.person, required this.g, required this.title, required this.badge});
  final Person person;
  final Genealogy g;
  final String title;
  final String badge;

  @override
  Widget build(BuildContext context) {
    final p = person;
    final nasab = CardNasab.of(g, p);
    return Column(
      children: [
        _BrandRow(badge),
        const SizedBox(height: 12),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w700,
              height: 1.25,
              color: _goldLight,
              shadows: [
                Shadow(color: Color(0xAA000000), blurRadius: 8, offset: Offset(0, 3)),
                Shadow(color: Color(0x66E2B652), blurRadius: 14),
              ],
            ),
          ),
        ),
        if (nasab.isNotEmpty && nasab != g.nameOf(p))
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              nasab,
              maxLines: 1,
              style: const TextStyle(fontSize: 14, color: Color(0xFFCFE6DC), height: 1.5),
            ),
          ),
      ],
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill(this.label, this.count, this.tone);
  final String label;
  final int count;
  final _Tone tone;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(4, 3, 10, 3),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      color: const Color(0x33000000),
      border: Border.all(color: _gold.withValues(alpha: 0.55)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Dot(tone, 12),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFFE9F3EE), height: 1.3)),
        const SizedBox(width: 6),
        Container(
          constraints: const BoxConstraints(minWidth: 22),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: const LinearGradient(colors: _rim, stops: _rimStops),
          ),
          child: Text(
            '$count',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF2A1C04), height: 1.35),
          ),
        ),
      ],
    ),
  );
}

class _Footer extends StatelessWidget {
  const _Footer({required this.femaleMain});
  final bool femaleMain;

  @override
  Widget build(BuildContext context) {
    final legend = [_father, _mother, _son, _daughter];
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final t in legend) ...[
              _Dot(t, 12),
              const SizedBox(width: 5),
              Text(t.label, style: const TextStyle(fontSize: 13, color: Color(0xFFE9F3EE), height: 1.3)),
              const SizedBox(width: 14),
            ],
            const _MournSample(),
            const SizedBox(width: 5),
            const Text('متوفى', style: TextStyle(fontSize: 13, color: Color(0xFFE9F3EE), height: 1.3)),
          ],
        ),
        const SizedBox(height: 6),
        Container(height: 1, width: 180, color: _gold.withValues(alpha: 0.4)),
        const SizedBox(height: 5),
        const Text(
          'الأنساب • البطون • الذاكرة العائلية',
          style: TextStyle(fontSize: 12.5, color: Color(0xFFBFD8CD), height: 1.3),
        ),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.tone, this.size);
  final _Tone tone;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(center: const Alignment(-0.3, -0.4), colors: [tone.hi, tone.lo]),
      border: Border.all(color: _gold, width: 1.2),
    ),
  );
}

// ---------------------------------------------------------------------------
// Raised gold-rimmed boxes

class _Bevel extends StatelessWidget {
  const _Bevel({
    required this.tone,
    required this.radius,
    required this.child,
    this.rim = 2.4,
    this.lift = 1,
    this.mourning = 0,
  });

  final _Tone tone;
  final double radius;
  final double rim;
  final double lift;
  final Widget child;

  /// Deceased: how far from the top-left corner the thin black mourning
  /// ribbon crosses the box (0 = alive or unknown).
  final double mourning;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: _rim,
        stops: _rimStops,
      ),
      boxShadow: [
        BoxShadow(color: const Color(0xAA000000), blurRadius: 12 * lift, offset: Offset(0, 6 * lift)),
        BoxShadow(color: const Color(0x55000000), blurRadius: 3 * lift, offset: Offset(0, 2 * lift)),
      ],
    ),
    padding: EdgeInsets.all(rim),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(math.max(0, radius - rim)),
      // The polished stone of every box, in its own colours.
      child: DecoratedBox(
        key: identical(tone, _ended) ? const Key('ended-gem') : null,
        decoration: identical(tone, _ended)
            ? EndedGem(radius: math.max(0, radius - rim), rim: 0, lift: false)
            : GemDecoration(
                colors: [tone.hi, tone.lo],
                radius: math.max(0, radius - rim),
                rim: 0,
                lift: false,
              ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (mourning > 0) Positioned.fill(child: _MourningRibbon(reach: mourning)),
          ],
        ),
      ),
    ),
  );
}

/// The owner's mark for «متوفى» (7 Dec 2026): a thin dark-black ribbon across
/// the top-left corner of the box, from its top edge down to its left side, as
/// on a mourning photograph. The corner stays visible behind it; it is a sign,
/// so it must stay thin and never cover the name.
class _MourningRibbon extends StatelessWidget {
  const _MourningRibbon({required this.reach, this.thickness});

  /// Distance from the corner, along each edge, where the ribbon meets it.
  final double reach;
  final double? thickness;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(painter: _RibbonPainter(reach, thickness ?? math.max(3.2, reach * 0.17))),
  );
}

class _RibbonPainter extends CustomPainter {
  _RibbonPainter(this.reach, this.thickness);
  final double reach;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn past both edges; the box's rounded clip trims the ends cleanly.
    final a = Offset(reach + thickness * 2, -thickness * 2);
    final b = Offset(-thickness * 2, reach + thickness * 2);
    canvas.drawLine(
      a + const Offset(0, 1.2),
      b + const Offset(0, 1.2),
      Paint()
        ..color = const Color(0x66000000)
        ..strokeWidth = thickness + 1.2
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1),
    );
    canvas.drawLine(a, b, Paint()
      ..color = const Color(0xFF080808)
      ..strokeWidth = thickness);
    // A faint sheen along the upper edge keeps it from looking flat.
    final n = const Offset(-1, -1) / math.sqrt2 * (thickness / 2 - 0.5);
    canvas.drawLine(a + n, b + n, Paint()
      ..color = const Color(0x40FFFFFF)
      ..strokeWidth = 0.6);
  }

  @override
  bool shouldRepaint(_RibbonPainter old) => old.reach != reach || old.thickness != thickness;
}

String _initial(String name) {
  var n = name.trim();
  if (n.startsWith('ال') && n.length > 2) n = n.substring(2);
  return n.isEmpty ? '؟' : n.characters.first;
}

class _Medallion extends StatelessWidget {
  const _Medallion(this.text, this.tone, this.size, {this.emblem = false});
  final String text;
  final _Tone tone;
  final double size;

  /// The family's emblem instead of the first letter: a wife who is a
  /// daughter of the family (owner, 2026-12-26).
  final bool emblem;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: EdgeInsets.all(size * 0.075),
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      gradient: SweepGradient(
        colors: [Color(0xFFFCEDB0), Color(0xFFB8861F), Color(0xFFF6D77F), Color(0xFF8E600F), Color(0xFFFCEDB0)],
      ),
      boxShadow: [BoxShadow(color: Color(0x88000000), blurRadius: 5, offset: Offset(0, 2))],
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 0.9,
          colors: [Color.lerp(tone.hi, Colors.white, 0.18)!, tone.lo],
        ),
      ),
      child: emblem
          ? Padding(
              padding: EdgeInsets.all(size * 0.04),
              child: ClipOval(
                key: const Key('family-emblem'),
                child: Image.asset(NasabLogo.asset, fit: BoxFit.cover, filterQuality: FilterQuality.medium),
              ),
            )
          : Center(
            child: Text(
              _initial(text),
              style: TextStyle(
                fontSize: size * 0.44,
                fontWeight: FontWeight.w700,
                color: _goldLight,
                height: 1.15,
                shadows: const [Shadow(color: Color(0x99000000), blurRadius: 3, offset: Offset(0, 1))],
              ),
            ),
          ),
    ),
  );
}

/// A parent card: medallion, role and name.
class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.tone,
    required this.role,
    required this.name,
    this.big = false,
    this.showMedal = true,
    this.deceased = false,
    this.emblem = false,
  });

  final bool showMedal;

  /// The family's emblem in the medallion ([_Medallion.emblem]).
  final bool emblem;
  final bool deceased;


  final _Tone tone;
  final String role;
  final String name;
  final bool big;

  static const _shadow = [Shadow(color: Color(0x99000000), blurRadius: 4, offset: Offset(0, 1.5))];

  static TextStyle _nameStyle(double size) =>
      TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: Colors.white, height: 1.2, shadows: _shadow);

  /// The largest letters [name] can take in [room], on up to three lines and
  /// with no word broken (owner, 2026-12-26: «يكون حجم الخط المكتوب مناسب مع
  /// حجم الحاوية»).
  static double _fitting(BuildContext context, String name, Size room, double most) {
    final base = DefaultTextStyle.of(context).style;
    final words = name.split(' ');
    bool fits(double size) {
      final style = base.merge(_nameStyle(size));
      final text = TextPainter(
        text: TextSpan(text: name, style: style),
        textDirection: TextDirection.rtl,
        maxLines: 3,
      )..layout(maxWidth: room.width);
      var ok = text.height <= room.height && !text.didExceedMaxLines;
      text.dispose();
      for (final word in ok ? words : const <String>[]) {
        final one = TextPainter(text: TextSpan(text: word, style: style), textDirection: TextDirection.rtl)..layout();
        ok = ok && one.width <= room.width;
        one.dispose();
      }
      return ok;
    }

    var lo = 6.0, hi = math.max(6.0, most);
    if (fits(hi)) return hi;
    for (var i = 0; i < 7; i++) {
      final mid = (lo + hi) / 2;
      fits(mid) ? lo = mid : hi = mid;
    }
    return lo;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, outer) {
      final rim = big ? 3.0 : 2.4;
      final side = big ? 10.0 : 7.0;
      final h = outer.maxHeight - 2 * rim - 8, w = outer.maxWidth - 2 * rim - 2 * side;
      // The same order on every card, so that they match: the medallion, the
      // role in small letters, and the rest for the name.
      final medal = showMedal ? math.min(h * 0.62, w * 0.2) : 0.0;
      final roleSize = (h * 0.24).clamp(7.0, 14.0);
      final roleW = role.isEmpty ? 0.0 : roleSize * 2.8;
      final room = Size(
        math.max(1, w - (medal > 0 ? medal + 6 : 0) - (roleW > 0 ? roleW + 5 : 0)),
        math.max(1, h),
      );
      final size = _fitting(context, name, room, h * 0.68);
      return _Bevel(
        tone: tone,
        radius: big ? 22 : 18,
        rim: rim,
        lift: big ? 1.3 : 1,
        mourning: deceased ? (h * 0.3).clamp(14.0, big ? 30.0 : 24.0) : 0,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: side, vertical: 4),
          child: Row(
            children: [
              if (medal > 0) ...[_Medallion(name, tone, medal, emblem: emblem), const SizedBox(width: 6)],
              if (roleW > 0) ...[
                SizedBox(
                  width: roleW,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    // Two words go one over the other: «الزوجة» over «الأولى».
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: roleSize * 3.1),
                      child: Text(
                        role,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: roleSize, fontWeight: FontWeight.w700, color: _goldLight, height: 1.25),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(name, textAlign: TextAlign.center, maxLines: 3, style: _nameStyle(size)),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// A child: a small raised capsule with a medallion and the name.
class _ChildChip extends StatelessWidget {
  const _ChildChip(this.name, this.tone, {this.deceased = false, this.medal, this.emblem = false});
  final String name;

  /// The family's emblem in the medallion ([_Medallion.emblem]).
  final bool emblem;

  /// The name whose first letter the medallion shows, when [name] begins
  /// with something else («والده محمود»).
  final String? medal;
  final _Tone tone;
  final bool deceased;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final h = c.maxHeight;
      // A narrow chip gives the whole width to the name, so it stays readable.
      final medal = c.maxWidth >= 120;
      // Across the rounded left end, clear of the name.
      final ribbon = deceased ? math.min(h * 0.6, c.maxWidth * 0.42) : 0.0;
      return _Bevel(
        tone: tone,
        radius: h / 2,
        rim: 1.8,
        lift: 0.7,
        mourning: ribbon,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            // By the width too, so that a tall narrow chip leaves its name room.
            start: medal ? 3 : math.min(h * 0.3, c.maxWidth * 0.09),
            end: deceased
                ? math.min(h * 0.42, c.maxWidth * 0.2)
                : math.min(h * 0.3, c.maxWidth * (medal ? 0.12 : 0.09)),
          ),
          child: Row(
            children: [
              if (medal) ...[
                _Medallion(this.medal ?? name, tone, math.min(h - 8, c.maxWidth * 0.27), emblem: emblem),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    name,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: h * 0.62,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.2,
                      shadows: const [Shadow(color: Color(0x99000000), blurRadius: 3, offset: Offset(0, 1))],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// The heading of a group of children: gold pill, colour dot, title, count.
class _GroupPill extends StatelessWidget {
  const _GroupPill(this.tone, this.count, {this.label});
  final _Tone tone;
  final int count;

  /// A title other than the tone's («أعمامه», «إخوته»).
  final String? label;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) => _pill(c.maxHeight));

  // The text grows with the pill (15 on a pill 30 high).
  Widget _pill(double h) => Container(
    decoration: GemDecoration(
      colors: const [Color(0xFFFBE7A0), Color(0xFFDDAE45), Color(0xFFB5821E)],
      radius: h / 2,
      rim: 0.8,
      rimColor: const Color(0xFF7A5208),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Dot(tone, h * 0.37),
          const SizedBox(width: 5),
          Text(
            label ?? tone.label,
            style: TextStyle(fontSize: h * 0.5, fontWeight: FontWeight.w700, color: const Color(0xFF2A1C04), height: 1.3),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              color: const Color(0xFF0B3A29),
            ),
            child: Text(
              '$count',
              style: TextStyle(fontSize: h * 0.42, fontWeight: FontWeight.w700, color: _goldLight, height: 1.35),
            ),
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Layout: every box gets a rectangle, and the gold links are drawn between them.

class _Placed {
  const _Placed(this.rect, this.child, this.who, [this.wife]);
  final Rect rect;
  final Widget child;

  /// The person whose card opens on a tap: the one the box names, when he has
  /// a record, or the father of a wife who is a daughter of the family.
  final Person? who;

  /// A wife from outside the family: a tap shows what is written about her.
  final WifeRef? wife;
}

class _TreeLayout {
  _TreeLayout._(this.card, this.g, this.k, [this.w = width, this.sp = 1, this.v = 0]);

  /// The arrangement of a family card: bit 1 puts the names under a heading
  /// in two columns sooner; bit 2 lays the wife with the most children (of
  /// three or more wives) across the whole width, below the others.
  final int v;
  bool get _dense => v & 1 != 0;
  bool get _wideBranch => v & 2 != 0;

  /// Bit 4: the father's and the wives' cards made shorter, so a large
  /// family's children get the room (owner, 2026-12-10: «تصغير مربعات الأب
  /// والزوجات في الأسر الكبيرة لتأخذ مربعات الأبناء مساحتها»).
  bool get _compact => v & 4 != 0;

  /// How far apart the rows are drawn beyond the usual ([_FittedTree]).
  final double sp;

  /// The most a small tree's rows are moved apart.
  static const maxSpread = 2.5;

  /// The width the tree is laid out in. The upward card may take more than
  /// [width] (more names to a row) when that lets it be shrunk less.
  final double w;

  /// Vertical roominess: 1 normally, more for a small family so it fills the page.
  final double k;

  /// The most a family is enlarged: its children's names nearly twice as tall.
  static const maxK = 1.9;

  /// The tightest a large family is drawn before the whole tree is shrunk.
  static const minK = 0.6;

  final FamilyCard card;
  final Genealogy g;

  /// The person the card is about: a tap on him leads nowhere. Null on the
  /// kinship card, which is about two people, each with a card of his own.
  late int? self = card.main.id;

  /// How large the names come out, for choosing between arrangements.
  late double nameSize = k;
  final items = <_Placed>[];
  final lines = <List<Offset>>[];
  final dots = <Offset>[];
  final rings = <Offset>[];
  double height = 0;

  static const width = 392.0;
  double get _chipH => 34.0 * k;
  double get _chipGap => 8.0 * k * sp;
  double get _pillH => 30.0 * math.min(k, 1.3);
  double get _drop => 22.0 * k * sp;
  double get _parentH => 92.0 * math.min(k, 1.3) * (_compact ? 0.62 : 1);

  static _TreeLayout build(FamilyCard card, Genealogy g, {double k = 1, double w = width, double sp = 1, int v = 0}) {
    final l = _TreeLayout._(card, g, k, w, sp, v);
    final n = card.branches.length;
    if (n <= 1) {
      l._couple();
    } else if (n == 2) {
      l._twoColumns();
    } else {
      l._spine();
    }
    l._parentOnTop();
    return l;
  }

  /// His father (or, for a child recorded under his mother alone, his mother)
  /// in a small box above him, so a tap goes up to the family he was born in
  /// (owner, 2026-12-10: «اجعل بطاقة الأسرة تعرض الأب لأصعد إليه بالضغط»).
  /// No box for a name above كعب (owner, 2026-12-19).
  /// Beside the father, joined by the rings, the mother (owner, 2026-12-26), so
  /// that of a man's several wives it is clear whose child this is.
  void _parentOnTop() {
    final m = card.main;
    final up = g.byId(m.fatherId) ?? g.byId(m.motherId);
    if (up == null || g.isAboveKaab(up.id)) return;
    final width = w;
    final mainRect = items.firstWhere((it) => it.who?.id == m.id).rect;
    final h = 36.0 * math.min(k, 1.3);
    final dy = h + _drop;
    // Everything moves down to make room.
    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      items[i] = _Placed(it.rect.shift(Offset(0, dy)), it.child, it.who, it.wife);
    }
    for (final l in lines) {
      for (var i = 0; i < l.length; i++) {
        l[i] = l[i] + Offset(0, dy);
      }
    }
    for (final list in [dots, rings]) {
      for (var i = 0; i < list.length; i++) {
        list[i] = list[i] + Offset(0, dy);
      }
    }
    height += dy;
    final her = m.gender == Gender.female;
    final label = up.gender == Gender.female
        ? (her ? 'والدتها' : 'والدته')
        : (her ? 'والدها' : 'والده');
    final x = mainRect.center.dx;
    final box = _ChildChip(
      '$label ${g.nameOf(up)}',
      up.gender == Gender.female ? _mother : _father,
      deceased: !up.isAlive,
      medal: up.firstName,
    );
    final mother = up.gender == Gender.female ? null : motherOnCard(g, m);
    if (mother == null) {
      final cw = math.min(width * 0.6, 150 + 30 * k);
      final left = (x - cw / 2).clamp(0.0, width - cw);
      _put(Rect.fromLTWH(left, 0, cw, h), box, up);
      lines.add([Offset(x, h), Offset(x, mainRect.top + dy)]);
      return;
    }
    // Side by side across the width; the longer name gets the wider box.
    const gap = 30.0;
    final ofFamily = isFamilyDaughter(mother.record);
    final herName = ofFamily ? mother.record!.firstName : mother.name;
    final his = g.nameOf(up).length + 6, hers = herName.length + 7;
    final fw = (width - gap) * (his / (his + hers)).clamp(0.36, 0.6);
    final father = Rect.fromLTWH(width - fw, 0, fw, h);
    final wife = Rect.fromLTWH(0, 0, width - gap - fw, h);
    _put(father, box, up);
    _putWife(
      wife,
      _ChildChip(
        '${her ? 'والدتها' : 'والدته'} $herName',
        _mother,
        deceased: mother.record != null && !mother.record!.isAlive,
        medal: herName,
        emblem: ofFamily,
      ),
      (marriage: mother.marriage, record: mother.record, name: herName),
    );
    final ring = Offset((wife.right + father.left) / 2, h / 2);
    final midY = h + _drop / 2;
    lines
      ..add([Offset(wife.right, h / 2), Offset(father.left, h / 2)])
      ..add([ring, Offset(ring.dx, midY), Offset(x, midY), Offset(x, mainRect.top + dy)]);
    rings.add(ring);
  }

  /// The upward card: one row per generation from برعاص down to the person.
  /// The man on the line stands in a column on the right, joined to the next
  /// by the gold trunk; his brothers hang to the left under a heading, and the
  /// mother of the next one stands beside him, joined by the rings.
  static _TreeLayout ancestry(AncestryCard a, Genealogy g, {double k = 1, double w = width, double sp = 1}) {
    final l = _TreeLayout._(FamilyCard(main: a.main, branches: const []), g, k, w, sp);
    if (a.lineOnly) {
      l._line(a);
    } else {
      l._ancestry(a);
    }
    return l;
  }

  /// The line alone: from برعاص at the top down to the person, one name
  /// under the other, joined by the gold trunk.
  void _line(AncestryCard a) {
    final last = a.levels.length - 1;
    final h = 34.0 * k, gap = 8.0 * k * sp;
    final cw = math.min(w, 190 + 50 * k);
    final x0 = (w - cw) / 2;
    var y = 0.0;
    for (var i = 0; i <= last; i++) {
      final x = a.levels[i].person;
      final r = Rect.fromLTWH(x0, y, cw, h);
      final name = x.nickname == 'برعاص' ? '${g.nameOf(x)} برعاص' : g.nameOf(x);
      final tone = i == last
          ? (x.gender == Gender.female ? _daughter : _son)
          : (x.gender == Gender.female ? _mother : _father);
      _put(r, _ChildChip(name, _toneFor(x, tone), deceased: !x.isAlive), x);
      if (i > 0) lines.add([Offset(w / 2, y - gap), Offset(w / 2, y)]);
      y += h + gap;
    }
    height = y - gap;
  }

  void _ancestry(AncestryCard a) {
    const gutter = 20.0, colGap = 6.0, runGap = 14.0;
    final width = w;
    final chainW = math.max(146.0, width * 0.34);
    final sideW = width - chainW - gutter;
    final chainX = width - chainW;
    final trunkX = width - chainW / 2;
    final rowGap = 14.0 * k * sp;
    final last = a.levels.length - 1;
    // A man with no brothers (not the first, the father or the person) is
    // "plain": several plain men in a row share rows across the whole width,
    // three to a row, so a long line keeps its names large.
    bool plain(int i) =>
        i > 0 && i < last && a.levels[i].siblings.isEmpty && a.levels[i].partnerName == null;
    var y = 0.0;
    Offset? prev; // bottom centre of the last man on the line
    void join(double targetX, double top) {
      final p = prev;
      if (p == null) return;
      if ((p.dx - targetX).abs() < 0.5) {
        lines.add([p, Offset(targetX, top)]);
      } else {
        final mid = (p.dy + top) / 2;
        lines.add([p, Offset(p.dx, mid), Offset(targetX, mid), Offset(targetX, top)]);
      }
    }

    String nameOf(Person x, int i) => x.nickname == 'برعاص' ? '${g.nameOf(x)} برعاص' : g.nameOf(x);
    _Tone toneOf(Person x, int i) => i == last
        ? (x.gender == Gender.female ? _daughter : _son)
        : (x.gender == Gender.female ? _mother : _father);

    var i = 0;
    while (i <= last) {
      if (plain(i) && i + 1 <= last && plain(i + 1)) {
        // A run of plain men.
        var j = i;
        while (j + 1 <= last && plain(j + 1)) {
          j++;
        }
        final most = math.max(3, ((width + runGap) / (124 + runGap)).floor());
        // Rows evened out, so no name is left alone on a row.
        final per = ((j - i + 1) / ((j - i + 1) / most).ceil()).ceil();
        final cw = (width - (per - 1) * runGap) / per;
        final h = 38.0 * math.min(k, 1.5);
        final rowStep = h + rowGap;
        Rect? before;
        for (var n = 0; n <= j - i; n++) {
          final row = n ~/ per, col = n % per;
          final r = Rect.fromLTWH(width - (col + 1) * cw - col * runGap, y + row * rowStep, cw, h);
          final x = a.levels[i + n].person;
          _put(r, _ChildChip(nameOf(x, i + n), _toneFor(x, toneOf(x, i + n)), deceased: !x.isAlive), x);
          if (before == null) {
            join(r.center.dx, r.top);
          } else if (col == 0) {
            // down to the next row, back to its right end
            final mid = before.bottom + rowGap / 2;
            lines.add([
              Offset(before.center.dx, before.bottom),
              Offset(before.center.dx, mid),
              Offset(r.center.dx, mid),
              Offset(r.center.dx, r.top),
            ]);
          } else {
            lines.add([Offset(before.left, before.center.dy), Offset(r.right, r.center.dy)]);
          }
          before = r;
        }
        prev = Offset(before!.center.dx, before.bottom);
        y = before.bottom + rowGap;
        i = j + 1;
        continue;
      }

      final lv = a.levels[i];
      final x = lv.person;
      final isMain = i == last, isTop = i == 0, isFather = i == last - 1;
      final boxH = (isMain || isTop ? 46.0 : 38.0) * math.min(k, 1.5);
      final r = Rect.fromLTWH(chainX, y, chainW, boxH);
      _put(r, _ChildChip(nameOf(x, i), _toneFor(x, toneOf(x, i)), deceased: !x.isAlive), x);
      join(trunkX, r.top);
      prev = Offset(trunkX, r.bottom);

      var sy = y;
      double? joinY; // where the side group meets the line
      final partnerName = lv.shownPartnerName;
      if (partnerName != null) {
        // The other parent beside: his mother, or علي beside فاطمة.
        final mate = lv.partner;
        final mr = Rect.fromLTWH(0, y + (boxH - _chipH) / 2, sideW, _chipH);
        final chip = _ChildChip(
          partnerName,
          x.gender == Gender.female ? _father : _mother,
          deceased: mate != null && !mate.isAlive,
          emblem: lv.partnerFromFamily,
        );
        if (x.gender == Gender.female) {
          _put(mr, chip, mate);
        } else {
          _putWife(mr, chip, (marriage: lv.partnerMarriage, record: mate, name: partnerName));
        }
        lines.add([Offset(mr.right, mr.center.dy), Offset(r.left, mr.center.dy)]);
        rings.add(Offset((mr.right + r.left) / 2, mr.center.dy));
        sy = math.max(mr.bottom, r.bottom) + _chipGap;
        joinY = mr.center.dy;
      }
      final sibs = lv.siblings;
      if (sibs.isNotEmpty) {
        final her = a.main.gender == Gender.female;
        final label = isMain
            ? (her ? 'إخوتها' : 'إخوته')
            : x.gender == Gender.female
            ? 'إخوة ${x.firstName}'
            : isFather
            ? (her ? 'أعمامها' : 'أعمامه')
            : i == last - 2
            ? (her ? 'أعمام أبيها' : 'أعمام أبيه')
            : 'إخوة ${x.firstName}';
        final pw = math.min(sideW, 110 + 40 * k);
        final pill = Rect.fromLTWH(sideW - pw, sy, pw, 30.0 * math.min(k, 1.6));
        _put(pill, _GroupPill(_son, sibs.length, label: label));
        if (joinY == null) {
          lines.add([Offset(pill.right, pill.center.dy), Offset(r.left, pill.center.dy)]);
        } else {
          final elbowX = chainX - gutter / 2;
          lines.add([Offset(elbowX, joinY), Offset(elbowX, pill.center.dy), Offset(pill.right, pill.center.dy)]);
        }
        final n = sibs.length;
        // As many columns as keep a name readable (about 96 wide), then
        // evened out so the last row is not nearly empty.
        final fit = math.max(1, ((sideW + colGap) / (96 + colGap)).floor());
        final rows = (n / math.min(n, fit)).ceil();
        final cols = (n / rows).ceil();
        final cw = (sideW - (cols - 1) * colGap) / cols;
        final top = pill.bottom + 6;
        for (var m = 0; m < n; m++) {
          final row = m ~/ cols, col = m % cols;
          final s = sibs[m];
          _put(
            Rect.fromLTWH(sideW - (col + 1) * cw - col * colGap, top + row * (_chipH + _chipGap), cw, _chipH),
            _ChildChip(g.nameOf(s), _toneFor(s, s.gender == Gender.female ? _daughter : _son), deceased: !s.isAlive),
            s,
          );
        }
        sy = top + ((n + cols - 1) ~/ cols) * (_chipH + _chipGap) - _chipGap;
      }
      y = math.max(r.bottom, sy) + rowGap;
      i++;
    }
    height = y - rowGap;
  }

  /// [tone], or the ruby of a deceased person whose line ended.
  _Tone _toneFor(Person? p, _Tone tone) => p != null && g.hasEnded(p) ? _ended : tone;

  _Tone get _mainTone => card.mainIsFemale ? _mother : _father;
  _Tone get _spouseTone => card.mainIsFemale ? _father : _mother;

  Widget _mainCard() => _PersonCard(
    tone: _toneFor(card.main, _mainTone),
    role: card.mainIsFemale ? 'الأم' : 'الأب',
    name: g.nameOf(card.main),
    big: true,
    deceased: !card.main.isAlive,
  );

  static const _fem = [
    'الأولى', 'الثانية', 'الثالثة', 'الرابعة', 'الخامسة', 'السادسة',
    'السابعة', 'الثامنة', 'التاسعة', 'العاشرة', 'الحادية عشرة', 'الثانية عشرة',
  ];
  static const _masc = [
    'الأول', 'الثاني', 'الثالث', 'الرابع', 'الخامس', 'السادس',
    'السابع', 'الثامن', 'التاسع', 'العاشر', 'الحادي عشر', 'الثاني عشر',
  ];

  Widget _spouseCard(FamilyBranch b) {
    if (b.unclassified) {
      return _PersonCard(tone: _neutral, role: '', name: FamilyCard.unclassifiedTitle, showMedal: false);
    }
    final i = card.branches.where((x) => !x.unclassified).toList().indexOf(b);
    final several = card.spouseCount > 1;
    final base = card.mainIsFemale ? 'الزوج' : 'الزوجة';
    final ord = card.mainIsFemale ? _masc : _fem;
    final role = !several ? base : (i < ord.length ? '$base ${ord[i]}' : '$base ${i + 1}');
    return _PersonCard(
      tone: _toneFor(b.spouse, _spouseTone),
      role: role,
      name: b.shownSpouseName!.isEmpty ? '—' : b.shownSpouseName!,
      // Only a spouse with her own record has a known life status.
      deceased: b.spouse != null && !b.spouse!.isAlive,
      emblem: b.fromFamily,
    );
  }

  void _put(Rect r, Widget w, [Person? who]) => items.add(_Placed(r, w, who));

  /// A spouse's box, and where a tap on it leads (owner, 2026-12-26): a
  /// husband's card; for a daughter of the family, her father's, so that her
  /// own family opens (on her card she would only stand where her husband
  /// stood); for a wife from outside, what is written about her.
  Person? _parentOf(Person p) => g.byId(p.fatherId) ?? g.byId(p.motherId);

  void _putSpouse(Rect r, FamilyBranch b) {
    final box = _spouseCard(b);
    if (b.unclassified || card.mainIsFemale) return _put(r, box, b.spouse);
    _putWife(r, box, (marriage: b.marriage, record: b.spouse, name: b.shownSpouseName ?? ''));
  }

  /// The box of a wife or a mother, on either card, leading as [_putSpouse] says.
  void _putWife(Rect r, Widget box, WifeRef wife) {
    if (isFamilyDaughter(wife.record)) return _put(r, box, _parentOf(wife.record!));
    items.add(_Placed(r, box, null, wife));
  }

  /// One person on top (with the wife beside him when there is one), and the
  /// children below split into sons and daughters.
  void _couple() {
    final width = w;
    final b = card.branches.isEmpty ? null : card.branches.first;
    final h = _parentH;
    final cx = width / 2;
    Offset from;
    if (b != null && !b.unclassified) {
      const w = 170.0;
      final mainR = Rect.fromLTWH(width - w, 0, w, h);
      final wifeR = Rect.fromLTWH(0, 0, w, h);
      _put(mainR, _mainCard(), card.main);
      _putSpouse(wifeR, b);
      lines.add([Offset(wifeR.right, h / 2), Offset(mainR.left, h / 2)]);
      rings.add(Offset(cx, h / 2));
      // The children's line leaves from the rings between husband and wife.
      from = Offset(cx, h / 2 + 15);
    } else {
      // No wife recorded: the children hang straight from the father.
      const w = 236.0;
      _put(Rect.fromLTWH((width - w) / 2, 0, w, h), _mainCard(), card.main);
      from = Offset(cx, h);
    }
    height = h;
    if (b == null || b.childCount == 0) return;
    height = _kids(0, width, h + _drop * 1.6, from, b, wide: true);
  }

  /// Two wives side by side under the father, each with her children.
  void _twoColumns() {
    final width = w;
    const mainW = 230.0, gap = 10.0;
    final mainH = _parentH;
    _put(Rect.fromLTWH((width - mainW) / 2, 0, mainW, mainH), _mainCard(), card.main);
    final cw = (width - gap) / 2;
    final top = mainH + _drop * 1.8;
    final forkY = mainH + _drop * 0.9;
    var bottom = top;
    // Only one of the two has children (a wife with none, or the children
    // with no mother): they spread over the whole width, not half of it.
    final withKids = [for (final b in card.branches) if (b.childCount > 0) b];
    for (var i = 0; i < 2; i++) {
      final x0 = width - (i + 1) * cw - i * gap;
      final cx = x0 + cw / 2;
      lines.add([Offset(width / 2, mainH), Offset(width / 2, forkY), Offset(cx, forkY), Offset(cx, top)]);
      final b = card.branches[i];
      if (withKids.length == 1 && b.childCount > 0) {
        final r = _spouseRect(x0, cw, top);
        _putSpouse(r, b);
        bottom = math.max(bottom, _kids(0, width, r.bottom + _drop * 1.5, Offset(r.center.dx, r.bottom), b, wide: true));
      } else {
        bottom = math.max(bottom, _block(x0, cw, top, b));
      }
    }
    dots.add(Offset(width / 2, forkY));
    height = bottom;
  }

  /// Three wives or more: a gold spine down the middle, each wife with her
  /// children hanging off it, alternating sides so the page stays balanced.
  void _spine() {
    final width = w;
    const mainW = 236.0, gap = 22.0;
    final mainH = _parentH;
    _put(Rect.fromLTWH((width - mainW) / 2, 0, mainW, mainH), _mainCard(), card.main);
    final cw = (width - gap) / 2;
    final spineX = width / 2;
    final start = mainH + 26;
    var yRight = start, yLeft = start;
    var lastTick = start;
    // The wife with the most children, across the whole width at the bottom.
    final big = !_wideBranch
        ? null
        : (card.branches.where((b) => b.childCount >= 5).toList()
                ..sort((a, b) => b.childCount.compareTo(a.childCount)))
              .firstOrNull;
    for (final b in card.branches) {
      if (identical(b, big)) continue;
      final right = yRight <= yLeft;
      final x0 = right ? width - cw : 0.0;
      final y = right ? yRight : yLeft;
      final cardR = _spouseRect(x0, cw, y);
      final tickX = right ? cardR.left : cardR.right;
      lines.add([Offset(spineX, cardR.center.dy), Offset(tickX, cardR.center.dy)]);
      dots.add(Offset(spineX, cardR.center.dy));
      lastTick = math.max(lastTick, cardR.center.dy);
      final bottom = _block(x0, cw, y, b) + 16;
      if (right) {
        yRight = bottom;
      } else {
        yLeft = bottom;
      }
    }
    if (big != null) {
      final r = _spouseRect((width - cw) / 2, cw, math.max(yRight, yLeft));
      _putSpouse(r, big);
      lines.add([Offset(spineX, mainH), Offset(spineX, r.top)]);
      height = _kids(0, width, r.bottom + _drop * 1.5, Offset(r.center.dx, r.bottom), big, wide: true);
      return;
    }
    lines.add([Offset(spineX, mainH), Offset(spineX, lastTick)]);
    height = math.max(yRight, yLeft) - 16;
  }

  double get _spouseH => 80.0 * math.min(k, 1.3) * (_compact ? 0.68 : 1);

  Rect _spouseRect(double x0, double w, double y) =>
      Rect.fromLTWH(x0 + 3, y, w - 6, _spouseH);

  /// A wife's card and her children under it; returns the bottom.
  double _block(double x0, double w, double y, FamilyBranch b) {
    final r = _spouseRect(x0, w, y);
    _putSpouse(r, b);
    if (b.childCount == 0) return r.bottom;
    return _kids(x0, w, r.bottom + _drop * 1.5, Offset(r.center.dx, r.bottom), b);
  }

  /// The children of one branch below [from]: sons and daughters side by side
  /// (or one group alone), each under its own heading. Returns the bottom.
  double _kids(double x0, double w, double top, Offset from, FamilyBranch b, {bool wide = false}) {
    final groups = <(List<Person>, _Tone)>[
      if (b.sons.isNotEmpty) (b.sons, _son),
      if (b.daughters.isNotEmpty) (b.daughters, _daughter),
    ];
    final forkY = top - _drop * 0.7;
    if (groups.length == 1) {
      final n = groups.first.$1.length;
      final gw = wide && n >= 6 ? w : math.min(w, wide ? 230.0 : w);
      final gx = x0 + (w - gw) / 2;
      lines.add([from, Offset(from.dx, forkY), Offset(gx + gw / 2, forkY), Offset(gx + gw / 2, top)]);
      return _group(gx, gw, top, groups.first.$1, groups.first.$2);
    }
    const gap = 8.0;
    final gw = (w - gap) / 2;
    var bottom = top;
    lines.add([from, Offset(from.dx, forkY)]);
    for (var i = 0; i < 2; i++) {
      final gx = x0 + w - (i + 1) * gw - i * gap;
      final cx = gx + gw / 2;
      lines.add([Offset(from.dx, forkY), Offset(cx, forkY), Offset(cx, top)]);
      bottom = math.max(bottom, _group(gx, gw, top, groups[i].$1, groups[i].$2));
    }
    dots.add(Offset(from.dx, forkY));
    return bottom;
  }

  /// A heading and its children, each child joined to a gold rail.
  double _group(double x0, double w, double y, List<Person> kids, _Tone tone) {
    final pw = math.min(w - 4, 132.0);
    final pill = Rect.fromLTWH(x0 + (w - pw) / 2, y, pw, _pillH);
    _put(pill, _GroupPill(tone, kids.length));
    final n = kids.length;
    final cols = (w >= 300 && n >= 4) || (w >= 186 && n >= (_dense ? 4 : 7)) || (_dense && w >= 172 && n >= 6) ? 2 : 1;
    final top = pill.bottom + 14;
    final rows = (n / cols).ceil();
    double mid(int row) => top + row * (_chipH + _chipGap) + _chipH / 2;
    final lastMid = mid(rows - 1);
    if (cols == 1) {
      final railX = x0 + w - 9;
      final chipL = x0 + 2, chipR = railX - 12;
      lines.add([
        Offset(pill.center.dx, pill.bottom),
        Offset(pill.center.dx, pill.bottom + 7),
        Offset(railX, pill.bottom + 7),
        Offset(railX, lastMid),
      ]);
      for (var i = 0; i < n; i++) {
        final m = mid(i);
        lines.add([Offset(railX, m), Offset(chipR, m)]);
        _put(
          Rect.fromLTRB(chipL, m - _chipH / 2, chipR, m + _chipH / 2),
          _ChildChip(g.nameOf(kids[i]), _toneFor(kids[i], tone), deceased: !kids[i].isAlive),
          kids[i],
        );
      }
    } else {
      final railX = x0 + w / 2;
      lines.add([Offset(railX, pill.bottom), Offset(railX, lastMid)]);
      for (var i = 0; i < n; i++) {
        final m = mid(i ~/ 2);
        final right = i.isEven;
        final l = right ? railX + 12 : x0 + 2;
        final r = right ? x0 + w - 2 : railX - 12;
        lines.add([Offset(railX, m), Offset(right ? l : r, m)]);
        _put(
          Rect.fromLTRB(l, m - _chipH / 2, r, m + _chipH / 2),
          _ChildChip(g.nameOf(kids[i]), _toneFor(kids[i], tone), deceased: !kids[i].isAlive),
          kids[i],
        );
      }
    }
    return top + rows * (_chipH + _chipGap) - _chipGap;
  }
}

// ---------------------------------------------------------------------------
// Painters

Path _rounded(List<Offset> pts, double r) {
  final pts2 = <Offset>[pts.first];
  for (final p in pts.skip(1)) {
    if ((p - pts2.last).distance > 0.01) pts2.add(p);
  }
  final path = Path()..moveTo(pts2.first.dx, pts2.first.dy);
  for (var i = 1; i < pts2.length - 1; i++) {
    final a = pts2[i - 1], b = pts2[i], c = pts2[i + 1];
    final d1 = (b - a).distance, d2 = (c - b).distance;
    final rr = math.min(r, math.min(d1, d2) / 2);
    final p1 = b - (b - a) / d1 * rr;
    final p2 = b + (c - b) / d2 * rr;
    path.lineTo(p1.dx, p1.dy);
    path.quadraticBezierTo(b.dx, b.dy, p2.dx, p2.dy);
  }
  path.lineTo(pts2.last.dx, pts2.last.dy);
  return path;
}

class _LinkPainter extends CustomPainter {
  _LinkPainter(this.l);
  final _TreeLayout l;

  @override
  void paint(Canvas canvas, Size size) {
    final shadow = Paint()
      ..color = const Color(0x99000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6);
    final gold = Paint()
      ..color = _gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final shine = Paint()
      ..color = _goldLight.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeCap = StrokeCap.round;
    final paths = [for (final pts in l.lines) _rounded(pts, 10)];
    for (final p in paths) {
      canvas.drawPath(p.shift(const Offset(0, 2)), shadow);
    }
    for (final p in paths) {
      canvas.drawPath(p, gold);
    }
    for (final p in paths) {
      canvas.drawPath(p.shift(const Offset(-0.4, -0.6)), shine);
    }
    for (final d in l.dots) {
      canvas.drawCircle(d + const Offset(0, 1.5), 5, Paint()..color = const Color(0x88000000));
      canvas.drawCircle(
        d,
        4.6,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.4, -0.5),
            colors: [Color(0xFFFFF4C4), Color(0xFFB8861F)],
          ).createShader(Rect.fromCircle(center: d, radius: 4.6)),
      );
    }
    for (final c in l.rings) {
      // Two interlaced rings between husband and wife.
      canvas.drawCircle(c + const Offset(0, 2), 15, Paint()..color = const Color(0x99000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
      canvas.drawCircle(
        c,
        15,
        Paint()
          ..shader = const RadialGradient(colors: [Color(0xFF0F5A40), Color(0xFF04241A)])
              .createShader(Rect.fromCircle(center: c, radius: 15)),
      );
      canvas.drawCircle(c, 15, Paint()..color = _gold..style = PaintingStyle.stroke..strokeWidth = 1.8);
      final ring = Paint()
        ..color = _goldLight
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawCircle(c + const Offset(-3.6, 0), 5.6, ring);
      canvas.drawCircle(c + const Offset(3.6, 0), 5.6, ring);
    }
  }

  @override
  bool shouldRepaint(_LinkPainter old) => old.l != l;
}

class _FramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final outer = RRect.fromRectAndRadius(
      Rect.fromLTWH(10, 10, size.width - 20, size.height - 20),
      const Radius.circular(30),
    );
    final inner = outer.deflate(5);
    canvas.drawRRect(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _rim,
          stops: _rimStops,
        ).createShader(outer.outerRect),
    );
    canvas.drawRRect(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..color = _gold.withValues(alpha: 0.55),
    );
    // Small diamonds at the middle of each side.
    final dia = Paint()..color = _gold;
    for (final c in [
      Offset(size.width / 2, 10),
      Offset(size.width / 2, size.height - 10),
      Offset(10, size.height / 2),
      Offset(size.width - 10, size.height / 2),
    ]) {
      final p = Path()
        ..moveTo(c.dx, c.dy - 5)
        ..lineTo(c.dx + 5, c.dy)
        ..lineTo(c.dx, c.dy + 5)
        ..lineTo(c.dx - 5, c.dy)
        ..close();
      canvas.drawPath(p, dia);
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => false;
}

/// The legend's sample: a small box with the mourning ribbon across its corner.
class _MournSample extends StatelessWidget {
  const _MournSample();

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 13,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(4),
      border: Border.all(color: _gold, width: 1),
      gradient: const LinearGradient(colors: [Color(0xFF5E7F73), Color(0xFF2F4A40)]),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: const _MourningRibbon(reach: 9, thickness: 2.4),
    ),
  );
}
