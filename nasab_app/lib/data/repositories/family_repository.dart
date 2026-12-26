import 'dart:typed_data';

import '../../models/app_role.dart';
import '../../models/family_document.dart';
import '../../models/family_event.dart';
import '../../models/marriage.dart';
import '../../models/person.dart';
import '../../models/suggestion.dart';
import '../../models/tree_scope.dart';
import '../offline_pack.dart';

export '../../models/tree_scope.dart';

class TreeSnapshot {
  const TreeSnapshot({required this.version, required this.persons, required this.marriages, this.scope});
  final int version;
  final List<Person> persons;
  final List<Marriage> marriages;

  /// Null: the whole tree.
  final TreeScopeInfo? scope;
}

class TreeDelta {
  const TreeDelta({
    required this.version,
    required this.persons,
    required this.marriages,
    this.deletedPersons = const [],
    this.deletedMarriages = const [],
    this.scope,
  });
  final int version;
  final TreeScopeInfo? scope;
  final List<Person> persons;
  final List<Marriage> marriages;
  final List<int> deletedPersons;
  final List<int> deletedMarriages;
}

/// Outcome of a person write: applied now, or queued for central review.
sealed class WriteResult {
  const WriteResult(this.message, {this.local = false});
  final String message;

  /// Saved on this device only: there was no connection, and it is sent when
  /// the connection returns.
  final bool local;
}

class Applied extends WriteResult {
  const Applied(this.person, super.message, {super.local});
  final Person person;
}

class Queued extends WriteResult {
  const Queued(this.requestId, super.message, {super.local});
  final int requestId;
}

/// What a member proposed: a person added or edited, or a wife added to the
/// husband in [ChangeRequestItem.personId] or her name corrected (owner,
/// 2026-12-23), whose marriage is `marriage_id` in the payload.
enum RequestKind {
  add('add'),
  edit('edit'),
  wifeAdd('wife_add'),
  wifeEdit('wife_edit');

  const RequestKind(this.apiValue);
  final String apiValue;

  bool get isWife => this == wifeAdd || this == wifeEdit;

  static RequestKind fromApi(Object? v) => values.firstWhere((k) => k.apiValue == v, orElse: () => add);
}

/// A marriage write: the marriage as the server saved it, or the proposal it
/// became for a member ([queued]).
typedef MarriageWrite = ({Marriage? marriage, Queued? queued});

enum RequestStatus {
  pending('بانتظار المراجعة'),
  approved('معتمد'),
  rejected('مرفوض');

  const RequestStatus(this.label);
  final String label;
}

class ChangeRequestItem {
  const ChangeRequestItem({
    required this.id,
    required this.kind,
    required this.status,
    required this.payload,
    required this.requesterName,
    this.personId,
    this.current,
    this.reviewNote,
    this.createdAt,
  });

  final int id;
  final RequestKind kind;
  final RequestStatus status;
  final int? personId;

  /// Proposed values, API field names.
  final Map<String, dynamic> payload;

  /// Present values of the changed fields (approvers only).
  final Map<String, dynamic>? current;
  final String requesterName;
  final String? reviewNote;
  final DateTime? createdAt;

  ChangeRequestItem withPayload(Map<String, dynamic> payload) => _with(payload, personId);

  ChangeRequestItem withPerson(int personId) => _with(payload, personId);

  ChangeRequestItem _with(Map<String, dynamic> payload, int? personId) => ChangeRequestItem(
        id: id,
        kind: kind,
        status: status,
        payload: payload,
        requesterName: requesterName,
        personId: personId,
        current: current,
        reviewNote: reviewNote,
        createdAt: createdAt,
      );

  factory ChangeRequestItem.fromApi(Map<String, dynamic> j) => ChangeRequestItem(
        id: j['id'] as int,
        kind: RequestKind.fromApi(j['type']),
        status: RequestStatus.values.byName(j['status'] as String),
        personId: j['person_id'] as int?,
        payload: (j['payload'] as Map).cast<String, dynamic>(),
        current: (j['current'] as Map?)?.cast<String, dynamic>(),
        requesterName: ((j['requested_by'] as Map?)?['name'] as String?) ?? '—',
        reviewNote: j['review_note'] as String?,
        createdAt: j['created_at'] == null ? null : DateTime.parse(j['created_at'] as String).toLocal(),
      );
}

class ExportJob {
  const ExportJob({required this.id, required this.status, this.downloadUrl, this.error});
  final int id;
  final String status; // queued | done | failed
  final String? downloadUrl;
  final String? error;

