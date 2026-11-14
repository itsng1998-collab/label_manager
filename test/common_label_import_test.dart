import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fortune_sheet/fortune_sheet.dart';
import 'package:label_manager/database/drivers/db_driver.dart';
import 'package:label_manager/database/dao.dart';
import 'package:label_manager/database/db_server_connect_info.dart';
import 'package:label_manager/database/windows_odbc/odbc_driver.dart';
import 'package:label_manager/features/admin_copy/data/admin_copy_dao.dart';
import 'package:label_manager/features/label_column/data/label_column_save.dart';
import 'package:label_manager/features/label_sheet/data/common_label_import_dao.dart';
import 'package:label_manager/features/label_sheet/presentation/common_label_import_dialog.dart';
import 'package:label_manager/features/label_sheet/presentation/label_sheet_settings.dart';
import 'package:label_manager/widgets/modeless_dropdown_form_field.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _modern = LabelColumnSchemaCapabilities(
  hasCoreSchema: true,
  hasMainMissingKeywordCheck: true,
  hasContentEditable: true,
  hasUpdateContent: true,
  hasStatusData: true,
);
const _old = LabelColumnSchemaCapabilities(
  hasCoreSchema: true,
  hasMainMissingKeywordCheck: false,
  hasContentEditable: false,
  hasUpdateContent: false,
  hasStatusData: false,
);
const _sources = <CommonLabelImportSource>[
  (labelSizeId: 10, brandId: 1, brandName: '현재브랜드', labelSizeName: '원본A'),
  (labelSizeId: 20, brandId: 2, brandName: '다른브랜드', labelSizeName: '원본B'),
  (labelSizeId: 30, brandId: 1, brandName: '현재브랜드', labelSizeName: '대상'),
];

DbTransactionStatement _statement([
  LabelColumnSchemaCapabilities schema = _modern,
]) => CommonLabelImportDao.buildCopyStatement(
  customerId: 7,
  sourceLabelSizeId: 10,
  targetLabelSizeId: 30,
  capabilities: schema,
);

