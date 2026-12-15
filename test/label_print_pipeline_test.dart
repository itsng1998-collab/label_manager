import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_manager/core/barcode.dart';
import 'package:label_manager/features/item/domain/additional_item.dart';
import 'package:label_manager/features/item/domain/column_content.dart';
import 'package:label_manager/features/item/domain/item.dart';
import 'package:label_manager/features/item/domain/item_of_market.dart';
import 'package:label_manager/features/label_column/domain/column.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';
import 'package:label_manager/features/label_print/domain/label_print.dart';
import 'package:label_manager/features/label_print/presentation/label_print_page.dart';
import 'package:label_manager/features/label_print/data/label_print_persistence.dart';
import 'package:label_manager/features/label_print/domain/label_print_auto_increment.dart';
import 'package:label_manager/features/label_size/domain/label_size.dart';
import 'package:label_manager/printing/label_print_dispatcher.dart';
import 'package:label_manager/features/label_print/application/label_print_pipeline.dart';

void main() {
  testWidgets('non-numeric print-count values stay in checked list as zero copies',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final column = _column(1, autoIncSave: false, autoIncUpdate: false).copyWith(
      columnType: const TColumnType(
        code: TColumnType.TYPE_PRINTCOUNT,
        name: '매수',
        order: 1,
      ),
    );
    final baseline = [_row(10, 9), _row(20, 9), _row(30, 9)];
    final contents = TColumnContentScopedView({
      for (final entry in {10: 'a', 20: '0', 30: ' 2 '}.entries)
        ColumnItemKey(columnId: 1, itemId: entry.key): TColumnContent(
          colContentId: entry.key,
          columnId: 1,
          itemId: entry.key,
          editable: true,
          dataString: entry.value,
        ),
    });
    final controller = LabelPrintSessionController();
    addTearDown(controller.dispose);
    void sync(Set<int> checkedIds) => controller.syncCheckedItems(
      baselineItems: baseline.map((row) => row.item).toList(),
      checkedItemIds: checkedIds,
      createRow: (item) => baseline
          .firstWhere((row) => row.itemId == item.item.itemId)
          .copyWith(
            copies: resolveLabelPrintCopies(
              item: item,
              columns: [column],
              columnContents: contents,
            ),
          ),
    );

    sync({10, 20, 30});
    expect(controller.rows.map((row) => (row.itemId, row.copies)),
        [(10, 0), (20, 0), (30, 2)]);
    expect(controller.selectedItemId, 10);
    expect(controller.totalCopies, 2);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LabelPrintPage(
          controller: controller,
          previewBuilder: (_, _) => const SizedBox(),
          onPrinterSettings: () {},
          onIssue: () {},
          onCancelIssue: () {},
          busy: false,
        ),
      ),
    ));
    expect(find.text('품목 10'), findsOneWidget);
    expect(find.text('품목 20'), findsOneWidget);
    expect(find.text('품목 30'), findsOneWidget);
    expect(find.text('0'), findsNWidgets(2));
    final units = expandLabelPrintUnits(
      controller.rows,
      referenceAt: _referenceAt,
    );
    expect(units.map((unit) => (unit.row.itemId, unit.rowIndex, unit.copyIndex)),
        [(30, 2, 0), (30, 2, 1)]);
    expect(contents.value(1, 10), 'a');
    expect(baseline.first.item.printCount, 9);

    sync({10, 20});
    await tester.pump();
    expect(controller.rows, hasLength(2));
    expect(find.text('품목 30'), findsNothing);
    expect(find.text('0'), findsNWidgets(2));
    expect(expandLabelPrintUnits(controller.rows, referenceAt: _referenceAt),
        isEmpty);
    controller.editCopies(10, 3);
    sync({10, 20});
    expect(controller.rows.first.copies, 3);
    expect(controller.rows.first.copiesSource,
        LabelPrintValueSource.sessionEdited);
    expect(tester.takeException(), isNull);
  });

  test('print-count normalization does not accept numeric prefixes', () {
    final item = _row(10, 9).item;
    final column = _column(1, autoIncSave: false, autoIncUpdate: false).copyWith(
      columnType: const TColumnType(
        code: TColumnType.TYPE_PRINTCOUNT,
        name: '매수',
        order: 1,
      ),
    );
    for (final raw in ['', '  ', 'a', '1a', '1.5', ' 0 ']) {
      final contents = TColumnContentScopedView({
        const ColumnItemKey(columnId: 1, itemId: 10): _content(1, raw),
      });
      expect(resolveLabelPrintCopies(
        item: item,
        columns: [column],
        columnContents: contents,
      ), 0, reason: 'raw=$raw');
    }
    expect(resolveLabelPrintCopies(
      item: item,
      columns: [],
      columnContents: TColumnContentScopedView({}),
    ), 9);
  });

  test('committed non-numeric print count becomes zero without losing edits', () {
    final column = _column(1, autoIncSave: true, autoIncUpdate: true).copyWith(
      columnType: const TColumnType(
        code: TColumnType.TYPE_PRINTCOUNT,
        name: '매수',
        order: 1,
      ),
    );
    final rows = [_row(10, 2), _row(20, 3)];
    final controller = LabelPrintSessionController();
    addTearDown(controller.dispose);
    controller.syncCheckedItems(
      baselineItems: rows.map((row) => row.item).toList(),
      checkedItemIds: {10, 20},
      createRow: (item) =>
          rows.firstWhere((row) => row.itemId == item.item.itemId),
    );
    controller.editCopies(20, 4);
    controller.applyCommittedAutoIncrementValues(
      columns: [column],
      values: {
        const ColumnItemKey(columnId: 1, itemId: 10): 'a',
        const ColumnItemKey(columnId: 1, itemId: 20): 'a',
      },
    );
    expect(controller.rows.map((row) => row.copies), [0, 4]);
  });

  test('units exclude zero copies and preserve row and copy order', () {
    final rows = [
      _row(10, 2),
      _row(20, 0),
      _row(30, 2),
    ];
    final units = expandLabelPrintUnits(rows, referenceAt: _referenceAt);
    expect(
      units.map((unit) => (unit.row.itemId, unit.rowIndex, unit.copyIndex)),
      [(10, 0, 0), (10, 0, 1), (30, 2, 0), (30, 2, 1)],
    );
  });

  test('grouping combines only adjacent equal physical specs', () {
    final units = expandLabelPrintUnits(
      [_row(10, 1), _row(20, 1), _row(30, 1)],
      referenceAt: _referenceAt,
    );
    const first = LabelPhysicalPageSpec(
      widthMm: 60,
      heightMm: 40,
      sourceWidthMm: 50,
      sourceHeightMm: 30,
      dpi: 203,
      backend: LabelPrintBackend.pdf,
    );
    const second = LabelPhysicalPageSpec(
      widthMm: 80,
      heightMm: 40,
      sourceWidthMm: 50,
      sourceHeightMm: 30,
      dpi: 203,
      backend: LabelPrintBackend.pdf,
    );
    final groups = groupAdjacentLabelPrintUnits(
      units,
      (unit) => unit.row.itemId == 20 ? second : first,
    );
    expect(groups.map((group) => group.units.length), [1, 1, 1]);
  });

  test('PDF single file combines all units into one ordered group', () {
    final units = expandLabelPrintUnits(
      [_row(10, 1), _row(20, 1), _row(30, 1)],
      referenceAt: _referenceAt,
    );
    const first = LabelPhysicalPageSpec(
      widthMm: 60,
      heightMm: 40,
      sourceWidthMm: 50,
      sourceHeightMm: 30,
      dpi: 203,
      backend: LabelPrintBackend.pdf,
    );
    const second = LabelPhysicalPageSpec(
      widthMm: 80,
      heightMm: 40,
      sourceWidthMm: 50,
      sourceHeightMm: 30,
      dpi: 203,
      backend: LabelPrintBackend.pdf,
    );
    LabelPhysicalPageSpec specFor(LabelPrintUnit unit) =>
        unit.row.itemId == 20 ? second : first;

    final combined = groupLabelPrintUnitsForDispatch(
      units,
      specFor,
      pdfSingleFile: true,
    );
    final separate = groupLabelPrintUnitsForDispatch(
      units,
      specFor,
      pdfSingleFile: false,
    );

    expect(combined, hasLength(1));
    expect(combined.single.units.map((unit) => unit.row.itemId), [10, 20, 30]);
    expect(separate.map((group) => group.units.length), [1, 1, 1]);
  });

  test('single file option does not combine Windows driver groups', () {
    final units = expandLabelPrintUnits(
      [_row(10, 1), _row(20, 1)],
      referenceAt: _referenceAt,
    );
    final groups = groupLabelPrintUnitsForDispatch(
      units,
      (unit) => LabelPhysicalPageSpec(
        widthMm: unit.row.itemId == 10 ? 60 : 80,
        heightMm: 40,
        sourceWidthMm: 50,
        sourceHeightMm: 30,
        dpi: 203.2,
        backend: LabelPrintBackend.windowsDriver,
      ),
      pdfSingleFile: true,
    );

    expect(groups.map((group) => group.units.length), [1, 1]);
  });

  const windowsSpec = LabelPhysicalPageSpec(
    widthMm: 60,
    heightMm: 40,
    sourceWidthMm: 60,
    sourceHeightMm: 40,
    dpi: 203.2,
    backend: LabelPrintBackend.windowsDriver,
  );
  const historyContext = LabelPrintHistoryContext(
    userId: '1',
    userName: 'Tester',
    userGradeCode: 1,
    userGradeLabel: 'Tester',
    marketId: 1,
    marketName: 'Market',
    customerId: 1,
    customerName: 'Customer',
    brandId: 1,
    brandName: 'Brand',
    labelSizeId: 1,
    labelSizeName: 'Label',
    printerName: 'Printer',
    extraAreaMm: 0,
  );
  List<LabelPrintJobGroup> windowsGroups(List<LabelPrintUnit> units) =>
      groupLabelPrintUnitsForDispatch(
        units,
        (_) => windowsSpec,
        pdfSingleFile: true,
      );

  test('three identical copies share one Windows driver request', () {
    final units = expandLabelPrintUnits(
      [_row(10, 3)],
      referenceAt: _referenceAt,
    );
    final groups = windowsGroups(units);
    expect(groups, hasLength(1));
    expect(groups.single.units, orderedEquals(units));
    expect(groups.single.units.length, 3);
    expect(groups.single.units.first.copyIndex, 0);
    final history = buildLabelPrintHistoryParents(
      acceptedUnits: groups.single.units,
      columns: const [],
      columnContents: const {},
      context: historyContext,
    );
    expect(history, hasLength(1));
    expect(history.single['printCount'], 3);
  });

  test('Windows copies keep different rows and projected values separate', () {
    final units = expandLabelPrintUnits(
      [_row(10, 3), _row(20, 2)],
      referenceAt: _referenceAt,
      columns: [_column(1, autoIncSave: true, autoIncUpdate: true)],
      columnContents: {
        const ColumnItemKey(columnId: 1, itemId: 10): _content(1, '001'),
      },
    );
    final groups = windowsGroups(units);
    expect(groups.map((group) => group.units.length), [1, 1, 1, 2]);
    expect(
      groupAdjacentLabelPrintUnits(units, (_) => windowsSpec).single.units,
      orderedEquals(units),
    );
    expect(
      groups.take(3).map(
        (group) => group.units.single.projectedColumnValues[1],
      ),
      ['001', '002', '003'],
    );
    expect(
      groups.expand((group) => group.units),
      orderedEquals(units),
    );
    final identicalRows = windowsGroups(
      expandLabelPrintUnits(
        [_row(10, 3), _row(20, 2)],
        referenceAt: _referenceAt,
      ),
    );
    expect(identicalRows.map((group) => group.units.length), [3, 2]);
    final history = buildLabelPrintHistoryParents(
      acceptedUnits: groups.expand((group) => group.units).toList(),
      columns: [_column(1, autoIncSave: true, autoIncUpdate: true)],
      columnContents: {
        const ColumnItemKey(columnId: 1, itemId: 10): _content(1, '001'),
      },
      context: historyContext,
    );
    expect(history.map((parent) => parent['printCount']), [1, 1, 1, 1, 1]);
  });

  test('Windows grouping compares map content but preserves adjacent order', () {
    final row = _row(10, 5);
    final units = [
      for (final entry in [
        {1: 'A', 2: 'B'},
        {2: 'B', 1: 'A'},
        {1: 'C', 2: 'B'},
        {1: 'A', 2: 'B'},
        {1: 'A', 2: 'B'},
      ].indexed)
        LabelPrintUnit(
          row: row,
          rowIndex: 0,
          copyIndex: entry.$1,
          projectedColumnValues: entry.$2,
        ),
    ];
    final groups = windowsGroups(units);
    expect(groups.map((group) => group.units.length), [2, 1, 2]);
    expect(groups.expand((group) => group.units), orderedEquals(units));
    expect(() => groups.add(groups.first), throwsUnsupportedError);
    expect(() => groups.first.units.add(units.first), throwsUnsupportedError);
  });

  test('Windows driver batches stay within signed DEVMODE copy limit', () {
    final units = expandLabelPrintUnits(
      [_row(10, 32768)],
      referenceAt: _referenceAt,
    );
    final groups = windowsGroups(units);
    expect(groups.map((group) => group.units.length), [32767, 1]);
    expect(groups.expand((group) => group.units), orderedEquals(units));
  });

  test('auto increment separates draft and immediate persistence values', () {
    final row = _row(10, 2);
    final columns = [
      _column(1, autoIncSave: true, autoIncUpdate: false),
      _column(2, autoIncSave: false, autoIncUpdate: true),
      _column(3, autoIncSave: false, autoIncUpdate: false),
      _column(4, autoIncSave: true, autoIncUpdate: true),
    ];
    final contents = <ColumnItemKey, TColumnContent>{
      const ColumnItemKey(columnId: 1, itemId: 10): _content(1, '001'),
      const ColumnItemKey(columnId: 2, itemId: 10): _content(2, '010'),
      const ColumnItemKey(columnId: 3, itemId: 10): _content(3, '100'),
      const ColumnItemKey(columnId: 4, itemId: 10): _content(4, '020'),
    };
    final units = expandLabelPrintUnits(
      [row],
      referenceAt: _referenceAt,
      columns: columns,
      columnContents: contents,
    );

    final plan = buildAcceptedAutoIncrementValuePlan(
      acceptedUnits: units,
      columns: columns,
      columnContents: contents,
      referenceAt: _referenceAt,
    );

    expect(plan.draftValues, {
      const ColumnItemKey(columnId: 1, itemId: 10): '003',
      const ColumnItemKey(columnId: 4, itemId: 10): '022',
    });
    expect(plan.persistenceValues, {
      const ColumnItemKey(columnId: 2, itemId: 10): '011',
      const ColumnItemKey(columnId: 4, itemId: 10): '022',
    });
  });

  test('hidden QR auto increment is ignored by copy projection and print saves', () {
    final columns = [
      for (final (id, mode) in [
        (1, QRCodeCreateType.QRCODE_TYPE_PLAIN_TEXT),
        (2, QRCodeCreateType.QRCODE_TYPE_USER_DEFINE),
        (3, QRCodeCreateType.QRCODE_TYPE_NATRIUM),
      ])
        _column(id, autoIncSave: true, autoIncUpdate: true).copyWith(
          columnType: const TColumnType(code: TColumnType.TYPE_QR_CODE, name: 'QR', order: 1),
          qrCodeCreateType: mode,
          barcodeType: BarcodeType.QrCode,
        ),
    ];
    final contents = {
      for (final column in columns)
        ColumnItemKey(columnId: column.columnId, itemId: 10): _content(column.columnId, '001'),
    };
    final units = expandLabelPrintUnits(
      [_row(10, 2)], referenceAt: _referenceAt, columns: columns, columnContents: contents,
    );
    expect(
      projectLabelPrintColumnValues(
        itemId: 10, copyIndex: 1, columns: columns,
        columnContents: contents, referenceAt: _referenceAt,
      ),
      {1: '002', 2: '001', 3: '001'},
    );
    final plan = buildAcceptedAutoIncrementValuePlan(
      acceptedUnits: units, columns: columns, columnContents: contents, referenceAt: _referenceAt,
    );
    final expected = {const ColumnItemKey(columnId: 1, itemId: 10): '003'};
    expect(plan.draftValues, expected);
    expect(plan.persistenceValues, expected);
  });
}

