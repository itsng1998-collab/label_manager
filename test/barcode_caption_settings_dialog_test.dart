import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_manager/core/barcode.dart';
import 'package:label_manager/features/brand/domain/brand.dart';
import 'package:label_manager/features/label_column/domain/barcode_caption_settings.dart';
import 'package:label_manager/features/label_column/domain/column.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';
import 'package:label_manager/features/label_column/domain/label_column_edit.dart';
import 'package:label_manager/features/label_column/presentation/barcode_caption_settings_dialog.dart';
import 'package:label_manager/features/label_size/domain/label_size.dart';

const BarcodeCaptionScope _customer = (
  customerId: 7,
  brandId: null,
  labelSizeId: null,
);
const BarcodeCaptionScope _brand = (customerId: 7, brandId: 8, labelSizeId: null);
const BarcodeCaptionScope _size = (customerId: 7, brandId: 8, labelSizeId: 9);

void main() {
  testWidgets('resolves independent label drafts and keeps unsaved node edits', (
    tester,
  ) async {
    final saves = <(BarcodeCaptionScope, BarcodeCaptionValues)>[];
    final initialSettings = {
      _customer: (oneD: '거래처 1D {제품명}', twoD: '거래처 2D {제품명}'),
      _brand: (oneD: '브랜드 {제품명}', twoD: ''),
      _size: (oneD: '라벨 {가격}', twoD: ''),
    };
    await _open(
      tester,
      settings: initialSettings,
      save: (scope, values) async => saves.add((scope, values)),
    );

    await tester.tap(find.byTooltip('테스트 브랜드 펼치기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('소형 라벨'));
    await tester.pumpAndSettle();

    final oneD = find.byType(TextField).first;
    final twoD = find.byType(TextField).last;
    expect(tester.widget<TextField>(oneD).controller!.text, '라벨 {가격}');
    expect(tester.widget<TextField>(oneD).decoration!.hintText, '브랜드 {제품명}');
    expect(tester.widget<TextField>(twoD).controller!.text, isEmpty);
    expect(tester.widget<TextField>(twoD).decoration!.hintText, '거래처 2D {제품명}');
    expect(find.text('미입력 시: ${BarcodeCaptionSource.brand.label}'), findsOneWidget);
    expect(find.text('미입력 시: ${BarcodeCaptionSource.customer.label}'), findsOneWidget);

    List<List<String?>> previewRows() => [
      for (final row in tester.widget<Table>(find.byType(Table)).children.skip(1))
        [for (final cell in row.children) ((cell as Padding).child as Text).data],
    ];
    expect(previewRows(), [
      ['GS1 Code128', '라벨 {가격}', BarcodeCaptionSource.labelSize.label],
      ['GS1 Data Matrix', '거래처 2D {제품명}', BarcodeCaptionSource.customer.label],
      ['개별 바코드', '개별 {일자}', BarcodeCaptionSource.individual.label],
    ]);

    await tester.enterText(twoD, '새 2D {제품명}');
    await tester.pumpAndSettle();
    expect(previewRows()[1], [
      'GS1 Data Matrix',
      '새 2D {제품명}',
      BarcodeCaptionSource.labelSize.label,
    ]);

    await tester.tap(find.text('테스트 브랜드'));
    await tester.pumpAndSettle();
    await tester.enterText(oneD, '브랜드 미저장');
    await tester.pumpAndSettle();
    expect(find.byTooltip('저장하지 않은 변경'), findsNWidgets(2));
    await tester.tap(find.text('소형 라벨'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(twoD).controller!.text, '새 2D {제품명}');

    await tester.tap(find.text('현재 단계 초기화'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(oneD).controller!.text, isEmpty);
    expect(tester.widget<TextField>(twoD).controller!.text, isEmpty);
    expect(previewRows()[0], [
      'GS1 Code128',
      '브랜드 {제품명}',
      BarcodeCaptionSource.brand.label,
    ]);
    expect(saves, isEmpty);

    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(saves, [(_size, emptyBarcodeCaptionValues)]);
    await tester.tap(find.text('테스트 브랜드'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(oneD).controller!.text, '브랜드 미저장');
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(find.byType(BarcodeCaptionSettingsDialog), findsNothing);
    expect(saves, hasLength(1));
    expect(initialSettings[_size]!.oneD, '라벨 {가격}');
  });

  testWidgets('disables editing during save and retains a failed save for retry', (
    tester,
  ) async {
    final pending = Completer<void>();
    var attempts = 0;
    await _open(
      tester,
      settings: {},
      save: (scope, values) async {
        expect(scope, _customer);
        expect(values, (oneD: '거래처 문구', twoD: ''));
        if (++attempts == 1) await pending.future;
      },
    );

    final field = find.byType(TextField).first;
    await tester.enterText(field, '거래처 문구');
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).enabled, isFalse);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '취소')).onPressed, isNull);
    final close = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == '닫기',
    );
    expect(tester.widget<IconButton>(close).onPressed, isNull);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, '테스트 브랜드')).enabled, isFalse);

    pending.completeError(StateError('저장 오류'));
    await tester.pumpAndSettle();
    expect(find.textContaining('저장 오류'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, '거래처 문구');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.textContaining('저장 오류'), findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '저장')).onPressed, isNull);
  });
}

Future<void> _open(
  WidgetTester tester, {
  required Map<BarcodeCaptionScope, BarcodeCaptionValues> settings,
  required Future<void> Function(BarcodeCaptionScope, BarcodeCaptionValues) save,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (context) => BarcodeCaptionSettingsDialog(
                customerId: _customer.customerId,
                customerName: '테스트 거래처',
                brands: const [
                  Brand(brandId: 8, customerId: 7, brandName: '테스트 브랜드'),
                ],
                initialSettings: settings,
                loadLabelSizes: (brandId) async {
                  expect(brandId, 8);
                  return const [
                    LabelSize(labelSizeId: 9, brandId: 8, labelSizeName: '소형 라벨'),
                  ];
                },
                loadColumns: (labelSizeId) async {
                  expect(labelSizeId, 9);
                  return [
                    _column('GS1 Code128', TColumnType.TYPE_GS1_BARCODE, BarcodeType.Code128),
                    _column('GS1 Data Matrix', TColumnType.TYPE_GS1_BARCODE, BarcodeType.DataMatrix),
                    _column('개별 바코드', TColumnType.TYPE_BARCODE, BarcodeType.Code128)
                        .copyWith(userDefineQRText: '개별 {일자}'),
                    _column('나트륨 QR', TColumnType.TYPE_QR_CODE, BarcodeType.QrCode)
                        .copyWith(qrCodeCreateType: QRCodeCreateType.QRCODE_TYPE_NATRIUM),
                  ];
                },
                save: save,
                close: () => Navigator.of(context).pop(),
              ),
            ),
            child: const Text('열기'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('열기'));
  await tester.pumpAndSettle();
}

TColumn _column(String name, int type, BarcodeType format) =>
    LabelColumnDraft.fromCandidate(
      draftKey: name,
      labelSizeId: 9,
      order: 0,
      columnType: TColumnType(code: type, name: name, order: 0),
      keyword: name,
      columnName: name,
    ).column.copyWith(barcodeType: format);
