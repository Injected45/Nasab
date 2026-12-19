import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../domain/genealogy.dart';
import '../domain/kinship.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/card_sharing.dart';
import '../widgets/common.dart';
import '../widgets/family_card_view.dart';
import '../widgets/logo.dart';
import 'family_card_screen.dart';

/// Whether [tie] may be shown as a card: never with a name above كعب on it,
/// whether chosen or only passed through (owner, 2026-12-19). The calculator
/// itself still answers for those names.
bool hasKinshipCard(Genealogy g, Person a, Person b, Relationship tie) =>
    a.id != b.id && ![a, b, tie.common, ...tie.pathA, ...tie.pathB].any((p) => g.isAboveKaab(p.id));

/// Opens one result of the kinship calculator as a card.
void openKinshipCard(BuildContext context, int a, int b, Relationship tie) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => KinshipCardScreen(a: a, b: b, tie: tie)),
  );
}

/// The result of the kinship calculator at the size of a phone screen, shared
/// as a 1320 × 2868 PNG the way the family card is (owner, 2026-12-19).
class KinshipCardScreen extends StatefulWidget {
  const KinshipCardScreen({super.key, required this.a, required this.b, required this.tie});

  /// The two persons, by id, so two people of one name are never confused.
  final int a;
  final int b;

  /// Which of their ties it was opened on (they may be related several ways).
  final Relationship tie;

  @override
  State<KinshipCardScreen> createState() => _KinshipCardScreenState();
}

class _KinshipCardScreenState extends State<KinshipCardScreen> {
  final _shareButton = GlobalKey();
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The emblem must be decoded before the card is turned into an image.
    precacheImage(const AssetImage(NasabLogo.asset), context);
  }

  /// The same tie in the tree as it is now: it may have changed since (a sync,
  /// an edit made from a name on the card). The closest one when it is gone.
  Relationship? _tie(Genealogy g, Person a, Person b) {
    String women(Relationship r) => r.viaWomen.map((w) => w.id).join(',');
    bool same(Relationship r) =>
        r.marriage == widget.tie.marriage &&
        r.common.id == widget.tie.common.id &&
        r.stepsA == widget.tie.stepsA &&
        r.stepsB == widget.tie.stepsB &&
        women(r) == women(widget.tie);
    final ties = g.kinshipReport(a.id, b.id).relations.where((r) => hasKinshipCard(g, a, b, r));
    return ties.where(same).firstOrNull ?? ties.firstOrNull;
  }

  Future<void> _share(KinshipCardView card) async {
    setState(() => _busy = true);
    await shareCard(
      context,
      png: () => cardPng(context, card),
      fileName: 'nasab-kinship-${widget.a}-${widget.b}.png',
      button: _shareButton,
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);
    final a = g.byId(widget.a), b = g.byId(widget.b);
    final tie = a == null || b == null ? null : _tie(g, a, b);
    if (a == null || b == null || tie == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: EmptyHint(
            a == null || b == null
                ? 'هذا السجل لم يعد موجوداً (ربما تم دمجه).'
                : g.kinshipReport(a.id, b.id).relations.isEmpty
                ? 'لا توجد صلة نسب بينهما في الأسماء المسجَّلة حاليًا.'
                : 'لا بطاقة لصلة فيها اسم فوق كعب.',
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.emerald950,
      appBar: AppBar(backgroundColor: AppColors.emerald950, title: const Text('بطاقة القرابة')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: CardStage(
                builder: (height) => KinshipCardView(
                  relation: tie,
                  a: a,
                  b: b,
                  genealogy: g,
                  height: height,
                  onOpen: (p) {
                    if (!_busy) openFamilyCard(context, p.id);
                  },
                ),
              ),
            ),
            CardShareBar(
              button: _shareButton,
              busy: _busy,
              // The image: its fixed size, and no links.
              onShare: () => _share(KinshipCardView(relation: tie, a: a, b: b, genealogy: g)),
            ),
          ],
        ),
      ),
    );
  }
}
