import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:netease_client/api/netease_api.dart';
import 'package:netease_client/app/app.dart';
import 'package:netease_client/pages/login_page.dart';

import 'support/fakes.dart';

void main() {
  group('NeteaseApi 手机号登录', () {
    test('sendCaptcha 优先走 v1 EAPI 且不带旧账号 Cookie，失败时回退 WEAPI', () async {
      final paths = <String>[];
      final cookies = <String>[];
      final client = MockClient((req) async {
        paths.add(req.url.path);
        cookies.add(req.headers['Cookie'] ?? '');
        if (req.url.path == '/eapi/middle/captcha/sent/v1') {
          return http.Response(jsonEncode({'code': 500, 'message': 'v1 error'}), 200);
        }
        return http.Response(jsonEncode({'code': 200, 'data': true}), 200);
      });
      final api = NeteaseApi(client: client, cookies: const {'MUSIC_U': 'old_secret'});
      await api.sendCaptcha('13800138000');

      expect(paths, ['/eapi/middle/captcha/sent/v1', '/weapi/sms/captcha/sent']);
      for (final c in cookies) {
        expect(c, isNot(contains('MUSIC_U')));
      }
    });

    test('loginCellphone 走 /weapi/w/login/cellphone 并解析 Set-Cookie', () async {
      http.Request? seen;
      final client = MockClient((req) async {
        seen = req;
        return http.Response(
          jsonEncode({'code': 200, 'account': {'id': 42}}),
          200,
          headers: {
            'content-type': 'application/json',
            'set-cookie': 'MUSIC_U=token123; Path=/, __csrf=csrf456; Path=/',
          },
        );
      });
      final api = NeteaseApi(client: client, cookies: const {'MUSIC_U': 'stale'});
      final result = await api.loginCellphone(phone: '13800138000', captcha: '1234');

      expect(seen?.url.path, '/weapi/w/login/cellphone');
      expect(seen?.headers['Cookie'], isNot(contains('MUSIC_U')));
      expect(result['MUSIC_U'], 'token123');
      expect(result['__csrf'], 'csrf456');
    });

    test('loginCellphone 返回错误码时抛出 ApiException', () async {
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode({'code': 503, 'message': '验证码错误'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final api = NeteaseApi(client: client);
      expect(
        () => api.loginCellphone(phone: '13800138000', captcha: '0000'),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', '验证码错误')),
      );
    });
  });

  testWidgets('LoginPage 手机号标签支持获取验证码并完成登录', (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var sentCaptcha = false;
    final client = MockClient((req) async {
      if (req.url.path == '/eapi/middle/captcha/sent/v1') {
        sentCaptcha = true;
        return http.Response(jsonEncode({'code': 200, 'data': true}), 200);
      }
      if (req.url.path == '/weapi/w/login/cellphone') {
        return http.Response(
          jsonEncode({'code': 200}),
          200,
          headers: {'set-cookie': 'MUSIC_U=phone_u; Path=/'},
        );
      }
      if (req.url.path.contains('account')) {
        return http.Response(
          jsonEncode({
            'code': 200,
            'account': {'id': 77},
            'profile': {'userId': 77, 'nickname': '手机用户'},
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response(jsonEncode({'code': 200}), 200);
    });

    final f = await fakeServices(client: client);
    await tester.pumpWidget(NeteaseClientApp(services: f.services));
    await tester.pump();

    // 打开登录页并切到「手机号」标签。
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(builder: (_) => const LoginPage()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('手机号'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, '手机号'), '13800138000');
    await tester.tap(find.text('获取验证码'));
    await tester.pump();
    expect(sentCaptcha, isTrue);

    await tester.enterText(find.widgetWithText(TextField, '短信验证码'), '1234');
    await tester.tap(find.widgetWithText(FilledButton, '登录'));
    await tester.pumpAndSettle();

    expect(f.services.account.isLoggedIn, isTrue);
    expect(f.services.account.profile?.nickname, '手机用户');
  });
}
