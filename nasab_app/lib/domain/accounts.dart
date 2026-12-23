import '../models/app_role.dart';
import '../models/person.dart';
import 'genealogy.dart';

/// What the server makes of an account (the twin of UserController::place
/// and MeResource::scopeLabel), for one saved without a connection. Anyone but
/// a super admin is a person of the tree, sees the whole tree or his own line
/// up to one of his ancestors (owner, 2026-12-21) with the whole offspring of
/// one of that line: his own, his father's (his brothers), his grandfather's
/// (his uncles), and so on up to that ancestor (owner, 2026-12-22), and adds
/// in his own branch.
abstract final class AccountRules {
  /// The fields that change what an account is; the server checks the whole
  /// account again when any of them is sent.
  static const fields = ['role', 'linked_person_id', 'view_scope', 'view_root_person_id', 'view_branch_person_id'];

  /// [linked], then each parent up: the father, or a mother he is recorded
  /// under alone (LineageService::ancestorIds).
  static List<int> lineOf(int linked, Person? Function(int? id) byId) {
    final line = <int>[];
    for (var p = byId(linked); p != null && !line.contains(p.id); p = byId(p.fatherId ?? p.motherId)) {
      line.add(p.id);
    }
    return line;
  }

  /// أبوفراج بن محمود بن الشوبكي: a new subscriber of his offspring sees all
  /// of it at first (owner, 2026-12-23). The name repeats under him (206,
  /// 228), so he is named by his id.
  static const abuFarajId = 152;

  /// What a new subscriber sees until the administration sets it for him
  /// (owner, 2026-12-23): his line up to محمد «برعاص», and the whole
  /// offspring of أبوفراج when he is of it, else of his father's grandfather
  /// («أعمام أبيه وفروعهم»), never above برعاص. Null when he is not of
  /// برعاص's offspring: the form then gives his line up to كعب, as before.
  static ({int ceiling, int branch})? newcomerView(Genealogy g, int linked) {
    final top = g.baras;
    if (top == null) return null;
    final up = lineOf(linked, g.byId);
    final at = up.indexOf(top.id);
    if (at < 1) return null;
    final faraj = up.indexOf(abuFarajId);
    return (ceiling: top.id, branch: up[faraj > 0 && faraj < at ? faraj : (at < 3 ? at : 3)]);
  }

  /// The field and the message where the server would refuse the account.
  /// [branchSent]: the branch is in what is saved (an old value that no
  /// longer fits is narrowed by [branchFor] instead).
  static (String, String)? refusal({
    required AppRole role,
    required int? linked,
    required String viewScope,
    required int? ceiling,
    int? branch,
    bool branchSent = false,
    required Genealogy g,
  }) {
    if (role == AppRole.superAdmin) return null;
    if (linked == null) return ('linked_person_id', 'اختر اسم المشترك من الشجرة.');
    if (viewScope != 'line') return null;
    if (ceiling == null) return ('view_root_person_id', 'اختر الجد الذي يرى نسبه حتى يبلغه.');
    final up = lineOf(linked, g.byId);
    final at = up.indexOf(ceiling);
    if (at < 0) return ('view_root_person_id', 'هذا الاسم ليس من أجداده.');
    if (branchSent && branch != null && branch != linked && !up.take(at + 1).contains(branch)) {
      return (
        'view_branch_person_id',
        up.contains(branch) ? 'الفروع التي يراها لا تعلو الجد الذي يرى نسبه حتى يبلغه.' : 'هذا الاسم ليس من أجداده.',
      );
    }
    return null;
  }

  /// The branch the server keeps: one of his line up to the ceiling. Himself,
  /// one that no longer fits, or the whole tree: none (his own).
  static int? branchFor({
    required String viewScope,
    required int? linked,
    required int? ceiling,
    required int? branch,
    required Person? Function(int? id) byId,
  }) {
    if (viewScope != 'line' || linked == null || branch == null || branch == linked) return null;
    final up = lineOf(linked, byId);
    final at = up.indexOf(ceiling ?? -1);
    return at >= 0 && up.take(at + 1).contains(branch) ? branch : null;
  }

  /// The branches he sees, by how far up their ancestor is: the twin of
  /// MeResource::branchWords.
  static String branchWords(int degree, String? name) => switch (degree) {
    0 => 'ذريته',
    1 => 'إخوته وفروعهم',
    2 => 'أعمامه وفروعهم',
    3 => 'أعمام أبيه وفروعهم',
    4 => 'أعمام جده وفروعهم',
    _ => 'كل ذرية ${name ?? '؟'}',
  };

  /// What the account sees, and where it adds when that is not its own branch.
  static String scopeLabel({
    required AppRole role,
    required String viewScope,
    required int? linked,
    required int? viewRoot,
    int? viewBranch,
    required int? branch,
    required Person? Function(int? id) byId,
  }) {
    if (role == AppRole.superAdmin) return 'كامل الشجرة';
    String wide() {
      if (viewBranch == null || linked == null) return branchWords(0, null);
      final up = lineOf(linked, byId);
      final top = up.indexOf(viewRoot ?? -1), degree = up.indexOf(viewBranch);
      return top < 0 || degree < 0 || degree > top ? branchWords(0, null) : branchWords(degree, byId(viewBranch)?.firstName);
    }

    var label = viewScope != 'line'
        ? 'يرى الشجرة كاملة'
        : viewRoot == linked
        ? 'يرى نفسه وذريته'
        : 'يرى نسبه حتى ${byId(viewRoot)?.firstName ?? '؟'} و${wide()}';
    if (branch != null && branch != linked) label += ' • فرع ${byId(branch)?.firstName ?? '؟'}';
    return label;
  }
}