TColumn _column(
  int id, {
  required bool autoIncSave,
  required bool autoIncUpdate,
}) => TColumn(
  columnType: const TColumnType(code: TColumnType.TYPE_BASE, name: '기본', order: 1),
  keyword: 'COL$id', columnName: '항목$id', useMissingKeywordCheck: false,
  useMinColumnCheck: false, columnId: id, labelSizeId: 1, order: id,
  width: 0, height: 0, barcodeType: BarcodeType.Code128,
  useBarcodeCheckDigit: false, showBarcodeNum: true, showQRCodeText: false,
  qrTextAlignment: QRTextAlignment.ALIGN_LEFT, useUserDefineQRData: false,
  userDefineQRData: '', userDefineQRText: '', pixelSize: 0, title: '',
  visible: true, qrCodeCreateType: QRCodeCreateType.QRCODE_TYPE_PLAIN_TEXT,
  natriumJoinString: '', qrTextFontSize: 10, qrTextFontName: '',
  qrCodeScalePercent: 100, timeBarcodeType: 0, autoInc: true,
  autoIncSize: 1, autoIncSave: autoIncSave, autoIncRange: 3,
  autoIncZeroDel: false, autoIncUpdate: autoIncUpdate, searchPrint: false,
  userDefineBarcodeText: '', lineCheck: 0, lineSize: 0, gs1ai: '01',
  formatOption: -1, useGS1Code: false, containColumns: '', showGS1Code: false,
  rotate: 0, useDateRange: false, dateRange: '',
);

