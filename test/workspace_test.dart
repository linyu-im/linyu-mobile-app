import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/features/auth/connect.dart';
import 'package:linyu/im/mapper.dart';
import 'package:linyu/im/session.dart';
import 'support/fixtures.dart';

void main() {
  test('service address validation', () {
    expect(originOf('https://test.invalid/api'), 'https://test.invalid');
    expect(originOf(' https://test.invalid:65535/api/ '), 'https://test.invalid:65535');
    expect(originOf('https://[::1]:8443'), 'https://[::1]:8443');
    expect(originOf('https://[::1]'), 'https://[::1]');
    for (final path in [
      'http://test.invalid',
      'https://user@host',
      'https://bad host.invalid',
      'https://bad%20host.invalid',
      r'https://test.invalid\api',
      'https://test.invalid:0',
      'https://test.invalid:65536',
      'https://[::1]:65536',
      'https://test.invalid:',
      'https://test.invalid:/api/',
      'https://test.invalid:abc',
      'https://test.invalid:999999999999999999999999',
      'https://test.invalid/other',
      'file:///x',
    ]) {
      expect(() => originOf(path), throwsA(isA<ServiceError>()), reason: path);
    }
  });
  test('account snapshots do not cross account boundaries', () async {
    final api = LayoutSession();
    addTearDown(api.close);
    final scope = scopeOf(api);
    api.userId = 'another';
    expect(scopeOf(api), isNot(scope));
    expect((await restore(api)).threads, isEmpty);
  });
  test('incoming links, message IDs and quoted replies', () {
    final api = LayoutSession();
    addTearDown(api.close);
    final mapper = Mapper(api);
    expect(mapper.url('file:///secret'), isEmpty);
    expect(mapper.url('/storage/file'), 'https://test.invalid/storage/file');
    final m = mapper.message(
      {
        'id': '312345678912345678',
        'fromId': 'self',
        'quoteMsgId': '12',
        'content': {'text': 'ok'},
        'msgType': 'text',
      },
      context: {
        '12': {
          'msgType': 'text',
          'content': {'text': 'test'},
        },
      },
    );
    expect(m.mine, isTrue);
    expect(m.id, 312345678912345678);
    expect(m.quote, 'test');
  });
}
