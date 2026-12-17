import 'package:flutter_test/flutter_test.dart';

import 'package:silver_palace_revelation_gacha_analyzer/services/log_sanitize.dart';

void main() {
  group('sanitizeUrl', () {
    test('redacts authkey', () {
      final out = sanitizeUrl(
        'https://hk4e-api.example.com/event?authkey=ABCDEF&end_id=0',
      );
      expect(out, contains('authkey=***'));
      expect(out, contains('end_id=0'));
      expect(out, isNot(contains('ABCDEF')));
    });

    test('redacts all sensitive keys simultaneously', () {
      final out = sanitizeUrl(
        'https://x.example.com/y?authkey=A&authkey_ver=1&sign_type=2&game_biz=hk4e_global&gacha_type=301',
      );
      expect(out, contains('authkey=***'));
      expect(out, contains('authkey_ver=***'));
      expect(out, contains('sign_type=***'));
      expect(out, contains('game_biz=***'));
      expect(out, contains('gacha_type=301'));
    });

    test('keeps non-sensitive query params untouched', () {
      final out = sanitizeUrl(
        'https://x.example.com/y?gacha_type=301&end_id=0&size=20',
      );
      expect(out, contains('gacha_type=301'));
      expect(out, contains('end_id=0'));
      expect(out, contains('size=20'));
    });

    test('returns marker on malformed url', () {
      expect(sanitizeUrl('not a url ##'), equals('<malformed url>'));
    });

    test('handles url with no query string', () {
      final out = sanitizeUrl('https://x.example.com/y');
      expect(out, equals('https://x.example.com/y'));
    });
  });

  group('sanitizeLogMessage', () {
    test('redacts secrets inside a log line with a redirect url', () {
      const msg =
          'redirect seen: GET https://tw-gacha.silverpalacegame.com/gacha/redirect?pool_id=2001&role_id=123456789&region=tw&lang=c_zhtw&ticket=TICKETSECRET&sign=SIGNSECRET&authkey=X%2bYD8cYuvO2c';
      final out = sanitizeLogMessage(msg);
      expect(out, startsWith('redirect seen: GET https://'));
      expect(out, contains('ticket=***'));
      expect(out, contains('sign=***'));
      expect(out, contains('role_id=***'));
      expect(out, contains('authkey=***'));
      expect(out, contains('pool_id=2001'));
      expect(out, contains('region=tw'));
      for (final secret in [
        'TICKETSECRET',
        'SIGNSECRET',
        '123456789',
        'X%2bYD8cYuvO2c',
        'XYD8cYuvO2c',
      ]) {
        expect(out, isNot(contains(secret)), reason: secret);
      }
    });

    test('returns message without url unchanged', () {
      expect(sanitizeLogMessage('capture started'), equals('capture started'));
      expect(
        sanitizeLogMessage('MITM session done, hasUrl=false'),
        equals('MITM session done, hasUrl=false'),
      );
    });

    test('sanitizes only the url segment, keeps trailing fields', () {
      final out = sanitizeLogMessage(
        'fetched url=https://x.example.com/y?authkey=SECRET&size=5 status=200',
      );
      expect(out, contains('authkey=***'));
      expect(out, contains('size=5'));
      expect(out, contains('status=200'));
      expect(out, isNot(contains('SECRET')));
    });

    test('leaves a contentless scheme token untouched (no match, no leak)', () {
      expect(
        sanitizeLogMessage('bad link https://'),
        equals('bad link https://'),
      );
    });

    test('sanitizes multiple urls in one message', () {
      final out = sanitizeLogMessage(
        'a https://h1.example.com/p?authkey=AAA b https://h2.example.com/q?authkey=BBB',
      );
      expect(out, isNot(contains('AAA')));
      expect(out, isNot(contains('BBB')));
      expect('authkey=***'.allMatches(out).length, equals(2));
    });

    test('masks the user name of home paths anywhere in the text', () {
      expect(
        sanitizeLogMessage(
          r"PathNotFoundException: Cannot open file, path = 'c:\users\bob\a.txt'",
        ),
        r"PathNotFoundException: Cannot open file, path = 'c:\users\***\a.txt'",
      );
      expect(
        sanitizeLogMessage('at file:///C:/Users/bob/x.dart:1:2'),
        'at file:///C:/Users/***/x.dart:1:2',
      );
      expect(sanitizeLogMessage('dir=/home/bob/app'), 'dir=/home/***/app');
      expect(sanitizeLogMessage('dir=/Users/bob/app'), 'dir=/Users/***/app');
    });

    test('keeps url paths and non-home paths', () {
      expect(
        sanitizeLogMessage('GET https://h.example.com/home/page'),
        'GET https://h.example.com/home/page',
      );
      expect(
        sanitizeLogMessage(r'D:\Games\SilverPalace'),
        r'D:\Games\SilverPalace',
      );
      expect(sanitizeLogMessage('/data/user/0/x'), '/data/user/0/x');
    });

    test('masks the playerId in records and credential file names', () {
      expect(
        sanitizeLogMessage('/d/800123456.records.json'),
        '/d/800****456.records.json',
      );
      expect(
        sanitizeLogMessage(r'\d\800123456.cred.json'),
        r'\d\800****456.cred.json',
      );
      expect(
        sanitizeLogMessage('/d/800123456.records.json.tmp'),
        '/d/800****456.records.json.tmp',
      );
      expect(
        sanitizeLogMessage('/d/item_image_index.json'),
        '/d/item_image_index.json',
      );
    });

    test('redacts authkey even when scheme is uppercase', () {
      final out = sanitizeLogMessage(
        'weird HTTPS://x.example.com/y?authkey=SECRET&size=5',
      );
      expect(out, contains('authkey=***'));
      expect(out, contains('size=5'));
      expect(out, isNot(contains('SECRET')));
    });
  });

  group('sanitizeUid', () {
    test('masks middle of long uid', () {
      expect(sanitizeUid('186123456'), equals('186****456'));
    });

    test('masks very long uid', () {
      expect(sanitizeUid('1234567890'), equals('123****890'));
    });

    test('masks at exact length-6 boundary', () {
      expect(sanitizeUid('123456'), equals('123****456'));
    });

    test('returns full mask for short uid', () {
      expect(sanitizeUid('12345'), equals('***'));
    });

    test('returns full mask for empty', () {
      expect(sanitizeUid(''), equals('***'));
    });
  });

  group('sanitizeFsPath', () {
    test('redacts Windows home directory username (backslash)', () {
      expect(
        sanitizeFsPath(r'C:\Users\Alice\Downloads\foo.json'),
        equals(r'C:\Users\***\Downloads\foo.json'),
      );
    });

    test('Windows home redaction is case-insensitive on drive letter', () {
      expect(
        sanitizeFsPath(r'd:\Users\Bob\file.log'),
        equals(r'd:\Users\***\file.log'),
      );
    });

    test('redacts macOS home directory username', () {
      expect(
        sanitizeFsPath('/Users/Alice/Downloads/foo.json'),
        equals('/Users/***/Downloads/foo.json'),
      );
    });

    test('redacts Linux home directory username', () {
      expect(
        sanitizeFsPath('/home/alice/Downloads/foo.json'),
        equals('/home/***/Downloads/foo.json'),
      );
    });

    test('passes through non-home Windows path unchanged', () {
      expect(
        sanitizeFsPath(r'C:\Tools\foo.json'),
        equals(r'C:\Tools\foo.json'),
      );
    });

    test('passes through non-home Unix path unchanged', () {
      expect(sanitizeFsPath('/tmp/foo.log'), equals('/tmp/foo.log'));
      expect(sanitizeFsPath('/var/log/x.log'), equals('/var/log/x.log'));
    });

    test('passes through empty string unchanged', () {
      expect(sanitizeFsPath(''), equals(''));
    });
  });

  group('silver palace secrets', () {
    const url =
        'https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect'
        '?inapp=1&lang=c_zhtw&packtype=release&pool_id=1001&region=asia'
        '&role_id=123456789&ticket=T&timeoffset=28800&timestamp=1765700000'
        '&udid=U&user_id=9&world_id=976&sign=S';

    test('sanitizeUrl masks redirect secrets', () {
      final out = sanitizeUrl(url);
      for (final key in ['ticket', 'sign', 'udid', 'user_id', 'role_id']) {
        expect(out, contains('$key=***'), reason: key);
      }
      expect(out, contains('pool_id=1001'));
      expect(out, contains('lang=c_zhtw'));
      expect(out, isNot(contains('123456789')));
    });

    test('sanitizeUrl masks access_token', () {
      expect(
        sanitizeUrl('https://x.example.com/y?access_token=abc'),
        contains('access_token=***'),
      );
    });

    test('sanitizeLogMessage masks bearer tokens', () {
      expect(
        sanitizeLogMessage('Authorization: Bearer abc.DEF-123_x'),
        'Authorization: Bearer ***',
      );
    });
  });
}
