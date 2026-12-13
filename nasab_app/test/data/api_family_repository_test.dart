import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:nasab_app/core/api_client.dart';
import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/core/token_store.dart';
import 'package:nasab_app/data/repositories/api_family_repository.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';

/// Shapes copied from the Laravel resources (PersonLiteResource etc.): the
/// snapshot row carries the biography, the places and the source too (the
/// Prophet's chart reads his foster brothers from `bio`), never the phone.
const lite = {
  'id': 66,
  'first_name': 'محمد',
  'nickname': 'برعاص',
  'gender': 'male',
  'is_alive': false,
  'father_id': 65,
  'mother_id': null,
  'marriage_id': null,
  'birth_year': null,
  'death_year': null,
  'birth_place': 'مكة المكرمة',
  'current_place': null,
  'burial_place': 'المدينة المنورة',
  'verification': 'oral_tradition',
  'verification_source': 'مصدر الاختبار',
  'is_locked': true,
  'bio': 'الحسيب النسيب الشريف محمد الملقب «برعاص»، الجد الجامع للأشراف البراعصة.',
  'stage': 2,
  'has_narration': false,
  'version': 3,
  'masked': <String>[],
};

void main() {
  late DioAdapter server;
  late ApiFamilyRepository repo;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'));
    server = DioAdapter(dio: dio);
    repo = ApiFamilyRepository(ApiClient(dio: dio, tokens: MemoryTokenStore()));
  });

  test('snapshot parses persons and marriages', () async {
    server.onGet('/tree/snapshot', (s) => s.reply(200, {
          'version': 9,
          'persons': [lite],
          'marriages': [
            {'id': 101, 'husband_id': 2, 'wife_name': 'فاطمة بنت عمرو', 'origin_type': 'outside', 'order': 1, 'version': 1},
          ],
        }));
    final snap = await repo.snapshot();
    expect(snap.version, 9);
    expect(snap.persons.single.nickname, 'برعاص');
    expect(snap.persons.single.verification, Verification.oralTradition);
    expect(snap.persons.single.version, 3);
    expect(snap.marriages.single.originType, Marriage.outsideLabel);
    // the text the chart and the info panel read straight from the cached row
    final p = snap.persons.single;
    expect(p.bio, contains('الجد الجامع للأشراف البراعصة'));
    expect(p.birthPlace, 'مكة المكرمة');
    expect(p.burialPlace, 'المدينة المنورة');
    expect(p.verificationSource, 'مصدر الاختبار');
    expect(p.stage, 2);
    expect(p.phone, isNull);
  });

  test('delta carries deletions', () async {
    server.onGet('/tree/changes', (s) => s.reply(200, {
          'version': 12,
          'persons': [lite],
          'marriages': [],
          'deleted': {'persons': [10], 'marriages': []},
        }), queryParameters: {'since': 9});
    final d = await repo.changes(9);
    expect(d.version, 12);
    expect(d.deletedPersons, [10]);
  });

  test('410 surfaces as isGone', () async {
    server.onGet('/tree/changes', (s) => s.reply(410, {'message': 'x'}), queryParameters: {'since': 1});
    await expectLater(repo.changes(1), throwsA(isA<ApiException>().having((e) => e.isGone, 'gone', isTrue)));
  });

  test('201 is Applied, 202 is Queued with the server message', () async {
    server.onPost('/persons', (s) => s.reply(201, {...lite, 'id': 300}), data: Matchers.any);
    final applied = await repo.createPerson({'first_name': 'يوسف', 'father_id': 66});
    expect(applied, isA<Applied>());
    expect((applied as Applied).person.id, 300);

    server.onPut('/persons/66', (s) => s.reply(202, {
          'change_request': {'id': 4, 'status': 'pending'},
          'message': 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.',
        }), data: {'bio': 'x', 'version': 3});
    final queued = await repo.updatePerson(66, {'bio': 'x'}, 3);
    expect(queued, isA<Queued>());
    expect(queued.message, 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.');
  });

  test('person card parses masked fields, can flags and narration', () async {
    server.onGet('/persons/6', (s) => s.reply(200, {
          ...lite,
          'id': 6,
          'is_alive': true,
          'phone': null,
          'bio': 'نبذة',
          'masked': ['phone', 'current_place'],
          'narration': {'title': 'وصية', 'duration_sec': 75, 'url': 'https://api.test/n?signature=a'},
          'can': {'update': true, 'direct': false, 'add_child': true, 'reason': null},
        }));
    final p = await repo.person(6);
    expect(p.isMasked('phone'), isTrue);
    expect(p.can!.direct, isFalse);
    expect(p.audioDuration, '01:15');
    expect(p.narrationUrl, contains('signature='));
  });

  test('source pictures are uploaded, deleted and read from the card', () async {
    final card = {
      ...lite,
      'images': [
        {'id': 3, 'title': 'مجلة', 'url': 'https://api.test/person-images/3?signature=a'},
      ],
    };
    server.onPost('/persons/6/images', (s) => s.reply(200, card), data: Matchers.any);
    server.onDelete('/persons/6/images/3', (s) => s.reply(200, {...lite, 'images': <Object>[]}));
    final saved = await repo.uploadImage(6, [1, 2, 3], 'page.jpg', 'مجلة');
    expect(saved.images.single.title, 'مجلة');
    expect(saved.images.single.url, contains('signature='));
    expect((await repo.deleteImage(6, 3)).images, isEmpty);
  });

  test('locations and pending count', () async {
    server.onGet('/stats/locations', (s) => s.reply(200, {
          'data': [
            {'place': 'البيضاء', 'count': 4},
          ],
        }));
    server.onGet('/change-requests/count', (s) => s.reply(200, {'count': 2}), queryParameters: {'status': 'pending'});
    expect(await repo.locations(), {'البيضاء': 4});
    expect(await repo.pendingCount(), 2);
  });

  test('approve returns the warning', () async {
    server.onPost('/change-requests/5/approve', (s) => s.reply(200, {
          'id': 5,
          'type': 'edit',
          'status': 'approved',
          'person_id': 9,
          'payload': {'bio': 'x'},
          'current': null,
          'requested_by': {'id': 2, 'name': 'عضو'},
          'warning': 'تم تعديل السجل بعد تقديم الطلب',
        }));
    final (item, warning) = await repo.approve(5);
    expect(item.status, RequestStatus.approved);
    expect(warning, 'تم تعديل السجل بعد تقديم الطلب');
  });

  test('memory snapshot cache round-trips and clears', () async {
    final cache = MemorySnapshotCache();
    await cache.write({'version': 1, 'persons': [lite]});
    expect((await cache.read())!['version'], 1);
    await cache.clear();
    expect(await cache.read(), isNull);
  });

  test('a created user parses even without is_active', () async {
    server.onPost('/users', (s) => s.reply(201, {
          'id': 4,
          'name': 'QA',
          'phone': '+218915550123',
          'role': 'member',
          'role_label': 'عضو عائلة',
          'scope_label': 'عرض واقتراح للمراجعة',
          'is_active': null,
          'branch_root_person_id': null,
          'linked_person_id': null,
          'last_login_at': null,
        }), data: Matchers.any);
    final u = await repo.createUser({'name': 'QA'});
    expect(u.isActive, isTrue);
  });

  test('a user\'s activity parses direct changes and proposed ones', () async {
    server.onGet('/users/4/activity', (s) => s.reply(200, {
          'data': [
            {
              'action': 'request.edit',
              'person_id': 7,
              'person_name': 'محمد بن علي',
              'fields': ['nickname', 'unknown_column'],
              'status': 'rejected',
              'note': 'مكرر',
              'detail': null,
              'created_at': '2026-12-03T09:05:00+00:00',
            },
            {'action': 'event.posted', 'person_id': null, 'person_name': null, 'fields': [], 'status': null, 'note': null, 'detail': 'ملتقى', 'created_at': null},
          ],
          'meta': {'added': 3, 'edited': 1, 'pending': 0, 'truncated': true},
        }));
    final activity = await repo.userActivity(4);
    expect((activity.added, activity.edited, activity.pending, activity.truncated), (3, 1, 0, true));
    final items = activity.items;
    expect(items.first.actionLabel, 'طلب تعديل');
    expect(items.first.changedLabels, ['الكنية']);
    expect(items.first.status, RequestStatus.rejected);
    expect(items.last.detail, 'ملتقى');
  });
}
