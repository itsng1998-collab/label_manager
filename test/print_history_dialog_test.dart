import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fortune_sheet/fortune_sheet.dart';
import 'package:label_manager/features/print_history/domain/print_log.dart';
import 'package:label_manager/features/print_history/presentation/print_history_dialog.dart';
import 'package:label_manager/features/cooperator/domain/cooperator.dart';
import 'package:label_manager/features/customer/domain/customer.dart';
import 'package:label_manager/core/user.dart';
import 'package:label_manager/widgets/modeless_dropdown_form_field.dart';

class _CountingTextScaler extends TextScaler {
  const _CountingTextScaler(this.onScale);

  final VoidCallback onScale;

  @override
  double get textScaleFactor => 1;

  @override
  double scale(double fontSize) {
    onScale();
    return fontSize;
  }
}

void main() {
  const initialCooperator = Cooperator(id: 'coop1', name: '협력업체 1');
  const initialCustomer = Customer(
    customerId: 10,
    cooperatorId: 'coop1',
    customerName: '거래처 1',
  );

  PrintLog printLog() => const PrintLog(
    logId: 1,
    userId: 'user01',
    userName: '사용자 1',
    userGrade: 3,
    marketId: 1,
    marketName: '지점 1',
    customerId: 10,
    customerName: '거래처 1',
    brandName: '브랜드 1',
    labelSizeName: '라벨 1',
    itemName: '상품 1',
    printCount: 4,
    dateTime: '2025-01-02 03:04:05',
    dateYYYYMMDD: '20250102',
    printerName: '프린터 1',
    columnsWire: '품명|가격|',
    printCellsWire: '상품 1|1000|',
    savedCellsWire: '상품 1|900|',
    formWidth: 60,
    formHeight: 40,
    leftMargin: 1,
    rightMargin: 2,
    topMargin: 3,
    leftPush: 4,
    topPush: 5,
    appendant: 6,
    itemId: 20,
  );

  Future<void> pumpContent(
    WidgetTester tester, {
    required UserGrade grade,
    required PrintHistoryQuery query,
    required PrintHistorySummaryQuery querySummary,
    PrintHistoryDetailQuery? queryDetail,
    PrintHistoryIndexEnsurer? ensureQueryIndex,
    PrintHistoryCooperatorLoader? loadCooperators,
    PrintHistoryCustomerLoader? loadCustomers,
    TextScaler? textScaler,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => textScaler == null
            ? child!
            : MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: textScaler),
                child: child!,
              ),
        home: Scaffold(
          body: SizedBox(
            width: 1400,
            height: 800,
            child: PrintHistoryDialogContent(
              userGrade: grade,
              initialCooperator: initialCooperator,
              initialCustomer: initialCustomer,
              query: query,
              querySummary: querySummary,
              ensureQueryIndex: ensureQueryIndex ?? ({onCreating}) async {},
              queryDetail:
                  queryDetail ??
                  (_) async => const PrintLogDetail(
                    columnsWire: '품명|가격|',
                    printCellsWire: '상품 1|1000|',
                    savedCellsWire: '상품 1|900|',
                  ),
              loadCooperators:
                  loadCooperators ?? () async => const [initialCooperator],
              loadCustomers:
                  loadCustomers ?? (_) async => const [initialCustomer],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final grade in [
    UserGrade.SYSTEM_ADMIN_USER,
    UserGrade.COOP_ADMIN_USER,
  ]) {
    testWidgets('administrator $grade searches and selects history customer', (
      tester,
    ) async {
      const otherCustomer = Customer(
        customerId: 20,
        cooperatorId: 'coop1',
        customerName: 'TEST 거래처',
      );
      final queriedCustomers = <int?>[];
      final summaryCustomers = <String?>[];
      await pumpContent(
        tester,
        grade: grade,
        loadCustomers: (_) async => const [initialCustomer, otherCustomer],
        query: ({
          required startDate,
          required endDate,
          required searchType,
          required searchText,
          customerId,
        }) async {
          queriedCustomers.add(customerId);
          return queriedCustomers.length == 1 ? [printLog()] : const [];
        },
        querySummary: ({
          required startDate,
          required endDate,
          customerName,
        }) async {
          summaryCustomers.add(customerName);
          return const [];
        },
      );
      await tester.tap(find.text('조회'));
      await tester.pumpAndSettle();
      final table = find.byType(FortuneTable<PrintHistoryTableRow>);
      final originalRows =
          tester.widget<FortuneTable<PrintHistoryTableRow>>(table).rows;
      final customers = find.byType(ModelessDropdownFormField<Customer>);
      await tester.tap(customers);
      await tester.pumpAndSettle();
      final search = find.byKey(
        const ValueKey('modeless-dropdown-search-field'),
      );
      expect(search, findsOneWidget);
      expect(find.text('거래처 검색'), findsOneWidget);
      await tester.enterText(search, '없는 거래처');
      await tester.pump();
      expect(find.text('검색 결과가 없습니다.'), findsOneWidget);
      expect(
        tester.widget<ModelessDropdownFormField<Customer>>(customers)
            .initialValue!.customerId,
        initialCustomer.customerId,
      );
      await tester.enterText(search, '');
      await tester.pump();
      expect(find.text('[전체 보기]'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('modeless-dropdown-menu-item-2')),
        findsOneWidget,
      );
      await tester.enterText(search, ' test ');
      await tester.pump();
      expect(find.text('TEST 거래처'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('modeless-dropdown-menu-item-1')),
        findsNothing,
      );
      await tester.tap(find.text('TEST 거래처'));
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      expect(
        tester.widget<ModelessDropdownFormField<Customer>>(customers)
            .initialValue!.customerId,
        otherCustomer.customerId,
      );
      expect(queriedCustomers, [initialCustomer.customerId]);
      expect(
        tester.widget<FortuneTable<PrintHistoryTableRow>>(table).rows,
        same(originalRows),
      );
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');
      await tester.tap(find.text('조회'));
      await tester.pumpAndSettle();
      expect(queriedCustomers, [initialCustomer.customerId, otherCustomer.customerId]);
      expect(summaryCustomers, [initialCustomer.customerName, otherCustomer.customerName]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('history filters retain results until the next query completes', (
    tester,
  ) async {
    const otherCooperator = Cooperator(id: 'coop2', name: '협력업체 2');
    const otherCustomer = Customer(
      customerId: 20,
      cooperatorId: 'coop2',
      customerName: '거래처 2',
    );
    final pending = Completer<List<PrintLog>>();
    var queries = 0;
    int? queriedCustomerId;
    String? queriedStartDate;
    String? queriedEndDate;
    PrintLogSearchType? queriedType;
    String? queriedText;
    await pumpContent(
      tester,
      grade: UserGrade.SYSTEM_ADMIN_USER,
      loadCooperators: () async => const [initialCooperator, otherCooperator],
      loadCustomers: (_) async => const [initialCustomer, otherCustomer],
      query: ({
        required startDate,
        required endDate,
        required searchType,
        required searchText,
        customerId,
      }) async {
        queries++;
        queriedCustomerId = customerId;
        queriedStartDate = startDate;
        queriedEndDate = endDate;
        queriedType = searchType;
        queriedText = searchText;
        return queries == 1 ? [printLog()] : pending.future;
      },
      querySummary: ({
        required startDate,
        required endDate,
        customerName,
      }) async => const [
        PrintLogSummary(
          labelSizeName: '라벨 1',
          totalPrintCount: 100,
          periodPrintCount: 10,
        ),
      ],
    );
    await tester.tap(find.text('조회'));
    await tester.pumpAndSettle();
    final table = find.byType(FortuneTable<PrintHistoryTableRow>);
    final originalRows = tester.widget<FortuneTable<PrintHistoryTableRow>>(table).rows;
    expect(originalRows.last.log!.itemName, '상품 1');

    await tester.tap(find.byType(ModelessDropdownFormField<Customer>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('거래처 2').last);
    await tester.pumpAndSettle();
    expect(tester.widget<FortuneTable<PrintHistoryTableRow>>(table).rows, same(originalRows));

    await tester.tap(find.byType(ModelessDropdownFormField<PrintLogSearchType>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('사용자ID').last);
    await tester.pumpAndSettle();
    expect(tester.widget<FortuneTable<PrintHistoryTableRow>>(table).rows, same(originalRows));

    final dates = [DateTime(2025, 1, 1), DateTime(2025, 1, 31)];
    for (var index = 0; index < dates.length; index++) {
      await tester.tap(find.byType(OutlinedButton).at(index));
      await tester.pumpAndSettle();
      tester.widget<CalendarDatePicker>(find.byType(CalendarDatePicker))
          .onDateChanged(dates[index]);
      await tester.pump();
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(tester.widget<FortuneTable<PrintHistoryTableRow>>(table).rows, same(originalRows));
    }

    await tester.tap(find.byType(ModelessDropdownFormField<Cooperator>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('협력업체 2').last);
    await tester.pumpAndSettle();
    expect(tester.widget<FortuneTable<PrintHistoryTableRow>>(table).rows, same(originalRows));
    await tester.tap(find.byType(ModelessDropdownFormField<Customer>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('거래처 2').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'user02');
    expect(queries, 1);

    await tester.tap(find.text('조회'));
    await tester.pump();
    expect(queries, 2);
    expect(queriedCustomerId, 20);
    expect(queriedStartDate, '20250101');
    expect(queriedEndDate, '20250131');
    expect(queriedType, PrintLogSearchType.userId);
    expect(queriedText, 'user02');
    expect(tester.widget<FortuneTable<PrintHistoryTableRow>>(table).rows, same(originalRows));
    pending.complete(const []);
    await tester.pumpAndSettle();
    final refreshedRows = tester.widget<FortuneTable<PrintHistoryTableRow>>(table).rows;
    expect(refreshedRows, hasLength(2));
    expect(refreshedRows.every((row) => row.isSummary), isTrue);
    expect(refreshedRows.first.customerName, '거래처 2');
    expect(find.text('상품 1'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large history keeps all rows with bounded auto-fit work', (
    tester,
  ) async {
    var scaleCalls = 0;
    final scaler = _CountingTextScaler(() => scaleCalls++);
    await pumpContent(
      tester,
      grade: UserGrade.CLIENT_USER,
      textScaler: scaler,
      query: ({
        required startDate,
        required endDate,
        required searchType,
        required searchText,
        customerId,
      }) async => List<PrintLog>.filled(58000, printLog()),
      querySummary: ({
        required startDate,
        required endDate,
        customerName,
      }) async => const [
        PrintLogSummary(
          labelSizeName: '라벨 1',
          totalPrintCount: 232000,
          periodPrintCount: 232000,
        ),
      ],
    );
    scaleCalls = 0;
    await tester.tap(find.text('조회'));
    await tester.pumpAndSettle();
    final table = tester.widget<FortuneTable<PrintHistoryTableRow>>(
      find.byType(FortuneTable<PrintHistoryTableRow>),
    );
    expect(table.rows.length, 58003);
    expect(scaleCalls, lessThan(15000));
    expect(table.rows.first.printCount, 232000);
    expect(table.rows.last.log!.itemName, '상품 1');
    expect(tester.takeException(), isNull);
  });

  testWidgets('system admin queries current customer and opens row detail', (
    tester,
  ) async {
    var queryCount = 0;
    final summaryCustomers = <String?>[];
    final debugMessages = <String>[];
    await pumpContent(
      tester,
      grade: UserGrade.SYSTEM_ADMIN_USER,
      query:
          ({
            required startDate,
            required endDate,
            required searchType,
            required searchText,
            customerId,
          }) async {
            queryCount += 1;
            expect(searchType, PrintLogSearchType.itemName);
            expect(searchText, isEmpty);
            expect(customerId, 10);
            return [printLog()];
          },
      querySummary: ({required startDate, required endDate, customerName}) async {
        summaryCustomers.add(customerName);
        return const [
          PrintLogSummary(
            labelSizeName: '라벨 1',
            totalPrintCount: 100,
            periodPrintCount: 10,
          ),
        ];
      },
    );

    expect(find.byType(ModelessDropdownFormField<Cooperator>), findsOneWidget);
    expect(find.byType(ModelessDropdownFormField<Customer>), findsOneWidget);
    expect(find.text('품명'), findsWidgets);
    expect(queryCount, 0);

    final originalDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) debugMessages.add(message);
    };
    try {
      await tester.tap(find.text('조회'));
      await tester.pumpAndSettle();

      expect(queryCount, 1);
      expect(summaryCustomers, ['거래처 1']);
      expect(find.text('[총 누계]'), findsOneWidget);
      expect(find.text('[기간별 합계]'), findsOneWidget);
      expect(find.text('[라벨사이즈별 합계] 라벨 1'), findsOneWidget);
      expect(find.text('상품 1'), findsOneWidget);

      await tester.tap(find.text('상품 1'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('상품 1'));
      await tester.pumpAndSettle();
    } finally {
      debugPrint = originalDebugPrint;
    }

    expect(find.text('발행내역 상세'), findsOneWidget);
    expect(find.text('저장값'), findsOneWidget);
    expect(find.text('출력값'), findsOneWidget);
    expect(find.text('900'), findsOneWidget);
    expect(find.text('1000'), findsOneWidget);
    for (final event in [
      'queryStarted',
      'detailCompleted',
      'summaryCompleted',
      'queryCompleted',
      'detailLoadStarted',
      'detailLoadCompleted',
    ]) {
      expect(
        debugMessages,
        contains(contains('feature=printHistoryQuery event=$event')),
      );
    }
  });

  for (final fails in [false, true]) {
    testWidgets(
      'history waits for index creation and ${fails ? 'reports failure' : 'then queries'}',
      (tester) async {
        final pending = Completer<void>();
        var queryCount = 0;
        var summaryCount = 0;
        await pumpContent(
          tester,
          grade: UserGrade.CLIENT_USER,
          ensureQueryIndex: ({onCreating}) {
            onCreating?.call();
            return pending.future;
          },
          query: ({
            required startDate,
            required endDate,
            required searchType,
            required searchText,
            customerId,
          }) async {
            queryCount += 1;
            return [printLog()];
          },
          querySummary: ({
            required startDate,
            required endDate,
            customerName,
          }) async {
            summaryCount += 1;
            return const <PrintLogSummary>[];
          },
        );
        await tester.tap(find.text('조회'));
        await tester.pump();
        expect(find.text('인덱스 생성 중입니다.'), findsOneWidget);
        expect(queryCount, 0);
        expect(summaryCount, 0);
        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(queryCount, 0);

        if (fails) {
          pending.completeError(StateError('index permission denied'));
        } else {
          pending.complete();
        }
        await tester.pumpAndSettle();
        expect(find.text('인덱스 생성 중입니다.'), findsNothing);
        if (fails) {
          expect(queryCount, 0);
          expect(summaryCount, 0);
          expect(find.textContaining('index permission denied'), findsOneWidget);
          await tester.tap(find.text('확인'));
          await tester.pumpAndSettle();
        } else {
          expect(queryCount, 1);
          expect(summaryCount, 1);
          expect(find.text('상품 1'), findsOneWidget);
        }
        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNotNull,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final grade in [UserGrade.CLIENT_USER, UserGrade.MANAGER_USER]) {
    testWidgets('non-admin $grade cannot select customer-name search', (
      tester,
    ) async {
      var queries = 0;
      int? queriedCustomerId;
      PrintLogSearchType? queriedSearchType;
      String? queriedSearchText;
      String? summaryCustomer;
      await pumpContent(
        tester,
        grade: grade,
        query: ({
          required startDate,
          required endDate,
          required searchType,
          required searchText,
          customerId,
        }) async {
          queries++;
          queriedCustomerId = customerId;
          queriedSearchType = searchType;
          queriedSearchText = searchText;
          return const <PrintLog>[];
        },
        querySummary: ({
          required startDate,
          required endDate,
          customerName,
        }) async {
          summaryCustomer = customerName;
          return const <PrintLogSummary>[];
        },
      );
      final search = tester.widget<ModelessDropdownFormField<PrintLogSearchType>>(
        find.byType(ModelessDropdownFormField<PrintLogSearchType>),
      );
      expect(search.items.map((item) => item.value),
          [PrintLogSearchType.itemName, PrintLogSearchType.userId]);
      search.onChanged!(PrintLogSearchType.customerName);
      await tester.pump();
      final updated = tester.widget<ModelessDropdownFormField<PrintLogSearchType>>(
        find.byType(ModelessDropdownFormField<PrintLogSearchType>),
      );
      expect(updated.initialValue, PrintLogSearchType.itemName);
      expect(queries, 0);
      await tester.enterText(find.byType(TextField), '다른 거래처');
      await tester.tap(find.text('조회'));
      await tester.pumpAndSettle();
      expect(queries, 1);
      expect(queriedCustomerId, initialCustomer.customerId);
      expect(queriedSearchType, PrintLogSearchType.itemName);
      expect(queriedSearchText, '다른 거래처');
      expect(summaryCustomer, initialCustomer.customerName);
      updated.onChanged!(PrintLogSearchType.userId);
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'user01');
      await tester.tap(find.text('조회'));
      await tester.pumpAndSettle();
      expect(queries, 2);
      expect(queriedCustomerId, initialCustomer.customerId);
      expect(queriedSearchType, PrintLogSearchType.userId);
      expect(queriedSearchText, 'user01');
      expect(tester.takeException(), isNull);
    });
  }

  for (final grade in [
    UserGrade.SYSTEM_ADMIN_USER,
    UserGrade.COOP_ADMIN_USER,
  ]) {
    testWidgets('administrator $grade keeps authorized customer-name search', (
      tester,
    ) async {
      var queries = 0;
      int? queriedCustomerId = 99;
      PrintLogSearchType? queriedSearchType;
      String? queriedSearchText;
      await pumpContent(
        tester,
        grade: grade,
        query: ({
          required startDate,
          required endDate,
          required searchType,
          required searchText,
          customerId,
        }) async {
          queries++;
          queriedCustomerId = customerId;
          queriedSearchType = searchType;
          queriedSearchText = searchText;
          return const <PrintLog>[];
        },
        querySummary: ({
          required startDate,
          required endDate,
          customerName,
        }) async => const <PrintLogSummary>[],
      );
      await tester.tap(find.byType(ModelessDropdownFormField<PrintLogSearchType>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('거래처').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '다른 거래처');
      await tester.tap(find.text('조회'));
      await tester.pumpAndSettle();
      expect(queries, 1);
      expect(queriedCustomerId, isNull);
      expect(queriedSearchType, PrintLogSearchType.customerName);
      expect(queriedSearchText, '다른 거래처');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('non-admin rejects stale administrator search and customer scope', (
    tester,
  ) async {
    var queries = 0;
    int? queriedCustomerId;
    final summaryCustomers = <String?>[];
    var indexChecks = 0;
    Future<List<PrintLog>> query({
      required String startDate,
      required String endDate,
      required PrintLogSearchType searchType,
      required String searchText,
      int? customerId,
    }) async {
      queries++;
      queriedCustomerId = customerId;
      return const [];
    }
    Future<List<PrintLogSummary>> querySummary({
      required String startDate,
      required String endDate,
      String? customerName,
    }) async {
      summaryCustomers.add(customerName);
      return const [];
    }
    Future<void> ensureQueryIndex({VoidCallback? onCreating}) async {
      indexChecks++;
    }

    await pumpContent(
      tester,
      grade: UserGrade.SYSTEM_ADMIN_USER,
      query: query,
      querySummary: querySummary,
      ensureQueryIndex: ensureQueryIndex,
    );
    final customers = tester.widget<ModelessDropdownFormField<Customer>>(
      find.byType(ModelessDropdownFormField<Customer>),
    );
    customers.onChanged!(const Customer(
      customerId: 99,
      cooperatorId: 'coop1',
      customerName: '다른 거래처',
    ));
    final search = tester.widget<ModelessDropdownFormField<PrintLogSearchType>>(
      find.byType(ModelessDropdownFormField<PrintLogSearchType>),
    );
    search.onChanged!(PrintLogSearchType.customerName);
    await tester.pump();
    await pumpContent(
      tester,
      grade: UserGrade.CLIENT_USER,
      query: query,
      querySummary: querySummary,
      ensureQueryIndex: ensureQueryIndex,
    );
    await tester.tap(find.text('조회'));
    await tester.pumpAndSettle();
    expect(queries, 0);
    expect(indexChecks, 0);
    expect(summaryCustomers, isEmpty);
    expect(find.textContaining('현재 계정에서는 거래처 검색을 사용할 수 없습니다.'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();

    final current = tester.widget<ModelessDropdownFormField<PrintLogSearchType>>(
      find.byType(ModelessDropdownFormField<PrintLogSearchType>),
    );
    current.onChanged!(PrintLogSearchType.itemName);
    await tester.pump();
    await tester.tap(find.text('조회'));
    await tester.pumpAndSettle();
    expect(queries, 1);
    expect(queriedCustomerId, initialCustomer.customerId);
    expect(summaryCustomers, [initialCustomer.customerName]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('client hides selectors and Enter queries current customer', (
    tester,
  ) async {
    var queryCount = 0;
    await pumpContent(
      tester,
      grade: UserGrade.CLIENT_USER,
      query:
          ({
            required startDate,
            required endDate,
            required searchType,
            required searchText,
            customerId,
          }) async {
            queryCount += 1;
            expect(customerId, 10);
            return const <PrintLog>[];
          },
        querySummary: ({required startDate, required endDate, customerName}) async =>
          const <PrintLogSummary>[],
    );

    expect(find.byType(ModelessDropdownFormField<Cooperator>), findsNothing);
    expect(find.byType(ModelessDropdownFormField<Customer>), findsNothing);
    expect(queryCount, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(queryCount, 1);
    expect(find.text('[총 누계]'), findsOneWidget);
    expect(find.text('[기간별 합계]'), findsOneWidget);

    await tester.tap(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(queryCount, 2);
  });

  testWidgets('all customers keeps query and summaries in global scope', (
    tester,
  ) async {
    int? queriedCustomerId = 99;
    final summaryCustomers = <String?>[];
    await pumpContent(
      tester,
      grade: UserGrade.SYSTEM_ADMIN_USER,
      query:
          ({
            required startDate,
            required endDate,
            required searchType,
            required searchText,
            customerId,
          }) async {
            queriedCustomerId = customerId;
            return const <PrintLog>[];
          },
      querySummary: ({required startDate, required endDate, customerName}) async {
        summaryCustomers.add(customerName);
        return const <PrintLogSummary>[];
      },
    );

    await tester.tap(find.byType(ModelessDropdownFormField<Customer>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('[전체 보기]').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('조회'));
    await tester.pumpAndSettle();

    expect(queriedCustomerId, isNull);
    expect(summaryCustomers, [null]);
    expect(find.text('[총 누계]'), findsOneWidget);
    expect(find.text('[기간별 합계]'), findsOneWidget);
  });
}
