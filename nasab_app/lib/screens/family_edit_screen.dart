import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/api_exception.dart';
import '../domain/arabic_normalizer.dart';
import '../domain/family_card.dart';
import '../models/app_role.dart';
import '../models/marriage.dart';
import '../models/person.dart';
import '../models/stage.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/delete_person_dialog.dart';
import '../widgets/digits.dart';
import '../widgets/text_editing.dart';
import '../widgets/person_picker.dart';
import 'person_detail_screen.dart';
import 'person_form_screen.dart';

void openFamilyEdit(BuildContext context, int personId) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => FamilyEditScreen(personId: personId)),
  );
}

/// One family on one screen (owner's order, 2026-12-07: «أي أب أسرة أستطيع أن
/// أضيف له ابناً أو بنتاً أو ألغي ولداً أو بنتاً … بسلاسة»): each wife with her
/// children, «+ ابن» and «+ بنت» under her, a wife added with the same dialog
/// as the person form, a child's name corrected in place, and a child deleted
/// with his or her branch (the super admin only, as on the person page) or moved
/// with it to another mother. Any family in the tree, for the roles that edit
/// directly. Adding never moves the selected person.
///
/// A member opens it for a family of his branch (owner, 2026-12-23), from
/// «بطاقة الأسرة» or from «اقتراح تعديل»: he adds a son, a daughter or a wife
/// and corrects their names («اظافة وتعديل اسم ابن … بنت … زوجته او زوجة
/// ثانية»). It is sent for the administration to approve, and shows in the tree
/// once approved. Moving, deleting and what is written about a wife stay with
/// those who write directly.
class FamilyEditScreen extends StatelessWidget {
  const FamilyEditScreen({super.key, required this.personId});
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
    final card = FamilyCard.of(g, p);
    final branches = <FamilyBranch?>[...card.branches];
    // Nobody recorded yet (no spouse, no child): still a place to add the
    // forgotten children, under him (or her) alone.
    if (branches.isEmpty) branches.add(null);
    final proposer = !store.role.canDirectEdit;
    return Scaffold(
      appBar: AppBar(title: Text(proposer ? 'اقتراح تعديل أسرة ${g.nameOf(p)}' : 'تعديل أسرة ${g.nameOf(p)}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Text(
            proposer
                ? 'أضف ابناً أو بنتاً تحت أمّه، أو أضف زوجة، أو صحّح اسماً. يُرسل للإدارة، ويظهر في الشجرة بعد اعتماده.'
                : store.role == AppRole.superAdmin
                ? 'أضف ابناً أو بنتاً تحت أمّه، أو أضف زوجة. حذف الابن أو البنت يحذف ذريته معه.'
                : 'أضف ابناً أو بنتاً تحت أمّه، أو أضف زوجة. الحذف للإدارة العليا فقط.',
            style: const TextStyle(color: AppColors.ink700),
          ),
          if (!proposer && !card.mainIsFemale && branches.any((b) => b?.marriage != null))
            const Text('اضغط اسم الزوجة لتظهر معلوماتها.', style: TextStyle(color: AppColors.ink700)),
          if (branches.any((b) => (b?.childCount ?? 0) > 0))
            Wrap(
              spacing: 16,
              children: [
                _legend(_renameIcon, AppColors.ink700, 'تصحيح الاسم'),
                if (!proposer && !card.mainIsFemale) _legend(_moveIcon, AppColors.emerald700, 'نقل مع كامل الذرية إلى أم أخرى'),
              ],
            ),
          const SizedBox(height: 12),
          for (final b in branches) ...[
            _BranchSection(
              key: ValueKey('branch-${b?.marriage?.id}'),
              card: card,
              branch: b,
              onMove: (kids, {choose = false}) => _moveToMother(context, p, kids, choose: choose),
            ),
            const SizedBox(height: 12),
          ],
          if (!card.mainIsFemale)
            OutlinedButton.icon(
              key: const Key('add-wife'),
              onPressed: () => _addWife(context, p),
              icon: const Icon(Icons.add_rounded),
              label: const Text('إضافة زوجة'),
            ),
        ],
      ),
    );
  }

  /// What a button beside a name does. Not icons inside one sentence: Flutter
  /// puts two of them in each other's place on an Arabic line.
  static Widget _legend(IconData icon, Color color, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 18, color: color),
      const SizedBox(width: 6),
      Flexible(child: Text(text, style: const TextStyle(color: AppColors.ink700))),
    ],
  );

  Future<void> _addWife(BuildContext context, Person husband) async {
    final store = context.read<FamilyStore>();
    final batn = await showDialog<NewWife>(
      context: context,
      builder: (_) => const BatnDialog(),
    );
    if (batn == null || batn.name.isEmpty || !context.mounted) return;
    // A member's goes for approval.
    final r = await store.addWife(
      husbandId: husband.id,
      wifeName: batn.name,
      originType: batn.inside ? Marriage.insideLabel : Marriage.outsideLabel,
      wifeId: batn.wifeId,
      wifeInfo: batn.info,
    );
    if (context.mounted) showToast(context, r.message);
  }

  /// Moves [kids] of [father] to their mother: another wife of his, or a new one
  /// added first (owner, 2026-12-19: «أغيّر الأصل بكامل فروعه إلى الأم الجديدة
  /// بدل ما نحذف القديم كله ونكتب من جديد»). Whoever is under them goes along.
  /// [choose]: several with no mother yet, and the user ticks which are hers.
  /// Done from the page and not from their section, which is gone once empty.
  Future<void> _moveToMother(BuildContext context, Person father, List<Person> kids, {required bool choose}) async {
    final store = context.read<FamilyStore>();
    final g = store.genealogy;
    final wives = g.marriagesOf(father.id);
    final pick = await showDialog<({int? wife, List<int> kids})>(
      context: context,
      builder: (_) => choose
          ? _AssignMotherDialog(wives: wives, kids: kids)
          : _AssignMotherDialog(
              wives: [for (final m in wives) if (m.id != kids.single.marriageId) m],
              kids: kids,
              moving: (name: g.nameOf(kids.single), descendants: g.descendantCount(kids.single.id)),
            ),
    );
    if (pick == null || !context.mounted) return;
    var marriageId = pick.wife;
    if (marriageId == null) {
      final batn = await showDialog<NewWife>(
        context: context,
        builder: (_) => const BatnDialog(),
      );
      if (batn == null || batn.name.isEmpty || !context.mounted) return;
      try {
        final m = await store.addMarriage(
          husbandId: father.id,
          wifeName: batn.name,
          originType: batn.inside ? Marriage.insideLabel : Marriage.outsideLabel,
          wifeId: batn.wifeId,
          wifeInfo: batn.info,
        );
        marriageId = m.id;
      } on ApiException catch (e) {
        if (context.mounted) showToast(context, e.message);
        return;
      }
    }
    final chosen = [for (final k in kids) if (pick.kids.contains(k.id)) k];
    final r = await store.assignToMarriage(chosen, marriageId);
    if (!context.mounted) return;
    showToast(context, r.message);
    // Only the super admin may fold one record into another.
    if (store.role != AppRole.superAdmin) return;
    for (final k in chosen) {
      final moved = store.genealogy.byId(k.id);
      if (moved == null || moved.marriageId != store.genealogy.marriageById(marriageId)?.id) continue;
      await _askAboutCopy(context, store, moved);
      if (!context.mounted) return;
    }
  }

  /// The mother may already have an empty record of the moved child's name, typed
  /// for him before he could be moved: asked about, never assumed.
  Future<void> _askAboutCopy(BuildContext context, FamilyStore store, Person p) async {
    final g = store.genealogy;
    final copy = store.emptyCopyOf(p);
    if (copy == null) return;
    final n = g.descendantCount(p.id);
    final mother = g.marriageById(p.marriageId)!.wifeName;
    final same = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('«${p.firstName}» مكتوب مرتين'),
        content: Text(
          'عند «$mother» سجلّان باسم «${p.firstName}»: الذي نقلته الآن${n == 0 ? '' : ' ومعه ذريته ($n)'}، '
          'وآخر فارغ بلا ذرية ولا بيانات.\n\nهل هما الشخص نفسه؟ عند الدمج يزول الفارغ ويبقى الذي نقلته كما هو.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('لا، شخصان مختلفان')),
          FilledButton(
            key: ValueKey('merge-copy-${copy.id}'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('نعم، ادمجهما'),
          ),
        ],
      ),
    );
    if (same != true || !context.mounted) return;
    final r = await store.mergePersons(copy.id, p.id);
    if (context.mounted) showToast(context, r.message);
  }
}