TColumnContent _content(int columnId, String value) => TColumnContent(
  colContentId: columnId,
  columnId: columnId,
  itemId: 10,
  editable: true,
  dataString: value,
);

LabelPrintRowDraft _row(int itemId, int copies) {
  final source = ItemOfMarket(
    marketId: 1,
    item: Item(
      itemId: itemId,
      labelSizeId: 1,
      itemName: '품목 $itemId',
      labelSizeName: '중형',
      element: '',
      elementRTF: '',
      price: 0,
      order: itemId,
    ),
    additionalItem: AdditionalItem(
      AdditionalItemId: 0,
      itemId: itemId,
      element: '',
      elementRTF: '',
      price: 0,
    ),
    gdsNo: 0,
    dateSaleStart: DateTime(2026),
    dateSaleEnd: DateTime(2026),
    discountPercent: 0,
    discountAmount: 0,
    dateStartDiscount: DateTime(2026),
    dateEndDiscount: DateTime(2026),
    useDefineElement: false,
    rtfText: '',
    useLinefeed: false,
    linefeed: 0,
    useScaleBarcode: false,
    printCount: copies,
    useLabelSize: false,
    labelSizeWidth: 0,
    labelSizeHeight: 0,
    useMargin: false,
    leftMargin: 0,
    rightMargin: 0,
    topMargin: 0,
    leftPush: 0,
    topPush: 0,
  );
  return LabelPrintRowDraft.fromBaseline(
    item: source,
    labelSize: const LabelSize(
      labelSizeId: 1,
      brandId: 1,
      labelSizeName: '중형',
      labelSizeCommon: LabelSizeCommon(width: 60, height: 40, rtf: ''),
    ),
    copies: copies,
    settings: const LabelPrintSettingsSnapshot.empty(),
  );
}

final _referenceAt = DateTime(2026, 7, 16, 12, 34, 56);