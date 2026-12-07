import 'package:flutter/material.dart';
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
          const SizedBox(height: 12),
          for (final b in branches) ...[
            _BranchSection(card: card, branch: b),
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
    final batn = await showDialog<({String name, bool inside, int? wifeId})>(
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
      );
      if (context.mounted) showToast(context, 'تمت إضافة الزوجة «${batn.name}».');
    } on ApiException catch (e) {
      if (context.mounted) showToast(context, e.message);
    }
  }
}

/// One wife (or husband, for a woman) with her children and the two add
/// buttons; [branch] null is the empty family of a person with nobody yet.
class _BranchSection extends StatelessWidget {
  const _BranchSection({required this.card, required this.branch});
  final FamilyCard card;
  final FamilyBranch? branch;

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
    return SectionCard(
      title: _title,
      icon: Icons.family_restroom_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
