import 'package:dio/dio.dart';

import '../../core/api_client.dart';
import '../../models/family_event.dart';
import '../../models/marriage.dart';
import '../../models/person.dart';
import 'family_repository.dart';

/// [FamilyRepository] over the Laravel API (`/api/v1`).
class ApiFamilyRepository implements FamilyRepository {
  ApiFamilyRepository(this.api);
  final ApiClient api;

  static List<Map<String, dynamic>> _list(dynamic v) =>
      [for (final e in (v as List? ?? const [])) (e as Map).cast<String, dynamic>()];

  @override
  Future<TreeSnapshot> snapshot() async {
    final j = (await api.get('/tree/snapshot')).json;
    return TreeSnapshot(
      version: j['version'] as int,
      persons: _list(j['persons']).map(Person.fromApi).toList(),
      marriages: _list(j['marriages']).map(Marriage.fromApi).toList(),
    );
  }

  @override
  Future<TreeDelta> changes(int since) async {
    final j = (await api.get('/tree/changes', query: {'since': since})).json;
    final deleted = (j['deleted'] as Map?)?.cast<String, dynamic>() ?? const {};
    return TreeDelta(
      version: j['version'] as int,
      persons: _list(j['persons']).map(Person.fromApi).toList(),
      marriages: _list(j['marriages']).map(Marriage.fromApi).toList(),
      deletedPersons: [for (final id in (deleted['persons'] as List? ?? const [])) id as int],
      deletedMarriages: [for (final id in (deleted['marriages'] as List? ?? const [])) id as int],
    );
  }

  @override
  Future<Person> person(int id) async => Person.fromApi((await api.get('/persons/$id')).json);

  WriteResult _write(ApiResponse res) {
    final j = res.json;
    if (res.status == 202) {
      return Queued((j['change_request'] as Map)['id'] as int, j['message'] as String);
    }
    return Applied(Person.fromApi(j), res.status == 201 ? 'تمت إضافة الفرد مباشرة واعتماده في الشجرة.' : 'تم حفظ التعديلات.');
  }

  @override
  Future<WriteResult> createPerson(Map<String, dynamic> fields, {String? key}) async =>
      _write(await api.post('/persons', data: fields, key: key));

  @override
  Future<WriteResult> updatePerson(int id, Map<String, dynamic> fields, int version, {String? key}) async =>
      _write(await api.put('/persons/$id', data: {...fields, 'version': version}, key: key));

  @override
  Future<Marriage> addMarriage(int fatherId, String wifeName, {required bool inside, int? wifeId, String? key}) async =>
      Marriage.fromApi(
        (await api.post('/persons/$fatherId/marriages', key: key, data: {
          'wife_name': wifeName,
          'origin_type': inside ? 'inside' : 'outside',
          'wife_id': ?wifeId,
        }))
            .json,
      );

  @override
  Future<Marriage> updateMarriage(int id, Map<String, dynamic> fields, int version, {String? key}) async =>
      Marriage.fromApi((await api.put('/marriages/$id', data: {...fields, 'version': version}, key: key)).json);

  @override
  Future<WriteResult> addFatherOf(int childId, String name, {String? nickname}) async {
    final j = (await api.post('/persons/$childId/father', data: {
      'first_name': name,
      'nickname': ?nickname,
    }))
        .json;
    return Applied(Person.fromApi(j), j['message'] as String? ?? 'تمت إضافة الأب.');
  }

  @override
  Future<String> deletePerson(int id) async =>
      (await api.delete('/persons/$id')).json['message'] as String;

