import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_exception.dart';
import '../data/repositories/family_repository.dart';
import '../domain/account_search.dart';
import '../domain/accounts.dart';
import '../domain/genealogy.dart';
import '../domain/phone.dart';
import '../domain/tree_cut.dart';
import '../models/app_role.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/digits.dart';
import '../widgets/text_editing.dart';
import '../widgets/person_picker.dart';
import 'user_activity_screen.dart';

/// Super admin: the subscribers, what each sees and where he adds.
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  /// Opens the phone's dialer on a number; replaced in tests.
  static Future<bool> Function(Uri) dial = launchUrl;

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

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
            final all = store.users;
            final search = AccountSearch(_query.text);
            final sections = AccountSections.of(all);
            // Searched inside each list, so its own order stays among equals.
            final activated = search.apply(sections.activated);
            final waiting = search.apply(sections.waiting);
            final stopped = search.apply(sections.stopped);
            final found = activated.length + waiting.length + stopped.length;
            Widget tile(UserAccount u, Color color) => _AccountTile(
              key: ValueKey('user-${u.id}'),
              user: u,
              number: sections.numberOf(u),
              color: color,
              unsent: store.isUnsentAccount(u.id),
              onEdit: () => _edit(u),
            );
            // Built as they come on the screen: a long list stays light.
            final rows = <Widget Function()>[
              // In the list, not above it: a short phone keeps the room for the accounts.
              () => TextField(
                selectionWidthStyle: kTightSelection,
                contextMenuBuilder: editMenu,
                selectAllOnFocus: false,
                key: const Key('users-search'),
                controller: _query,
                inputFormatters: kWesternDigits,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: 'ابحث بالاسم أو برقم الهاتف…',
                  suffixIcon: _query.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'مسح البحث',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(_query.clear),
                        ),
                ),
              ),
              if (!search.isEmpty)
                () => found == 0
                    ? const EmptyHint('لا توجد نتائج مطابقة.')
                    : Text(
                        'النتائج: $found من ${all.length}',
                        key: const Key('users-search-count'),
                        style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.emerald800),
                      ),
              if (activated.isNotEmpty)
                () => _SectionHeader(
                  key: const Key('users-activated'),
                  title: 'مستخدمون مفعّلون',
                  count: activated.length,
                  color: _AccountNumber.on,
                ),
              for (final u in activated) () => tile(u, _AccountNumber.on),
              if (waiting.isNotEmpty)
                () => _SectionHeader(
                  key: const Key('users-waiting'),
                  title: 'مستخدمون غير مفعّلين',
                  count: waiting.length,
                  color: _AccountNumber.off,
                )
              else if (search.isEmpty && all.isNotEmpty)
                () => const Text(
                  'كل الحسابات سبق لها الدخول.',
                  style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.emerald800),
                ),
              for (final u in waiting) () => tile(u, _AccountNumber.off),
              if (stopped.isNotEmpty)
                () => _SectionHeader(
                  key: const Key('users-stopped'),
                  title: 'مستخدمون موقوفون',
                  count: stopped.length,
                  color: _AccountNumber.stopped,
                ),
              for (final u in stopped) () => tile(u, _AccountNumber.stopped),
            ];
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              itemCount: rows.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) => rows[i](),
            );
          },
        ),
      ),
    );
  }
}

/// A list's title, with how many accounts are in it.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({super.key, required this.title, required this.count, required this.color});
  final String title;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.ink900)),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
          child: Text('$count', style: TextStyle(fontWeight: FontWeight.w900, color: color)),
        ),
      ],
    ),
  );
}

/// The account's number in its list: green once it has entered the app,
/// orange while it has not, red when it is stopped (owner, 2026-12-24).
class _AccountNumber extends StatelessWidget {
  const _AccountNumber({super.key, required this.number, required this.color});
  final int number;
  final Color color;

  static const on = AppColors.emerald700;
  static const off = AppColors.orange600;
  static const stopped = AppColors.danger;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: switch (color) {
      on => 'مفعّل',
      off => 'لم يفعّل بعد',
      _ => 'موقوف',
    },
    child: CircleAvatar(
      radius: 18,
      backgroundColor: color,
      child: Text(
        '$number',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: number > 99 ? 12 : 15),
      ),
    ),
  );
}

