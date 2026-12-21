import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_exception.dart';
import '../data/repositories/family_repository.dart';
import '../domain/genealogy.dart';
import '../domain/phone.dart';
import '../models/app_role.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/person_picker.dart';
import 'user_activity_screen.dart';

/// Super admin: the subscribers, what each sees and where he adds.
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  @override
  void initState() {
    super.initState();
    final store = context.read<FamilyStore>();
    // What each account did last is not in the tree: ask for it now.
    WidgetsBinding.instance.addPostFrameCallback((_) => store.refreshLists());
  }

  Future<void> _edit([UserAccount? user]) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.sand50,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _UserForm(user: user),
  );

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة المستخدمين')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.person_add_rounded),
        label: const Text('تسجيل مشترك'),
      ),
      body: RefreshIndicator(
        onRefresh: store.refreshLists,
        child: Builder(
          builder: (context) {
            if (!store.hasLists) {
              if (store.syncing) return const Center(child: CircularProgressIndicator());
              return ListView(
                children: const [Padding(padding: EdgeInsets.all(24), child: EmptyHint('تعذر تحميل المستخدمين.'))],
              );
            }
            final users = store.users;
            final never = users.where((u) => u.lastLoginAt == null).length;
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              itemCount: users.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                if (i == 0) {
                  return Text(
                    never == 0 ? 'كل الحسابات سبق لها الدخول.' : 'لم يدخل بعد: $never من ${users.length}',
                    style: TextStyle(fontWeight: FontWeight.w800, color: never == 0 ? AppColors.emerald800 : AppColors.danger),
                  );
                }
                final u = users[i - 1];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: u.isActive ? AppColors.emerald100 : AppColors.sand100,
                      child: Text(u.name.characters.first,
                          style: TextStyle(color: u.isActive ? AppColors.emerald900 : AppColors.ink500, fontWeight: FontWeight.w800)),
                    ),
                    title: Text(u.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${u.roleLabel} • ${u.scopeLabel}${u.isActive ? '' : ' • موقوف'}'),
                        // Under the name, not beside it: it left no room on a narrow phone.
                        Text(localPhone(u.phone), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12, color: AppColors.ink500)),
                        const SizedBox(height: 4),
                        if (store.isUnsentAccount(u.id))
                          const Padding(
                            padding: EdgeInsets.only(bottom: 4),
                            child: PillBadge('لم يُرسل بعد', tone: BadgeTone.gold, icon: Icons.cloud_upload_outlined),
                          ),
                        _LoginState(u.lastSeenAt ?? u.lastLoginAt),
                        TextButton.icon(
                          style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => UserActivityScreen(user: u))),
                          icon: const Icon(Icons.history_rounded, size: 18),
                          label: const Text('الإضافات والتعديلات'),
                        ),
                      ],
                    ),
                    onTap: () => _edit(u),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// When the account last used the app, or a red mark that it never has.
class _LoginState extends StatelessWidget {
  const _LoginState(this.at);
  final DateTime? at;

  @override
  Widget build(BuildContext context) {
    final at = this.at;
    final color = at == null ? AppColors.danger : AppColors.emerald800;
    return Row(
      children: [
        Icon(at == null ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, size: 16, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            at == null ? 'لم يدخل بعد' : 'آخر فتح للتطبيق: ${formatMoment(at)}',
            style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _UserForm extends StatefulWidget {
  const _UserForm({this.user});
  final UserAccount? user;

  @override
  State<_UserForm> createState() => _UserFormState();
}

/// A subscriber is a person of the tree: what he sees (his line up to one of
/// his ancestors, and his descendants) and whether he adds in his own branch
/// are set here, in a few taps (owner, 2026-12-21).
class _UserFormState extends State<_UserForm> {
  late final _name = TextEditingController(text: widget.user?.name);
  late final _phone = TextEditingController(text: widget.user == null ? null : localPhone(widget.user!.phone));
  late bool _admin = widget.user?.role == AppRole.superAdmin;

  /// What he may do with his branch: viewer, member or branchSupervisor.
  late AppRole _adds = switch (widget.user?.role) {
    null || AppRole.superAdmin => AppRole.member,
    final role => role,
  };
  late int? _linked = widget.user?.linkedPersonId;

  /// The ancestor his view reaches; null: the whole tree.
  late int? _ceiling = widget.user?.viewScope == 'line' ? widget.user!.viewRootPersonId : null;
  late bool _active = widget.user?.isActive ?? true;
  Map<String, List<String>> _errors = const {};
  bool _saving = false;

  bool get _isNew => widget.user == null;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  /// The highest of his line the app shows: كعب, or the first of a line that
  /// does not pass through him.
  int? _top(Genealogy g, int id) => g.ancestorsUpToKaab(id).lastOrNull?.id;

  void _pickLinked(Genealogy g, int id) => setState(() {
    final first = _linked == null;
    _linked = id;
    if (_name.text.trim().isEmpty) _name.text = g.shownNasabOf(id, limit: 4);
    // A new subscriber sees his line up to كعب; one who was moved keeps his
    // reach where it is still above him.
    if (first && _isNew) {
      _ceiling = _top(g, id);
    } else if (_ceiling != null && !g.isUnder(id, _ceiling!)) {
      _ceiling = _top(g, id);
    }
  });

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _errors = const {};
    });
    final fields = <String, dynamic>{
      'name': _name.text.trim(),
      'phone': _phone.text.trim(),
      'role': (_admin ? AppRole.superAdmin : _adds).apiValue,
      'linked_person_id': _linked,
      if (!_admin) ...{
        'view_scope': _ceiling == null ? 'all' : 'line',
        'view_root_person_id': _ceiling,
      },
      if (!_isNew) 'is_active': _active,
    };
    try {
      final done = await context.read<FamilyStore>().saveAccount(widget.user, fields);
      if (!mounted) return;
      showToast(context, done);
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errors = e.fieldErrors;
      });
      if (e.fieldErrors.isEmpty) showToast(context, e.message);
    } catch (_) {
      // Never leave the sheet stuck in "saving" on an unexpected error.
      if (!mounted) return;
      setState(() => _saving = false);
      showToast(context, 'حدث خطأ غير متوقع، حاول مرة أخرى.');
    }
  }