const _moveIcon = Icons.swap_horiz_rounded;
const _renameIcon = Icons.edit_rounded;

/// One wife (or husband, for a woman) with her children and the two add
/// buttons; [branch] null is the empty family of a person with nobody yet.
class _BranchSection extends StatefulWidget {
  const _BranchSection({super.key, required this.card, required this.branch, required this.onMove});
  final FamilyCard card;
  final FamilyBranch? branch;

  /// Asks for another mother of these children and moves them to her.
  final void Function(List<Person> kids, {bool choose}) onMove;

  @override
  State<_BranchSection> createState() => _BranchSectionState();
}

class _BranchSectionState extends State<_BranchSection> {
  FamilyCard get card => widget.card;
  FamilyBranch? get branch => widget.branch;

  /// What is written about the wife stays out of sight until her name is
  /// tapped (owner, 2026-12-19), each time the page is opened.
  bool _notesOpen = false;

  String get _title {
    final b = branch;
    if (b == null) return card.mainIsFemale ? 'أبناؤها' : 'أبناؤه';
    if (b.unclassified) return FamilyCard.unclassifiedTitle;
    return '${card.mainIsFemale ? 'الزوج' : 'الزوجة'}: ${b.spouseName}';
  }

  /// The father the new child is recorded under: the man himself, or, for a
  /// woman, the husband of that marriage (the server refuses a child under a
  /// linked wife alone); a woman with no husband in the tree is the parent
  /// herself (the store records her as the mother).
  int get _fatherId => card.mainIsFemale ? (branch?.marriage?.husbandId ?? card.main.id) : card.main.id;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final g = store.genealogy;
    final admin = store.role == AppRole.superAdmin;
    // A member adds and renames here, for approval; nothing else.
    final proposer = !store.role.canDirectEdit;
    final kids = [...?branch?.sons, ...?branch?.daughters];
    final m = branch?.marriage;
    final wife = card.mainIsFemale ? null : m;
    return SectionCard(
      title: _title,
      icon: Icons.family_restroom_rounded,
      titleOpen: _notesOpen,
      onTitleTap: wife == null || proposer ? null : () => setState(() => _notesOpen = !_notesOpen),
      trailing: wife == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: ValueKey('wife-rename-${wife.id}'),
                  tooltip: 'تعديل اسم الزوجة',
                  icon: const Icon(_renameIcon),
                  onPressed: () => _renameWife(context, wife),
                ),
                // Only a wife with no children (owner, 2026-12-26).
                if (admin && kids.isEmpty)
                  IconButton(
                    key: ValueKey('wife-delete-${wife.id}'),
                    tooltip: 'حذف الزوجة',
                    icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                    onPressed: () => _deleteWife(context, wife),
                  ),
              ],
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wife != null && _notesOpen) _WifeNotes(marriage: wife),
          if (wife != null && !proposer) _WifeStatus(marriage: wife),
          if (!proposer && !card.mainIsFemale && (branch?.unclassified ?? false) && kids.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: FilledButton.tonalIcon(
                key: const Key('assign-mother'),
                onPressed: () => widget.onMove(kids, choose: true),
                icon: const Icon(Icons.woman_rounded),
                label: const Text('تحديد أمّ هؤلاء الأبناء'),
              ),
            ),
          if (kids.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('لا أبناء مسجّلون بعد.', style: TextStyle(color: AppColors.ink500)),
            ),
          for (final k in kids)
            ListTile(
              key: ValueKey('child-${k.id}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                k.gender == Gender.female ? Icons.female_rounded : Icons.male_rounded,
                color: k.gender == Gender.female ? const Color(0xFFB0476E) : const Color(0xFF2F5FA8),
              ),
              title: Text(k.firstName),
              subtitle: Text(
                '${k.gender == Gender.female ? 'بنت' : 'ابن'} · ${k.isAlive ? 'حيّ' : 'متوفى'}'
                '${g.descendantCount(k.id) == 0 ? '' : ' · الذرية: ${g.descendantCount(k.id)}'}',
              ),
              onTap: () => openPerson(context, k.id),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: ValueKey('rename-${k.id}'),
                    style: _rowButton,
                    tooltip: 'تعديل الاسم',
                    icon: const Icon(_renameIcon, color: AppColors.ink700),
                    onPressed: () => _renameChild(context, k),
                  ),
                  if (!proposer && !card.mainIsFemale)
                    IconButton(
                      key: ValueKey('move-${k.id}'),
                      style: _rowButton,
                      tooltip: 'نقل إلى أم أخرى',
                      icon: const Icon(_moveIcon, color: AppColors.emerald700),
                      onPressed: () => widget.onMove([k]),
                    ),
                  if (admin)
                    IconButton(
                      key: ValueKey('delete-${k.id}'),
                      style: _rowButton,
                      tooltip: 'حذف',
                      icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                      onPressed: () => _delete(context, k),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _add(context, Gender.male),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('ابن'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _add(context, Gender.female),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('بنت'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _add(BuildContext context, Gender gender) async {
    final store = context.read<FamilyStore>();
    final g = store.genealogy;
    final fatherId = _fatherId;
    // Outside the lines of الشوبكي and عبدالمولى everyone is deceased, fixed:
    // a child added there is recorded deceased, with no switch.
    final choosable = LivingBranches.canChoose(g, fatherId);
    final siblings = g.kidsOf(card.main).map((k) => k.firstName).toList();
    final r = await showDialog<({String name, bool alive})>(
      context: context,
      builder: (_) => AddChildDialog(gender: gender, choosable: choosable, siblings: siblings),
    );
    if (r == null || !context.mounted) return;
    final result = await store.addPerson(
      Person(
        id: 0,
        firstName: r.name,
        gender: gender,
        isAlive: choosable && r.alive,
        fatherId: fatherId,
        marriageId: branch?.marriage?.id,
        // the same as a person added from the full form
        verification: Verification.documented,
        verificationSource: 'إضافة عبر التطبيق',
        stage: g.byId(fatherId)?.stage ?? kFirstStage,
      ),
      selectNew: false,
    );
    if (context.mounted) showToast(context, result.message);
  }

  /// Three buttons stand beside a name: a little narrower than usual, so that
  /// the name keeps its line on a small phone.
  static final _rowButton = IconButton.styleFrom(
    minimumSize: const Size(40, 48),
    padding: EdgeInsets.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );

  Future<void> _renameChild(BuildContext context, Person k) async {
    final store = context.read<FamilyStore>();
    final female = k.gender == Gender.female;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        title: female ? 'تعديل اسم البنت' : 'تعديل اسم الابن',
        label: female ? 'اسم البنت' : 'اسم الابن',
        initial: k.firstName,
        limit: 80,
        siblings: [for (final s in store.genealogy.kidsOf(card.main)) if (s.id != k.id) s.firstName],
      ),
    );
    if (name == null || !context.mounted) return;
    final r = await store.renamePerson(k, name);
    if (context.mounted) showToast(context, r.message);
  }

  Future<void> _renameWife(BuildContext context, Marriage m) async {
    final store = context.read<FamilyStore>();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(title: 'تعديل اسم الزوجة', label: 'اسم الزوجة', initial: m.wifeName, limit: 150),
    );
    if (name == null || !context.mounted) return;
    final r = await store.renameWife(m, name);
    if (context.mounted) showToast(context, r.message);
  }

  Future<void> _deleteWife(BuildContext context, Marriage m) async {
    final store = context.read<FamilyStore>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('حذف الزوجة «${m.wifeName}»؟'),
        content: Text(
          store.wifeRecordGoes(m)
              ? 'ستُحذف هذه الزوجة من الأسرة، ومعها سجلها، نهائياً. لا يمكن التراجع.'
              : 'ستُحذف هذه الزوجة من الأسرة نهائياً. لا يمكن التراجع.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
          FilledButton(
            key: const Key('wife-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final r = await store.deleteWife(m);
    if (context.mounted) showToast(context, r.message);
  }

  Future<void> _delete(BuildContext context, Person k) async {
    final store = context.read<FamilyStore>();
    if (!await confirmDeletePerson(context, store, k) || !context.mounted) return;
    final result = await store.deletePerson(k.id);
    if (context.mounted) showToast(context, result.message);
  }
}

/// What to say when a brother or sister already has the name typed.
String? _twinWarning(String text, List<String> siblings) {
  final typed = normalizeArabic(text.trim());
  final twin = typed.isEmpty ? null : siblings.where((s) => normalizeArabic(s) == typed).firstOrNull;
  return twin == null ? null : 'يوجد بين الأبناء «$twin». تأكد أنه ليس الشخص نفسه.';
}

/// The name of the new son or daughter and, inside the two lines, whether he
/// or she is alive. Warns (does not refuse) when a sibling has the same name.
class AddChildDialog extends StatefulWidget {
  const AddChildDialog({super.key, required this.gender, required this.choosable, required this.siblings});
  final Gender gender;
  final bool choosable;
  final List<String> siblings;

  @override
  State<AddChildDialog> createState() => _AddChildDialogState();
}

class _AddChildDialogState extends State<AddChildDialog> {
  final _name = TextEditingController();
  bool _alive = true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final female = widget.gender == Gender.female;
    return AlertDialog(
      title: Text(female ? 'إضافة بنت' : 'إضافة ابن'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            selectionWidthStyle: kTightSelection,
            contextMenuBuilder: editMenu,
            selectAllOnFocus: false,
            key: const Key('child-name'),
            autofocus: true,
            inputFormatters: kWesternDigits,
            controller: _name,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: female ? 'اسم البنت' : 'اسم الابن',
              helperText: _twinWarning(_name.text, widget.siblings),
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 8),
          if (widget.choosable)
            SwitchListTile(
              key: const Key('child-alive'),
              contentPadding: EdgeInsets.zero,
              value: _alive,
              onChanged: (v) => setState(() => _alive = v),
              title: Text(_alive ? 'على قيد الحياة' : 'متوفى'),
            )
          else
            const Text(
              'يُسجَّل متوفى: مَن قبل الشوبكي وعبدالمولى عبدالمولى متوفون ثابتاً.',
              style: TextStyle(color: AppColors.ink500, fontSize: 13),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : () => Navigator.pop(context, (name: _name.text.trim(), alive: _alive)),
          child: const Text('إضافة'),
        ),
      ],
    );
  }
}