  bool get done => status == 'done';
  bool get failed => status == 'failed';

  factory ExportJob.fromApi(Map<String, dynamic> j) => ExportJob(
        id: j['id'] as int,
        status: j['status'] as String,
        downloadUrl: j['download_url'] as String?,
        error: j['error'] as String?,
      );
}

class UserAccount {
  const UserAccount({
    required this.id,
    required this.name,
    required this.phone,
    required this.role,
    required this.roleLabel,
    required this.scopeLabel,
    required this.isActive,
    this.branchRootPersonId,
    this.linkedPersonId,
    this.viewScope = 'all',
    this.viewRootPersonId,
    this.viewBranchPersonId,
    this.simpleUi = false,
    this.lastLoginAt,
    this.firstLoginAt,
    this.lastSeenAt,
  });

  final int id;
  final String name;
  final String phone;
  final AppRole role;
  final String roleLabel;
  final String scopeLabel;
  final bool isActive;
  final int? branchRootPersonId;
  final int? linkedPersonId;

  /// 'all', or 'line': his line up to [viewRootPersonId] and the whole
  /// offspring of [viewBranchPersonId], one of that line (null: his own).
  final String viewScope;
  final int? viewRootPersonId;
  final int? viewBranchPersonId;

  /// The shorter app: see [Me.simpleUi].
  final bool simpleUi;
  final DateTime? lastLoginAt;

  /// Its first sign-in: the account was activated then (owner, 2026-12-24).
  final DateTime? firstLoginAt;

  /// When the account last used the app (the sign-in may be weeks older).
  final DateTime? lastSeenAt;

  /// When it was activated, as far as is known: a server that does not send
  /// the first sign-in still sends the last one. Null: it never entered the app.
  DateTime? get activatedAt => firstLoginAt ?? lastLoginAt ?? lastSeenAt;

  factory UserAccount.fromApi(Map<String, dynamic> j) => UserAccount(
        id: j['id'] as int,
        name: j['name'] as String,
        phone: j['phone'] as String,
        role: AppRole.fromApi(j['role'] as String),
        roleLabel: j['role_label'] as String,
        scopeLabel: j['scope_label'] as String,
        isActive: j['is_active'] as bool? ?? true,
        branchRootPersonId: j['branch_root_person_id'] as int?,
        linkedPersonId: j['linked_person_id'] as int?,
        viewScope: j['view_scope'] as String? ?? 'all',
        viewRootPersonId: j['view_root_person_id'] as int?,
        viewBranchPersonId: j['view_branch_person_id'] as int?,
        simpleUi: j['simple_ui'] as bool? ?? false,
        lastLoginAt: j['last_login_at'] == null ? null : DateTime.parse(j['last_login_at'] as String).toLocal(),
        firstLoginAt: j['first_login_at'] == null ? null : DateTime.parse(j['first_login_at'] as String).toLocal(),
        lastSeenAt: j['last_seen_at'] == null ? null : DateTime.parse(j['last_seen_at'] as String).toLocal(),
      );
}

/// An account's recent activity and its whole-history totals.
class UserActivity {
  const UserActivity({this.items = const [], this.added = 0, this.edited = 0, this.pending = 0, this.truncated = false});
  final List<ActivityItem> items;

  /// Persons added and edits that reached the tree, directly or by approval.
  final int added;
  final int edited;

  /// Proposals still waiting for approval.
  final int pending;

  /// Whether [items] is only the newest part.
  final bool truncated;

  factory UserActivity.fromApi(Map<String, dynamic> j) {
    final meta = (j['meta'] as Map?) ?? const {};
    return UserActivity(
      items: [for (final e in (j['data'] as List? ?? const [])) ActivityItem.fromApi((e as Map).cast<String, dynamic>())],
      added: meta['added'] as int? ?? 0,
      edited: meta['edited'] as int? ?? 0,
      pending: meta['pending'] as int? ?? 0,
      truncated: meta['truncated'] as bool? ?? false,
    );
  }
}

/// One thing an account did: a direct change, a proposed one, or an event.
class ActivityItem {
  const ActivityItem({
    required this.action,
    this.personId,
    this.personName,
    this.fields = const [],
    this.status,
    this.note,
    this.detail,
    this.createdAt,
  });
  final String action;
  final int? personId;
  final String? personName;

  /// API names of the fields an edit changed (never their values).
  final List<String> fields;

