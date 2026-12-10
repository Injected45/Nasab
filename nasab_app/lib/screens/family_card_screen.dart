import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/family_card.dart';
import '../domain/genealogy.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/family_card_view.dart';
import '../widgets/logo.dart';
import 'family_edit_screen.dart';

final _goldOutline = OutlinedButton.styleFrom(
  foregroundColor: AppColors.gold500,
  side: const BorderSide(color: AppColors.gold500),
);

/// A card (the family card, or the upward card when [up] is given) as PNG
/// bytes at its fixed size (1320 × 2868), whatever shape the screen gave it:
/// drawn once, off screen, from the same widget.
Future<Uint8List> familyCardPng(BuildContext context, FamilyCard card, Genealogy g, {AncestryCard? up}) async {
  final key = GlobalKey();
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      left: -10000,
      top: 0,
      child: RepaintBoundary(
        key: key,
        child: up != null ? AncestryCardView(card: up, genealogy: g) : FamilyCardView(card: card, genealogy: g),
      ),
    ),
  );
  Overlay.of(context).insert(entry);
  try {
    await WidgetsBinding.instance.endOfFrame;
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: FamilyCardView.pixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    entry.remove();
  }
}

/// [up] and [bare] open it on the upward card (with or without details), the
/// way the card it was opened from was showing.
void openFamilyCard(BuildContext context, int personId, {bool up = false, bool bare = false}) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => FamilyCardScreen(personId: personId, up: up, bare: bare)),
  );
}

/// Shows the family card of one person (by id, so two people with the same
/// name are never confused) and shares it as a 1320 × 2868 PNG.
class FamilyCardScreen extends StatefulWidget {
  const FamilyCardScreen({super.key, required this.personId, this.up = false, this.bare = false});
  final int personId;

  /// Opened on the upward card (when the person has one), with or without details.
  final bool up;
  final bool bare;

  @override
  State<FamilyCardScreen> createState() => _FamilyCardScreenState();
}

class _FamilyCardScreenState extends State<FamilyCardScreen> {
  final _shareButton = GlobalKey();
  bool _busy = false;

  /// The upward card (owner, 2026-12-10): the person's line up to برعاص.
  late bool _up = widget.up;

