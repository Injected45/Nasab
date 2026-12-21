import '../models/app_role.dart';
import '../models/person.dart';
import 'genealogy.dart';

/// What the server makes of an account (the twin of UserController::place
/// and MeResource::scopeLabel), for one saved without a connection. Anyone but
/// a super admin is a person of the tree, sees the whole tree or his own line
/// up to one of his ancestors with his descendants, and adds in his own
/// branch (owner, 2026-12-21).
abstract final class AccountRules {
  /// The fields that change what an account is; the server checks the whole
  /// account again when any of them is sent.
  static const fields = ['role', 'linked_person_id', 'view_scope', 'view_root_person_id'];

  /// The field and the message where the server would refuse the account.
  static (String, String)? refusal({
    required AppRole role,
    required int? linked,
    required String viewScope,
    required int? ceiling,
    required Genealogy g,
  }) {
    if (role == AppRole.superAdmin) return null;
    if (linked == null) return ('linked_person_id', 'اختر اسم المشترك من الشجرة.');
    if (viewScope != 'line') return null;
    if (ceiling == null) return ('view_root_person_id', 'اختر الجد الذي يرى نسبه حتى يبلغه.');
    if (!g.isUnder(linked, ceiling)) return ('view_root_person_id', 'هذا الاسم ليس من أجداده.');
    return null;
  }

  /// What the account sees, and where it adds when that is not its own branch.
  static String scopeLabel({
    required AppRole role,
    required String viewScope,
    required int? linked,
    required int? viewRoot,
    required int? branch,
    required Person? Function(int? id) byId,
  }) {
    if (role == AppRole.superAdmin) return 'كامل الشجرة';
    var label = viewScope != 'line'
        ? 'يرى الشجرة كاملة'
        : viewRoot == linked
        ? 'يرى نفسه وذريته'
        : 'يرى نسبه حتى ${byId(viewRoot)?.firstName ?? '؟'} وذريته';
    if (branch != null && branch != linked) label += ' • فرع ${byId(branch)?.firstName ?? '؟'}';
    return label;
  }
}
