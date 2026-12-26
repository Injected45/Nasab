import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/api_exception.dart';
import '../data/repositories/family_repository.dart';
import '../domain/genealogy.dart';
import '../domain/permissions.dart';
import '../models/marriage.dart';
import '../models/person.dart';
import '../models/stage.dart';
import '../state/family_store.dart';
import '../state/outbox.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/digits.dart';
import '../widgets/text_editing.dart';
import '../widgets/person_picker.dart';
import 'family_edit_screen.dart';

/// Add a new person (child of [fatherId]) or edit [editing].
///
/// A member's «اقتراح تعديل» (owner, 2026-12-23) keeps the person where he is:
/// his father, stage and batn are not in it, and moving him stays with the
/// administration. In their place, «الأسرة» opens the family editor, where he
/// proposes a son, a daughter or a wife and corrects their names.
class PersonFormScreen extends StatefulWidget {
  const PersonFormScreen({super.key, this.fatherId, this.editing, this.stage});
  final int? fatherId;
  final Person? editing;

  /// Stage to preselect for a new person (otherwise inherited from the father).
  final int? stage;

  @override
  State<PersonFormScreen> createState() => _PersonFormScreenState();
}

class _PersonFormScreenState extends State<PersonFormScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name,
      _nick,
      _birth,
      _death,
      _birthPlace,
      _place,
      _burial,
      _phone,
      _nationalId,
      _source,
      _bio;
  int? _fatherId;
  int? _marriageId;
  late bool _alive;
  late Verification _verification;
  late int _stage;
  bool _saving = false;

  /// The server's version of the record being edited (updated after a 409).
  late Person? _original = widget.editing;

  bool get _isEdit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _name = TextEditingController(text: e?.firstName);
    _nick = TextEditingController(text: e?.nickname);
    _birth = TextEditingController(
      text:
          e?.birthYear?.toString() ??
          (e == null ? '${DateTime.now().year}' : ''),
    );
    _death = TextEditingController(text: e?.deathYear?.toString());
    _birthPlace = TextEditingController(
      text: e?.birthPlace ?? (e == null ? 'البيضاء' : null),
    );
    _place = TextEditingController(
      text: e?.currentPlace ?? (e == null ? 'البيضاء' : null),
    );
    _burial = TextEditingController(text: e?.burialPlace);
    _phone = TextEditingController(text: e?.phone);
    _nationalId = TextEditingController(text: e?.nationalId);
    _source = TextEditingController(
      text: e?.verificationSource ?? (e == null ? 'إضافة عبر التطبيق' : null),
    );
    _bio = TextEditingController(text: e?.bio);
    // the parent he is entered under: the father, or the mother alone
    _fatherId = e?.fatherId ?? e?.motherId ?? widget.fatherId;
    _marriageId = e?.marriageId;
    _alive = e?.isAlive ?? true;
    _verification = e?.verification ?? Verification.documented;
    final store = context.read<FamilyStore>();
    if (_fatherId != null && store.genealogy.byId(_fatherId) == null) {
      _fatherId = null;
    }
    _stage =
        e?.stage ??
        widget.stage ??
        store.genealogy.byId(_fatherId)?.stage ??
        kFirstStage;
    // Early stages rarely have a known birth year; don't prefill the current one.
    if (e == null && _stage < kLastStage) _birth.text = '';
    if (!_isEdit) _normalizeMarriage(store);
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _nick,
      _birth,
      _death,
      _birthPlace,
      _place,
      _burial,
      _phone,
      _nationalId,
      _source,
      _bio,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Keep the batn consistent with the chosen father.
  void _normalizeMarriage(FamilyStore store) {
    final options = _fatherId == null
        ? const []
        : store.genealogy.marriagesOf(_fatherId!);
    if (!options.any((m) => m.id == _marriageId)) {
      _marriageId = options.isEmpty ? null : options.first.id;
    }
  }

  String? _yearValidator(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final y = int.tryParse(v.trim());
    if (y == null) return 'أدخل سنة صحيحة (أرقام فقط)';
    if (y > DateTime.now().year) return 'السنة في المستقبل';
    return null;
  }

  String? _clean(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    final store = context.read<FamilyStore>();
    if (_fatherId == null && !_isEdit && store.persons.isNotEmpty) {
      showToast(context, 'يرجى اختيار الأب في السلسلة.');
      return;
    }
    // A wife linked to her husband's batn already shows his children: a child is
    // never recorded again under her alone.
    final parent = store.genealogy.byId(_fatherId);
    if (!_isEdit &&
        parent?.gender == Gender.female &&
        store.genealogy.marriagesOfWife(parent!.id).isNotEmpty) {
      showToast(context, 'هذه الزوجة مرتبطة ببطن زوجها: أضف الابن تحت أبيه في بطنها، فيظهر عندها تلقائيًا بلا تكرار.');
      return;
    }
    final birth = int.tryParse(_birth.text.trim());
    final death = _alive ? null : int.tryParse(_death.text.trim());
    if (birth != null && death != null && death < birth) {
      showToast(context, 'سنة الوفاة قبل سنة الميلاد.');
      return;
    }
    final base = _original ?? const Person(id: 0, firstName: '');
    final record = base.copyWith(
      firstName: _name.text.trim(),
      nickname: _clean(_nick),
      fatherId: _fatherId,
      marriageId: _marriageId,
      birthYear: birth,
      deathYear: death,
      isAlive: _alive,
      birthPlace: _clean(_birthPlace),
      currentPlace: _clean(_place),
      burialPlace: _alive ? null : _clean(_burial),
      phone: _clean(_phone),
      nationalId: _clean(_nationalId),
      verification: _verification,
      verificationSource: _clean(_source),
      stage: _stage,
      bio: _clean(_bio) ?? (_isEdit ? null : 'تمت إضافته ضمن سجل نسب برعاص.'),
    );
    setState(() => _saving = true);
    try {
      final WriteResult result;
      if (_isEdit) {
        final changes = _original!.changedFields(_parentFixed(store, record));
        if (changes.isEmpty) {
          setState(() => _saving = false);
          showToast(context, 'لا توجد تغييرات للحفظ.');
          return;
        }
        result = await store.savePersonChanges(_original!, changes);
      } else {
        result = await store.createPersonOrThrow(record);
      }
      if (!mounted) return;
      showToast(context, result.message);
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      if (e.isConflict) {
        await _conflict(record);
      } else {
        showToast(context, e.fieldErrors.values.firstOrNull?.firstOrNull ?? e.message);
      }
    }
  }

  /// Same rule as the store: a woman chosen as parent is the mother.
  Person _parentFixed(FamilyStore store, Person p) {
    final parent = store.genealogy.byId(p.fatherId);
    if (parent == null || parent.gender != Gender.female) return p;
    return p.copyWith(fatherId: null, motherId: parent.id, marriageId: null);
  }

  /// Someone else saved first: take their version, re-apply only this
  /// user's own edits, and let them review and save again.
  Future<void> _conflict(Person draft) async {
    final reload = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعارض في التعديل'),
        content: const Text('تم تعديل هذا السجل من مستخدم آخر. حدّث السجل ثم احفظ تعديلاتك مرة أخرى.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تحديث')),
        ],
      ),
    );
    if (reload != true || !mounted) return;
    final store = context.read<FamilyStore>();
    final mine = _original!.changedFields(_parentFixed(store, draft));
    try {
      final fresh = await context.read<FamilyRepository>().person(_original!.id);
      if (!mounted) return;
      setState(() {
        _original = fresh;
        _fill(fresh);
        _applyApiFields(mine);
      });
      showToast(context, 'تم تحديث السجل، راجع التعديلات ثم احفظ.');
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    }
  }

  void _fill(Person p) {
    _name.text = p.firstName;
    _nick.text = p.nickname ?? '';
    _birth.text = p.birthYear?.toString() ?? '';
    _death.text = p.deathYear?.toString() ?? '';
    _birthPlace.text = p.birthPlace ?? '';
    _place.text = p.currentPlace ?? '';
    _burial.text = p.burialPlace ?? '';
    _phone.text = p.phone ?? '';
    _nationalId.text = p.nationalId ?? '';
    _source.text = p.verificationSource ?? '';
    _bio.text = p.bio ?? '';
    _fatherId = p.fatherId ?? p.motherId;
    _marriageId = p.marriageId;
    _alive = p.isAlive;
    _verification = p.verification;
    _stage = p.stage;
  }

  /// Puts API-named values (from [Person.changedFields]) back into the form.
  void _applyApiFields(Map<String, dynamic> f) {
    final controllers = {
      'first_name': _name,
      'nickname': _nick,
      'birth_year': _birth,
      'death_year': _death,
      'birth_place': _birthPlace,
      'current_place': _place,
      'burial_place': _burial,
      'phone': _phone,
      'national_id': _nationalId,
      'verification_source': _source,
      'bio': _bio,
    };
    f.forEach((k, v) {
      final c = controllers[k];
      if (c != null) {
        c.text = v?.toString() ?? '';
      } else if (k == 'father_id' || k == 'mother_id') {
        if (v != null) _fatherId = v as int;
      } else if (k == 'marriage_id') {
        _marriageId = v as int?;
      } else if (k == 'is_alive') {
        _alive = v as bool;
      } else if (k == 'verification') {
        _verification = Verification.fromApi(v as String?);
      } else if (k == 'stage') {
        _stage = v as int;
      }
    });
  }

  Future<void> _newBatn(FamilyStore store) async {
    final batn = await showDialog<NewWife>(
      context: context,
      builder: (_) => const BatnDialog(),
    );
    if (batn == null || batn.name.isEmpty || _fatherId == null) return;
    try {
      final m = await store.addMarriage(
        husbandId: _fatherId!,
        wifeName: batn.name,
        originType: batn.inside ? Marriage.insideLabel : Marriage.outsideLabel,
        wifeId: batn.wifeId,
        wifeInfo: batn.info,
      );
      if (mounted) setState(() => _marriageId = m.id);
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    }
  }

  /// A father or a batn added offline gets its real id when it is sent, which
  /// may happen while this form is open.
  void _followIds(Genealogy g) {
    _fatherId = g.byId(_fatherId)?.id ?? _fatherId;
    if (isLocalId(_marriageId)) _marriageId = g.marriageById(_marriageId)?.id;
  }

  /// Why a private field cannot be typed in, or null when it can: its value is
  /// hidden from this viewer, or is not on the device.
  String? _hiddenNote(FamilyStore store, String field) {
    if (!(_original?.isMasked(field) ?? false)) return null;
    return store.showSensitive ? 'يظهر ويُعدَّل عند عودة الاتصال.' : 'محجوب حسب الصلاحية';
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    _followIds(store.genealogy);
    final phoneNote = _hiddenNote(store, 'phone');
    final nationalIdNote = _hiddenNote(store, 'national_id');
    final marriages = [
      ...(_fatherId == null ? const [] : store.genealogy.marriagesOf(_fatherId!)),
    ];
    // Never crash on a stored batn missing from the father's list; show it.
    final stored = store.genealogy.marriageById(_marriageId);
    if (stored != null && !marriages.any((m) => m.id == stored.id)) {
      marriages.add(stored);
    }
    final direct = store.role.canDirectEdit;
    final placed = _isEdit && !direct;
    final family = placed && canAddChild(store.role, widget.editing!, store.genealogy, branchRootId: store.branchRootId).ok;
    // a woman chosen here is the mother (the father is then not recorded)
    final parentIsMother =
        store.genealogy.byId(_fatherId)?.gender == Gender.female;
    const gap = SizedBox(height: 12);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEdit ? 'تعديل: ${widget.editing!.firstName}' : 'إضافة فرد جديد',
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.emerald100,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.shield_outlined,
                    color: AppColors.emerald800,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${store.role.label}${store.me == null ? '' : ' • ${store.me!.scopeLabel}'}\n'
                      '${direct ? 'سيتم الحفظ مباشرة في الشجرة.' : 'سيُرسل الطلب للمراجعة المركزية.'}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.emerald900,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            gap,
            SectionCard(
              title: 'الهوية',
              icon: Icons.person_outline_rounded,
              child: Column(
                children: [
                  TextFormField(
                    selectionWidthStyle: kTightSelection,
                    contextMenuBuilder: editMenu,
                    selectAllOnFocus: false,
                    inputFormatters: kWesternDigits,
                    controller: _name,
                    decoration: const InputDecoration(
                      labelText: 'الاسم الأول الرسمي *',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'يرجى إدخال الاسم الأول.'
                        : null,
                  ),
                  gap,
                  TextFormField(
                    selectionWidthStyle: kTightSelection,
                    contextMenuBuilder: editMenu,
                    selectAllOnFocus: false,
                    inputFormatters: kWesternDigits,
                    controller: _nick,
                    decoration: const InputDecoration(
                      labelText: 'الكنية أو اللقب (اختياري)',
                    ),
                  ),
                  gap,
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('على قيد الحياة'),
                    value: _alive,
                    onChanged: (v) => setState(() => _alive = v),
                  ),
                ],
              ),
            ),
            if (family) ...[
              gap,
              SectionCard(
                title: 'الأسرة',
                icon: Icons.family_restroom_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'أضف ابناً أو بنتاً أو زوجة، أو صحّح أسماءهم. يُرسل كل طلب للإدارة وحده.',
                      style: TextStyle(color: AppColors.ink700, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const Key('form-family'),
                      onPressed: () => openFamilyEdit(context, widget.editing!.id),
                      icon: const Icon(Icons.family_restroom_rounded),
                      label: const Text('الأبناء والبنات والزوجات'),
                    ),
                  ],
                ),
              ),
            ],
            if (!placed) ...[
            gap,
            SectionCard(
              title: 'الموقع في الشجرة',
              icon: Icons.account_tree_outlined,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PersonField(
                    label: parentIsMother
                        ? 'الأم في السلسلة (الأب غير مسجَّل)'
                        : 'الأب في السلسلة',
                    persons: store.persons,
                    value: _fatherId,
                    excludeId: widget.editing?.id,
                    onChanged: (id) => setState(() {
                      _fatherId = id;
                      final f = store.genealogy.byId(id);
                      if (f != null && !_isEdit && f.stage > _stage) {
                        _stage = f.stage;
                      }
                      _normalizeMarriage(store);
                    }),
                  ),
                  gap,
                  DropdownButtonFormField<int>(
                    key: ValueKey('stage-$_stage'),
                    initialValue: _stage,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'المرحلة'),
                    items: [
                      for (final s in kStages)
                        DropdownMenuItem(
                          value: s.number,
                          child: Text(
                            '${s.number}. ${s.title}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _stage = v ?? _stage),
                  ),
                  gap,
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int?>(
                          key: ValueKey('m-$_fatherId-${[for (final m in marriages) m.id].join(',')}'),
                          initialValue: _marriageId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'البطن / الزواج',
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: null,
                              child: Text('غير مصنف ببطن'),
                            ),
                            for (final m in marriages)
                              DropdownMenuItem(
                                value: m.id,
                                child: Text(
                                  m.wifeName,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) => setState(() => _marriageId = v),
                        ),
                      ),
                      // Batns are added directly (no review): editors only.
                      if (direct) const SizedBox(width: 8),
                      if (direct) IconButton.filledTonal(
                        tooltip: 'بطن جديد',
                        onPressed: (_fatherId == null || parentIsMother)
                            ? null
                            : () => _newBatn(store),
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            ],
            gap,
            SectionCard(
              title: 'التواريخ والأماكن',
              icon: Icons.event_note_outlined,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          selectionWidthStyle: kTightSelection,
                          contextMenuBuilder: editMenu,
                          selectAllOnFocus: false,
                          inputFormatters: kWesternDigits,
                          controller: _birth,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'سنة الميلاد',
                          ),
                          validator: _yearValidator,
                        ),
                      ),
                      if (!_alive) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            selectionWidthStyle: kTightSelection,
                            contextMenuBuilder: editMenu,
                            selectAllOnFocus: false,
                            inputFormatters: kWesternDigits,
                            controller: _death,
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'سنة الوفاة',
                            ),
                            validator: _yearValidator,
                          ),
                        ),
                      ],
                    ],
                  ),
                  gap,
                  TextFormField(
                    selectionWidthStyle: kTightSelection,
                    contextMenuBuilder: editMenu,
                    selectAllOnFocus: false,
                    inputFormatters: kWesternDigits,
                    controller: _birthPlace,
                    decoration: const InputDecoration(
                      labelText: 'مكان الميلاد',
                    ),
                  ),
                  gap,
                  TextFormField(
                    selectionWidthStyle: kTightSelection,
                    contextMenuBuilder: editMenu,
                    selectAllOnFocus: false,
                    inputFormatters: kWesternDigits,
                    controller: _place,
                    decoration: const InputDecoration(
                      labelText: 'مكان الإقامة / الموطن',
                    ),
                  ),
                  if (!_alive) ...[
                    gap,
                    TextFormField(
                      selectionWidthStyle: kTightSelection,
                      contextMenuBuilder: editMenu,
                      selectAllOnFocus: false,
                      inputFormatters: kWesternDigits,
                      controller: _burial,
                      decoration: const InputDecoration(
                        labelText: 'مكان الدفن',
                      ),
                    ),
                  ],
                  gap,
                  TextFormField(
                    selectionWidthStyle: kTightSelection,
                    contextMenuBuilder: editMenu,
                    selectAllOnFocus: false,
                    inputFormatters: kWesternDigits,
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                    enabled: phoneNote == null,
                    decoration: InputDecoration(
                      labelText: 'رقم الهاتف (بيانات حساسة)',
                      helperText: phoneNote,
                    ),
                  ),
                  gap,
                  TextFormField(
                    selectionWidthStyle: kTightSelection,
                    contextMenuBuilder: editMenu,
                    selectAllOnFocus: false,
                    inputFormatters: kWesternDigits,
                    controller: _nationalId,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    enabled: nationalIdNote == null,
                    decoration: InputDecoration(
                      labelText: 'الرقم الوطني (بيانات حساسة)',
                      hintText: 'أرقام فقط',
                      helperText: nationalIdNote,
                    ),
                    validator: (v) {
                      final t = (v ?? '').trim();
                      if (t.isEmpty) return null; // optional
                      return RegExp(r'^[0-9]+$').hasMatch(t)
                          ? null
                          : 'الرقم الوطني أرقام فقط.';
                    },
                  ),
                ],
              ),
            ),
            gap,
            SectionCard(
              title: 'التوثيق',
              icon: Icons.verified_outlined,
              child: Column(
                children: [
                  DropdownButtonFormField<Verification>(
                    initialValue: _verification,
                    decoration: const InputDecoration(
                      labelText: 'درجة التوثيق',
                    ),
                    items: [
                      for (final v in Verification.values)
                        DropdownMenuItem(value: v, child: Text(v.label)),
                    ],
                    onChanged: (v) =>
                        setState(() => _verification = v ?? _verification),
                  ),
                  gap,
                  TextFormField(
                    selectionWidthStyle: kTightSelection,
                    contextMenuBuilder: editMenu,
                    selectAllOnFocus: false,
                    inputFormatters: kWesternDigits,
                    controller: _source,
                    decoration: const InputDecoration(
                      labelText: 'مصدر التوثيق',
                    ),
                  ),
                  gap,
                  TextFormField(
                    selectionWidthStyle: kTightSelection,
                    contextMenuBuilder: editMenu,
                    selectAllOnFocus: false,
                    inputFormatters: kWesternDigits,
                    controller: _bio,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'نبذة'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : _submit,
              icon: Icon(direct ? Icons.save_rounded : Icons.send_rounded),
              label: Text(
                direct ? 'حفظ مباشرة في الشجرة' : 'إرسال للمراجعة المركزية',
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// What [BatnDialog] answers. [info]: see [Marriage.wifeInfo].
typedef NewWife = ({String name, bool inside, int? wifeId, String? info});

/// Adds a batn (a wife): her name, inside or outside the family; for an inside
/// wife her own record picked from the tree, and for one from outside what is
/// known of her (owner, 2026-12-19: «مجال لكتابة معلومات عن الأم مثل اسمها رباعي
/// وقبيلتها»). Shared by the person form and the family editor. Owns its
/// controllers so they outlive the dialog's closing animation.
class BatnDialog extends StatefulWidget {
  const BatnDialog({super.key});

  @override
  State<BatnDialog> createState() => _BatnDialogState();
}

class _BatnDialogState extends State<BatnDialog> {
  final _wife = TextEditingController();
  final _fullName = TextEditingController();
  final _tribe = TextEditingController();
  final _other = TextEditingController();
  bool _inside = true;
  int? _wifeId;
  bool _nameless = false;

  @override
  void dispose() {
    for (final c in [_wife, _fullName, _tribe, _other]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Picks the wife among the women of the tree: her own record is linked, and
  /// the name is filled in with her lineage (still editable).
  Future<void> _pickWife() async {
    final store = context.read<FamilyStore>();
    final g = store.genealogy;
    final id = await pickPerson(
      context,
      persons: [for (final p in store.persons) if (p.gender == Gender.female) p],
      title: 'اختر الزوجة من الشجرة',
    );
    if (id == null || !mounted) return;
    final w = g.byId(id);
    if (w == null) return;
    final father = w.fatherId == null ? '' : g.nasabOf(w.fatherId!, limit: 6).replaceAll(' بن ', ' ');
    setState(() {
      _wifeId = id;
      _wife.text = father.isEmpty ? w.firstName : '${w.firstName} بنت $father';
    });
  }

  void _done() {
    final fullName = _fullName.text.trim();
    var name = _wife.text.trim();
    if (name.isEmpty && !_inside) name = fullName; // her four-part name is enough
    if (name.isEmpty) return setState(() => _nameless = true);
    Navigator.pop<NewWife>(context, (
      name: name,
      inside: _inside,
      wifeId: _inside ? _wifeId : null,
      info: _inside ? null : Marriage.composeInfo(fullName: fullName, tribe: _tribe.text, other: _other.text),
    ));
  }

  Widget _infoField(String key, TextEditingController c, String label, int limit, {int lines = 1}) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextField(
      selectionWidthStyle: kTightSelection,
      contextMenuBuilder: editMenu,
      selectAllOnFocus: false,
      key: Key(key),
      controller: c,
      minLines: lines,
      maxLines: lines == 1 ? 1 : 6,
      inputFormatters: [...kWesternDigits, LengthLimitingTextInputFormatter(limit)],
      decoration: InputDecoration(labelText: label),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // With the keyboard open a small phone has no room for all the fields.
      scrollable: true,
      title: const Text('إضافة بطن / زواج'),
      // One width for both choices, or the dialog would jump between them.
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              selectionWidthStyle: kTightSelection,
              contextMenuBuilder: editMenu,
              selectAllOnFocus: false,
              inputFormatters: kWesternDigits,
              controller: _wife,
              decoration: InputDecoration(
                labelText: 'اسم الزوجة أو الأسرة',
                helperText: _inside ? null : 'هذا الاسم هو الذي يظهر في الشجرة والبطاقات.',
                helperMaxLines: 2,
                errorText: _nameless ? 'يرجى إدخال اسم الزوجة.' : null,
              ),
              onChanged: (_) {
                if (_nameless) setState(() => _nameless = false);
              },
            ),
            const SizedBox(height: 10),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('داخل العائلة')),
                ButtonSegment(value: false, label: Text('من خارجها')),
              ],
              selected: {_inside},
              onSelectionChanged: (s) => setState(() {
                _inside = s.first;
                if (!_inside) _wifeId = null;
              }),
            ),
            if (_inside) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('pick-wife'),
                icon: const Icon(Icons.link_rounded),
                label: Text(_wifeId == null ? 'اختيار الزوجة من الشجرة (يمنع التكرار)' : 'تم ربطها بسجلها: غيّر الاختيار'),
                onPressed: _pickWife,
              ),
            ] else ...[
              const SizedBox(height: 14),
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text('معلومات الزوجة', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              _infoField('wife-full-name', _fullName, 'الاسم الرباعي', 150),
              _infoField('wife-tribe', _tribe, 'القبيلة', 100),
              _infoField('wife-other', _other, 'معلومات أخرى', 1700, lines: 2),
              const SizedBox(height: 6),
              const Text(
                'لا تظهر في البطاقات ولا في مربعات الشجرة.',
                style: TextStyle(color: AppColors.ink500, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _done,
          child: const Text('إضافة'),
        ),
      ],
    );
  }
}
