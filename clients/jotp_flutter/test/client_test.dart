// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jotp/main.dart';

import 'sync_test.dart' show MemoryStore;

void main() {
  testWidgets('opens Worker settings and saves a local OTP account', (
    tester,
  ) async {
    final store = MemoryStore();
    await tester.pumpWidget(JotpApp(openStore: () async => store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('连接 Cloudflare Worker'));
    await tester.pumpAndSettle();
    expect(find.text('Worker 地址'), findsOneWidget);
    expect(find.text('服务令牌'), findsOneWidget);
    expect(find.text('加密密钥'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('添加账户'));
    await tester.pumpAndSettle();
    Finder field(String title) => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == title,
    );
    await tester.enterText(field('服务'), '本地测试');
    await tester.enterText(field('OTP 密钥'), 'JBSWY3DPEHPK3PXP');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('本地测试'), findsOneWidget);
    expect(find.byTooltip('复制验证码'), findsOneWidget);
    expect(store.value.entries.values.single.issuer, '本地测试');
  });
}