/// The wife's alive/deceased status inside her section (owner, 2026-12-10:
/// «أي زوجة تظهر في تعديل الأسرة مع إمكانية التعديل متوفية أو حية»): every wife
/// has «حيّة / متوفاة». A wife with her own record changes it directly; a wife
/// known by name only is given a record of her own with the status chosen
/// (super admin), or linked to her record in the tree. Above the lines of
/// الشوبكي and عبدالمولى everyone is deceased, fixed: «حيّة» is disabled there.
class _WifeStatus extends StatelessWidget {
  const _WifeStatus({required this.marriage});
  final Marriage marriage;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final g = store.genealogy;
    final wife = g.byId(marriage.wifeId);
    // Her record lies outside what this account sees: it is not his to change.
    if (marriage.wifeId != null && wife == null) return const SizedBox.shrink();
    final admin = store.role == AppRole.superAdmin;
    const note = TextStyle(color: AppColors.ink500, fontSize: 13);
    // Her status follows the lines: inside الشوبكي and عبدالمولى it is chosen,
    // above them everyone is deceased, fixed.
    final choosable = wife != null
        ? LivingBranches.canChoose(g, wife.id)
        : LivingBranches.canChoose(g, marriage.husbandId);
    // A wife known by name only has no status yet: choosing one gives her a
    // record of her own (super admin: a record with no parent), linked here.
    final canSet = wife != null || admin;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text('حالة الزوجة:', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: 10),
              Expanded(
                child: SegmentedButton<bool>(
                  key: ValueKey('wife-status-${marriage.id}'),
                  showSelectedIcon: false,
                  emptySelectionAllowed: true,
                  segments: [
                    ButtonSegment(value: true, label: const Text('حيّة'), enabled: choosable),
                    const ButtonSegment(value: false, label: Text('متوفاة')),
                  ],
                  selected: wife == null ? const {} : {wife.isAlive},
                  onSelectionChanged: !canSet
                      ? null
                      : (s) async {
                          if (s.isEmpty) return;
                          final r = wife != null
                              ? await store.setAlive({wife.id: s.first})
                              : await store.createWifeRecord(marriage, alive: s.first);
                          if (context.mounted) showToast(context, r.message);
                        },
                ),
              ),
            ],
          ),
          if (wife == null && !admin)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('حالتها غير مسجّلة بعد؛ تسجيلها للإدارة العليا.', style: note),
            ),
          if (!choosable)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('مَن قبل الشوبكي وعبدالمولى عبدالمولى متوفون ثابتاً.', style: note),
            ),
          if (wife == null && marriage.inside)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: ValueKey('wife-link-${marriage.id}'),
                onPressed: () => _link(context),
                icon: const Icon(Icons.link_rounded),
                label: const Text('لها سجل في الشجرة؟ اربطها به'),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _link(BuildContext context) async {
    final store = context.read<FamilyStore>();
    final id = await pickPerson(
      context,
      persons: [for (final p in store.persons) if (p.gender == Gender.female) p],
      title: 'اختر «${marriage.wifeName}» من الشجرة',
    );
    if (id == null || !context.mounted) return;
    final r = await store.linkWife(marriage, id);
    if (context.mounted) showToast(context, r.message);
  }
}