/// One account: its name only, and all of it once tapped (owner, 2026-12-24:
/// «طي حاويات المستخدمين ولا يظهر إلا اسم المستخدم»).
class _AccountTile extends StatelessWidget {
  const _AccountTile({
    super.key,
    required this.user,
    required this.number,
    required this.color,
    required this.unsent,
    required this.onEdit,
  });
  final UserAccount user;
  final int number;
  final Color color;
  final bool unsent;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final u = user;
    const small = TextStyle(fontSize: 12, color: AppColors.ink500);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        // Kept open while the list is searched or reloaded.
        key: PageStorageKey<String>('user-tile-${u.id}'),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: _AccountNumber(key: Key('user-number-${u.id}'), number: number, color: color),
        title: Text(u.name, style: const TextStyle(fontWeight: FontWeight.w800)),
        expandedAlignment: AlignmentDirectional.centerStart.resolve(Directionality.of(context)),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
        children: [
          // What he may do and see, plain to read (owner, 2026-12-24).
          Text(
            '${u.roleLabel} • ${u.scopeLabel}${u.isActive ? '' : ' • موقوف'}',
            key: Key('user-reach-${u.id}'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.emerald800),
          ),
          // Under the name, not beside it: it left no room on a narrow phone.
          // A tap calls him (owner, 2026-12-24).
          if (u.phone.isEmpty)
            const SizedBox.shrink()
          else
            TextButton.icon(
              key: Key('user-call-${u.id}'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                foregroundColor: AppColors.emerald700,
              ),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final opened = await UsersScreen.dial(Uri(scheme: 'tel', path: u.phone)).catchError((_) => false);
                if (!opened) messenger.showSnackBar(const SnackBar(content: Text('تعذر فتح الاتصال على هذا الجهاز.')));
              },
              icon: const Icon(Icons.call_rounded, size: 18),
              label: Text(
                localPhone(u.phone),
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          const SizedBox(height: 4),
          if (unsent)
            const Padding(
              padding: EdgeInsets.only(bottom: 4),
              child: PillBadge('لم يُرسل بعد', tone: BadgeTone.gold, icon: Icons.cloud_upload_outlined),
            ),
          if (u.firstLoginAt case final first?) Text('أول دخول للتطبيق: ${formatMoment(first)}', style: small),
          _LoginState(u.lastSeenAt ?? u.lastLoginAt),
          Wrap(
            spacing: 12,
            children: [
              TextButton.icon(
                key: Key('user-edit-${u.id}'),
                style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                onPressed: onEdit,
                icon: const Icon(Icons.edit_rounded, size: 18),
                label: const Text('تعديل الحساب'),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => UserActivityScreen(user: u))),
                icon: const Icon(Icons.history_rounded, size: 18),
                label: const Text('الإضافات والتعديلات'),
              ),
            ],
          ),
        ],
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
/// his ancestors, and the branches of one of that line: his own, his
/// brothers', his uncles' and so on) and whether he adds in his own branch
/// are set here, in a few taps (owner, 2026-12-21 and 2026-12-22).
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

  /// The one of his line whose whole offspring he sees; null: his own.
  late int? _wide = widget.user?.viewScope == 'line' ? widget.user!.viewBranchPersonId : null;
  late bool _active = widget.user?.isActive ?? true;

  /// The shorter app; on for a new subscriber (owner, 2026-12-23).
  late bool _simple = widget.user?.simpleUi ?? true;

  /// The reach or the branches were chosen by hand on this form.
  bool _reachSet = false;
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
    _linked = id;
    if (_name.text.trim().isEmpty) _name.text = g.shownNasabOf(id, limit: 4);
    // A new subscriber sees what every new one sees (owner, 2026-12-23: up to
    // برعاص, with أبوفراج's offspring) until it is set by hand; one who was
    // moved keeps his reach where it is still above him.
    if (_isNew && !_reachSet) {
      final view = AccountRules.newcomerView(g, id);
      _ceiling = view?.ceiling ?? _top(g, id);
      _wide = view?.branch;
    } else if (_ceiling != null && !g.isUnder(id, _ceiling!)) {
      _ceiling = _top(g, id);
    }
    _narrow(g);
  });

  /// A branch above the new ceiling, or off his new line, goes back to his own.
  void _narrow(Genealogy g) => _wide = AccountRules.branchFor(
    viewScope: _ceiling == null ? 'all' : 'line',
    linked: _linked,
    ceiling: _ceiling,
    branch: _wide,
    byId: g.byId,
  );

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
        'view_branch_person_id': _ceiling == null ? null : _wide,
        'simple_ui': _simple,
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

  /// Deletes the account, once confirmed (owner, 2026-12-23): it is stopped
  /// and the app closes for him; it opens again only if he is registered
  /// anew. The tree is not touched.
  Future<void> _delete() async {
    final account = widget.user!;
    final store = context.read<FamilyStore>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف المستخدم'),
        content: Text(
          'حذف حساب «${account.name}»؟\n'
          'يُقفل التطبيق عنده، ولا يفتح إلا إذا سجّلته من جديد. الشجرة لا تتأثر.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            key: const Key('delete-user-confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    final r = await store.deleteAccount(account);
    if (!mounted) return;
    showToast(context, r.message);
    if (r.ok) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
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
            TextField(
              selectionWidthStyle: kTightSelection,
              contextMenuBuilder: editMenu,
              selectAllOnFocus: false,
              controller: _name,
              inputFormatters: kWesternDigits,
              decoration: InputDecoration(labelText: 'الاسم', errorText: _err('name')),
            ),
            const SizedBox(height: 10),
            TextField(
              selectionWidthStyle: kTightSelection,
              contextMenuBuilder: editMenu,
              selectAllOnFocus: false,
              controller: _phone,
              keyboardType: TextInputType.phone,
              inputFormatters: kWesternDigits,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: 'رقم الواتساب',
                hintText: '09XXXXXXXX',
                prefixIcon: const Icon(Icons.chat_rounded),
                errorText: _err('phone'),
              ),
            ),
            if (!_admin) ...[
              const SizedBox(height: 18),
              _Heading('ما يراه'),
              const SizedBox(height: 8),
              _Reach(
                g: g,
                linked: linked,
                value: _ceiling,
                onChanged: (v) => setState(() {
                  _reachSet = true;
                  _ceiling = v;
                  _narrow(g);
                }),
              ),
              _error('view_root_person_id'),
              if (linked != null && _ceiling != null && _ceiling != linked.id) ...[
                const SizedBox(height: 10),
                _Branches(
                  g: g,
                  linked: linked,
                  ceiling: _ceiling!,
                  value: _wide,
                  onChanged: (v) => setState(() {
                    _reachSet = true;
                    _wide = v;
                  }),
                ),
                _error('view_branch_person_id'),
              ],
              if (linked != null) _Seen(g: g, linked: linked.id, ceiling: _ceiling, wide: _wide),
              const SizedBox(height: 18),
              _Heading('الإضافة في ذريته'),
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
              // Seeing wider gives no more to add to (owner, 2026-12-22: by default).
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('في ذريته وحدها، مهما اتسع ما يراه.', style: TextStyle(fontSize: 12, color: AppColors.ink500)),
              ),
            ],
            _error('role'),
            const SizedBox(height: 18),
            _Heading('الحساب'),
            if (!_admin)
              SwitchListTile(
                key: const Key('simple-ui'),
                contentPadding: EdgeInsets.zero,
                title: const Text('الواجهة المختصرة'),
                subtitle: const Text('بلا «الرئيسية»، وبلا «صلاحياتك» و«الخصوصية» و«التصدير» في الإدارة'),
                value: _simple,
                onChanged: (v) => setState(() => _simple = v),
              ),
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
            // Any account but his own (owner, 2026-12-23).
            if (!_isNew && widget.user!.id != store.me?.id) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('delete-user'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: const BorderSide(color: AppColors.danger),
                ),
                onPressed: _saving ? null : _delete,
                icon: const Icon(Icons.person_remove_rounded),
                label: const Text('حذف المستخدم'),
              ),
            ],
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

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800));
}