  /// For a proposed change: what became of it.
  final RequestStatus? status;
  final String? note;
  final String? detail;
  final DateTime? createdAt;

  /// Arabic names of the fields a write may change.
  static const fieldLabels = {
    'first_name': 'الاسم',
    'nickname': 'الكنية',
    'father_id': 'الأب',
    'mother_id': 'الأم',
    'gender': 'الجنس',
    'stage': 'المرحلة',
    'verification_source': 'مصدر التوثيق',
    'marriage_id': 'البطن',
    'wife_name': 'اسم الزوجة',
    'wife_info': 'معلومات الزوجة',
    'wife_id': 'سجل الزوجة',
    'birth_year': 'الميلاد',
    'death_year': 'الوفاة',
    'birth_place': 'مكان الميلاد',
    'current_place': 'الإقامة',
    'burial_place': 'المدفن',
    'bio': 'النبذة',
    'phone': 'الهاتف',
    'national_id': 'الرقم الوطني',
    'verification': 'التوثيق',
    'is_alive': 'الحالة',
  };

  String get actionLabel => AuditEntry.labels[action] ?? action;

  List<String> get changedLabels => [for (final f in fields) ?fieldLabels[f]];

  factory ActivityItem.fromApi(Map<String, dynamic> j) => ActivityItem(
        action: j['action'] as String,
        personId: j['person_id'] as int?,
        personName: j['person_name'] as String?,
        fields: [for (final f in (j['fields'] as List? ?? const [])) f as String],
        status: j['status'] == null ? null : RequestStatus.values.byName(j['status'] as String),
        note: j['note'] as String?,
        detail: j['detail'] as String?,
        createdAt: j['created_at'] == null ? null : DateTime.parse(j['created_at'] as String).toLocal(),
      );
}

/// One change of a person, for the history on his page.
class AuditEntry {
  const AuditEntry({required this.action, required this.userName, this.fields = const [], this.createdAt});
  final String action;
  final String userName;

  /// API names of the fields it changed (never their values).
  final List<String> fields;
  final DateTime? createdAt;

  static const labels = {
    'person.created': 'إضافة',
    'person.updated': 'تعديل',
    'person.merged': 'دمج',
    'person.deleted': 'حذف فرع',
    'person.restored': 'استعادة فرع',
    'marriage.created': 'إضافة زوجة',
    'marriage.updated': 'تعديل زوجة',
    'narration.uploaded': 'رفع مروية',
    'narration.deleted': 'حذف مروية',
    'image.uploaded': 'رفع صورة مصدر',
    'image.deleted': 'حذف صورة مصدر',
    'document.created': 'رفع وثيقة',
    'document.updated': 'تعديل وثيقة',
    'document.deleted': 'حذف وثيقة',
    'request.add': 'طلب إضافة',
    'request.edit': 'طلب تعديل',
    'request.wife_add': 'طلب إضافة زوجة',
    'request.wife_edit': 'طلب تعديل اسم زوجة',
    'request.approved': 'اعتماد طلب',
    'request.rejected': 'رفض طلب',
    'event.posted': 'نشر مناسبة',
    'user.created': 'إنشاء حساب',
    'user.updated': 'تعديل حساب',
    'settings.updated': 'تغيير الإعدادات',
    'tree.imported': 'استيراد الشجرة',
    'chat.deleted': 'حذف رسالة',
    'chat.cleared': 'مسح محادثة',
  };

  String get actionLabel => labels[action] ?? action;

  List<String> get changedLabels => [for (final f in fields) ?ActivityItem.fieldLabels[f]];

  factory AuditEntry.fromApi(Map<String, dynamic> j) => AuditEntry(
        action: j['action'] as String,
        userName: ((j['user'] as Map?)?['name'] as String?) ?? 'النظام',
        fields: [for (final f in (j['fields'] as List? ?? const [])) f as String],
        createdAt: j['created_at'] == null ? null : DateTime.parse(j['created_at'] as String).toLocal(),
      );
}

/// Every backend call the app makes. Implementations: [ApiFamilyRepository]
/// (production) and an in-memory fake for widget tests.
abstract class FamilyRepository {
  // Tree sync (screens: dashboard, tree, kinship).
  Future<TreeSnapshot> snapshot();
  /// [scope]: the hash of the part this device holds ([TreeScopeInfo.hash]);
  /// the server answers 410 when the account's part is no longer that one.
  Future<TreeDelta> changes(int since, {String? scope});