Future<void> _pumpDialog(
  WidgetTester tester, {
  required Future<void> Function(CommonLabelImportSource) copy,
  bool Function()? canCopy,
  VoidCallback? committed,
  VoidCallback? close,
  ValueChanged<bool>? busyChanged,
  Future<List<CommonLabelImportSource>> Function(int, int)? load,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CommonLabelImportDialog(
          customerId: 7,
          targetLabelSizeId: 30,
          targetBrandId: 1,
          targetName: '현재브랜드 / 대상',
          canCopy: canCopy ?? () => true,
          onCopy: copy,
          onCommitted: committed ?? () {},
          onClose: close ?? () {},
          onBusyChanged: busyChanged ?? (_) {},
          loadSources:
              load ??
              (customer, target) async {
                expect(customer, 7);
                expect(target, 30);
                return _sources;
              },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _choose(WidgetTester tester, String key, int value) {
  tester
      .widget<ModelessDropdownFormField<int>>(find.byKey(ValueKey(key)))
      .onChanged!(value);
}

void main() {
  test(
    'load-common-label command invokes and awaits the actual callback',
    () async {
      var calls = 0;
      final pending = Completer<void>();
      final settings = labelSheetSettings(
        const FortuneSettings(),
        onLoadCommonLabel: () async {
          calls++;
          await pending.future;
        },
      );
      var completed = false;
      final result = Future<void>.value(
        settings.onContextMenuCommand!(fortuneContextLoadCommonLabelCommand),
      ).then((_) => completed = true);
      expect(calls, 1);
      await Future<void>.delayed(Duration.zero);
      expect(completed, false);
      pending.complete();
      await result;
      expect(completed, true);
    },
  );

  test(
    'copy guards ownership, empty form/settings/keywords/items before writing',
    () {
      final statement = _statement();
      final sql = statement.sql;
      expect(statement.params, {
        'customerId': 7,
        'sourceLabelSizeId': 10,
        'targetLabelSizeId': 30,
      });
      final firstInsert = sql.indexOf('INSERT BM_RICH_COLUMN');
      for (final guard in [
        'B.RICH_CUSTOMER_ID=@customerId',
        'Target common label is not empty.',
        'RICH_SETUP_READONLY<>0',
        'RICH_SETUP_USE_SCALE<>0',
        'COALESCE(RICH_SETUP_MAKEDATE_TYPE, 0)<>0',
        'RTRIM(RICH_USER_MAKEDATE)',
        'FROM BM_RICH_ITEM WITH (UPDLOCK, HOLDLOCK)',
        'FROM BM_UPDATE_ITEM WITH (UPDLOCK, HOLDLOCK)',
        'RICH_CHECK_YN<>0',
        'RICH_MIN_CHECK<>0',
      ]) {
        expect(sql.indexOf(guard), inInclusiveRange(0, firstInsert - 1));
      }
      expect(sql, contains('SET NOCOUNT ON;'));
      expect(sql, isNot(contains('DELETE FROM BM_')));
      expect(sql, isNot(contains('INSERT BM_RICH_ITEM')));
      expect(sql, isNot(contains('INSERT BM_RICH_COL_CONTENT')));
      expect(sql, isNot(contains('BEGIN TRANSACTION')));
      expect(sql, isNot(contains('COMMIT TRANSACTION')));
      expect(sql, isNot(contains('STRING_AGG')));
    },
  );

  test(
    'all properties and GS1 relationships use fresh explicit ID mappings',
    () {
      final sql = _statement().sql;
      final fields = AdminCopyDAO.copyColumnNames
          .split(',')
          .map((value) => value.trim())
          .toList();
      for (final field in fields) {
        expect(sql, contains(field));
        if (field != 'RICH_LABELSIZE_ID') expect(sql, contains('C.$field'));
      }
      expect(sql, contains('OUTPUT INSERTED.RICH_COLUMN_ID INTO @Captured'));
      expect(
        sql,
        contains(
          'INSERT @ColumnMap SELECT @SourceId, TARGET_ID FROM @Captured',
        ),
      );
      expect(
        sql,
        contains('SELECT M.TARGET_ID, A.TARGET_ID FROM BM_GS1_CONTAIN_COLUMN'),
      );
      expect(sql, contains('M.SOURCE_ID=S.MAIN_COLUMN_ID'));
      expect(sql, contains('A.SOURCE_ID=S.CONTAIN_COLUMN_ID'));
      expect(
        sql,
        contains('Source GS1 AI mapping is outside the copied label.'),
      );
      expect(sql, contains('COALESCE(M.TARGET_ID, S.RICH_COLUMN_ID)'));
      expect(sql, contains('S.RICH_COLUMN_ID>0 AND M.TARGET_ID IS NULL'));
      expect(sql, contains('S.COLUMN_ID<=0 AND T.RICH_KEYWORD=S.RICH_KEYWORD'));
      expect(sql, contains('Common label copy mapping verification failed.'));
      expect(sql, contains('T.RICH_FORM_DATA=S.RICH_FORM_DATA'));
      expect(sql, contains('T.RICH_SETUP_USE_SCALE=S.RICH_SETUP_USE_SCALE'));
      expect(sql, isNot(contains('T.RICH_LABELSIZE_NAME=')));
      expect(sql, isNot(contains('T.RICH_BRAND_ID=')));
    },
  );

  test('legacy schema omits optional fields in both aligned insert lists', () {
    final sql = _statement(_old).sql;
    expect(sql, isNot(contains('RICH_USE_MISSING_KEYWORD_CHECK')));
    expect(sql, isNot(contains('BM_UPDATE_ITEM')));
    expect(sql, contains('RICH_CHECK_YN'));
    expect(sql, contains('RICH_MIN_CHECK'));
    expect(sql, contains('BM_GS1_COLUMN_INFO'));
  });

  test('invalid and self-copy identifiers fail before any database call', () {
    for (final pair in [(0, 30), (10, 0), (30, 30)]) {
      expect(
        () => CommonLabelImportDao.buildCopyStatement(
          customerId: 7,
          sourceLabelSizeId: pair.$1,
          targetLabelSizeId: pair.$2,
          capabilities: _modern,
        ),
        throwsArgumentError,
      );
    }
  });

  testWidgets(
    'same customer other-brand source selection is scoped and resets size',
    (tester) async {
      final copies = <int>[];
      var committed = 0;
      await _pumpDialog(
        tester,
        copy: (source) async => copies.add(source.labelSizeId),
        committed: () => committed++,
      );
      final sizes = tester.widget<ModelessDropdownFormField<int>>(
        find.byKey(const ValueKey('common-import-size')),
      );
      expect(sizes.items.map((item) => item.value), [10]);
      _choose(tester, 'common-import-size', 10);
      await tester.pump();
      _choose(tester, 'common-import-brand', 2);
      await tester.pump();
      expect(
        tester
            .widget<ModelessDropdownFormField<int>>(
              find.byKey(const ValueKey('common-import-size')),
            )
            .initialValue,
        null,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '복사'))
            .onPressed,
        null,
      );
      _choose(tester, 'common-import-size', 20);
      await tester.pump();
      await tester.tap(find.text('복사'));
      await tester.pumpAndSettle();
      expect(copies, [20]);
      expect(committed, 1);
    },
  );

  testWidgets('cancel and revoked permission do not copy', (tester) async {
    var copies = 0;
    var closes = 0;
    await _pumpDialog(
      tester,
      copy: (_) async => copies++,
      canCopy: () => false,
      close: () => closes++,
    );
    _choose(tester, 'common-import-size', 10);
    await tester.pump();
    await tester.tap(find.text('복사'));
    await tester.pumpAndSettle();
    expect(copies, 0);
    expect(find.textContaining('편집 권한'), findsOneWidget);
    await tester.tap(find.text('닫기'));
    expect(closes, 1);
  });

  testWidgets(
    'copying cannot close or change selections; failure is explicit',
    (tester) async {
      final pending = Completer<void>();
      var closes = 0;
      final busy = <bool>[];
      await _pumpDialog(
        tester,
        copy: (_) => pending.future,
        close: () => closes++,
        busyChanged: busy.add,
      );
      _choose(tester, 'common-import-size', 10);
      await tester.pump();
      await tester.tap(find.text('복사'));
      await tester.pump();
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '닫기'))
            .onPressed,
        null,
      );
      expect(
        tester
            .widget<ModelessDropdownFormField<int>>(
              find.byKey(const ValueKey('common-import-brand')),
            )
            .onChanged,
        null,
      );
      expect(closes, 0);
      pending.completeError(StateError('Target common label is not empty.'));
      await tester.pumpAndSettle();
      expect(busy, [true, false]);
      expect(find.textContaining('비어 있는 라벨'), findsOneWidget);
    },
  );

  testWidgets('unknown commit disables retry and asks for a fresh query', (
    tester,
  ) async {
    var copies = 0;
    await _pumpDialog(
      tester,
      copy: (_) async {
        copies++;
        throw const DbCommitOutcomeUnknown('connection lost');
      },
    );
    _choose(tester, 'common-import-size', 10);
    await tester.pump();
    await tester.tap(find.text('복사'));
    await tester.pumpAndSettle();
    expect(copies, 1);
    expect(find.textContaining('다시 조회'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '복사'))
          .onPressed,
      null,
    );
  });

  testWidgets(
    'source query failure is not disguised as an empty successful list',
    (tester) async {
      await _pumpDialog(
        tester,
        copy: (_) async {},
        load: (_, _) async => throw StateError('failed to query'),
      );
      expect(find.textContaining('원본을 불러오지 못했습니다'), findsOneWidget);
      expect(find.text('현재 거래처에 다른 라벨크기가 없습니다.'), findsNothing);
    },
  );
  test(
    'native copy SQL compiles with SHOWPLAN; no copy is executed',
    () async {
      sqfliteFfiInit();
      final local = await databaseFactoryFfiNoIsolate.openDatabase(
        '${Directory.current.path}\\assets\\data\\labelmanager_server_connect_info.db',
        options: OpenDatabaseOptions(readOnly: true),
      );
      late final ServerConnectInfo info;
      try {
        final rows = await local.rawQuery('''
SELECT S.* FROM BM_LAST_CONNECT_DB_SERVER L
JOIN BM_DB_SERVER_CONNECT_INFO S
  ON L.RICH_SERVER_IP=S.RICH_SERVER_IP AND L.RICH_DATABASE_NAME=S.RICH_DATABASE_NAME
''');
        expect(rows, hasLength(1));
        info = ServerConnectInfo.fromMap(rows.single);
      } finally {
        await local.close();
      }
      final driver = OdbcMssqlDriver(logger: (_) {});
      try {
        expect(
          await driver.connect(
            ip: info.serverIp,
            port: '${info.serverPort}',
            databaseName: info.databaseName,
            username: info.userId,
            password: info.password,
          ),
          isTrue,
        );
        final schema = LabelColumnSchemaCapabilities.fromResult(
          await driver.getData(LabelColumnSaveDao.capabilitySql),
        );
        expect(schema.hasCoreSchema, isTrue);
        await driver.getData('SET SHOWPLAN_XML ON');
        try {
          // Verify SHOWPLAN before ever submitting statements that could write.
          final probe = DAO.getRowsFromResult(
            await driver.getData('SELECT 1 AS CompileOnly'),
          );
          expect(probe, isNotEmpty);
          expect(
            probe.every(
              (row) => (row as Map).values.any(
                (value) => value is String && value.contains('<ShowPlanXML'),
              ),
            ),
            isTrue,
          );
          final sourcePlans = DAO.getRowsFromResult(
            await driver.getData(
              CommonLabelImportDao.sourcesSql
                  .replaceAll('@customerId', '7')
                  .replaceAll('@targetLabelSizeId', '30'),
            ),
          );
          expect(sourcePlans, isNotEmpty);
          expect(
            sourcePlans.map((row) => (row as Map).values.join()).join(),
            contains('<ShowPlanXML'),
          );
          final statement = _statement(schema);
          final compileSql = statement.params.entries.fold(
            statement.sql,
            (sql, entry) => sql.replaceAll('@${entry.key}', '${entry.value}'),
          );
          final plans = DAO.getRowsFromResult(await driver.getData(compileSql));
          final xml = plans.map((row) => (row as Map).values.join()).join('\n');
          expect(xml, contains('<ShowPlanXML'));
          expect(xml, contains('INSERT BM_RICH_COLUMN'));
          expect(xml, contains('INSERT BM_GS1_CONTAIN_COLUMN'));
          expect(xml, contains('RICH_FORM_DATA'));
        } finally {
          await driver.getData('SET SHOWPLAN_XML OFF');
        }
        expect(
          DAO.getRowMapFromResult(
            await driver.getData('SELECT 1 AS SessionCheck'),
          )!['SessionCheck'],
          1,
        );
      } finally {
        await driver.disconnect();
      }
    },
    skip:
        !Platform.isWindows ||
        !const bool.fromEnvironment('COMMON_LABEL_IMPORT_NATIVE'),
  );
}