  /// The upward card as the line alone, without brothers or mother.
  late bool _bare = widget.bare;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The emblem must be decoded before the card is turned into an image.
    precacheImage(const AssetImage(NasabLogo.asset), context);
  }

  Future<void> _share(FamilyCard card, Genealogy g, AncestryCard? up) async {
    setState(() => _busy = true);
    try {
      final bytes = await familyCardPng(context, card, g, up: up);
      final name = 'nasab-family-${widget.personId}.png';
      final box = _shareButton.currentContext?.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'image/png', name: name)],
          fileNameOverrides: [name],
          sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (mounted) showToast(context, 'تعذّرت مشاركة الصورة. حاول مرة أخرى.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A name tapped on the card: his own card, as if opened from outside,
  /// shown the same way (owner, 2026-12-10: «أتحرك بين البطاقات وبين الأسر من
  /// داخل البطاقات بدون الخروج لواجهة التطبيق»). Back returns to this one.
  void _open(Person p) {
    if (_busy || p.id == widget.personId) return;
    openFamilyCard(context, p.id, up: _up, bare: _bare);
  }

  Future<void> _chooseAlive(FamilyCard card, Genealogy g) async {
    final changes = await showModalBottomSheet<Map<int, bool>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AliveSheet(card: card, genealogy: g),
    );
    if (changes == null || changes.isEmpty || !mounted) return;
    final r = await context.read<FamilyStore>().setAlive(changes);
    if (mounted) showToast(context, r.message);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final g = store.genealogy;
    final p = g.byId(widget.personId);
    if (p == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: EmptyHint('هذا السجل لم يعد موجوداً (ربما تم دمجه).')),
      );
    }
    final card = FamilyCard.of(g, p);
    // Only a descendant of برعاص has the upward card.
    final ancestry = AncestryCard.of(g, p);
    final up = !_up || ancestry == null ? null : (_bare ? ancestry.bare : ancestry);
    final editor = store.role.canDirectEdit;
    final choosable = editor && card.people.any((x) => LivingBranches.canChoose(g, x.id));
    return Scaffold(
      backgroundColor: AppColors.emerald950,
      appBar: AppBar(
        backgroundColor: AppColors.emerald950,
        title: Text(up != null ? 'بطاقة النسب' : 'بطاقة الأسرة'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Down: his wives and children. Up: his line to برعاص.
            if (ancestry != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: SegmentedButton<bool>(
                  key: const Key('card-direction'),
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    foregroundColor: AppColors.gold400,
                    selectedForegroundColor: AppColors.emerald950,
                    selectedBackgroundColor: AppColors.gold500,
                    side: const BorderSide(color: AppColors.gold500),
                  ),
                  segments: [
                    const ButtonSegment(value: false, icon: Icon(Icons.south_rounded), label: Text('الأسرة')),
                    ButtonSegment(
                      value: true,
                      icon: const Icon(Icons.north_rounded),
                      label: Text(ancestry.toProphet ? 'النسب إلى رسول الله $kSalla' : 'النسب إلى برعاص'),
                    ),
                  ],
                  selected: {_up},
                  onSelectionChanged: _busy ? null : (s) => setState(() => _up = s.first),
                ),
              ),
            // Up: with the brothers and the mother, or the names of the line alone.
            if (up != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: SegmentedButton<bool>(
                  key: const Key('ancestry-detail'),
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppColors.gold400,
                    selectedForegroundColor: AppColors.emerald950,
                    selectedBackgroundColor: AppColors.gold500,
                    side: const BorderSide(color: AppColors.gold500),
                  ),
                  segments: const [
                    ButtonSegment(value: false, icon: Icon(Icons.account_tree_rounded), label: Text('بالتفاصيل')),
                    ButtonSegment(value: true, icon: Icon(Icons.linear_scale_rounded), label: Text('بدون تفاصيل')),
                  ],
                  selected: {_bare},
                  onSelectionChanged: _busy ? null : (s) => setState(() => _bare = s.first),
                ),
              ),
            // The card takes the screen's proportions, so its frame reaches the
            // edges of the phone and the tree uses the room (any phone width).
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 4, 0, 6),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final height = (FamilyCardView.size.width * box.maxHeight / box.maxWidth)
                        .clamp(FamilyCardView.minHeight, FamilyCardView.maxHeight);
                    return Center(
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: up != null
                            ? AncestryCardView(card: up, genealogy: g, height: height, onOpen: _open)
                            : FamilyCardView(card: card, genealogy: g, height: height, onOpen: _open),
                      ),
                    );
                  },
                ),
              ),
            ),
            const Text(
              'اضغط أي اسم في البطاقة لتفتح بطاقته',
              style: TextStyle(fontSize: 12, color: AppColors.gold400),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: _shareButton,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.gold500,
                    foregroundColor: AppColors.emerald950,
                  ),
                  onPressed: _busy ? null : () => _share(card, g, up),
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.share_rounded),
                  label: const Text('مشاركة الصورة'),
                ),
              ),
            ),
            if (choosable || editor)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    if (choosable)
                      Expanded(
                        child: OutlinedButton.icon(
                          style: _goldOutline,
                          onPressed: _busy ? null : () => _chooseAlive(card, g),
                          icon: const Icon(Icons.how_to_reg_rounded),
                          label: const FittedBox(child: Text('تعيين الأحياء والمتوفين')),
                        ),
                      ),
                    if (choosable && editor) const SizedBox(width: 10),
                    // Add or delete a son or daughter, or add a wife, anywhere in
                    // the tree (owner, 2026-12-07).
                    if (editor)
                      Expanded(
                        child: OutlinedButton.icon(
                          style: _goldOutline,
                          onPressed: _busy ? null : () => openFamilyEdit(context, p.id),
                          icon: const Icon(Icons.edit_rounded),
                          label: const FittedBox(child: Text('تعديل الأسرة')),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The alive/deceased choice for the people on one card. Only those
/// [LivingBranches] allows can be changed; the rest are listed as fixed so
/// nobody wonders where they went. Pops the changed entries (id → alive).
class AliveSheet extends StatefulWidget {
  const AliveSheet({super.key, required this.card, required this.genealogy});
  final FamilyCard card;
  final Genealogy genealogy;

  @override
  State<AliveSheet> createState() => _AliveSheetState();
}

class _AliveSheetState extends State<AliveSheet> {
  late final Map<int, bool> _alive = {for (final p in widget.card.people) p.id: p.isAlive};

  String _role(Person p) {
    final card = widget.card;
    if (p.id == card.main.id) return card.mainIsFemale ? 'الأم' : 'الأب';
    for (final b in card.branches) {
      if (b.spouse?.id == p.id) return card.mainIsFemale ? 'الزوج' : 'الزوجة';
    }
    return p.gender == Gender.female ? 'بنت' : 'ابن';
  }

  Map<int, bool> get _changes => {
        for (final p in widget.card.people)
          if (_alive[p.id] != p.isAlive) p.id: _alive[p.id]!,
      };

  @override
  Widget build(BuildContext context) {
    final g = widget.genealogy;
    final people = widget.card.people;
    final open = people.where((p) => LivingBranches.canChoose(g, p.id)).toList();
    final fixed = people.where((p) => !LivingBranches.canChoose(g, p.id)).toList();
    final n = _changes.length;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                'الأحياء والمتوفون',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'الشريط الأسود على البطاقة يتبع هذا الاختيار. مَن قبل الشوبكي وعبدالمولى عبدالمولى متوفون ثابتاً.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Colors.black54),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in open)
                    SwitchListTile(
                      key: ValueKey('alive-${p.id}'),
                      value: _alive[p.id]!,
                      onChanged: (v) => setState(() => _alive[p.id] = v),
                      title: Text(p.firstName),
                      subtitle: Text(
                        '${_role(p)} · ${_alive[p.id]! ? 'حيّ' : 'متوفى'}',
                        style: TextStyle(
                          color: _alive[p.id]! ? AppColors.emerald900 : Colors.black87,
                          fontWeight: _alive[p.id] != p.isAlive ? FontWeight.w700 : null,
                        ),
                      ),
                    ),
                  for (final p in fixed)
                    ListTile(
                      key: ValueKey('fixed-${p.id}'),
                      enabled: false,
                      title: Text(p.firstName),
                      subtitle: Text('${_role(p)} · ${p.isAlive ? 'حيّ' : 'متوفى'} (ثابت)'),
                      trailing: const Icon(Icons.lock_outline_rounded),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: n == 0 ? null : () => Navigator.pop(context, _changes),
                  child: Text(n == 0 ? 'لا تغييرات' : 'حفظ ($n)'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}