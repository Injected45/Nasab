import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/family_card.dart';
import '../domain/genealogy.dart';
import '../state/family_store.dart';

/// Opens [WifeInfoScreen] for [wife].
void openWifeInfo(BuildContext context, WifeRef wife) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => WifeInfoScreen(wife: wife)));

/// What is written about a wife from outside the family, on a card the size of
/// the screen (owner, 2026-12-26: «الزوجة من خارج العائله يمكن ان نحعل عند
/// الضغط عليها يعرض البطاقة بحجم الشاشه بعرض ماكتب عنها وعن سيرتها»). It
/// opens from her box on the family card and the upward card, never from the
/// shared image, which still carries her name alone.
class WifeInfoScreen extends StatelessWidget {
  const WifeInfoScreen({super.key, required this.wife});
  final WifeRef wife;

  static const _gold = Color(0xFFE2B652);
  static const _goldLight = Color(0xFFFFF1B8);

  /// The lines «الاسم الرباعي: …» and «القبيلة: …» of [Marriage.composeInfo].
  static final _labelled = RegExp(r'^([^:\n]{2,20}):\s*(.+)$');

  @override
  Widget build(BuildContext context) {
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);
    final writer = context.select<FamilyStore, bool>((s) => s.role.canDirectEdit);
    // Read again from the tree: a note written since shows at once.
    final m = g.marriageById(wife.marriage?.id) ?? wife.marriage;
    final record = g.byId(m?.wifeId ?? wife.record?.id) ?? wife.record;
    final husband = g.byId(m?.husbandId);
    final name = (m?.wifeName ?? '').trim().isEmpty ? wife.name : m!.wifeName;
    // Both hold something only when an app older than [Marriage.wifeInfo] made her record.
    final info = [record?.bio, m?.wifeInfo].map((t) => (t ?? '').trim()).where((t) => t.isNotEmpty).join('\n');
    final kids = m == null ? 0 : g.childrenOfMarriage(m).length;
    final lines = info.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF05261B),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: _goldLight,
        elevation: 0,
        title: const Text('معلومات الزوجة'),
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: DecoratedBox(
            key: const Key('wife-info-card'),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF0E4A35), Color(0xFF07301F)],
              ),
              border: Border.all(color: _gold, width: 2),
              boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 14, offset: Offset(0, 6))],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              // No emblem here: on the cards it marks a daughter of the family.
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 28, 22, 28),
                children: [
                  if (husband != null)
                    Text(
                      'زوجة ${g.nameOf(husband)}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _gold, fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    name,
                    key: const Key('wife-info-name'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                      shadows: [Shadow(color: Color(0x99000000), blurRadius: 4, offset: Offset(0, 1.5))],
                    ),
                  ),
                  if (record != null || kids > 0) ...[
                    const SizedBox(height: 6),
                    Text(
                      [
                        if (record != null) record.isAlive ? 'على قيد الحياة' : 'متوفاة',
                        if (kids > 0) 'الأبناء منها: $kids',
                      ].join(' · '),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFCFE6DC), fontSize: 15),
                    ),
                  ],
                  const SizedBox(height: 18),
                  const _Ornament(),
                  const SizedBox(height: 18),
                  if (lines.isEmpty)
                    Text(
                      writer ? 'لم يُكتب عنها شيء بعد. يُكتب عنها من «تعديل الأسرة».' : 'لم يُكتب عنها شيء بعد.',
                      key: const Key('wife-info-empty'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFBFD8CD), fontSize: 17, height: 1.6),
                    )
                  else
                    for (final l in lines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: switch (_labelled.firstMatch(l)) {
                          final RegExpMatch hit => Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${hit[1]}: ',
                                  style: const TextStyle(color: _gold, fontWeight: FontWeight.w700),
                                ),
                                TextSpan(text: hit[2]),
                              ],
                            ),
                            style: const TextStyle(color: Colors.white, fontSize: 19, height: 1.6),
                          ),
                          _ => Text(l, style: const TextStyle(color: Colors.white, fontSize: 19, height: 1.6)),
                        },
                      ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A thin gold line with a diamond in its middle, between her name and her story.
class _Ornament extends StatelessWidget {
  const _Ornament();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Container(height: 1.2, color: WifeInfoScreen._gold.withValues(alpha: 0.6))),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 10),
        child: Icon(Icons.diamond_outlined, size: 16, color: WifeInfoScreen._gold),
      ),
      Expanded(child: Container(height: 1.2, color: WifeInfoScreen._gold.withValues(alpha: 0.6))),
    ],
  );
}