/// Children recorded with no mother (owner, 2026-12-10: «أي فرع لا يوجد فيه
/// زوجة … إظهار الزوجة»): choose their mother among the wives, or add a new
/// wife, and which of the children are hers (all of them by default). With
/// [moving], one child alone: the wives are the others, and none is chosen for
/// the user unless she is the only one.
class _AssignMotherDialog extends StatefulWidget {
  const _AssignMotherDialog({required this.wives, required this.kids, this.moving});
  final List<Marriage> wives;
  final List<Person> kids;
  final ({String name, int descendants})? moving;

  @override
  State<_AssignMotherDialog> createState() => _AssignMotherDialogState();
}

class _AssignMotherDialogState extends State<_AssignMotherDialog> {
  static const _newWife = 0;

  /// The chosen marriage id, or [_newWife]; null = nothing chosen yet.
  late int? _wife = widget.wives.isEmpty
      ? _newWife
      : widget.moving == null || widget.wives.length == 1
      ? widget.wives.first.id
      : null;
  late final Set<int> _kids = {for (final k in widget.kids) k.id};

  @override
  Widget build(BuildContext context) {
    final moving = widget.moving;
    return AlertDialog(
      title: Text(moving == null ? 'تحديد أمّ الأبناء' : 'نقل «${moving.name}» إلى أم أخرى'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(
          shrinkWrap: true,
          children: [
            if (moving != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  moving.descendants == 0
                      ? 'تتغيّر الأم فقط، ولا يُحذف شيء.'
                      : 'تنتقل الذرية كلها (${moving.descendants}) كما هي، ولا يُحذف شيء.',
                  style: const TextStyle(color: AppColors.ink700),
                ),
              ),
            const Text('الأم', style: TextStyle(fontWeight: FontWeight.w700)),
            RadioGroup<int>(
              groupValue: _wife,
              onChanged: (v) => setState(() => _wife = v),
              child: Column(
                children: [
                  for (final m in widget.wives)
                    RadioListTile<int>(
                      key: ValueKey('mother-${m.id}'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: m.id,
                      title: Text(m.wifeName),
                    ),
                  const RadioListTile<int>(
                    key: Key('mother-new'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: _newWife,
                    title: Text('زوجة جديدة…'),
                  ),
                ],
              ),
            ),
            if (moving == null) ...[
              const Divider(),
              const Text('أبناؤها', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final k in widget.kids)
                CheckboxListTile(
                  key: ValueKey('mother-kid-${k.id}'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: _kids.contains(k.id),
                  onChanged: (v) => setState(() => v == true ? _kids.add(k.id) : _kids.remove(k.id)),
                  title: Text('${k.firstName} (${k.gender == Gender.female ? 'بنت' : 'ابن'})'),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _kids.isEmpty || _wife == null
              ? null
              : () => Navigator.pop(context, (wife: _wife == _newWife ? null : _wife, kids: _kids.toList())),
          child: Text(_wife == _newWife ? 'التالي' : (moving == null ? 'حفظ' : 'نقل')),
        ),
      ],
    );
  }
}

/// Notes about a wife (owner, 2026-12-10: «أكتب معلومات عن الزوجة ولا تظهر في
/// عرض البطاقات … تظهر أثناء الفحص»). Kept in her record's biography: shown here,
/// in the family editor, and on her own page, never on the tree's boxes or the
/// family card. A wife from outside known by name only has them beside her name
/// ([Marriage.wifeInfo], owner, 2026-12-19) until she gets a record; one from
/// inside the family gets her record first (her status, or a link to it).
class _WifeNotes extends StatelessWidget {
  const _WifeNotes({required this.marriage});
  final Marriage marriage;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final wife = store.genealogy.byId(marriage.wifeId);
    // Her record lies outside what this account sees.
    if (marriage.wifeId != null && wife == null) return const SizedBox.shrink();
    const note = TextStyle(color: AppColors.ink500, fontSize: 13);
    if (wife == null && marriage.inside) {
      return const Padding(
        padding: EdgeInsets.only(bottom: 8),
        child: Text('معلومات الزوجة: حدّد حالتها أولاً لتُفتح لها صفحة تُكتب فيها المعلومات.', style: note),
      );
    }
    // Both hold something only when an app older than [Marriage.wifeInfo] made her record.
    final info = [wife?.bio, marriage.wifeInfo].map((t) => (t ?? '').trim()).where((t) => t.isNotEmpty).join('\n');
    return Container(
      key: ValueKey('wife-notes-${marriage.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 10),
      decoration: BoxDecoration(
        color: AppColors.sand50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.gold100),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('معلومات الزوجة', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              IconButton(
                key: ValueKey('wife-notes-edit-${marriage.id}'),
                tooltip: 'كتابة المعلومات',
                icon: const Icon(Icons.edit_note_rounded),
                onPressed: () => _edit(context, info),
              ),
            ],
          ),
          Text(info.isEmpty ? 'لا معلومات بعد.' : info, style: info.isEmpty ? note : const TextStyle(height: 1.6)),
          const SizedBox(height: 4),
          const Text('لا تظهر في البطاقات ولا في مربعات الشجرة.', style: note),
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, String info) async {
    final store = context.read<FamilyStore>();
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _NotesDialog(title: 'معلومات «${marriage.wifeName}»', initial: info),
    );
    if (text == null || !context.mounted) return;
    final r = await store.setWifeInfo(marriage, text);
    if (context.mounted) showToast(context, r.message);
  }
}

class _NotesDialog extends StatefulWidget {
  const _NotesDialog({required this.title, required this.initial});
  final String title;
  final String initial;

  @override
  State<_NotesDialog> createState() => _NotesDialogState();
}

class _NotesDialogState extends State<_NotesDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        selectionWidthStyle: kTightSelection,
        contextMenuBuilder: editMenu,
        selectAllOnFocus: false,
        key: const Key('wife-notes-field'),
        controller: _text,
        autofocus: true,
        minLines: 4,
        maxLines: 10,
        inputFormatters: [...kWesternDigits, LengthLimitingTextInputFormatter(2000)],
        decoration: const InputDecoration(
          hintText: 'اسمها الرباعي، قبيلتها، أخبارها…',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(context, _text.text), child: const Text('حفظ')),
      ],
    );
  }
}

/// One name in a dialog that owns its controller: a wife's, or a child's, with a
/// warning (not a refusal) when one of the [siblings] has the same name.
class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.limit,
    this.siblings = const [],
  });
  final String title;
  final String label;
  final String initial;

  /// The longest name the server takes.
  final int limit;
  final List<String> siblings;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        selectionWidthStyle: kTightSelection,
        contextMenuBuilder: editMenu,
        selectAllOnFocus: false,
        key: const Key('name-field'),
        controller: _text,
        autofocus: true,
        inputFormatters: [...kWesternDigits, LengthLimitingTextInputFormatter(widget.limit)],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: _twinWarning(_text.text, widget.siblings),
          helperMaxLines: 2,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _text.text.trim().isEmpty ? null : () => Navigator.pop(context, _text.text.trim()),
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