/// «ويرى من الفروع»: the whole offspring of one of his line, from his own up
/// to the ceiling: his brothers' (his father's), his uncles' (his
/// grandfather's), and so on (owner, 2026-12-22).
class _Branches extends StatelessWidget {
  const _Branches({required this.g, required this.linked, required this.ceiling, required this.value, required this.onChanged});
  final Genealogy g;
  final Person linked;
  final int ceiling;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final up = AccountRules.lineOf(linked.id, g.byId);
    final top = up.indexOf(ceiling);
    final line = top < 0 ? [linked.id] : up.sublist(0, top + 1);
    Widget item(int degree) {
      final p = g.byId(line[degree]);
      final name = p?.firstName;
      // Far up, by name as «يرى نسبه حتى» shows it: a line can repeat a name
      // (عبدالمولى بن عبدالمولى), and the number tells them apart.
      final words = switch (degree) {
        0 => 'ذريته فقط',
        <= 4 => AccountRules.branchWords(degree, name),
        _ => 'كل ذرية ${p == null ? '؟' : g.nameOf(p)}${(p?.nickname ?? '').isEmpty ? '' : ' (${p!.nickname})'}',
      };
      return Row(
        children: [
          Expanded(child: Text(words, overflow: TextOverflow.ellipsis)),
          if (degree > 0)
            Text(degree <= 4 ? 'ذرية ${name ?? '؟'}' : '$degree', style: const TextStyle(fontSize: 12, color: AppColors.ink500)),
        ],
      );
    }

    return DropdownButtonFormField<int?>(
      key: ValueKey('branches-${linked.id}-$ceiling'),
      initialValue: line.skip(1).contains(value) ? value : null,
      isExpanded: true,
      menuMaxHeight: 420,
      decoration: const InputDecoration(labelText: 'ويرى من الفروع'),
      items: [for (final (i, id) in line.indexed) DropdownMenuItem(value: i == 0 ? null : id, child: item(i))],
      onChanged: onChanged,
    );
  }
}

/// How many of the tree's names he will see, counted by the server's rules.
class _Seen extends StatelessWidget {
  const _Seen({required this.g, required this.linked, required this.ceiling, required this.wide});
  final Genealogy g;
  final int linked;
  final int? ceiling;
  final int? wide;

  @override
  Widget build(BuildContext context) {
    final all = g.persons.length;
    final seen = ceiling == null ? all : seenPart(g.persons, g.marriages, self: linked, ceiling: ceiling!, branch: wide).persons.length;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        'الأسماء التي يراها: $seen من $all',
        key: const ValueKey('seen-count'),
        style: const TextStyle(fontSize: 12, color: AppColors.emerald800, fontWeight: FontWeight.w700),
      ),
    );
  }
}
