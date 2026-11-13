import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_manager/core/admin_connect_session.dart';
import 'package:label_manager/core/system_password.dart';
import 'package:label_manager/core/user.dart';
import 'package:label_manager/features/cooperator/domain/cooperator.dart';
import 'package:label_manager/features/customer/domain/customer.dart';
import 'package:label_manager/features/login/application/startup_login_service.dart';
import 'package:label_manager/features/login/application/user_access_service.dart';
import 'package:label_manager/features/login/presentation/startup_dialog.dart';
import 'package:label_manager/features/market/domain/market.dart';
import 'package:label_manager/features/update_notice/domain/notice.dart';
import 'package:label_manager/features/update_notice/data/notice_dao.dart';
import 'package:label_manager/home_page.dart';
import 'package:label_manager/widgets/notice_display.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('login modal permits application exit but nested settings block it',
      (tester) async {
    late BuildContext hostContext;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        hostContext = context;
        return const Scaffold(body: SizedBox());
      }),
    ));
    expect(homePageHasBlockingModal(hostContext), isFalse);

    final login = StartupDialog.show(
      hostContext,
      onLogin: () {},
      forceNoticeClosed: true,
    );
    await tester.pumpAndSettle();
    expect(find.byType(StartupDialog), findsOneWidget);
    expect(homePageHasBlockingModal(hostContext), isFalse);

    final settings = showDialog<void>(
      context: hostContext,
      builder: (_) => const AlertDialog(title: Text('설정')),
    );
    await tester.pumpAndSettle();
    expect(homePageHasBlockingModal(hostContext), isTrue);

    Navigator.of(hostContext, rootNavigator: true).pop();
    await tester.pumpAndSettle();
    await settings;
    expect(homePageHasBlockingModal(hostContext), isFalse);

    Navigator.of(hostContext, rootNavigator: true).pop();
    await tester.pumpAndSettle();
    await login;
    expect(homePageHasBlockingModal(hostContext), isFalse);

    final ordinarySettings = showDialog<void>(
      context: hostContext,
      builder: (_) => const AlertDialog(title: Text('설정')),
    );
    await tester.pumpAndSettle();
    expect(homePageHasBlockingModal(hostContext), isTrue);
    Navigator.of(hostContext, rootNavigator: true).pop();
    await tester.pumpAndSettle();
    await ordinarySettings;

    final reopenedLogin = StartupDialog.show(
      hostContext,
      onLogin: () {},
      forceNoticeClosed: true,
    );
    await tester.pumpAndSettle();
    expect(homePageHasBlockingModal(hostContext), isFalse);
    Navigator.of(hostContext, rootNavigator: true).pop();
    await tester.pumpAndSettle();
    await reopenedLogin;
    expect(tester.takeException(), isNull);
  });

  testWidgets('new user without notice can log in with leading-zero password', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() {
      User.setInstance(null);
      Market.setInstance(null);
      Customer.setInstance(null);
      Cooperator.setInstance(null);
      AdminConnectSession.instance.resetForLogout();
    });
    const user = User(
      userId: 'new-user',
      marketId: 10,
      name: 'New user',
      pwd: '0000',
      grade: UserGrade.MANAGER_USER,
      marketName: 'Test market',
      customerName: 'Test customer',
    );
    var loggedIn = false;
    var accessSaved = false;
    var historyWritten = false;
    late BuildContext hostContext;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        hostContext = context;
        return const Scaffold(body: SizedBox());
      }),
    ));
    final closed = showDialog<void>(
      context: hostContext,
      builder: (_) => StartupDialog(
        onLogin: () => loggedIn = true,
        loginService: StartupLoginService(
          loadNotice: (id) => NoticeDAO.selectNoticeByUserId(
            id,
            read: (_, _) async => <String, dynamic>{'rows': []},
          ),
          loadUser: (id) async => id == user.userId ? user : null,
          loadMarket: (_) async =>
              const Market(marketId: 10, customerId: 20, name: 'Test market'),
          loadCustomer: (_) async => const Customer(
            customerId: 20, cooperatorId: 'C30', customerName: 'Test customer',
          ),
          loadCooperator: (_) async =>
              const Cooperator(id: 'C30', name: 'Test cooperator'),
          writeLoginLog: (_, _) async => historyWritten = true,
        ),
        userAccessService: UserAccessService(
          loadAccessData: (_) async => null,
          readLocalValue: () async => '',
          saveAccessData: (_, _) async {
            accessSaved = true;
            return '1234567812345678';
          },
          writeLocalValue: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final idField = find.byKey(const ValueKey('startup-login-user-id'));
    await tester.enterText(idField, 'unknown-user');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('잘못된 ID입니다!'), findsOneWidget);
    expect(loggedIn, isFalse);

    await tester.enterText(idField, user.userId);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('잘못된 ID입니다!'), findsNothing);
    expect(find.byType(NoticeDisplayPanel), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
      user.customerName,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).at(2)).controller!.text,
      user.marketName,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).at(3)).controller!.text,
      user.name,
    );

    await tester.enterText(find.byType(TextField).at(4), 'incorrect');
    final loginButton = find.widgetWithText(ElevatedButton, '로그인');
    await tester.ensureVisible(loginButton);
    await tester.tap(loginButton);
    await tester.pumpAndSettle();
    expect(find.text('패스워드가 올바르지 않습니다!'), findsOneWidget);
    expect(loggedIn, isFalse);
    expect(accessSaved, isFalse);

    await tester.enterText(find.byType(TextField).at(4), user.pwd);
    await tester.tap(loginButton);
    await tester.pumpAndSettle();
    await closed;
    expect(loggedIn, isTrue);
    expect(accessSaved, isTrue);
    expect(historyWritten, isTrue);
    expect(User.instance, same(user));
    expect(AdminConnectSession.instance.isMasterKeyLogin, isFalse);
    expect(find.byType(StartupDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('startup dialog coalesces concurrent show requests', (
    tester,
  ) async {
    late BuildContext hostContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            hostContext = context;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    );

    final first = StartupDialog.show(
      hostContext,
      onLogin: () {},
      forceNoticeClosed: true,
    );
    final second = StartupDialog.show(
      hostContext,
      onLogin: () {},
      forceNoticeClosed: true,
    );
    await tester.pump();

    expect(find.byType(StartupDialog), findsOneWidget);

    Navigator.of(hostContext, rootNavigator: true).pop();
    await tester.pumpAndSettle();
    await Future.wait([first, second]);

    final third = StartupDialog.show(
      hostContext,
      onLogin: () {},
      forceNoticeClosed: true,
    );
    await tester.pump();
    expect(find.byType(StartupDialog), findsOneWidget);

    Navigator.of(hostContext, rootNavigator: true).pop();
    await tester.pumpAndSettle();
    await third;
  });

  testWidgets('startup login failure message uses red text', (tester) async {
    late BuildContext hostContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            hostContext = context;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    );

    final dialog = StartupDialog.show(
      hostContext,
      onLogin: () {},
      forceNoticeClosed: true,
    );
    await tester.pump();

    final message = tester.widget<Text>(
      find.byKey(const ValueKey('startup-login-info-text')),
    );
    expect(message.style?.color, Colors.red);

    Navigator.of(hostContext, rootNavigator: true).pop();
    await tester.pumpAndSettle();
    await dialog;
  });

  testWidgets('startup login failure keeps dialog open', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'user_id': 'user',
      'save_id': true,
    });
    var loginCallbackCalled = false;
    const user = User(
      userId: 'user',
      marketId: 1,
      name: '사용자',
      pwd: 'pw',
      grade: UserGrade.CLIENT_USER,
      marketName: '지점',
      customerName: '거래처',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StartupDialog(
            forceNoticeClosed: true,
            onLogin: () => loginCallbackCalled = true,
            loginService: StartupLoginService(
              loadNotice: (_) async => const Notice(message: '', state: 0),
              loadUser: (_) async => user,
            ),
            userAccessService: UserAccessService(
              loadAccessData: (_) async => null,
              readLocalValue: () async => '',
              saveAccessData: (_, _) async => throw StateError('접속 정보 저장 실패'),
              writeLocalValue: (_) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(4), 'pw');
    final loginButton = find.widgetWithText(ElevatedButton, '로그인');
    await tester.ensureVisible(loginButton);
    await tester.tap(loginButton);
    await tester.pumpAndSettle();

    expect(find.byType(StartupDialog), findsOneWidget);
    expect(find.textContaining('접속 정보 저장 실패'), findsOneWidget);
    expect(loginCallbackCalled, isFalse);
  });

  testWidgets('startup login begins before progress snackbar is visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() {
      User.setInstance(null);
      Market.setInstance(null);
      Customer.setInstance(null);
      Cooperator.setInstance(null);
      AdminConnectSession.instance.resetForLogout();
    });
    SharedPreferences.setMockInitialValues(<String, Object>{
      'user_id': User.SYSTEM,
      'save_id': true,
    });
    var loginStarted = false;
    const user = User(
      userId: User.SYSTEM,
      marketId: 1,
      name: '시스템',
      pwd: '',
      grade: UserGrade.SYSTEM_ADMIN_USER,
      marketName: '지점',
      customerName: '거래처',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StartupDialog(
            forceNoticeClosed: true,
            onLogin: () {},
            loginService: StartupLoginService(
              loadNotice: (_) async => const Notice(message: '', state: 0),
              loadUser: (_) async => user,
              loadMarket: (_) async {
                loginStarted = true;
                return const Market(
                  marketId: 1,
                  customerId: 1,
                  name: '지점',
                );
              },
              loadCustomer: (_) async => const Customer(
                customerId: 1,
                cooperatorId: 'C1',
                customerName: '거래처',
              ),
              loadCooperator: (_) async => const Cooperator(
                id: 'C1',
                name: '협력업체',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).at(4),
      systemPasswordForDate(),
    );
    final loginButton = find.widgetWithText(ElevatedButton, '로그인');
    await tester.ensureVisible(loginButton);
    await tester.tap(loginButton);

    expect(loginStarted, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('startup notice stays closed when database state is suppressed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'user_id': 'user',
      'save_id': true,
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StartupDialog(
            onLogin: () {},
            loginService: _noticeService(
              const Notice(message: '업데이트 공지', state: 1),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NoticeDisplayPanel), findsNothing);
    expect(find.text('다음 업데이트까지 이 창 보지 않음'), findsNothing);
  });

  testWidgets('startup notice reopens when database state is reset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'user_id': 'user',
      'save_id': true,
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StartupDialog(
            onLogin: () {},
            loginService: _noticeService(
              const Notice(message: '새 업데이트 공지', state: 0),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NoticeDisplayPanel), findsOneWidget);
    final contentField = find.descendant(
      of: find.byKey(const ValueKey('notice-content-area')),
      matching: find.byType(EditableText),
    );
    expect(
      tester.widget<EditableText>(contentField).controller.text,
      '새 업데이트 공지',
    );
  });

  testWidgets('saved id does not replace edited id when notice closes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'user_id': '3575',
      'save_id': true,
    });
    final lookedUpIds = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StartupDialog(
            onLogin: () {},
            loginService: StartupLoginService(
              loadNotice: (userId) async => Notice(
                message: '업데이트 공지',
                state: userId == 'TESTER1' ? 1 : 0,
              ),
              loadUser: (userId) async {
                lookedUpIds.add(userId);
                return User(
                  userId: userId,
                  marketId: 1,
                  name: '사용자',
                  pwd: 'pw',
                  grade: UserGrade.CLIENT_USER,
                  marketName: '지점',
                  customerName: '거래처',
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final userIdField = find.byKey(
      const ValueKey('startup-login-user-id'),
    );
    await tester.enterText(userIdField, 'TESTER1');
    await tester.tap(find.byKey(const ValueKey('startup-login-password')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(userIdField).controller?.text,
      'TESTER1',
    );
    final editedLookupIndex = lookedUpIds.indexOf('TESTER1');
    expect(editedLookupIndex, greaterThanOrEqualTo(0));
    expect(lookedUpIds.where((userId) => userId == 'TESTER1'), hasLength(1));
    expect(
      lookedUpIds.skip(editedLookupIndex + 1),
      isNot(contains('3575')),
    );
    expect(find.byType(NoticeDisplayPanel), findsNothing);
  });

  testWidgets('typed TESTER1 shows updated notice after Enter', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'user_id': '3575',
      'save_id': true,
    });
    const updatedMessage = '업데이트 공지 (+1.4.16)';
    final debugMessages = <String>[];
    final originalDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) debugMessages.add(message);
    };
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StartupDialog(
              onLogin: () {},
              loginService: StartupLoginService(
                loadNotice: (userId) async => Notice(
                  message: userId == 'TESTER1' ? updatedMessage : '기존 공지',
                  state: 0,
                ),
                loadUser: (userId) async => User(
                  userId: userId,
                  marketId: 1,
                  name: '사용자',
                  pwd: '',
                  grade: UserGrade.CLIENT_USER,
                  marketName: '지점',
                  customerName: '거래처',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final contentField = find.descendant(
        of: find.byKey(const ValueKey('notice-content-area')),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(contentField).controller.text, '기존 공지');
      await tester.enterText(
        find.byKey(const ValueKey('startup-login-user-id')),
        'TESTER1',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(
        tester.widget<EditableText>(contentField).controller.text,
        updatedMessage,
      );
      expect(
        debugMessages,
        contains(contains('event=noticeApplied userId=TESTER1')),
      );
      expect(
        debugMessages,
        contains(
          contains(
            'event=displayContentSynced messageLength=${updatedMessage.length}',
          ),
        ),
      );
    } finally {
      debugPrint = originalDebugPrint;
    }
  });

  testWidgets('shared notice panel preserves editing on parent rebuild', (
    tester,
  ) async {
    var content = '공지';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => NoticeDisplayPanel(
              version: '1.4.16',
              content: content,
              editable: true,
              onContentChanged: (value) => setState(() => content = value),
            ),
          ),
        ),
      ),
    );
    final contentField = find.descendant(
      of: find.byKey(const ValueKey('notice-content-area')),
      matching: find.byType(EditableText),
    );
    final controller = tester.widget<EditableText>(contentField).controller;
    await tester.enterText(contentField, '공지 (+1.4.16)');
    final selection = controller.selection;
    await tester.pump();

    expect(tester.widget<EditableText>(contentField).controller, same(controller));
    expect(controller.text, '공지 (+1.4.16)');
    expect(controller.selection, selection);
  });

  testWidgets('edited id supersedes saved id lookup in flight', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'user_id': '3575',
      'save_id': true,
    });
    final savedNotice = Completer<Notice>();
    final noticeLookupIds = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StartupDialog(
            onLogin: () {},
            loginService: StartupLoginService(
              loadNotice: (userId) {
                noticeLookupIds.add(userId);
                if (userId == '3575') return savedNotice.future;
                return Future.value(
                  const Notice(message: '업데이트 공지', state: 1),
                );
              },
              loadUser: (userId) async => User(
                userId: userId,
                marketId: 1,
                name: 'name:$userId',
                pwd: 'pw',
                grade: UserGrade.CLIENT_USER,
                marketName: '지점',
                customerName: '거래처',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final userIdField = find.byKey(
      const ValueKey('startup-login-user-id'),
    );
    expect(tester.widget<TextField>(userIdField).controller?.text, '3575');
    await tester.enterText(userIdField, 'TESTER1');
    await tester.tap(find.byKey(const ValueKey('startup-login-password')));
    await tester.pump();

    savedNotice.complete(const Notice(message: '업데이트 공지', state: 1));
    await tester.pumpAndSettle();

    expect(noticeLookupIds, containsAllInOrder(['3575', 'TESTER1']));
    expect(
      tester.widget<TextField>(userIdField).controller?.text,
      'TESTER1',
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('startup-login-user-name')),
          )
          .controller
          ?.text,
      'name:TESTER1',
    );
  });

  test('notice confirmation resets only when user id changes', () {
    expect(didNoticeUserChange('3575', 'TESTER1'), isTrue);
    expect(didNoticeUserChange(' tester1 ', 'TESTER1'), isFalse);
    expect(didNoticeUserChange(null, 'TESTER1'), isFalse);
  });

  testWidgets('notice confirmation saves suppression before closing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'user_id': 'user',
      'save_id': true,
    });
    final writes = <(String, bool)>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StartupDialog(
            onLogin: () {},
            loginService: _noticeService(
              const Notice(message: '업데이트 공지', state: 0),
              writeNoticeState: (userId, dontShowAgain) async {
                writes.add((userId, dontShowAgain));
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('startup-notice-suppress-checkbox')),
    );
    await tester.tap(find.widgetWithText(ElevatedButton, '확인'));
    await tester.pumpAndSettle();

    expect(writes, [('user', true)]);
    expect(find.byType(NoticeDisplayPanel), findsNothing);
  });

  testWidgets('notice remains open when suppression save fails', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'user_id': 'user',
      'save_id': true,
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StartupDialog(
            onLogin: () {},
            loginService: _noticeService(
              const Notice(message: '업데이트 공지', state: 0),
              writeNoticeState: (_, _) async {
                throw StateError('공지 상태 저장 실패');
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('startup-notice-suppress-checkbox')),
    );
    await tester.tap(find.widgetWithText(ElevatedButton, '확인'));
    await tester.pump();

    expect(find.byType(NoticeDisplayPanel), findsOneWidget);
    expect(find.text('공지 설정 저장에 실패했습니다.'), findsOneWidget);
  });

  testWidgets('startup notice restores equal content and image widths', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 600,
            child: NoticeDisplayPanel(
              version: '1.0.0',
              content: '',
              contentFlex: startupNoticeContentFlex,
              adFlex: startupNoticeAdFlex,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final contentWidth = tester
        .getSize(find.byKey(const ValueKey('notice-content-area')))
        .width;
    final imageWidth = tester
        .getSize(find.byKey(const ValueKey('notice-ad-area')))
        .width;
    expect(imageWidth, moreOrLessEquals(contentWidth));
  });

  testWidgets('shared notice panel keeps editor content ratio by default', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 600,
            child: NoticeDisplayPanel(version: '1.0.0', content: ''),
          ),
        ),
      ),
    );
    await tester.pump();

    final contentWidth = tester
        .getSize(find.byKey(const ValueKey('notice-content-area')))
        .width;
    final imageWidth = tester
        .getSize(find.byKey(const ValueKey('notice-ad-area')))
        .width;
    expect(contentWidth, moreOrLessEquals(imageWidth * 2));
  });
}

StartupLoginService _noticeService(
  Notice notice, {
  StartupNoticeStateWriter? writeNoticeState,
}) => StartupLoginService(
  loadNotice: (_) async => notice,
  loadUser: (_) async => const User(
    userId: 'user',
    marketId: 1,
    name: '사용자',
    pwd: 'pw',
    grade: UserGrade.CLIENT_USER,
    marketName: '지점',
    customerName: '거래처',
  ),
  writeNoticeState: writeNoticeState ?? (_, _) async {},
);