import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:nasab_app/core/api_client.dart';
import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/core/token_store.dart';

void main() {
  late Dio dio;
  late DioAdapter server;
  late MemoryTokenStore tokens;
  late ApiClient api;
  var unauthorized = 0;

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'));
    server = DioAdapter(dio: dio);
    tokens = MemoryTokenStore();
    unauthorized = 0;
    api = ApiClient(dio: dio, tokens: tokens, onUnauthorized: () => unauthorized++);
  });

  test('sends the bearer token and returns status + data', () async {
    await tokens.write('abc');
    server.onGet('/me', (s) => s.reply(200, {'id': 1}), headers: {'Authorization': 'Bearer abc'});

    final res = await api.get('/me');
    expect(res.status, 200);
    expect(res.data['id'], 1);
  });

  test('maps 422 to an ApiException with Arabic message and field errors', () async {
    server.onPost(
      '/auth/login',
      (s) => s.reply(422, {
        'message': 'بيانات الدخول غير صحيحة.',
        'errors': {
          'phone': ['بيانات الدخول غير صحيحة.'],
        },
      }),
      data: Matchers.any,
    );

    await expectLater(
      api.post('/auth/login', data: {'phone': 'x'}),
      throwsA(isA<ApiException>()
          .having((e) => e.status, 'status', 422)
          .having((e) => e.message, 'message', 'بيانات الدخول غير صحيحة.')
          .having((e) => e.fieldErrors['phone'], 'phone', ['بيانات الدخول غير صحيحة.'])),
    );
  });

  test('401 clears the token and reports unauthorized', () async {
    await tokens.write('old');
    server.onGet('/me', (s) => s.reply(401, {'message': 'يرجى تسجيل الدخول.'}));

    await expectLater(api.get('/me'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)));
    expect(unauthorized, 1);
    expect(await tokens.read(), isNull);
  });

  test('network failures become an Arabic connection error', () async {
    server.onGet(
      '/me',
      (s) => s.throws(0, DioException.connectionError(requestOptions: RequestOptions(), reason: 'down')),
    );

    await expectLater(
      api.get('/me'),
      throwsA(isA<ApiException>()
          .having((e) => e.status, 'status', 0)
          .having((e) => e.message, 'message', 'تعذر الاتصال بالخادم، تحقق من الاتصال.')),
    );
  });

  test('a page in place of the API, or a gateway with no server behind it, is no connection', () async {
    server.onGet('/me', (s) => s.reply(200, '<html>Wi-Fi login</html>'));
    server.onGet('/events', (s) => s.reply(502, '<html>Bad Gateway</html>'));
    for (final path in ['/me', '/events']) {
      await expectLater(api.get(path), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'isNetwork', isTrue)));
    }
  });

  test('a keyed write carries its key', () async {
    server.onPost('/persons', (s) => s.reply(201, {'id': 1}), data: Matchers.any, headers: {'Idempotency-Key': 'k1'});
    expect((await api.post('/persons', data: {}, key: 'k1')).status, 201);
  });

  test('202 is returned, not thrown', () async {
    server.onPost('/persons', (s) => s.reply(202, {'message': 'queued'}), data: Matchers.any);
    final res = await api.post('/persons', data: {});
    expect(res.status, 202);
  });
}