  @override
  Future<Person> uploadNarration(int personId, List<int> bytes, String filename, String title,
      {int? durationSec, void Function(double progress)? onProgress}) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: filename),
      'title': title,
      'duration_sec': ?durationSec,
    });
    final res = await api.upload(
      '/persons/$personId/narration',
      form,
      onProgress: onProgress == null ? null : (sent, total) => onProgress(total <= 0 ? 0 : sent / total),
    );
    return Person.fromApi(res.json);
  }

  @override
  Future<Person> deleteNarration(int personId) async =>
      Person.fromApi((await api.delete('/persons/$personId/narration')).json);

  @override
  Future<Person> uploadImage(int personId, List<int> bytes, String filename, String title,
      {void Function(double progress)? onProgress}) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: filename),
      'title': title,
    });
    final res = await api.upload(
      '/persons/$personId/images',
      form,
      onProgress: onProgress == null ? null : (sent, total) => onProgress(total <= 0 ? 0 : sent / total),
    );
    return Person.fromApi(res.json);
  }

  @override
  Future<Person> deleteImage(int personId, int imageId) async =>
      Person.fromApi((await api.delete('/persons/$personId/images/$imageId')).json);

  @override
  Future<List<AuditEntry>> auditLogs({int? personId}) async => _list(
        (await api.get('/audit-logs', query: {'person_id': ?personId})).json['data'],
      ).map(AuditEntry.fromApi).toList();

  @override
  Future<List<FamilyEvent>> events() async =>
      _list((await api.get('/events')).json['data']).map((e) => FamilyEvent.fromApi(e)).toList();

  @override
  Future<FamilyEvent> postEvent({required EventType type, required String title, String? details, DateTime? date}) async =>
      FamilyEvent.fromApi((await api.post('/events', data: {
        'type': type.apiValue,
        'title': title,
        'details': details,
        if (date != null) 'event_date': '${date.year}-${_two(date.month)}-${_two(date.day)}',
      }))
          .json);

  static String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Future<void> deleteEvent(int id) async => api.delete('/events/$id');

  @override
  Future<Map<String, int>> locations() async => {
        for (final row in _list((await api.get('/stats/locations')).json['data'])) row['place'] as String: row['count'] as int,
      };

  @override
  Future<int> pendingCount() async =>
      (await api.get('/change-requests/count', query: {'status': 'pending'})).json['count'] as int;

  @override
  Future<List<ChangeRequestItem>> changeRequests({RequestStatus? status, bool mine = false}) async => _list(
        (await api.get('/change-requests', query: {
          if (status != null) 'status': status.name,
          if (mine) 'mine': 1,
        }))
            .json['data'],
      ).map(ChangeRequestItem.fromApi).toList();

  @override
  Future<(ChangeRequestItem, String?)> approve(int id) async {
    final j = (await api.post('/change-requests/$id/approve')).json;
    return (ChangeRequestItem.fromApi(j), j['warning'] as String?);
  }

  @override
  Future<ChangeRequestItem> reject(int id, {String? note}) async =>
      ChangeRequestItem.fromApi((await api.post('/change-requests/$id/reject', data: {'note': note})).json);

  @override
  Future<Person> merge(int duplicateId, int targetId) async => Person.fromApi(
        ((await api.post('/persons/$duplicateId/merge', data: {'target_id': targetId})).json['target'] as Map)
            .cast<String, dynamic>(),
      );

  @override
  Future<bool> hideSensitiveForMembers() async =>
      (await api.get('/settings')).json['hide_sensitive_for_members'] as bool;

  @override
  Future<bool> setHideSensitiveForMembers(bool hide) async =>
      (await api.put('/settings', data: {'hide_sensitive_for_members': hide})).json['hide_sensitive_for_members'] as bool;

  @override
  Future<ExportJob> startExport(String format) async =>
      ExportJob.fromApi((await api.post('/exports', data: {'format': format})).json);

  @override
  Future<ExportJob> exportStatus(int id) async => ExportJob.fromApi((await api.get('/exports/$id')).json);

  @override
  Future<List<UserAccount>> users() async =>
      _list((await api.get('/users')).json['data']).map(UserAccount.fromApi).toList();

  @override
  Future<UserAccount> createUser(Map<String, dynamic> fields) async =>
      UserAccount.fromApi((await api.post('/users', data: fields)).json);

  @override
  Future<UserAccount> updateUser(int id, Map<String, dynamic> fields) async =>
      UserAccount.fromApi((await api.put('/users/$id', data: fields)).json);

  @override
  Future<UserActivity> userActivity(int userId) async =>
      UserActivity.fromApi((await api.get('/users/$userId/activity')).json);
}
