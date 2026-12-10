import 'package:flutter_test/flutter_test.dart';
import 'package:dsh_app/web/web_navigation.dart';
import 'package:dsh_app/web/web_back.dart';

void main() {
  test('dshWebNavigation keeps local origin and opens external links outside', () {
    final base = Uri.parse('http://127.0.0.1:3080/?token=abc');
    expect(dshWebNavigation(base, 'http://127.0.0.1:3080/chat', true), DshWebNavigation.stay);
    expect(dshWebNavigation(base, 'https://accounts.google.com/o/oauth2/auth', true), DshWebNavigation.external);
    expect(dshWebNavigation(base, 'javascript:void(0)', true), DshWebNavigation.block);
  });

  test('WebBack parses JSON-quoted step answers', () {
    expect(WebBack.tookStep('"layer"'), isTrue);
    expect(WebBack.tookStep('"none"'), isFalse);
  });
}
