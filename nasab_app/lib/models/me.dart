import 'app_role.dart';

class Capabilities {
  const Capabilities({
    required this.directEdit,
    required this.editLocked,
    required this.approve,
    required this.merge,
    required this.viewSensitive,
  });

  final bool directEdit;
  final bool editLocked;
  final bool approve;
  final bool merge;
  final bool viewSensitive;

  Map<String, dynamic> toJson() => {
        'direct_edit': directEdit,
        'edit_locked': editLocked,
        'approve': approve,
        'merge': merge,
        'view_sensitive': viewSensitive,
      };

  factory Capabilities.fromJson(Map<String, dynamic> j) => Capabilities(
        directEdit: j['direct_edit'] == true,
        editLocked: j['edit_locked'] == true,
        approve: j['approve'] == true,
        merge: j['merge'] == true,
        viewSensitive: j['view_sensitive'] == true,
      );
}

/// The signed-in account (GET /me). Branch and view scope live here, not on
/// [AppRole].
class Me {
  const Me({
    required this.id,
    required this.name,
    required this.phone,
    required this.role,
    required this.roleLabel,
    required this.scopeLabel,
    required this.capabilities,
    this.branchRootPersonId,
    this.linkedPersonId,
    this.viewScope = 'all',
    this.viewRootPersonId,
    this.viewBranchPersonId,
    this.simpleUi = false,
  });

  final int id;
  final String name;
  final String phone;
  final AppRole role;
  final String roleLabel;
  final String scopeLabel;
  final Capabilities capabilities;
  final int? branchRootPersonId;
  final int? linkedPersonId;

  /// 'all', or 'line': his own line up to [viewRootPersonId] and his
  /// descendants, all that the server sends him (owner, 2026-12-21).
  final String viewScope;
  final int? viewRootPersonId;

  /// One of his line whose whole offspring he sees (his father: his brothers;
  /// his grandfather: his uncles); null: his own (owner, 2026-12-22).
  final int? viewBranchPersonId;

  /// The shorter app (owner, 2026-12-23): no «الرئيسية» tab, and in «الإدارة»
  /// no «صلاحياتك», «الخصوصية» or «التصدير والنسخ الاحتياطي». Never for a super
  /// admin ([shortApp]).
  final bool simpleUi;

  /// Whether this account sees the shorter app.
  bool get shortApp => simpleUi && role != AppRole.superAdmin;

  /// Same shape as `GET /me`.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'role': role.apiValue,
        'role_label': roleLabel,
        'scope_label': scopeLabel,
        'branch_root_person_id': branchRootPersonId,
        'linked_person_id': linkedPersonId,
        'view_scope': viewScope,
        'view_root_person_id': viewRootPersonId,
        'view_branch_person_id': viewBranchPersonId,
        'simple_ui': simpleUi,
        'capabilities': capabilities.toJson(),
      };

  /// Which cached tree this account may reuse: same user, same privacy view,
  /// same part of the tree.
  String get cacheOwner =>
      '$id:${role.apiValue}:${capabilities.viewSensitive ? 's' : 'm'}'
      '${viewScope == 'line' ? ':$linkedPersonId-$viewRootPersonId${viewBranchPersonId == null ? '' : '-$viewBranchPersonId'}' : ''}';

  factory Me.fromJson(Map<String, dynamic> j) => Me(
        id: j['id'] as int,
        name: j['name'] as String,
        phone: j['phone'] as String,
        role: AppRole.fromApi(j['role'] as String),
        roleLabel: j['role_label'] as String,
        scopeLabel: j['scope_label'] as String,
        capabilities: Capabilities.fromJson((j['capabilities'] as Map).cast<String, dynamic>()),
        branchRootPersonId: j['branch_root_person_id'] as int?,
        linkedPersonId: j['linked_person_id'] as int?,
        viewScope: j['view_scope'] as String? ?? 'all',
        viewRootPersonId: j['view_root_person_id'] as int?,
        viewBranchPersonId: j['view_branch_person_id'] as int?,
        // An older server knows no such switch: the whole app.
        simpleUi: j['simple_ui'] as bool? ?? false,
      );
}
