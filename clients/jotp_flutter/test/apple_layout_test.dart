import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jotp/main.dart';
import 'package:jotp/src/apple_layout.dart';
import 'package:jotp/src/models.dart';
import 'package:jotp/src/vault.dart';

import 'sync_test.dart' show MemoryStore;

DisplayFeature fold(Rect bounds) => DisplayFeature(
  bounds: bounds,
  type: DisplayFeatureType.fold,
  state: DisplayFeatureState.postureHalfOpened,
);

void main() {
  testWidgets(
    'uses a desktop sidebar, keeps selection, and supports Command-F',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(940, 640);
      addTearDown(tester.view.reset);
      final store = MemoryStore()
        ..value = VaultSnapshot(
          entries: {
            'first': OtpEntry(issuer: '账号一', secret: 'JBSWY3DPEHPK3PXP'),
            'second': OtpEntry(issuer: '账号二', secret: 'JBSWY3DPEHPK3PXP'),
          },
        );
      await tester.pumpWidget(JotpApp(openStore: () async => store));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(CupertinoSearchTextField)).right,
        lessThan(320),
      );

      await tester.tap(find.text('账号二'));
      await tester.pumpAndSettle();
      final selected = find.byKey(const ValueKey('apple-otp-detail-second'));
      expect(selected, findsOneWidget);
      expect(tester.getRect(selected).left, greaterThan(300));

      tester.view.physicalSize = const Size(480, 540);
      await tester.pumpAndSettle();
      expect(selected, findsOneWidget);
      expect(find.byType(CupertinoSearchTextField), findsNothing);
      await tester.sendKeyDownEvent(
        LogicalKeyboardKey.metaLeft,
        platform: 'macos',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF, platform: 'macos');
      await tester.sendKeyUpEvent(
        LogicalKeyboardKey.metaLeft,
        platform: 'macos',
      );
      await tester.pumpAndSettle();
      final search = find.byType(CupertinoSearchTextField);
      expect(search, findsOneWidget);
      expect(
        tester.widget<CupertinoSearchTextField>(search).focusNode!.hasFocus,
        isTrue,
      );

      await tester.tap(find.byTooltip('同步设置'));
      await tester.pumpAndSettle();
      expect(find.text('Cloudflare 同步'), findsOneWidget);
      expect(
        tester.getCenter(find.byType(CupertinoPopupSurface)).dy,
        closeTo(270, 1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  test('uses one pane when compact and places both around a fold', () {
    const outer = Rect.fromLTWH(0, 0, 390, 844);
    const inner = Rect.fromLTWH(0, 0, 626, 890);
    expect(vaultPanes(outer, [], false), (list: outer, detail: null));
    expect(vaultPanes(inner, [], true).detail, isNotNull);
    final book = vaultPanes(inner, [
      fold(const Rect.fromLTWH(300, 0, 26, 890)),
    ], true);
    expect(book.list.right, 300);
    expect(book.detail?.left, 326);
    final tabletop = vaultPanes(inner, [
      fold(const Rect.fromLTWH(0, 434, 626, 22)),
    ], true);
    expect(tabletop.list.bottom, 434);
    expect(tabletop.detail?.top, 456);
  });

  testWidgets(
    'keeps selection as iPhone resizes and keeps its sheet off the fold',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.padding = const FakeViewPadding(top: 50, bottom: 24);
      addTearDown(tester.view.reset);
      final store = MemoryStore()
        ..value = VaultSnapshot(
          entries: {
            'first': OtpEntry(issuer: '账号一', secret: 'JBSWY3DPEHPK3PXP'),
            'second': OtpEntry(issuer: '账号二', secret: 'JBSWY3DPEHPK3PXP'),
          },
        );
      await tester.pumpWidget(JotpApp(openStore: () async => store));
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoSearchTextField), findsOneWidget);
      expect(
        DefaultTextStyle.of(
          tester.element(find.byType(CupertinoSearchTextField)),
        ).style.fontSize,
        inInclusiveRange(12, 22),
      );
      await tester.tap(find.text('账号二'));
      await tester.pumpAndSettle();
      final selection = find.byKey(const ValueKey('apple-otp-detail-second'));
      expect(selection, findsOneWidget);

      tester.view.physicalSize = const Size(626, 890);
      tester.view.displayFeatures = [
        fold(const Rect.fromLTWH(300, 0, 26, 890)),
      ];
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoSearchTextField), findsOneWidget);
      expect(tester.getRect(selection).left, 326);
      expect(tester.getRect(find.text('账号一')).right, lessThanOrEqualTo(300));

      await tester.tap(find.byTooltip('同步设置'));
      await tester.pumpAndSettle();
      expect(find.text('Cloudflare 同步'), findsOneWidget);
      expect(
        tester.getRect(find.byType(CupertinoPopupSurface)).right,
        lessThanOrEqualTo(300),
      );
      expect(find.text('服务令牌'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      tester.view.displayFeatures = [];
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(selection, findsOneWidget);
      await tester.tap(find.byTooltip('返回账户'));
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoSearchTextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