  /// What the app shows besides the tree: private fields, requests, accounts,
  /// history and the list of pictures and recordings. [held] is what the device
  /// has; only what changed since comes over the line.
  Future<OfflinePack> offlinePack(OfflinePack? held);
  Future<Uint8List> file(MediaFile f);

  // Person card and form.
  Future<Person> person(int id);

  /// Every write takes a [key]: the server applies one key at most once, so a
  /// write whose answer was lost can be sent again without adding the same
  /// person twice.
  Future<WriteResult> createPerson(Map<String, dynamic> fields, {String? key});
  Future<WriteResult> updatePerson(int id, Map<String, dynamic> fields, int version, {String? key});

  /// [wifeId]: the wife's own record (a woman of the family), so her children are
  /// recorded once under the husband and show on her page through the link.
  /// A member's goes for approval.
  Future<MarriageWrite> addMarriage(int fatherId, String wifeName, {required bool inside, int? wifeId, String? wifeInfo, String? key});

  /// Changes a marriage: [fields] holds `wife_name` and/or `wife_id` (the
  /// link to the wife's own record). [version] guards against a stale copy.
  /// A member only proposes `wife_name`.
  Future<MarriageWrite> updateMarriage(int id, Map<String, dynamic> fields, int version, {String? key});

  /// Deletes a wife with no children (super admin), with her own record when
  /// it was hers alone; answers the server's message.
  Future<String> deleteMarriage(int id, {String? key});

  /// Creates a father above [childId] (who has none) and links them.
  Future<WriteResult> addFatherOf(int childId, String name, {String? nickname, String? key});

  /// Deletes [id] and its whole branch; returns the server's message. [known]
  /// is the branch the user saw: the server refuses (409) when someone else has
  /// been added to it since.
  Future<String> deletePerson(int id, {List<int>? known, String? key});
  Future<Person> uploadNarration(int personId, List<int> bytes, String filename, String title,
      {int? durationSec, void Function(double progress)? onProgress, String? key});
  Future<Person> deleteNarration(int personId, {String? key});

  /// Adds a source picture (a page of a book or magazine) to a person; it is
  /// the last of the [Person.images] returned.
  Future<Person> uploadImage(int personId, List<int> bytes, String filename, String title,
      {void Function(double progress)? onProgress, String? key});
  Future<Person> deleteImage(int personId, int imageId, {String? key});

  // Dashboard.
  Future<List<FamilyEvent>> events();

  /// [fields]: `type`, `title`, `details` and `event_date` in API form.
  Future<FamilyEvent> postEvent(Map<String, dynamic> fields, {String? key});
  Future<void> deleteEvent(int id, {String? key});
  Future<Map<String, int>> locations();

  // Admin.
  Future<int> pendingCount();

  /// The id of the person who resulted (of the marriage, for a wife's
  /// request), and the server's warning if any.
  Future<(int, String?)> approve(int id, {String? key});
  Future<void> reject(int id, {String? note, String? key});
  Future<Person> merge(int duplicateId, int targetId, {String? key});
  Future<bool> hideSensitiveForMembers();
  Future<bool> setHideSensitiveForMembers(bool hide, {String? key});
  Future<ExportJob> startExport(String format);
  Future<ExportJob> exportStatus(int id);
  Future<UserAccount> createUser(Map<String, dynamic> fields, {String? key});
  Future<UserAccount> updateUser(int id, Map<String, dynamic> fields, {String? key});
  Future<void> deleteUser(int id, {String? key});

  // «مقترحاتي» and «مقترحات الأعضاء»; the lists come in the [OfflinePack].

  /// [fields]: `title` and `body`.
  Future<Suggestion> sendSuggestion(Map<String, dynamic> fields, {String? key});

  /// A super admin: [fields] `status` (read or done) and/or `reply`.
  Future<Suggestion> markSuggestion(int id, Map<String, dynamic> fields, {String? key});

  // «الوثائق والمصادر»; the list without links comes in the [OfflinePack].

  /// Every document, newest first, each with a signed link (for the web).
  Future<List<FamilyDocument>> documents();

  /// A super admin: the picture with `title`, `note` and `person_ids` in [fields].
  Future<FamilyDocument> uploadDocument(List<int> bytes, String filename, Map<String, dynamic> fields,
      {void Function(double progress)? onProgress, String? key});

  /// A super admin: any of `title`, `note` and `person_ids`.
  Future<FamilyDocument> updateDocument(int id, Map<String, dynamic> fields, {String? key});
  Future<void> deleteDocument(int id, {String? key});
}
