import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_exception.dart';
import '../data/repositories/family_repository.dart';
import '../models/app_role.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/person_picker.dart';
import 'user_activity_screen.dart';

/// Super admin: invite accounts, set roles and supervisor branches.
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  late Future<List<UserAccount>> _users = context.read<FamilyRepository>().users();

  void _reload() {
    // Block body: a setState closure must not return the Future it assigns.
    setState(() {
      _users = context.read<FamilyRepository>().users();
    });
  }

  Future<void> _edit([UserAccount? user]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.sand50,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => _UserForm(user: user),
    );
    if (saved == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة المستخدمين')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.person_add_rounded),
        label: const Text('دعوة عضو'),
      ),
      body: RefreshIndicator(
        onRefresh: () async => _reload(),
        child: FutureBuilder<List<UserAccount>>(
          future: _users,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            if (snap.hasError) {
              final msg = snap.error is ApiException ? (snap.error as ApiException).message : 'تعذر تحميل المستخدمين.';
              return ListView(children: [Padding(padding: const EdgeInsets.all(24), child: EmptyHint(msg))]);
            }
            final users = snap.data!;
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
                        Text(u.phone, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12, color: AppColors.ink500)),
                        const SizedBox(height: 4),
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

class _UserFormState extends State<_UserForm> {
  late final _name = TextEditingController(text: widget.user?.name);
  late final _phone = TextEditingController(text: widget.user?.phone);
  final _password = TextEditingController();
  late AppRole _role = widget.user?.role ?? AppRole.member;
  late int? _branch = widget.user?.branchRootPersonId;
  late int? _linked = widget.user?.linkedPersonId;
  late bool _active = widget.user?.isActive ?? true;
  Map<String, List<String>> _errors = const {};
  bool _saving = false;

  bool get _isNew => widget.user == null;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _errors = const {};
    });
    final fields = <String, dynamic>{
      'name': _name.text.trim(),
      'phone': _phone.text.trim(),
      'role': _role.apiValue,
      'branch_root_person_id': _role == AppRole.branchSupervisor ? _branch : null,
      'linked_person_id': _linked,
      if (!_isNew) 'is_active': _active,
      if (_password.text.isNotEmpty) 'password': _password.text,
    };
    final repo = context.read<FamilyRepository>();
    try {
      if (_isNew) {
        await repo.createUser(fields);
      } else {
        await repo.updateUser(widget.user!.id, fields);
      }
      if (!mounted) return;
      showToast(context, _isNew ? 'تم إنشاء الحساب. شارك رقم الهاتف وكلمة المرور مع صاحبه.' : 'تم حفظ الحساب.');
      Navigator.pop(context, true);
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

  @override
  Widget build(BuildContext context) {
    final persons = context.watch<FamilyStore>().persons;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_isNew ? 'دعوة عضو جديد' : 'تعديل الحساب',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            TextField(controller: _name, decoration: InputDecoration(labelText: 'الاسم', errorText: _err('name'))),
            const SizedBox(height: 10),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: 'رقم الهاتف (للدخول)', hintText: '+2189XXXXXXXX', errorText: _err('phone')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: _isNew ? 'كلمة مرور مؤقتة (8 أحرف على الأقل)' : 'كلمة مرور جديدة (اتركها فارغة للإبقاء)',
                errorText: _err('password'),
              ),
            ),
            const SizedBox(height: 14),
            SegmentedButton<AppRole>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: AppRole.superAdmin, label: Text('إدارة عليا')),
                ButtonSegment(value: AppRole.branchSupervisor, label: Text('مشرف فرع')),
                ButtonSegment(value: AppRole.member, label: Text('عضو')),
              ],
              selected: {_role},
              onSelectionChanged: (s) => setState(() => _role = s.first),
            ),
            if (_err('role') != null) Text(_err('role')!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
            if (_role == AppRole.branchSupervisor) ...[
              const SizedBox(height: 10),
              PersonField(label: 'الفرع (الجد الذي يبدأ منه نطاقه)', persons: persons, value: _branch, onChanged: (v) => setState(() => _branch = v)),
              if (_err('branch_root_person_id') != null)
                Text(_err('branch_root_person_id')!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
            ],
            const SizedBox(height: 10),
            PersonField(label: 'الشخص المرتبط بالحساب (اختياري)', persons: persons, value: _linked, onChanged: (v) => setState(() => _linked = v)),
            if (!_isNew)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('الحساب نشط'),
                subtitle: const Text('إيقاف الحساب يسجّل خروجه من كل الأجهزة'),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _saving ? null : _save, child: Text(_isNew ? 'إنشاء الحساب' : 'حفظ')),
          ],
        ),
      ),
    );
  }
}