  String? _err(String k) => _errors[k]?.firstOrNull;

  Widget _error(String k) => _err(k) == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(_err(k)!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
        );

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final g = store.genealogy;
    final linked = g.byId(_linked);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_isNew ? 'تسجيل مشترك' : 'تعديل الحساب',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            PersonField(
              label: _admin ? 'اسمه في الشجرة (اختياري)' : 'اسمه في الشجرة',
              persons: store.persons,
              value: _linked,
              onChanged: (id) => _pickLinked(g, id),
            ),
            _error('linked_person_id'),
            const SizedBox(height: 10),
            TextField(controller: _name, decoration: InputDecoration(labelText: 'الاسم', errorText: _err('name'))),
            const SizedBox(height: 10),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: 'رقم الواتساب',
                hintText: '09XXXXXXXX',
                prefixIcon: const Icon(Icons.chat_rounded),
                errorText: _err('phone'),
              ),
            ),
            if (!_admin) ...[
              const SizedBox(height: 14),
              _Reach(g: g, linked: linked, value: _ceiling, onChanged: (v) => setState(() => _ceiling = v)),
              _error('view_root_person_id'),
              const SizedBox(height: 14),
              Text('الإضافة في ذريته', style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              SegmentedButton<AppRole>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: AppRole.viewer, label: Text('لا يضيف')),
                  ButtonSegment(value: AppRole.member, label: Text('بموافقتي')),
                  ButtonSegment(value: AppRole.branchSupervisor, label: Text('مباشرة')),
                ],
                selected: {_adds},
                onSelectionChanged: (s) => setState(() => _adds = s.first),
              ),
            ],
            _error('role'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('الإدارة العليا'),
              value: _admin,
              onChanged: (v) => setState(() => _admin = v),
            ),
            if (!_isNew)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('الحساب نشط'),
                subtitle: const Text('إيقاف الحساب يسجّل خروجه من كل الأجهزة'),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _saving ? null : _save, child: Text(_isNew ? 'تسجيل' : 'حفظ')),
          ],
        ),
      ),
    );
  }
}

/// «يرى نسبه حتى»: one of his ancestors up to كعب (his line from there down
/// to him, and his descendants), himself alone, or the whole tree.
class _Reach extends StatelessWidget {
  const _Reach({required this.g, required this.linked, required this.value, required this.onChanged});
  final Genealogy g;
  final Person? linked;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final line = linked == null ? const <Person>[] : g.ancestorsUpToKaab(linked!.id);
    // A reach set above كعب before stays on offer.
    final extra = value == null || line.any((p) => p.id == value) ? null : g.byId(value);
    final extraDegree = extra == null ? 0 : g.ancestorsOf(linked!.id).indexWhere((p) => p.id == extra.id);
    Widget name(Person p, int degree) => Row(
      children: [
        Expanded(
          child: Text(
            degree == 0
                ? 'نفسه وذريته فقط'
                : '${g.nameOf(p)}${(p.nickname ?? '').isEmpty ? '' : ' (${p.nickname})'}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (degree > 0) Text('$degree', style: const TextStyle(fontSize: 12, color: AppColors.ink500)),
      ],
    );
    return DropdownButtonFormField<int?>(
      key: ValueKey('reach-${linked?.id}'),
      initialValue: linked == null ? null : value,
      isExpanded: true,
      menuMaxHeight: 420,
      decoration: const InputDecoration(labelText: 'يرى نسبه حتى'),
      items: [
        const DropdownMenuItem(value: null, child: Text('الشجرة كاملة')),
        for (final (i, p) in line.indexed) DropdownMenuItem(value: p.id, child: name(p, i)),
        if (extra != null) DropdownMenuItem(value: extra.id, child: name(extra, extraDegree)),
      ],
      onChanged: linked == null ? null : onChanged,
    );
  }
}
