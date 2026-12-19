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
/// as the person form, and a child deleted with his or her branch (the super
/// admin only, as on the person page). Any family in the tree, for the roles
/// that edit directly. Adding never moves the selected person.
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
    return Scaffold(
      appBar: AppBar(title: Text('تعديل أسرة ${g.nameOf(p)}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Text(
            store.role == AppRole.superAdmin
                ? 'أضف ابناً أو بنتاً تحت أمّه، أو أضف زوجة. حذف الابن أو البنت يحذف ذريته معه.'
                : 'أضف ابناً أو بنتاً تحت أمّه، أو أضف زوجة. الحذف للإدارة العليا فقط.',
            style: const TextStyle(color: AppColors.ink700),
          ),
          if (!card.mainIsFemale && branches.any((b) => b?.marriage != null))
            const Text('اضغط اسم الزوجة لتظهر معلوماتها.', style: TextStyle(color: AppColors.ink700)),
          const SizedBox(height: 12),
          for (final b in branches) ...[
            _BranchSection(key: ValueKey('branch-${b?.marriage?.id}'), card: card, branch: b),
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

  Future<void> _addWife(BuildContext context, Person husband) async {
    final store = context.read<FamilyStore>();
    final batn = await showDialog<NewWife>(
      context: context,
      builder: (_) => const BatnDialog(),
    );
    if (batn == null || batn.name.isEmpty || !context.mounted) return;
    try {
      await store.addMarriage(
        husbandId: husband.id,
        wifeName: batn.name,
        originType: batn.inside ? Marriage.insideLabel : Marriage.outsideLabel,
        wifeId: batn.wifeId,
        wifeInfo: batn.info,
      );
      if (context.mounted) showToast(context, 'تمت إضافة الزوجة «${batn.name}».');
    } on ApiException catch (e) {
      if (context.mounted) showToast(context, e.message);
    }
  }
}

/// One wife (or husband, for a woman) with her children and the two add
/// buttons; [branch] null is the empty family of a person with nobody yet.
class _BranchSection extends StatefulWidget {
  const _BranchSection({super.key, required this.card, required this.branch});
  final FamilyCard card;
  final FamilyBranch? branch;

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
    final admin = store.role == AppRole.superAdmin;
    final kids = [...?branch?.sons, ...?branch?.daughters];
    final m = branch?.marriage;
    final wife = card.mainIsFemale ? null : m;
    return SectionCard(
      title: _title,
      icon: Icons.family_restroom_rounded,
      titleOpen: _notesOpen,
      onTitleTap: wife == null ? null : () => setState(() => _notesOpen = !_notesOpen),
      trailing: wife == null
          ? null
          : IconButton(
              key: ValueKey('wife-rename-${wife.id}'),
              tooltip: 'تعديل اسم الزوجة',
              icon: const Icon(Icons.edit_rounded),
              onPressed: () => _renameWife(context, wife),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wife != null && _notesOpen) _WifeNotes(marriage: wife),
          if (wife != null) _WifeStatus(marriage: wife),
          if (!card.mainIsFemale && (branch?.unclassified ?? false) && kids.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: FilledButton.tonalIcon(
                key: const Key('assign-mother'),
                onPressed: () => _assignMother(context, kids),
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
              subtitle: Text('${k.gender == Gender.female ? 'بنت' : 'ابن'} · ${k.isAlive ? 'حيّ' : 'متوفى'}'),
              onTap: () => openPerson(context, k.id),
              trailing: admin
                  ? IconButton(
                      key: ValueKey('delete-${k.id}'),
                      tooltip: 'حذف',
                      icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                      onPressed: () => _delete(context, k),
                    )
                  : null,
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

  /// Gives the children recorded with no mother their mother: an existing
  /// wife, or a new one added first, then the chosen children moved under her.
  Future<void> _assignMother(BuildContext context, List<Person> kids) async {
    final store = context.read<FamilyStore>();
    final pick = await showDialog<({int? wife, List<int> kids})>(
      context: context,
      builder: (_) => _AssignMotherDialog(wives: store.genealogy.marriagesOf(card.main.id), kids: kids),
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
          husbandId: card.main.id,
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
    if (context.mounted) showToast(context, r.message);
  }

  Future<void> _renameWife(BuildContext context, Marriage m) async {
    final store = context.read<FamilyStore>();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(title: 'تعديل اسم الزوجة', initial: m.wifeName),
    );
    if (name == null || !context.mounted) return;
    final r = await store.renameWife(m, name);
    if (context.mounted) showToast(context, r.message);
  }

  Future<void> _delete(BuildContext context, Person k) async {
    final store = context.read<FamilyStore>();
    if (!await confirmDeletePerson(context, store, k) || !context.mounted) return;
    final result = await store.deletePerson(k.id);
    if (context.mounted) showToast(context, result.message);
  }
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
    final typed = normalizeArabic(_name.text.trim());
    final twin = typed.isEmpty ? null : widget.siblings.where((s) => normalizeArabic(s) == typed).firstOrNull;
    return AlertDialog(
      title: Text(female ? 'إضافة بنت' : 'إضافة ابن'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('child-name'),
            autofocus: true,
            inputFormatters: kWesternDigits,
            controller: _name,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: female ? 'اسم البنت' : 'اسم الابن',
              helperText: twin == null ? null : 'يوجد بين الأبناء «$twin». تأكد أنه ليس الشخص نفسه.',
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
/// wife, and which of the children are hers (all of them by default).
class _AssignMotherDialog extends StatefulWidget {
  const _AssignMotherDialog({required this.wives, required this.kids});
  final List<Marriage> wives;
  final List<Person> kids;

  @override
  State<_AssignMotherDialog> createState() => _AssignMotherDialogState();
}

class _AssignMotherDialogState extends State<_AssignMotherDialog> {
  /// The chosen marriage id; null = a new wife.
  late int? _wife = widget.wives.firstOrNull?.id;
  late final Set<int> _kids = {for (final k in widget.kids) k.id};

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تحديد أمّ الأبناء'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(
          shrinkWrap: true,
          children: [
            const Text('الأم', style: TextStyle(fontWeight: FontWeight.w700)),
            RadioGroup<int?>(
              groupValue: _wife,
              onChanged: (v) => setState(() => _wife = v),
              child: Column(
                children: [
                  for (final m in widget.wives)
                    RadioListTile<int?>(
                      key: ValueKey('mother-${m.id}'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: m.id,
                      title: Text(m.wifeName),
                    ),
                  const RadioListTile<int?>(
                    key: Key('mother-new'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: null,
                    title: Text('زوجة جديدة…'),
                  ),
                ],
              ),
            ),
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
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _kids.isEmpty ? null : () => Navigator.pop(context, (wife: _wife, kids: _kids.toList())),
          child: Text(_wife == null ? 'التالي' : 'حفظ'),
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

/// One line of text in a dialog that owns its controller (the wife's name).
class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.initial});
  final String title;
  final String initial;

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
        key: const Key('wife-name-field'),
        controller: _text,
        autofocus: true,
        inputFormatters: kWesternDigits,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'اسم الزوجة'),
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
