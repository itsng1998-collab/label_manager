import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_manager/core/user.dart';
import 'package:label_manager/features/label_column/data/label_column_display_settings_dao.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';
import 'package:label_manager/features/label_column/domain/label_column_display_settings.dart';
import 'package:label_manager/features/label_column/presentation/label_column_display_settings_dialog.dart';
import 'package:label_manager/widgets/blocking_modeless_dialog.dart';

const _caption = (
  type: TColumnType.TYPE_BARCODE,
  field: LabelColumnDisplayField.caption,
);
const _format = (
  type: TColumnType.TYPE_BARCODE,
  field: LabelColumnDisplayField.barcodeType,
);

void main() {
  test('SQL changes only touched fields, with no customer scope', () {
    const changes = {
      _caption: LabelColumnDisplayMode.visible,
      _format: LabelColumnDisplayMode.readOnly,
    };
    for (final grade in <UserGrade?>[null, ...UserGrade.values]) {
      if (grade == null || grade.code > 1) {
        expect(
          () =>
              LabelColumnDisplaySettingsDao.buildSaveStatements(grade, changes),
          throwsStateError,
        );
        continue;
      }
      final statements = LabelColumnDisplaySettingsDao.buildSaveStatements(
        grade,
        changes,
      );
      expect(statements, hasLength(2));
      expect(statements.first.sql, contains('WITH (UPDLOCK, HOLDLOCK)'));
      expect(statements.first.params, {
        'type': 3,
        'field': 'barcodeType',
        'mode': 1,
      });
      expect(statements.last.sql, startsWith('DELETE'));
      expect(statements.last.params, {'type': 3, 'field': 'caption'});
    }
    expect(
      () => LabelColumnDisplaySettingsDao.buildSaveStatements(
        UserGrade.COOP_ADMIN_USER,
        const {
          (
            type: TColumnType.TYPE_IMAGE,
            field: LabelColumnDisplayField.caption,
          ): LabelColumnDisplayMode.hidden,
        },
      ),
      throwsArgumentError,
    );
  });

  test(
    'SQL read defaults before installation and reads global saved policies',
    () async {
      Future<Object> absent(String sql) async => {
        'rows': [
          {'IS_INSTALLED': 0},
        ],
      };
      expect(
        await LabelColumnDisplaySettingsDao.loadWithQuery(absent),
        isEmpty,
      );
      await expectLater(
        LabelColumnDisplaySettingsDao.loadWithQuery(
          absent,
          requireInstalled: true,
        ),
        throwsStateError,
      );
      final settings = await LabelColumnDisplaySettingsDao.loadWithQuery((
        sql,
      ) async {
        if (sql.contains('OBJECT_ID')) {
          return {
            'rows': [
              {'IS_INSTALLED': 1},
            ],
          };
        }
        expect(sql, isNot(contains('WHERE')));
        return {
          'rows': [
            {'COLUMN_TYPE': 3, 'FIELD_KEY': 'caption', 'DISPLAY_MODE': 2},
            {'COLUMN_TYPE': 3, 'FIELD_KEY': 'barcodeType', 'DISPLAY_MODE': 1},
          ],
        };
      });
      expect(settings, {
        _caption: LabelColumnDisplayMode.hidden,
        _format: LabelColumnDisplayMode.readOnly,
      });
    },
  );

  testWidgets(
    'settings show actual defaults and cancel discards changes across types',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 750));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final saves = <LabelColumnDisplaySettings>[];
      final pendingSave = Completer<void>();
      var fail = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showBlockingModelessOverlayDialog<void>(
                  context: context,
                  builder: (_, close) => LabelColumnDisplaySettingsDialog(
                    initialSettings: const {
                      _format: LabelColumnDisplayMode.hidden,
                    },
                    save: (changes) async {
                      if (fail) throw StateError('테스트 오류');
                      await pendingSave.future;
                      saves.add(changes);
                    },
                    close: () => close(null),
                  ),
                ),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );

      Future<void> tapText(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      final field = find.byKey(const ValueKey(_format));
      Future<void> chooseReadOnly() async {
        await tester.ensureVisible(field);
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(MenuItemButton, '읽기 전용').hitTestable(),
        );
        await tester.pumpAndSettle();
      }

      await tapText('열기');
      expect(find.byType(BlockingModelessDialogFrame), findsOneWidget);
      final closeButton = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == '닫기',
      );
      expect(closeButton, findsOneWidget);
      await tapText('1D 바코드');
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      expect(find.text('새 항목 기본값: CODE128'), findsOneWidget);
      await chooseReadOnly();
      await tapText('이미지');
      expect(find.byKey(const ValueKey(_caption)), findsNothing);
      await tapText('1D 바코드');
      expect(
        tester
            .widget<DropdownMenu<LabelColumnDisplayMode>>(field)
            .initialSelection,
        LabelColumnDisplayMode.readOnly,
      );
      await tapText('취소');
      expect(saves, isEmpty);

      await tapText('열기');
      await tester.tap(closeButton);
      await tester.pumpAndSettle();
      expect(find.byType(LabelColumnDisplaySettingsDialog), findsNothing);

      await tapText('열기');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(LabelColumnDisplaySettingsDialog), findsNothing);

      await tapText('열기');
      await tapText('1D 바코드');
      await chooseReadOnly();
      fail = true;
      await tapText('저장');
      expect(find.textContaining('테스트 오류'), findsOneWidget);
      fail = false;
      await tapText('저장');
      expect(find.text('저장 중…'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(LabelColumnDisplaySettingsDialog), findsOneWidget);
      expect(tester.widget<IconButton>(closeButton).onPressed, isNull);
      pendingSave.complete();
      await tester.pumpAndSettle();
      expect(saves.single, {_format: LabelColumnDisplayMode.readOnly});
      expect(find.byType(LabelColumnDisplaySettingsDialog), findsNothing);
    },
  );
}
