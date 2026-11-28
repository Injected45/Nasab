import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_exception.dart';
import '../data/repositories/family_repository.dart';
import '../models/person.dart';
import '../state/auth_store.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/person_picker.dart';

/// Add a new person (child of [fatherId]) or edit [editing] (a full record
/// from `GET /persons/{id}`). Edits send only the fields that changed.
class PersonFormScreen extends StatefulWidget {
  const PersonFormScreen({super.key, this.fatherId, this.editing});
  final int? fatherId;
  final Person? editing;

  @override
  State<PersonFormScreen> createState() => _PersonFormScreenState();
}

class _PersonFormScreenState extends State<PersonFormScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _nick, _birth, _death, _birthPlace, _place, _burial, _phone, _source, _bio;
  late Person? _original = widget.editing;
  int? _fatherId;
  int? _marriageId;
  late bool _alive;
  late Gender _gender;
  late Verification _verification;
  bool _saving = false;

  /// Server validation errors, keyed by API field name.
  Map<String, List<String>> _serverErrors = const {};

  bool get _isEdit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _name = TextEditingController(text: e?.firstName);
    _nick = TextEditingController(text: e?.nickname);
    _birth = TextEditingController(text: e?.birthYear?.toString() ?? (e == null ? '${DateTime.now().year}' : ''));
    _death = TextEditingController(text: e?.deathYear?.toString());
    _birthPlace = TextEditingController(text: e?.birthPlace);
    _place = TextEditingController(text: e?.currentPlace);
    _burial = TextEditingController(text: e?.burialPlace);
    _phone = TextEditingController(text: e?.phone);
    _source = TextEditingController(text: e?.verificationSource ?? (e == null ? 'إضافة عبر التطبيق' : null));
    _bio = TextEditingController(text: e?.bio);
    _fatherId = e?.fatherId ?? widget.fatherId;
    _marriageId = e?.marriageId;
    _alive = e?.isAlive ?? true;
    _gender = e?.gender ?? Gender.male;
    _verification = e?.verification ?? Verification.documented;
    final store = context.read<FamilyStore>();
    // Lineage is patrilineal: the father must exist and be male.
    if (_fatherId != null && store.genealogy.byId(_fatherId)?.gender != Gender.male) _fatherId = null;
    // A new person defaults to the father's first batn. An edit keeps its
    // stored batn; it is re-checked only when the user picks another father.
    if (!_isEdit) _normalizeMarriage(store);
  }

  @override
  void dispose() {
    for (final c in [_name, _nick, _birth, _death, _birthPlace, _place, _burial, _phone, _source, _bio]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Keep the batn consistent with the chosen father.
  void _normalizeMarriage(FamilyStore store) {
    final options = _fatherId == null ? const [] : store.genealogy.marriagesOf(_fatherId!);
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

  /// Shows the server's message for [field] under its input, if any.
  String? _server(String field) => _serverErrors[field]?.firstOrNull;

  String? _clean(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Person _draft() {
    final base = _original ?? const Person(id: 0, firstName: '');
    return base.copyWith(
      firstName: _name.text.trim(),
      nickname: _clean(_nick),
      gender: _gender,
      fatherId: _fatherId,
      marriageId: _marriageId,
      birthYear: int.tryParse(_birth.text.trim()),
      deathYear: _alive ? null : int.tryParse(_death.text.trim()),
      isAlive: _alive,
      birthPlace: _clean(_birthPlace),
      currentPlace: _clean(_place),
      burialPlace: _alive ? null : _clean(_burial),
      phone: _clean(_phone),
      verification: _verification,
      verificationSource: _clean(_source),
      bio: _clean(_bio),
    );
  }

  Future<void> _submit() async {
    setState(() => _serverErrors = const {});
    if (!_form.currentState!.validate()) return;
    if (_fatherId == null && !_isEdit) {
      showToast(context, 'يرجى اختيار الأب في السلسلة.');
      return;
    }
    final draft = _draft();
    if (draft.birthYear != null && draft.deathYear != null && draft.deathYear! < draft.birthYear!) {
      showToast(context, 'سنة الوفاة قبل سنة الميلاد.');
      return;
    }

    final store = context.read<FamilyStore>();
    setState(() => _saving = true);
    try {
      final WriteResult result;
      if (_isEdit) {
        final changes = _original!.changedFields(draft);
        if (changes.isEmpty) {
          showToast(context, 'لا توجد تغييرات للحفظ.');
          setState(() => _saving = false);
          return;
        }
        result = await store.updatePerson(_original!, changes);
      } else {
        result = await store.createPerson({
          for (final e in draft.toApiFields().entries)
            if (e.value != null) e.key: e.value,
        });
      }
      if (!mounted) return;
      showToast(context, result.message);
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      if (e.isConflict) {
        await _conflict();
      } else if (e.fieldErrors.isNotEmpty) {
        setState(() => _serverErrors = e.fieldErrors);
        _form.currentState!.validate();
        showToast(context, e.message);
      } else {
        showToast(context, e.message);
      }
    }
  }

  /// Someone else saved first: reload their version, keep what the user typed.
  Future<void> _conflict() async {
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
    // What this user changed, relative to the version they started from.
    final mine = _original!.changedFields(_draft());
    try {
      final fresh = await context.read<FamilyRepository>().person(_original!.id);
      if (!mounted) return;
      // Rebase: take the other user's values, then re-apply only our edits.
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
    _source.text = p.verificationSource ?? '';
    _bio.text = p.bio ?? '';
    _fatherId = p.fatherId;
    _marriageId = p.marriageId;
    _alive = p.isAlive;
    _gender = p.gender;
    _verification = p.verification;
  }

  /// Puts API-named field values (from [Person.changedFields]) back into the form.
  void _applyApiFields(Map<String, dynamic> f) {
    String t(Object? v) => v?.toString() ?? '';
    final controllers = {
      'first_name': _name,
      'nickname': _nick,
      'birth_year': _birth,
      'death_year': _death,
      'birth_place': _birthPlace,
      'current_place': _place,
      'burial_place': _burial,
      'phone': _phone,
      'verification_source': _source,
      'bio': _bio,
    };
    f.forEach((k, v) {
      final c = controllers[k];
      if (c != null) {
        c.text = t(v);
      } else if (k == 'father_id') {
        _fatherId = v as int?;
      } else if (k == 'marriage_id') {
        _marriageId = v as int?;
      } else if (k == 'is_alive') {
        _alive = v as bool;
      } else if (k == 'gender') {
        _gender = v == 'female' ? Gender.female : Gender.male;
      } else if (k == 'verification') {
        _verification = Verification.fromApi(v as String?);
      }
    });
  }

  Future<void> _newBatn(FamilyStore store) async {
    final batn = await showDialog<({String name, bool inside})>(context: context, builder: (_) => const _BatnDialog());
    if (batn == null || batn.name.isEmpty || _fatherId == null) return;
    try {
      final m = await store.addMarriage(_fatherId!, batn.name, inside: batn.inside);
      if (mounted) setState(() => _marriageId = m.id);
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final me = context.watch<AuthStore>().me;
    final marriages = [
      ...(_fatherId == null ? const [] : store.genealogy.marriagesOf(_fatherId!)),
    ];
    // Never crash on a stored batn missing from the father's list; show it.
    final stored = store.genealogy.marriageById(_marriageId);
    if (stored != null && !marriages.any((m) => m.id == stored.id)) marriages.add(stored);
    final direct = (me?.capabilities.directEdit ?? false) && (!_isEdit || (_original?.can?.direct ?? true));
    const gap = SizedBox(height: 12);

    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'تعديل: ${widget.editing!.firstName}' : 'إضافة فرد جديد')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.emerald100, borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  const Icon(Icons.shield_outlined, color: AppColors.emerald800),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${me?.roleLabel ?? ''} • ${me?.scopeLabel ?? ''}\n'
                      '${direct ? 'سيتم الحفظ مباشرة في الشجرة.' : 'سيُرسل الطلب للمراجعة المركزية.'}',
                      style: const TextStyle(fontSize: 12.5, color: AppColors.emerald900, fontWeight: FontWeight.w600),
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
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'الاسم الأول الرسمي *'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'يرجى إدخال الاسم الأول.' : _server('first_name'),
                  ),
                  gap,
                  TextFormField(
                    controller: _nick,
                    decoration: const InputDecoration(labelText: 'الكنية أو اللقب (اختياري)'),
                    validator: (_) => _server('nickname'),
                  ),
                  gap,
                  SegmentedButton<Gender>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: Gender.male, label: Text('ذكر'), icon: Icon(Icons.male_rounded)),
                      ButtonSegment(value: Gender.female, label: Text('أنثى'), icon: Icon(Icons.female_rounded)),
                    ],
                    selected: {_gender},
                    onSelectionChanged: (s) => setState(() => _gender = s.first),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('على قيد الحياة'),
                    value: _alive,
                    onChanged: (v) => setState(() => _alive = v),
                  ),
                ],
              ),
            ),
            gap,
            SectionCard(
              title: 'الموقع في الشجرة',
              icon: Icons.account_tree_outlined,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PersonField(
                    label: 'الأب في السلسلة',
                    persons: store.persons.where((p) => p.gender == Gender.male).toList(),
                    value: _fatherId,
                    excludeId: widget.editing?.id,
                    onChanged: (id) => setState(() {
                      _fatherId = id;
                      _normalizeMarriage(store);
                    }),
                  ),
                  if (_server('father_id') != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, right: 12),
                      child: Text(_server('father_id')!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                    ),
                  gap,
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int?>(
                          key: ValueKey('m-$_fatherId-${marriages.length}'),
                          initialValue: _marriageId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'البطن / الزواج'),
                          validator: (_) => _server('marriage_id'),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('غير مصنف ببطن')),
                            for (final m in marriages)
                              DropdownMenuItem(value: m.id, child: Text(m.wifeName, overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setState(() => _marriageId = v),
                        ),
                      ),
                      // Marriages are added directly (no review), so editors only.
                      if (me?.capabilities.directEdit ?? false) ...[
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          tooltip: 'بطن جديد',
                          onPressed: _fatherId == null ? null : () => _newBatn(store),
                          icon: const Icon(Icons.add_rounded),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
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
                          controller: _birth,
                          keyboardType: const TextInputType.numberWithOptions(signed: true),
                          decoration: const InputDecoration(labelText: 'سنة الميلاد'),
                          validator: (v) => _yearValidator(v) ?? _server('birth_year'),
                        ),
                      ),
                      if (!_alive) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _death,
                            keyboardType: const TextInputType.numberWithOptions(signed: true),
                            decoration: const InputDecoration(labelText: 'سنة الوفاة'),
                            validator: (v) => _yearValidator(v) ?? _server('death_year'),
                          ),
                        ),
                      ],
                    ],
                  ),
                  gap,
                  TextFormField(controller: _birthPlace, decoration: const InputDecoration(labelText: 'مكان الميلاد')),
                  gap,
                  if (_original?.isMasked('current_place') ?? false)
                    const InfoRow(icon: Icons.home_outlined, label: 'الإقامة', value: '', masked: true)
                  else
                    TextFormField(controller: _place, decoration: const InputDecoration(labelText: 'مكان الإقامة / الموطن')),
                  if (!_alive) ...[
                    gap,
                    TextFormField(controller: _burial, decoration: const InputDecoration(labelText: 'مكان الدفن')),
                  ],
                  gap,
                  if (_original?.isMasked('phone') ?? false)
                    const InfoRow(icon: Icons.phone_outlined, label: 'الهاتف', value: '', masked: true)
                  else
                    TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(labelText: 'رقم الهاتف (بيانات حساسة)'),
                      validator: (_) => _server('phone'),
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
                    decoration: const InputDecoration(labelText: 'درجة التوثيق'),
                    items: [for (final v in Verification.values) DropdownMenuItem(value: v, child: Text(v.label))],
                    onChanged: (v) => setState(() => _verification = v ?? _verification),
                  ),
                  gap,
                  TextFormField(controller: _source, decoration: const InputDecoration(labelText: 'مصدر التوثيق')),
                  gap,
                  TextFormField(controller: _bio, maxLines: 3, decoration: const InputDecoration(labelText: 'نبذة')),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : _submit,
              icon: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
                  : Icon(direct ? Icons.save_rounded : Icons.send_rounded),
              label: Text(direct ? 'حفظ مباشرة في الشجرة' : 'إرسال للمراجعة المركزية'),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// Owns its controller so it outlives the dialog's closing animation.
class _BatnDialog extends StatefulWidget {
  const _BatnDialog();

  @override
  State<_BatnDialog> createState() => _BatnDialogState();
}

class _BatnDialogState extends State<_BatnDialog> {
  final _wife = TextEditingController();
  bool _inside = true;

  @override
  void dispose() {
    _wife.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('إضافة بطن / زواج'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(controller: _wife, decoration: const InputDecoration(labelText: 'اسم الزوجة أو الأسرة')),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: true, label: Text('داخل العائلة')),
              ButtonSegment(value: false, label: Text('من خارجها')),
            ],
            selected: {_inside},
            onSelectionChanged: (s) => setState(() => _inside = s.first),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () => Navigator.pop(context, (name: _wife.text.trim(), inside: _inside)),
          child: const Text('إضافة'),
        ),
      ],
    );
  }
}
