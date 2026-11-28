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

/// The signed-in account (GET /me). Branch scope lives here, not on [AppRole].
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
        'capabilities': capabilities.toJson(),
      };

  /// Which cached tree this account may reuse: same user, same privacy view.
  String get cacheOwner => '$id:${role.apiValue}:${capabilities.viewSensitive ? 's' : 'm'}';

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
      );
}
