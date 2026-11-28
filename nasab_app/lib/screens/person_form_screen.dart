import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/person.dart';
import '../models/stage.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/digits.dart';
import '../widgets/person_picker.dart';

/// Add a new person (child of [fatherId]) or edit [editing].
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
    _normalizeMarriage(store);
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

  void _submit() {
    if (!_form.currentState!.validate()) return;
    final store = context.read<FamilyStore>();
    if (_fatherId == null && !_isEdit && store.persons.isNotEmpty) {
      showToast(context, 'يرجى اختيار الأب في السلسلة.');
      return;
    }
    final birth = int.tryParse(_birth.text.trim());
    final death = _alive ? null : int.tryParse(_death.text.trim());
    if (birth != null && death != null && death < birth) {
      showToast(context, 'سنة الوفاة قبل سنة الميلاد.');
      return;
    }
    final base = widget.editing ?? const Person(id: 0, firstName: '');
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
    final result = _isEdit
        ? store.updatePerson(record)
        : store.addPerson(record);
    showToast(context, result.message);
    if (result.ok) Navigator.pop(context);
  }

  Future<void> _newBatn(FamilyStore store) async {
    final wife = TextEditingController();
    var inside = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('إضافة بطن / زواج'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                inputFormatters: kWesternDigits,
                controller: wife,
                decoration: const InputDecoration(
                  labelText: 'اسم الزوجة أو الأسرة',
                ),
              ),
              const SizedBox(height: 10),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('داخل العائلة')),
                  ButtonSegment(value: false, label: Text('من خارجها')),
                ],
                selected: {inside},
                onSelectionChanged: (s) => setLocal(() => inside = s.first),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && wife.text.trim().isNotEmpty && _fatherId != null) {
      final m = store.addMarriage(
        husbandId: _fatherId!,
        wifeName: wife.text.trim(),
        originType: inside ? 'داخل العائلة/القبيلة' : 'من خارج العائلة/القبيلة',
      );
      setState(() => _marriageId = m.id);
    }
    wife.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final marriages = _fatherId == null
        ? const []
        : store.genealogy.marriagesOf(_fatherId!);
    final direct = store.role.canDirectEdit;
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
                      '${store.role.label} • ${store.role.scopeLabel}\n'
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
                          key: ValueKey('m-$_fatherId-${marriages.length}'),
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
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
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
                    inputFormatters: kWesternDigits,
                    controller: _birthPlace,
                    decoration: const InputDecoration(
                      labelText: 'مكان الميلاد',
                    ),
                  ),
                  gap,
                  TextFormField(
                    inputFormatters: kWesternDigits,
                    controller: _place,
                    decoration: const InputDecoration(
                      labelText: 'مكان الإقامة / الموطن',
                    ),
                  ),
                  if (!_alive) ...[
                    gap,
                    TextFormField(
                      inputFormatters: kWesternDigits,
                      controller: _burial,
                      decoration: const InputDecoration(
                        labelText: 'مكان الدفن',
                      ),
                    ),
                  ],
                  gap,
                  TextFormField(
                    inputFormatters: kWesternDigits,
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(
                      labelText: 'رقم الهاتف (بيانات حساسة)',
                    ),
                  ),
                  gap,
                  TextFormField(
                    inputFormatters: kWesternDigits,
                    controller: _nationalId,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(
                      labelText: 'الرقم الوطني (بيانات حساسة)',
                      hintText: 'أرقام فقط',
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
                    inputFormatters: kWesternDigits,
                    controller: _source,
                    decoration: const InputDecoration(
                      labelText: 'مصدر التوثيق',
                    ),
                  ),
                  gap,
                  TextFormField(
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
              onPressed: _submit,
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
