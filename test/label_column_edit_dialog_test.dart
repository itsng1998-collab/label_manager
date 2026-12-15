import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fortune_sheet/fortune_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:label_manager/features/label_column/application/special_columns.dart';
import 'package:label_manager/features/label_size/domain/label_size.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_save_codec.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_barcode_renderer.dart';
import 'package:label_manager/features/gs1/application/gs1_ai_definitions.dart';
import 'package:label_manager/features/gs1/domain/gs1_ai_definition.dart';
import 'package:label_manager/features/label_column/data/label_column_save.dart';
import 'package:label_manager/features/label_column/domain/label_column_candidates.dart';
import 'package:label_manager/features/label_column/domain/label_column_edit.dart';
import 'package:label_manager/features/label_column/domain/label_column_display_settings.dart';
import 'package:label_manager/core/barcode.dart';
import 'package:label_manager/features/label_column/domain/column.dart';
import 'package:label_manager/features/label_column/domain/barcode_caption_settings.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';
import 'package:label_manager/features/label_print/domain/item_code_data_resolver.dart';
import 'package:label_manager/features/label_column/presentation/label_column_edit_dialog.dart';
import 'package:label_manager/features/label_sheet/presentation/common_label_manage.dart';
import 'package:label_manager/widgets/blocking_modeless_dialog.dart';
import 'package:label_manager/widgets/swipe_action_table.dart';

const baseType = TColumnType(code: TColumnType.TYPE_BASE, name: '기본', order: 1);
const barcodeColumnType = TColumnType(
  code: TColumnType.TYPE_BARCODE,
  name: '바코드',
  order: 2,
);
const qrColumnType = TColumnType(
  code: TColumnType.TYPE_QR_CODE,
  name: 'QR 코드',
  order: 3,
);
const longQrColumnType = TColumnType(
  code: TColumnType.TYPE_QR_CODE,
  name: '2D 바코드(QR 코드)',
  order: 4,
);
const makeDateColumnType = TColumnType(
  code: TColumnType.TYPE_MAKEDATE,
  name: '제조일자',
  order: 5,
);
const validDateColumnType = TColumnType(
  code: TColumnType.TYPE_VALIDDATE,
  name: '소비기한',
  order: 6,
);
const fixedColumnType = TColumnType(
  code: TColumnType.TYPE_FIX,
  name: '고정',
  order: 7,
);
const gs1AiColumnType = TColumnType(
  code: TColumnType.TYPE_GS1_AI,
  name: 'GS1 AI',
  order: 8,
);
const gs1BarcodeColumnType = TColumnType(
  code: TColumnType.TYPE_GS1_BARCODE,
  name: 'GS1 바코드',
  order: 9,
);

Future<TestGesture> _startRowDrag(
  WidgetTester tester,
  Finder source,
) async {
  final gesture = await tester.startGesture(tester.getCenter(source));
  await tester.pump(swipeActionTableDragStartDelay);
  return gesture;
}

Future<void> _dragRowTo(
  WidgetTester tester,
  Finder source,
  Finder target,
) async {
  final gesture = await _startRowDrag(tester, source);
  await gesture.moveTo(tester.getCenter(target));
  await gesture.up();
}

TColumn _column(int id, String keyword, {int order = 1, int width = 0, int height = 0}) {
  return TColumn(
    columnType: baseType,
    keyword: keyword,
    columnName: keyword,
    useMissingKeywordCheck: false,
    useMinColumnCheck: false,
    columnId: id,
    labelSizeId: 10,
    order: order,
    width: width,
    height: height,
    barcodeType: BarcodeType.Code128,
    useBarcodeCheckDigit: true,
    showBarcodeNum: true,
    showQRCodeText: false,
    qrTextAlignment: QRTextAlignment.ALIGN_LEFT,
    useUserDefineQRData: false,
    userDefineQRData: '',
    userDefineQRText: '',
    pixelSize: 0,
    title: '',
    visible: false,
    qrCodeCreateType: QRCodeCreateType.QRCODE_TYPE_PLAIN_TEXT,
    natriumJoinString: '',
    qrTextFontSize: 10,
    qrTextFontName: '',
    qrCodeScalePercent: 100,
    timeBarcodeType: 0,
    autoInc: false,
    autoIncSize: 0,
    autoIncSave: false,
    autoIncRange: 0,
    autoIncZeroDel: false,
    autoIncUpdate: false,
    searchPrint: false,
    userDefineBarcodeText: '',
    lineCheck: 0,
    lineSize: 0,
    gs1ai: '01',
    formatOption: -1,
    useGS1Code: false,
    containColumns: '',
    showGS1Code: false,
    rotate: 0,
    useDateRange: false,
    dateRange: '',
  );
}

Future<void> _pumpDialog(
  WidgetTester tester, {
  List<TColumn>? columns,
  Future<void> Function(LabelColumnSaveCommand command)? onSave,
  Future<void> Function(CustomerColumnSaveCommand command)? saveCustomer,
  Future<void> Function(LabelColumnDialogSaveCommand command)? onDialogSave,
  Future<List<FixedColumnType>> Function()? loadFixedTypes,
  Future<List<FixedColumnCandidate>> Function(int typeId)? loadFixed,
  Future<List<CustomerColumnCandidate>> Function(int customerId)? loadCustomer,
  VoidCallback? onClose,
  bool settle = true,
  List<LabelColumnBarcodePreviewItem> barcodePreviewItems = const [],
  FortuneBarcodeRenderer barcodePreviewRenderer = labelSheetBarcodeRenderer,
  BarcodeCaptionLayers captionLayers = emptyBarcodeCaptionLayers,
  LabelColumnDisplaySettings displaySettings = const {},
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: LabelColumnEditDialog(
          labelSizeId: 10,
          customerId: 7,
          initialColumns: columns ?? [_column(1, 'BASE_A')],
          canSave: () async => true,
          barcodePreviewItems: barcodePreviewItems,
          barcodePreviewRenderer: barcodePreviewRenderer,
          captionLayers: captionLayers,
          displaySettings: displaySettings,
          onSave: (command) async {
            if (onDialogSave != null) {
              await onDialogSave(command);
              return;
            }
            final labelCommand = command.labelColumns;
            if (labelCommand != null) await onSave?.call(labelCommand);
            final customerCommand = command.customerColumns;
            if (customerCommand != null) {
              await saveCustomer?.call(customerCommand);
            }
          },
          onClose: onClose ?? () {},
          loadFixedTypes: loadFixedTypes ??
              () async => const [FixedColumnType(id: 1, name: '공통')],
          loadFixedCandidates: loadFixed ??
              (_) async => const [
                    FixedColumnCandidate(
                      id: 1,
                      typeId: 1,
                      columnType: baseType,
                      keyword: 'FIXED_A',
                      columnName: '고정 A',
                    ),
                    FixedColumnCandidate(
                      id: 2,
                      typeId: 1,
                      columnType: barcodeColumnType,
                      keyword: 'BARCODE_A',
                      columnName: '바코드 A',
                    ),
                  ],
          loadCustomerCandidates: loadCustomer ??
              (_) async => const [
                    CustomerColumnCandidate(
                      id: 11,
                      customerId: 7,
                      columnType: baseType,
                      keyword: 'CUSTOM_A',
                      columnName: '사용자 A',
                    ),
                  ],
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

class _OverlayHost extends StatefulWidget {
  const _OverlayHost({required this.child});

  final Widget child;

  @override
  State<_OverlayHost> createState() => _OverlayHostState();
}

class _OverlayHostState extends State<_OverlayHost> {
  OverlayEntry? _entry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final entry = OverlayEntry(
        builder: (_) => BlockingModelessDialog(child: widget.child),
      );
      _entry = entry;
      Overlay.of(context).insert(entry);
    });
  }

  @override
  void dispose() {
    _entry?.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

void main() {
  testWidgets('image property 30 to 31 then column name edit saves geometry against stored 30', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final previousColumns = TColumn.datas;
    final previousSpecials = TColumnSpecial.datas;
    addTearDown(() {
      TColumn.datas = previousColumns;
      TColumnSpecial.datas = previousSpecials;
    });
    const imageType = TColumnType(code: TColumnType.TYPE_IMAGE, name: '이미지', order: 1);
    TColumnType.datas = [baseType, imageType];
    TColumn.datas = [_column(1, 'PARTMARK', width: 30, height: 30).copyWith(
      columnType: imageType,
    )];
    TColumnSpecial.datas = [];
    final form = labelSheetEncodeWorkbookSave(FortuneWorkbook(sheets: [
      FortuneSheet(id: 'label', name: 'Label', images: [
        FortuneImage(
          id: 'image_1', src: '', left: 20, top: 20,
          width: fortuneMillimetersToLogicalPixels(30),
          height: fortuneMillimetersToLogicalPixels(30),
          extraFields: {
            fortuneImageObjectIdExtraKey: '#PARTMARK',
            'widthMm': 30.0, 'heightMm': 30.0,
          },
        ),
      ]),
    ]));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CommonLabelManage(
      title: '공용라벨관리',
      labelSize: LabelSize(
        labelSizeId: 10, brandId: 1, labelSizeName: 'test',
        labelSizeCommon: LabelSizeCommon(width: 100, height: 100, rtf: form),
      ),
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이미지 1'));
    await tester.pumpAndSettle();
    final imageWidth = find.byKey(const ValueKey('fortune-object-property-width'));
    await _tapVisible(tester, imageWidth);
    await tester.enterText(imageWidth, '31');
    await tester.drag(find.descendant(
      of: find.byType(FortuneObjectLayerPanel), matching: find.byType(ListView),
    ).last, const Offset(0, -600));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.byKey(const ValueKey('fortune-object-property-apply')));
    await tester.pumpAndSettle();
    expect((TColumn.datas!.single.width, TColumn.datas!.single.height), (31, 31));
    expect(TColumn.datas!.single.persistedWidth, 30);

    LabelColumnSaveCommand? saved;
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    await _pumpDialog(tester, columns: TColumn.datas, onSave: (command) async => saved = command);
    expect(find.widgetWithText(TextFormField, '폭'), findsNothing);
    await tester.enterText(find.byKey(const Key('label-column-name')), '이미지 변경');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(
      find.byKey(const Key('label-column-property-apply')),
    ).onPressed, isNotNull);
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();
    expect(saved, isNotNull);
    expect((saved!.originalColumnsById[1]!.column.width,
        saved!.originalColumnsById[1]!.column.height), (30, 30));
    expect((saved!.updatedColumns.single.column.width,
        saved!.updatedColumns.single.column.height), (31, 31));
    expect(saved!.changedKeysByColumnId[1], {'width', 'height', 'name'});
    final statement = LabelColumnSaveDao.buildSaveStatement(saved!,
      const LabelColumnSchemaCapabilities(
        hasCoreSchema: true, hasMainMissingKeywordCheck: true,
        hasContentEditable: false, hasUpdateContent: false, hasStatusData: false,
      ),
    );
    final xml = statement.params['commandXml'] as String;
    expect(RegExp(r'<originalColumns>(.*?)</originalColumns>', dotAll: true)
        .firstMatch(xml)!.group(1), contains('<width>30</width><height>30</height>'));
    expect(RegExp(r'<updatedColumns>(.*?)</updatedColumns>', dotAll: true)
        .firstMatch(xml)!.group(1), contains('<width>31</width><height>31</height>'));
    expect(statement.sql, contains('THROW 51113,'));
    expect(statement.sql, contains('EXCEPT'));
    expect(find.text('라벨 항목 저장 실패'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('time barcode options match legacy values', () {
    expect(labelColumnTimeBarcodeOptions, const {
      0: '사용안함',
      1: 'DDMM(1)',
      2: 'HHDD(2)',
      4: 'DDHH(4)',
      9: 'YYMMDD(9)',
    });
  });

  test('EAN and UPC barcodes disable and clear time barcode', () {
    for (final type in const [
      BarcodeType.CodeEAN13,
      BarcodeType.UpcA,
      BarcodeType.CodeEAN8,
    ]) {
      expect(labelColumnTimeBarcodeEnabled(type), isFalse);
      expect(labelColumnNormalizedTimeBarcodeType(type, 9), 0);
    }
    expect(labelColumnTimeBarcodeEnabled(BarcodeType.Code128), isTrue);
    expect(labelColumnNormalizedTimeBarcodeType(BarcodeType.Code128, 9), 9);
  });

  setUp(() {
    TColumnType.datas = [baseType, barcodeColumnType];
  });

  tearDown(() {
    TColumnType.datas = null;
  });

  for (final type in [barcodeColumnType, qrColumnType, gs1BarcodeColumnType]) {
    testWidgets('barcode dropdown options follow item kind ${type.code}', (tester) async {
      TColumnType.datas = [baseType, barcodeColumnType, qrColumnType, gs1BarcodeColumnType];
      await tester.binding.setSurfaceSize(const Size(1300, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpDialog(
        tester,
        columns: [_column(1, 'BARCODE').copyWith(columnType: type)],
      );
      final menu = tester.widget<DropdownMenu<BarcodeType>>(
        find.byType(DropdownMenu<BarcodeType>),
      );
      final expected = switch (type.code) {
        TColumnType.TYPE_BARCODE => const [
          'EAN13', 'CODE128', 'I2OF5', 'CODE39', 'UPC-A', 'CODE93', 'EAN8',
        ],
        TColumnType.TYPE_QR_CODE => const ['DataMatrix', 'QRCode', 'MicroQRCode'],
        _ => const ['CODE128', 'DataMatrix', 'QRCode'],
      };
      expect(menu.dropdownMenuEntries.map((entry) => entry.label), expected);
      expect(menu.initialSelection, BarcodeType.Code128);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('QR generation dropdown preserves stored internal link value', (tester) async {
    TColumnType.datas = [baseType, barcodeColumnType, qrColumnType];
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'QR_LEGACY').copyWith(
          columnType: qrColumnType,
          qrCodeCreateType: QRCodeCreateType.BARCODE_TEXT_LINK,
        ),
      ],
    );
    final menu = tester.widget<DropdownMenu<QRCodeCreateType>>(
      find.byType(DropdownMenu<QRCodeCreateType>),
    );
    expect(menu.initialSelection, QRCodeCreateType.BARCODE_TEXT_LINK);
    expect(menu.initialSelection!.code, 3);
    expect(
      menu.dropdownMenuEntries.map((entry) => entry.value),
      isNot(contains(QRCodeCreateType.BARCODE_TEXT_LINK)),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('QR generation dropdown uses Korean labels and excludes internal link', (tester) async {
    TColumnType.datas = [baseType, barcodeColumnType, qrColumnType];
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      columns: [_column(1, 'QR_A').copyWith(columnType: qrColumnType)],
    );
    final finder = find.byType(DropdownMenu<QRCodeCreateType>);
    final menu = tester.widget<DropdownMenu<QRCodeCreateType>>(finder);
    expect(menu.dropdownMenuEntries.map((entry) => entry.label), [
      '기본', '사용자 정의', '나트륨 표시 사항',
    ]);
    expect(menu.dropdownMenuEntries.map((entry) => entry.value.code), [0, 1, 2]);
    await _tapVisible(tester, finder);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(MenuItemButton, 'BARCODE_TEXT_LINK'), findsNothing);
    await _tapVisible(tester, find.widgetWithText(MenuItemButton, '사용자 정의').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<DropdownMenu<QRCodeCreateType>>(finder).initialSelection,
      QRCodeCreateType.QRCODE_TYPE_USER_DEFINE,
    );
  });

  testWidgets('opens three-area layout and switches fixed/customer candidates', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(tester);

    expect(find.text('라벨 항목 편집'), findsOneWidget);
    expect(labelColumnEditDialogWidth(1400), 1264);
    expect(find.text('속성'), findsOneWidget);
    expect(find.text('사용 항목'), findsOneWidget);
    expect(find.text('고정 A'), findsOneWidget);
    final appFontSize = Theme.of(
      tester.element(find.byType(Scaffold)),
    ).textTheme.bodyMedium!.fontSize!;
    final dialogFontSize = Theme.of(
      tester.element(find.byKey(const Key('label-column-edit-dialog'))),
    ).textTheme.bodyMedium!.fontSize!;
    expect(dialogFontSize, appFontSize - 1);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget.runtimeType.toString().startsWith('SwipeActionTable<'),
      ),
      findsNWidgets(2),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('label-column-candidate-list')),
        matching: find.text('키워드'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('label-column-candidate-list')),
        matching: find.text('상태'),
      ),
      findsNothing,
    );
    final usedTable = tester.widget(
      find.byKey(const Key('label-column-used-table')),
    ) as dynamic;
    expect(usedTable.rowNumberWidth, 34);
    expect(usedTable.autoFitColumns, isFalse);
    expect(usedTable.fillLastColumn, isTrue);
    expect(
      [for (final column in usedTable.columns) column.initialWidth],
      [44, 78, 75, 71, 58, 44],
    );
    expect(
      usedTable.columns
          .firstWhere((dynamic column) => column.header == '종류')
          .fillRemaining,
      isTrue,
    );
    expect(
      usedTable.columns
          .firstWhere((dynamic column) => column.header == '표시')
          .fillRemaining,
      isFalse,
    );
    final visibleCheckbox = find.descendant(
      of: find.byKey(const Key('label-column-used-table')),
      matching: find.byType(Checkbox),
    );
    expect(visibleCheckbox, findsOneWidget);
    expect(
      tester.widget<Checkbox>(visibleCheckbox).materialTapTargetSize,
      MaterialTapTargetSize.shrinkWrap,
    );
    final candidateTable = tester.widget(
      find.byKey(const Key('label-column-candidate-list')),
    ) as dynamic;
    expect(candidateTable.rowNumberWidth, 34);
    expect(candidateTable.autoFitColumns, isFalse);
    expect(candidateTable.fillLastColumn, isTrue);
    expect(
      candidateTable.columns
          .firstWhere((dynamic column) => column.header == '항목명')
          .initialWidth,
      111,
    );
    for (final key in const [
      Key('label-column-reorder'),
      Key('label-column-remove'),
      Key('label-column-add'),
    ]) {
      final button = tester.widget<IconButton>(find.byKey(key));
      expect(button.iconSize, 22);
      expect(button.constraints, const BoxConstraints.tightFor(width: 38, height: 38));
    }

    final typeDropdown = find.byKey(const Key('label-column-type'));
    expect(tester.getSize(typeDropdown).height, 36);
    expect(
      tester.getSize(find.byKey(const Key('label-column-fixed-type'))).height,
      36,
    );
    final fixedTypeDropdown = find.descendant(
      of: find.byKey(const Key('label-column-fixed-type')),
      matching: find.byType(DropdownMenu<int>),
    );
    expect(fixedTypeDropdown, findsOneWidget);
    final fixedTypeArrow = find.descendant(
      of: fixedTypeDropdown,
      matching: find.byIcon(Icons.arrow_drop_down),
    );
    expect(fixedTypeArrow, findsNWidgets(2));
    final fixedTypeCenteredTrailingIcon = find.descendant(
      of: fixedTypeDropdown,
      matching: find.byKey(
        const Key('dialog-dropdown-centered-trailing-icon'),
      ),
    );
    expect(fixedTypeCenteredTrailingIcon, findsNWidgets(2));
    for (var index = 0; index < 2; index++) {
      expect(
        tester.getSize(fixedTypeCenteredTrailingIcon.at(index)),
        const Size(32, 36),
      );
      expect(
        tester.getCenter(fixedTypeArrow.at(index)),
        offsetMoreOrLessEquals(
          tester.getCenter(fixedTypeCenteredTrailingIcon.at(index)),
          epsilon: 0.01,
        ),
      );
    }
    final dropdownArrow = find.descendant(
      of: typeDropdown,
      matching: find.byIcon(Icons.arrow_drop_down),
    );
    expect(dropdownArrow, findsNWidgets(2));
    final propertyTypeCenteredTrailingIcon = find.descendant(
      of: typeDropdown,
      matching: find.byKey(
        const Key('dialog-dropdown-centered-trailing-icon'),
      ),
    );
    expect(propertyTypeCenteredTrailingIcon, findsNWidgets(2));
    for (var index = 0; index < 2; index++) {
      expect(
        tester.getSize(propertyTypeCenteredTrailingIcon.at(index)),
        const Size(32, 36),
      );
      expect(
        tester.getCenter(dropdownArrow.at(index)),
        offsetMoreOrLessEquals(
          tester.getCenter(propertyTypeCenteredTrailingIcon.at(index)),
          epsilon: 0.01,
        ),
      );
    }
    final keywordField = find.byKey(const Key('label-column-keyword'));
    final nameField = find.byKey(const Key('label-column-name'));
    final titleField = find.widgetWithText(TextFormField, '제목');
    for (final field in [keywordField, nameField, titleField]) {
      expect(tester.getSize(field).height, 40);
    }
    expect(
      tester
          .widget<InputDecorator>(
            find.descendant(
              of: keywordField,
              matching: find.byType(InputDecorator),
            ),
          )
          .decoration
          .contentPadding,
      const EdgeInsets.fromLTRB(10, 12, 10, 4),
    );
    expect(
      tester.getTopLeft(nameField).dy - tester.getBottomLeft(keywordField).dy,
      4,
    );
    expect(
      tester.getTopLeft(typeDropdown).dy - tester.getBottomLeft(nameField).dy,
      4,
    );
    expect(
      tester.getTopLeft(titleField).dy - tester.getBottomLeft(typeDropdown).dy,
      4,
    );
    final keywordEditor = find.descendant(
      of: find.byKey(const Key('label-column-keyword')),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(keywordEditor).style.fontSize, 13);
    final dropdownEditor = find.descendant(
      of: typeDropdown,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(dropdownEditor).style.fontSize, 13);
    await _tapVisible(tester, typeDropdown);
    await tester.pump(const Duration(milliseconds: 400));
    final barcodeMenuItem = find.widgetWithText(MenuItemButton, '바코드');
    expect(barcodeMenuItem, findsAtLeastNWidgets(1));
    expect(tester.getSize(barcodeMenuItem.last).height, 28);
    await _tapVisible(tester, barcodeMenuItem.last);
    await tester.pumpAndSettle();
    final barcodeTypeDropdown = find.byType(DropdownMenu<BarcodeType>);
    expect(barcodeTypeDropdown, findsOneWidget);
    expect(
      tester
          .widget<DropdownMenu<BarcodeType>>(barcodeTypeDropdown)
          .inputDecorationTheme
          ?.fillColor,
      Colors.white,
    );
    expect(
      find.descendant(
        of: barcodeTypeDropdown,
        matching: find.byKey(
          const Key('dialog-dropdown-centered-trailing-icon'),
        ),
      ),
      findsNWidgets(2),
    );
    await _tapVisible(
      tester,
      find.byKey(const Key('label-column-property-apply')),
    );

    await _tapVisible(tester, find.text('사용자 항목'));
    await tester.pumpAndSettle();
    expect(find.text('사용자 A'), findsOneWidget);
    final userEdit = tester.widget<IconButton>(
      find.byKey(const Key('label-column-user-edit')),
    );
    expect(userEdit.iconSize, 22);
    expect(
      userEdit.constraints,
      const BoxConstraints.tightFor(width: 38, height: 38),
    );
  });

  testWidgets('dropdown popup is selectable above the modeless overlay', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: _OverlayHost(
          child: LabelColumnEditDialog(
            labelSizeId: 10,
            customerId: 7,
            initialColumns: [_column(1, 'BASE_A')],
            canSave: () async => true,
            onSave: (_) async {},
            onClose: () {},
            loadFixedTypes: () async => const [
              FixedColumnType(id: 1, name: '공통'),
            ],
            loadFixedCandidates: (_) async => const [],
            loadCustomerCandidates: (_) async => const [],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _tapVisible(tester, find.byKey(const Key('label-column-type')));
    await tester.pumpAndSettle();
    await _tapVisible(
      tester,
      find.widgetWithText(MenuItemButton, '바코드').last,
    );
    await tester.pumpAndSettle();

    final editor = find.descendant(
      of: find.byKey(const Key('label-column-type')),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(editor).controller.text, '바코드');
  });

  testWidgets('1D barcode hides legacy ratio controls without changing saved values', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    LabelColumnSaveCommand? saved;
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'BARCODE').copyWith(
          columnType: barcodeColumnType,
          showQRCodeText: true,
          qrTextFontSize: 20,
        ),
        _column(2, 'QR', order: 2).copyWith(columnType: qrColumnType),
      ],
      onSave: (command) async => saved = command,
    );

    expect(find.text('비율 조절'), findsNothing);
    expect(find.text('비율'), findsNothing);
    await _tapVisible(tester, find.widgetWithText(CheckboxListTile, '번호 표시'));
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('QR').last);
    await tester.pumpAndSettle();
    expect(find.text('하단 text 표시'), findsOneWidget);
    expect(find.text('텍스트 크기'), findsOneWidget);

    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();
    final barcode = saved!.updatedColumns.single.column;
    expect(barcode.showBarcodeNum, isFalse);
    expect(barcode.showQRCodeText, isTrue);
    expect(barcode.qrTextFontSize, 20);
    expect(saved!.changedKeysByColumnId[1], {'showBarcodeNum'});
  });

  testWidgets('individual barcode caption hints at the inherited value without copying it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      columns: [_column(1, 'BARCODE').copyWith(
        columnType: barcodeColumnType, showBarcodeNum: true,
      )],
      captionLayers: (labelSize: (oneD: '국내산', twoD: '2D 문구'), brand: null, customer: null),
    );
    final caption = find.byKey(const Key('label-column-barcode-caption'));
    expect(tester.widget<TextFormField>(caption).controller!.text, isEmpty);
    expect(find.text('(비어 있음 · 라벨크기 설정 "국내산" 사용)'), findsOneWidget);
    await tester.enterText(caption, '직접 입력');
    await tester.pumpAndSettle();
    expect(find.text('(비어 있음 · 라벨크기 설정 "국내산" 사용)'), findsNothing);
  });

  testWidgets('barcode display policy locks fields without clearing stored values', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    LabelColumnSaveCommand? saved;
    const type = TColumnType.TYPE_BARCODE;
    await _pumpDialog(
      tester,
      columns: [_column(1, 'BARCODE').copyWith(
        columnType: barcodeColumnType,
        userDefineQRText: '저장된 문구',
        showBarcodeNum: true,
        autoInc: true,
        autoIncSize: 5,
      )],
      displaySettings: const {
        (type: type, field: LabelColumnDisplayField.autoIncrement): LabelColumnDisplayMode.hidden,
        (type: type, field: LabelColumnDisplayField.caption): LabelColumnDisplayMode.readOnly,
      },
      onSave: (command) async => saved = command,
    );
    final caption = find.byKey(const Key('label-column-barcode-caption'));
    expect(tester.widget<TextFormField>(caption).enabled, isFalse);
    expect(tester.widget<TextFormField>(caption).controller!.text, '저장된 문구');
    final keywords = find.byKey(const Key('label-column-barcode-caption-keywords'));
    expect(tester.widget<IconButton>(keywords).onPressed, isNull);
    expect(find.byKey(const Key('label-column-auto-inc')), findsNothing);
    expect(find.byKey(const Key('label-column-auto-inc-size')), findsNothing);
    await _tapVisible(tester, find.widgetWithText(CheckboxListTile, '번호 표시'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();
    final column = saved!.updatedColumns.single.column;
    expect(column.showBarcodeNum, isFalse);
    expect(column.userDefineQRText, '저장된 문구');
    expect((column.autoInc, column.autoIncSize), (true, 5));
    expect(saved!.changedKeysByColumnId[1], {'showBarcodeNum'});
  });

  testWidgets('new 2D barcode uses a valid default when format is hidden', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    LabelColumnSaveCommand? saved;
    await _pumpDialog(
      tester,
      loadFixed: (_) async => const [
        FixedColumnCandidate(
          id: 1, typeId: 1, columnType: qrColumnType,
          keyword: 'NEWQR', columnName: '새 2D 항목',
        ),
      ],
      displaySettings: const {
        (type: TColumnType.TYPE_QR_CODE, field: LabelColumnDisplayField.barcodeType):
            LabelColumnDisplayMode.hidden,
      },
      onSave: (command) async => saved = command,
    );
    await _tapVisible(tester, find.text('새 2D 항목'));
    await _tapVisible(tester, find.byKey(const Key('label-column-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('label-column-barcode-type')), findsNothing);
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();
    expect(saved!.newColumns.single.column.barcodeType, BarcodeType.QrCode);
  });

  testWidgets('barcode template picker previews scan data even without raw BARCODE', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final requests = <FortuneBarcodeRequest>[];
    LabelColumnSaveCommand? saved;
    await _pumpDialog(tester,
      columns: [
        _column(1, 'BARCODE').copyWith(columnType: barcodeColumnType),
        _column(2, 'TEXT1', order: 2),
      ],
      barcodePreviewItems: [
        (name: '품목A', values: {1: '12345679123', 2: '2345'}),
        (name: '품목B', values: {2: '0012'}),
      ],
      barcodePreviewRenderer: (request) async {
        requests.add(request);
        return FortuneBarcodeRenderResult(bytes: base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j1ioAAAAASUVORK5CYII=',
        ));
      },
      onSave: (command) async => saved = command,
    );
    await _tapVisible(tester, find.byKey(const Key('label-column-text-keywords')));
    expect(find.text('품목을 선택하면 실제 값으로 표시합니다.'), findsOneWidget);
    final table = find.byKey(const Key('label-column-text-keyword-table'));
    final keyword = find.descendant(of: table, matching: find.text('TEXT1')).first;
    await tester.tap(keyword);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(keyword);
    await tester.pump();
    final input = find.byKey(const Key('label-column-text-template-input'));
    expect(tester.widget<TextField>(input).controller!.text, '#TEXT1');
    final select = find.byKey(const Key('label-column-barcode-preview-item'));
    await tester.tap(select);
    await tester.pumpAndSettle();
    await tester.tap(find.text('품목A').last);
    await tester.pumpAndSettle();
    expect(requests.last.text, '2345');
    expect(requests.last.humanReadableText, '2345');
    expect(find.text('하단 text: 2345'), findsOneWidget);
    expect(find.byKey(const Key('label-column-barcode-preview-image')), findsOneWidget);
    await tester.tap(select);
    await tester.pumpAndSettle();
    await tester.tap(find.text('품목B').last);
    await tester.pumpAndSettle();
    expect(requests.last.text, '0012');
    expect(requests.last.humanReadableText, '0012');
    await tester.enterText(input, 'LOT #TEXT1');
    await tester.pumpAndSettle();
    expect(requests.last.text, 'LOT 0012');
    expect(requests.last.humanReadableText, 'LOT 0012');
    await tester.tap(find.byKey(const Key('label-column-text-template-apply')));
    await tester.pumpAndSettle();
    final captionField = find.byKey(const Key('label-column-barcode-caption'));
    final captionButton = find.byKey(const Key('label-column-barcode-caption-keywords'));
    await _tapVisible(tester, captionButton);
    await tester.enterText(input, 'ITEM ');
    await tester.tap(keyword);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(keyword);
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, 'ITEM #TEXT1');
    await tester.tap(select);
    await tester.pumpAndSettle();
    await tester.tap(find.text('품목B').last);
    await tester.pumpAndSettle();
    expect(requests.last.text, 'LOT 0012');
    expect(requests.last.humanReadableText, 'ITEM 0012');
    await tester.tap(find.byKey(const Key('label-column-text-template-apply')));
    await tester.pumpAndSettle();

    final showNumber = find.widgetWithText(CheckboxListTile, '번호 표시');
    await _tapVisible(tester, showNumber);
    expect(tester.widget<TextFormField>(captionField).enabled, isFalse);
    expect(tester.widget<IconButton>(captionButton).onPressed, isNull);
    await _tapVisible(tester, showNumber);
    expect(tester.widget<TextFormField>(captionField).controller!.text, 'ITEM #TEXT1');
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();
    expect(saved!.updatedColumns.single.column.userDefineBarcodeText, 'LOT #TEXT1');
    expect(saved!.updatedColumns.single.column.userDefineQRText, 'ITEM #TEXT1');
    expect(saved!.changedKeysByColumnId[1], {'barcodeText', 'userQrText'});
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(900, 600), const Size(1400, 900)]) {
    testWidgets('preview item menu scrolls within the template dialog at $size', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final requests = <FortuneBarcodeRequest>[];
      await _pumpDialog(
        tester,
        columns: [
          _column(1, 'BARCODE').copyWith(
            columnType: barcodeColumnType, userDefineBarcodeText: '#TEXT1',
          ),
          _column(2, 'TEXT1', order: 2),
        ],
        barcodePreviewItems: [
          for (var index = 1; index <= 40; index++)
            (name: '미리보기 $index', values: {2: '$index'}),
        ],
        barcodePreviewRenderer: (request) async {
          requests.add(request);
          return null;
        },
      );
      await _tapVisible(tester, find.byKey(const Key('label-column-text-keywords')));
      final picker = find.byKey(const Key('label-column-barcode-preview-item'));
      final dialogSurface = find.ancestor(
        of: picker,
        matching: find.byWidgetPredicate(
          (widget) => widget is Material && widget.type == MaterialType.card,
        ),
      ).first;
      final bottom = tester.getRect(dialogSurface).bottom;
      await tester.tap(picker);
      await tester.pumpAndSettle();

      final first = find.widgetWithText(MenuItemButton, '미리보기 1').last;
      final list = find.ancestor(of: first, matching: find.byType(Scrollable)).first;
      final menuSurface = find.ancestor(of: list, matching: find.byType(Material)).first;
      final menu = tester.getRect(menuSurface);
      expect(menu.top, closeTo(tester.getRect(picker).bottom, 1));
      expect(menu.bottom, closeTo(bottom, 1));
      final last = find.widgetWithText(MenuItemButton, '미리보기 40').last;
      expect(last.hitTestable(), findsNothing);
      await tester.scrollUntilVisible(last, 180, scrollable: list);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(requests.single.text, '40');
      expect(find.text('스캔값: 40'), findsOneWidget);
    });
  }

  for (final failure in ['no-items', 'null-render', 'throw-render']) {
    testWidgets('barcode caption editor handles $failure and cancel at 900x600', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpDialog(tester,
        columns: [
          _column(1, 'BARCODE').copyWith(
            columnType: barcodeColumnType, userDefineBarcodeText: '#TEXT1'),
          _column(2, 'TEXT1', order: 2),
        ],
        barcodePreviewItems: failure == 'no-items' ? [] : [
          (name: '품목A', values: {1: '12345679123', 2: '2345'}),
        ],
        barcodePreviewRenderer: (_) async {
          if (failure == 'throw-render') throw StateError('test encoder failure');
          return null;
        },
      );
      await _tapVisible(tester, find.byKey(const Key('label-column-text-keywords')));
      if (failure == 'no-items') {
        expect(find.text('미리보기할 품목이 없습니다.'), findsOneWidget);
      } else {
        await tester.tap(find.byKey(const Key('label-column-barcode-preview-item')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(MenuItemButton, '품목A').last);
        await tester.pumpAndSettle();
        expect(find.text('바코드 이미지를 생성하지 못했습니다.'), findsOneWidget);
        expect(find.text('하단 text: 2345'), findsOneWidget);
      }
      await tester.enterText(find.byKey(const Key('label-column-text-template-input')), 'discard');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(
        find.byKey(const Key('label-column-user-define-text'))).controller!.text, '#TEXT1');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('basic text keyword editor inserts by double click and drag then saves', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    LabelColumnSaveCommand? saved;
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'TEXT1'),
        _column(2, 'TEXT2', order: 2),
        _column(10, 'TEXT10', order: 3),
      ],
      onSave: (command) async => saved = command,
    );
    await _tapVisible(tester, find.byKey(const Key('label-column-text-keywords')));
    final input = find.byKey(const Key('label-column-text-template-input'));
    await tester.enterText(input, '사용자 정의: ');
    final keywordTable = find.byKey(const Key('label-column-text-keyword-table'));
    final text2 = find.descendant(of: keywordTable, matching: find.text('TEXT2')).first;
    await tester.tap(text2);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(text2);
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, '사용자 정의: #TEXT2');

    final text10 = find.descendant(of: keywordTable, matching: find.text('TEXT10')).first;
    final gesture = await _startRowDrag(tester, text10);
    await gesture.moveTo(tester.getCenter(
      find.byKey(const Key('label-column-text-drop-target')),
    ));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, '사용자 정의: #TEXT2#TEXT10');

    final editorController = tester.widget<TextField>(input).controller!;
    editorController.selection = const TextSelection(baseOffset: 0, extentOffset: 6);
    final itemName = find.descendant(of: keywordTable, matching: find.text('ITEMNAME'));
    await tester.tap(itemName);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(itemName);
    await tester.pump();
    expect(editorController.text, '#ITEMNAME: #TEXT2#TEXT10');
    await tester.tap(find.byKey(const Key('label-column-text-template-apply')));
    await tester.pumpAndSettle();

    final used = tester.widget<SwipeActionTable<LabelColumnDraft>>(
      find.byKey(const Key('label-column-used-table')),
    );
    expect(used.rowColorBuilder!(used.rows[0], 0, true), const Color(0xFFE3F2FD));
    expect(used.rowColorBuilder!(used.rows[1], 1, false), labelColumnTextReferenceColor);
    expect(used.rowColorBuilder!(used.rows[2], 2, false), labelColumnTextReferenceColor);
    expect(find.text('TEXT1'), findsWidgets);
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();
    expect(saved!.updatedColumns.single.column.userDefineBarcodeText, '#ITEMNAME: #TEXT2#TEXT10');
    expect(saved!.changedKeysByColumnId[1], {'barcodeText'});
    expect(saved!.originalColumnsById[1]!.column.userDefineBarcodeText, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('basic keyword editor cancel and property cancel preserve saved template', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(tester, columns: [
      _column(1, 'TEXT1').copyWith(userDefineBarcodeText: '원본 #TEXT2'),
      _column(2, 'TEXT2', order: 2),
    ]);
    await _tapVisible(tester, find.byKey(const Key('label-column-text-keywords')));
    await tester.enterText(
      find.byKey(const Key('label-column-text-template-input')), '취소할 내용',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('label-column-user-define-text'));
    expect(tester.widget<TextFormField>(field).controller!.text, '원본 #TEXT2');
    await tester.enterText(field, '변경 #TEXT1');
    await tester.pump();
    final used = tester.widget<SwipeActionTable<LabelColumnDraft>>(
      find.byKey(const Key('label-column-used-table')),
    );
    expect(used.rowColorBuilder!(used.rows[0], 0, true), const Color(0xFFE3F2FD));
    expect(used.rowColorBuilder!(used.rows[1], 1, false), isNot(labelColumnTextReferenceColor));
    await _tapVisible(tester, find.byKey(const Key('label-column-property-cancel')));
    expect(tester.widget<TextFormField>(field).controller!.text, '원본 #TEXT2');
    expect(tester.takeException(), isNull);
  });

  testWidgets('basic text popup fits 900x600 and enforces 200 characters on keyword insertion', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(tester, columns: [_column(1, 'TEXT1')]);
    await _tapVisible(tester, find.byKey(const Key('label-column-text-keywords')));
    final input = find.byKey(const Key('label-column-text-template-input'));
    final table = find.byKey(const Key('label-column-text-keyword-table'));
    final self = find.descendant(of: table, matching: find.text('TEXT1')).first;
    final prefix = List.filled(195, 'a').join();
    await tester.enterText(input, prefix);
    await tester.tap(self);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(self);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<TextField>(input).controller!.text, prefix);
    expect(find.text('사용자 정의 text는 200자까지 입력할 수 있습니다.'), findsOneWidget);
    await tester.enterText(input, prefix.substring(1));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(self);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(self);
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, '${prefix.substring(1)}#TEXT1');
    expect(tester.widget<TextField>(input).controller!.text.length, 200);
    await tester.tap(find.byKey(const Key('label-column-text-template-apply')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(
      find.byKey(const Key('label-column-user-define-text')),
    ).controller!.text.length, 200);
    expect(tester.takeException(), isNull);
  });

  testWidgets('clearing legacy basic template disables it without reviving QR data', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    LabelColumnSaveCommand? saved;
    await _pumpDialog(
      tester,
      columns: [_column(1, 'TEXT1').copyWith(
        qrCodeCreateType: QRCodeCreateType.QRCODE_TYPE_USER_DEFINE,
        userDefineQRData: '이전 #TEXT1',
      )],
      onSave: (command) async => saved = command,
    );
    final field = find.byKey(const Key('label-column-user-define-text'));
    await tester.ensureVisible(field);
    expect(tester.widget<TextFormField>(field).controller!.text, '이전 #TEXT1');
    await tester.enterText(field, '');
    await tester.pump();
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();
    final column = saved!.updatedColumns.single.column;
    expect(column.userDefineBarcodeText, isEmpty);
    expect(column.qrCodeCreateType, QRCodeCreateType.QRCODE_TYPE_PLAIN_TEXT);
    expect(column.userDefineQRData, '이전 #TEXT1');
    expect(tester.takeException(), isNull);
  });

  testWidgets('fixed column disables user defined text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'FIX').copyWith(columnType: fixedColumnType),
      ],
    );

    final userDefinedText = find.byKey(
      const Key('label-column-user-define-text'),
    );
    await tester.ensureVisible(userDefinedText);
    expect(tester.widget<TextFormField>(userDefinedText).enabled, isFalse);

    await _tapVisible(tester, find.byKey(const Key('label-column-type')));
    await tester.pumpAndSettle();
    await _tapVisible(
      tester,
      find.widgetWithText(MenuItemButton, '기본').last,
    );
    await tester.pumpAndSettle();

    expect(tester.widget<TextFormField>(userDefinedText).enabled, isTrue);
  });

  testWidgets('QR data keyword editor preserves long data and previews scan values before saving', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final originalData = List.filled(240, 'X').join();
    final requests = <FortuneBarcodeRequest>[];
    LabelColumnSaveCommand? saved;
    await _pumpDialog(tester,
      columns: [
        _column(1, 'QRDATA').copyWith(
          columnType: qrColumnType, barcodeType: BarcodeType.QrCode,
          qrCodeCreateType: QRCodeCreateType.QRCODE_TYPE_USER_DEFINE,
          useUserDefineQRData: true, userDefineQRData: originalData,
          userDefineQRText: 'CAP #TEXT1', showQRCodeText: true,
          qrTextAlignment: QRTextAlignment.ALIGN_RIGHT,
          userDefineBarcodeText: 'UNCHANGED',
        ),
        _column(2, 'TEXT1', order: 2),
      ],
      barcodePreviewItems: [
        (name: '품목A', values: {1: 'RAW-A', 2: '2345'}),
        (name: '품목B', values: {1: 'RAW-B', 2: '0012'}),
      ],
      barcodePreviewRenderer: (request) async {
        requests.add(request);
        return FortuneBarcodeRenderResult(bytes: base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j1ioAAAAASUVORK5CYII=',
        ));
      },
      onSave: (command) async => saved = command,
    );
    final field = find.byKey(const Key('label-column-qr-user-define-data'));
    final button = find.byKey(const Key('label-column-qr-data-keywords'));
    await _tapVisible(tester, button);
    final input = find.byKey(const Key('label-column-text-template-input'));
    expect(tester.widget<TextField>(input).maxLength, isNull);
    expect(tester.widget<TextField>(input).controller!.text, originalData);
    await tester.enterText(input, 'discard');
    await tester.tap(find.widgetWithText(TextButton, '취소').last);
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(field).controller!.text, originalData);
    await _tapVisible(tester, button);
    await tester.enterText(input, 'DATA ');
    final table = find.byKey(const Key('label-column-text-keyword-table'));
    final keyword = find.descendant(of: table, matching: find.text('TEXT1')).first;
    await tester.tap(keyword);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(keyword);
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, 'DATA #TEXT1');
    final preview = find.byKey(const Key('label-column-barcode-preview-item'));
    await tester.tap(preview);
    await tester.pumpAndSettle();
    await tester.tap(find.text('품목A').last);
    await tester.pumpAndSettle();
    expect(requests.last.text, 'DATA 2345');
    expect(requests.last.humanReadableText, 'CAP 2345');
    expect(requests.last.isGs1, isFalse);
    expect(requests.last.formatId, 'qrCode');
    await tester.tap(preview);
    await tester.pumpAndSettle();
    await tester.tap(find.text('품목B').last);
    await tester.pumpAndSettle();
    expect(requests.last.text, 'DATA 0012');
    expect(requests.last.humanReadableText, 'CAP 0012');
    await tester.tap(find.byKey(const Key('label-column-text-template-apply')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(field).controller!.text, 'DATA #TEXT1');
    await _tapVisible(tester, find.byKey(const Key('label-column-qr-caption-keywords')));
    await tester.enterText(input, '9876 ');
    await tester.tap(keyword);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(keyword);
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, '9876 #TEXT1');
    await tester.tap(preview);
    await tester.pumpAndSettle();
    await tester.tap(find.text('품목B').last);
    await tester.pumpAndSettle();
    expect(requests.last.text, 'DATA 0012');
    expect(requests.last.humanReadableText, '9876 0012');
    expect(requests.last.captionAlignment, TextAlign.right);
    await tester.tap(find.byKey(const Key('label-column-text-template-apply')));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();
    final updated = saved!.updatedColumns.single.column;
    expect(updated.userDefineQRData, 'DATA #TEXT1');
    expect(updated.userDefineQRText, '9876 #TEXT1');
    expect(updated.userDefineBarcodeText, 'UNCHANGED');
    expect(updated.useUserDefineQRData, isTrue);
    expect(updated.qrCodeCreateType, QRCodeCreateType.QRCODE_TYPE_USER_DEFINE);
    expect(saved!.changedKeysByColumnId[1], {'userQrData', 'userQrText'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('QR modes show only applicable fields without clearing stored values', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    LabelColumnSaveCommand? saved;
    await _pumpDialog(tester, onSave: (command) async => saved = command, columns: [
      _column(1, 'QRDATA').copyWith(
        columnType: qrColumnType, barcodeType: BarcodeType.QrCode,
        userDefineQRData: 'SCAN', userDefineQRText: 'CAPTION',
        natriumJoinString: 'NATRIUM', autoInc: true,
        useUserDefineQRData: true, pixelSize: 7, qrCodeScalePercent: 75,
        qrTextFontName: 'Courier New', qrTextFontSize: 19, showQRCodeText: true,
      ),
    ]);
    final mode = find.byType(DropdownMenu<QRCodeCreateType>);
    final data = find.byKey(const Key('label-column-qr-user-define-data'));
    final caption = find.byKey(const Key('label-column-qr-caption'));
    final font = find.byKey(const Key('label-column-qr-font'));
    final alignment = find.byType(DropdownMenu<QRTextAlignment>);
    final autoInc = find.byKey(const Key('label-column-auto-inc'));
    void expectMode({required bool custom, required bool sodium}) {
      expect(data, custom ? findsOneWidget : findsNothing);
      expect(caption, custom ? findsOneWidget : findsNothing);
      expect(find.text('나트륨 조합'), sodium ? findsOneWidget : findsNothing);
      expect(find.text('하단 text 표시'), sodium ? findsNothing : findsOneWidget);
      expect(font, sodium ? findsNothing : findsOneWidget);
      expect(find.text('텍스트 크기'), sodium ? findsNothing : findsOneWidget);
      expect(alignment, sodium ? findsNothing : findsOneWidget);
      expect(autoInc, !sodium && !custom ? findsOneWidget : findsNothing);
      expect(find.widgetWithText(CheckboxListTile, '사용자 정의 data'), findsNothing);
      expect(find.text('QR data'), findsNothing);
      expect(find.text('Pixel size'), findsNothing);
      expect(find.text('Scale'), findsNothing);
    }

    expectMode(custom: false, sodium: false);
    expect(tester.widget<DropdownMenu<QRTextAlignment>>(alignment)
        .dropdownMenuEntries.map((entry) => entry.label), ['왼쪽', '가운데', '오른쪽']);
    await _tapVisible(tester, font);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: font, matching: find.byType(EditableText)),
      'Ari',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Arial').hitTestable().last);
    await tester.pumpAndSettle();
    await _tapVisible(tester, mode);
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.widgetWithText(MenuItemButton, '사용자 정의').last);
    await tester.pumpAndSettle();
    expectMode(custom: true, sodium: false);
    expect(tester.widget<TextFormField>(data).controller!.text, 'SCAN');
    expect(tester.widget<TextFormField>(caption).controller!.text, 'CAPTION');
    await _tapVisible(tester, mode);
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.widgetWithText(MenuItemButton, '나트륨 표시 사항').last);
    await tester.pumpAndSettle();
    expectMode(custom: false, sodium: true);
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await tester.pumpAndSettle();
    expect(find.text('초기화되지 않은 나트륨 정보가 있습니다!'), findsOneWidget);
    expect(saved, isNull);
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pumpAndSettle();
    await _tapVisible(tester, mode);
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.widgetWithText(MenuItemButton, '사용자 정의').last);
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();
    final updated = saved!.updatedColumns.single.column;
    expect(saved!.changedKeysByColumnId[1], {'qrCreateType', 'qrTextFont'});
    expect(updated.userDefineQRData, 'SCAN');
    expect(updated.userDefineQRText, 'CAPTION');
    expect(updated.natriumJoinString, 'NATRIUM');
    expect(updated.useUserDefineQRData, isTrue);
    expect(updated.pixelSize, 7);
    expect(updated.qrCodeScalePercent, 75);
    expect(updated.autoInc, isTrue);
    expect(updated.qrTextFontName, 'Arial');
    expect(updated.qrTextFontSize, 19);
    expect(updated.showQRCodeText, isTrue);
  });

  testWidgets('sodium editor links rows and previews without saving test values', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const remaining = '자료-DATA-/자료-DATA-/자료-DATA-/자료-DATA-/자료-DATA-/';
    final requests = <FortuneBarcodeRequest>[];
    LabelColumnSaveCommand? saved;
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'QRDATA').copyWith(
          columnType: qrColumnType, barcodeType: BarcodeType.QrCode,
          qrCodeCreateType: QRCodeCreateType.QRCODE_TYPE_NATRIUM,
          natriumJoinString: '--/$remaining',
        ),
        _column(2, 'DATA', order: 2).copyWith(columnName: '자료'),
      ],
      onSave: (command) async => saved = command,
      barcodePreviewRenderer: (request) async {
        requests.add(request);
        return FortuneBarcodeRenderResult(bytes: base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j1ioAAAAASUVORK5CYII=',
        ));
      },
    );
    await _tapVisible(tester, find.byKey(const Key('label-column-natrium-edit')));
    final apply = find.byKey(const Key('label-column-natrium-apply'));
    await _tapVisible(tester, apply);
    expect(find.text('초기화되지 않은 나트륨 정보가 있습니다!'), findsOneWidget);
    expect(requests, isEmpty);

    final row = find.byKey(const Key('label-column-natrium-row-product'));
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('나트륨 항목 선택'), findsOneWidget);
    await tester.tap(find.byKey(const Key('label-column-natrium-keyword')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, '품명 (ITEMNAME)').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pumpAndSettle();
    expect(find.descendant(of: row, matching: find.text('ITEMNAME')), findsOneWidget);
    expect(find.byKey(const Key('label-column-natrium-preview-image')), findsOneWidget);

    Future<void> testValue(String field, String value) =>
        tester.enterText(find.byKey(Key('label-column-natrium-test-$field')), value);
    await testValue('product', '테스트 & 제품');
    await testValue('sodium', '259');
    await testValue('comparison', '300');
    await _tapVisible(tester, find.text('테스트 값으로 미리보기'));
    await tester.pumpAndSettle();
    final request = requests.last;
    expect(request.formatId, 'qrCode');
    expect(request.showHumanReadableText, isFalse);
    expect(Uri.parse(request.text).queryParameters, {
      'i': '테스트 \t 제품', 'p': '', 'n': '259', 't': '', 'nn': '86', 'it': '',
    });
    await testValue('comparison', '0');
    await _tapVisible(tester, find.text('테스트 값으로 미리보기'));
    await tester.pumpAndSettle();
    expect(Uri.parse(requests.last.text).queryParameters['nn'], '');

    await _tapVisible(tester, apply);
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await _tapVisible(tester, find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();
    expect(saved!.updatedColumns.single.column.natriumJoinString,
      '품명-ITEMNAME-/$remaining');
    expect(saved!.changedKeysByColumnId[1], {'natrium'});
  });

  testWidgets('time barcode uses legacy options and disables for EAN13', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'BARCODE').copyWith(columnType: barcodeColumnType),
      ],
    );

    final timeBarcode = find.byKey(const Key('label-column-time-barcode'));
    final timeBarcodeMenu = find.descendant(
      of: timeBarcode,
      matching: find.byType(DropdownMenu<int>),
    );
    expect(tester.widget<DropdownMenu<int>>(timeBarcodeMenu).enabled, isTrue);
    expect(
      tester
          .widget<DropdownMenu<int>>(timeBarcodeMenu)
          .dropdownMenuEntries
          .map((entry) => entry.label),
      ['사용안함', 'DDMM(1)', 'HHDD(2)', 'DDHH(4)', 'YYMMDD(9)'],
    );

    await _tapVisible(tester, timeBarcode);
    await tester.pumpAndSettle();
    await _tapVisible(
      tester,
      find.widgetWithText(MenuItemButton, 'DDHH(4)').last,
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: timeBarcode,
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text,
      'DDHH(4)',
    );

    final barcodeType = find.byKey(const Key('label-column-barcode-type'));
    await _tapVisible(tester, barcodeType);
    await tester.pumpAndSettle();
    await _tapVisible(
      tester,
      find.widgetWithText(MenuItemButton, 'EAN13').last,
    );
    await tester.pumpAndSettle();

    expect(tester.widget<DropdownMenu<int>>(timeBarcodeMenu).enabled, isFalse);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: timeBarcode,
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text,
      '사용안함',
    );
  });

  testWidgets('GS1 AI and format options use definition dropdowns', (
    tester,
  ) async {
    LabelColumnSaveCommand? saved;
    TColumnType.datas = [baseType, barcodeColumnType, gs1AiColumnType];
    Gs1AiDefinitions.set(const [
      Gs1AiDefinition(
        code: '01',
        name: 'GTIN',
        content: '상품 식별 코드',
        dataFormat: '01+N14',
        dataFormatType: 0,
        needsFnc1: false,
      ),
      Gs1AiDefinition(
        code: '310',
        name: '순중량',
        content: '킬로그램 단위 순중량',
        dataFormat: '310n+N6',
        dataFormatType: 2,
        needsFnc1: false,
      ),
    ]);
    addTearDown(() => Gs1AiDefinitions.set(const []));
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'GS1AI').copyWith(columnType: gs1AiColumnType),
      ],
      onSave: (command) async => saved = command,
    );

    final aiCode = find.byKey(const Key('label-column-gs1-ai-code'));
    final formatOption = find.byKey(
      const Key('label-column-gs1-format-option'),
    );
    expect(
      tester.widget<DropdownMenu<int>>(
        find.descendant(of: formatOption, matching: find.byType(DropdownMenu<int>)),
      ).enabled,
      isFalse,
    );

    await _tapVisible(tester, aiCode);
    await tester.pumpAndSettle();
    await _tapVisible(
      tester,
      find.widgetWithText(MenuItemButton, '310 - 순중량').last,
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<DropdownMenu<int>>(
        find.descendant(of: formatOption, matching: find.byType(DropdownMenu<int>)),
      ).enabled,
      isTrue,
    );
    await _tapVisible(tester, formatOption);
    await tester.pumpAndSettle();
    await _tapVisible(
      tester,
      find.widgetWithText(MenuItemButton, '소수점 2 자리').last,
    );
    await tester.pumpAndSettle();

    final formatEditor = find.descendant(
      of: formatOption,
      matching: find.byType(EditableText),
    );
    expect(
      tester.widget<EditableText>(formatEditor).controller.text,
      '소수점 2 자리',
    );

    await _tapVisible(
      tester,
      find.byKey(const Key('label-column-property-apply')),
    );
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();

    expect(saved?.updatedColumns.single.column.gs1ai, '3102');
    expect(saved?.updatedColumns.single.column.formatOption, 2);
  });

  for (final type in [
    const TColumnType(code: TColumnType.TYPE_IMAGE, name: '이미지', order: 10),
    barcodeColumnType,
    gs1BarcodeColumnType,
  ]) {
    testWidgets('${type.name} hides redundant fields without changing saved geometry', (tester) async {
      LabelColumnSaveCommand? saved;
      TColumnType.datas = [baseType, type];
      await tester.binding.setSurfaceSize(const Size(1300, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpDialog(tester, columns: [
        _column(1, 'HIDDEN', width: 31, height: 17).copyWith(
          columnType: type, lineCheck: 4, lineSize: 3, rotate: 2,
        ),
      ], onSave: (command) async => saved = command);
      for (final label in ['폭', '높이', 'Line check', 'Line size', '회전', 'GS1 code 사용']) {
        expect(find.byWidgetPredicate((widget) =>
          widget is TextField && widget.decoration?.labelText == label), findsNothing);
        expect(find.widgetWithText(CheckboxListTile, label), findsNothing);
      }
      await tester.enterText(find.byKey(const Key('label-column-name')), '변경');
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
      await tester.tap(find.byKey(const Key('label-column-main-save')));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '확인').last);
      await tester.pump();
      await tester.pump();
      final column = saved!.updatedColumns.single.column;
      expect((column.width, column.height, column.lineCheck, column.lineSize, column.rotate),
        (31, 17, 4, 3, 2));
      if (type.code == TColumnType.TYPE_GS1_BARCODE) expect(column.useGS1Code, isTrue);
    });
  }

  testWidgets('GS1 barcode shows contain column IDs as keywords', (
    tester,
  ) async {
    LabelColumnSaveCommand? saved;
    TColumnType.datas = [
      baseType,
      barcodeColumnType,
      gs1AiColumnType,
      gs1BarcodeColumnType,
    ];
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      columns: [
        _column(140792, 'GS1AI').copyWith(columnType: gs1AiColumnType),
        _column(140793, 'GS1BAR', order: 2).copyWith(
          columnType: gs1BarcodeColumnType,
          containColumns: '140792|',
        ),
      ],
      onSave: (command) async => saved = command,
    );

    await _tapVisible(tester, find.text('GS1BAR').last);
    final containKeywords = find.byKey(
      const Key('label-column-gs1-contain-keywords'),
    );
    await tester.ensureVisible(containKeywords);
    expect(
      tester.widget<TextFormField>(containKeywords).initialValue,
      '#GS1AI',
    );

    await tester.enterText(containKeywords, '#GS1AI');
    expect(find.widgetWithText(CheckboxListTile, 'GS1 code 사용'), findsNothing);
    final formats = tester.widget<DropdownMenu<BarcodeType>>(
      find.byType(DropdownMenu<BarcodeType>),
    ).dropdownMenuEntries.map((entry) => entry.value).toList();
    expect(formats, isNot(contains(BarcodeType.Code39)));
    expect(formats, isNot(contains(BarcodeType.MicroQrCode)));
    expect(formats, isNot(contains(BarcodeType.Code93)));
    expect(formats, unorderedEquals([
      BarcodeType.Code128, BarcodeType.QrCode, BarcodeType.DataMatrix,
    ]));
    await _tapVisible(
      tester,
      find.byKey(const Key('label-column-property-apply')),
    );
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();

    expect(saved?.updatedColumns.single.column.containColumns, '140792|');
    expect(saved?.updatedColumns.single.column.useGS1Code, isTrue);
    expect(saved?.changedKeysByColumnId[140793], {'useGs1'});
    expect(
      () => LabelColumnSaveDao.buildSaveStatement(
        saved!,
        const LabelColumnSchemaCapabilities(
          hasCoreSchema: true,
          hasMainMissingKeywordCheck: false,
          hasContentEditable: false,
          hasUpdateContent: false,
          hasStatusData: false,
        ),
      ),
      returnsNormally,
    );
  });

  for (final usePicker in [false, true]) {
    testWidgets(
      'GS1 multiple keywords ${usePicker ? 'keyword editor' : 'adjacent input'} saves ordered AI data',
      (tester) async {
        LabelColumnSaveCommand? saved;
        final requests = <FortuneBarcodeRequest>[];
        Gs1AiDefinitions.set(const [
          Gs1AiDefinition(code: '01', name: 'GTIN', content: '', dataFormat: 'N2+N14', dataFormatType: 0, needsFnc1: false),
          Gs1AiDefinition(code: '10', name: 'LOT', content: '', dataFormat: 'N2+X..20', dataFormatType: 0, needsFnc1: true),
        ]);
        addTearDown(() => Gs1AiDefinitions.set(const []));
        TColumnType.datas = [baseType, gs1AiColumnType, gs1BarcodeColumnType];
        await tester.binding.setSurfaceSize(const Size(1300, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final ai1 = _column(
          140792,
          'GS1AI1',
        ).copyWith(columnType: gs1AiColumnType);
        final ai2 = _column(
          140794,
          'GS1AI2',
          order: 2,
        ).copyWith(columnType: gs1AiColumnType, gs1ai: '10');
        final barcode = _column(
          140793,
          'GS1BAR',
          order: 3,
        ).copyWith(columnType: gs1BarcodeColumnType, containColumns: '140792|');
        await _pumpDialog(
          tester,
          columns: [ai1, ai2, barcode],
          onSave: (command) async => saved = command,
          barcodePreviewItems: [(name: 'GS1 품목', values: {140792: '08809357930266', 140794: 'LOT-A'})],
          barcodePreviewRenderer: (request) async {
            requests.add(request);
            return FortuneBarcodeRenderResult(bytes: base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j1ioAAAAASUVORK5CYII=',
            ));
          },
        );
        await _tapVisible(tester, find.text('GS1BAR').last);
        final field = find.byKey(
          const Key('label-column-gs1-contain-keywords'),
        );
        await tester.ensureVisible(field);
        if (usePicker) {
          final picker = find.byKey(const Key('label-column-gs1-select'));
          await tester.tap(picker);
          await tester.pump();
          final input = find.byKey(const Key('label-column-text-template-input'));
          final table = find.byKey(const Key('label-column-text-keyword-table'));
          final ai1Entry = find.descendant(of: table, matching: find.text('GS1AI1')).first;
          final ai2Entry = find.descendant(of: table, matching: find.text('GS1AI2')).first;
          expect(tester.widget<TextField>(input).controller!.text, '#GS1AI1');
          expect(find.descendant(of: table, matching: find.text('GS1BAR')), findsNothing);
          expect(find.descendant(of: table, matching: find.text('ITEMNAME')), findsNothing);
          await tester.tap(ai2Entry);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tap(ai2Entry);
          await tester.pump();
          await tester.tap(find.widgetWithText(TextButton, '취소').last);
          await tester.pump();
          expect(
            tester.widget<TextFormField>(field).controller!.text,
            '#GS1AI1',
          );

          await tester.tap(picker);
          await tester.pump();
          await tester.enterText(input, '');
          final drag = await _startRowDrag(tester, ai2Entry);
          await drag.moveTo(tester.getCenter(find.byKey(const Key('label-column-text-drop-target'))));
          await tester.pump();
          await drag.up();
          await tester.pump();
          await tester.tap(ai1Entry);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tap(ai1Entry);
          await tester.pump();
          expect(tester.widget<TextField>(input).controller!.text, '#GS1AI2#GS1AI1');
          final previewItem = find.byKey(const Key('label-column-barcode-preview-item'));
          await tester.tap(previewItem);
          await tester.pumpAndSettle();
          await tester.tap(find.text('GS1 품목').last);
          await tester.pumpAndSettle();
          expect(requests.last.isGs1, isTrue);
          expect(requests.last.text, '10LOT-A\u001d0108809357930266');
          await tester.enterText(input, '#UNKNOWN');
          await tester.pumpAndSettle();
          expect(find.textContaining('GS1 AI 키워드를 찾을 수 없습니다'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.enterText(input, '#GS1AI2#GS1AI1');
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const Key('label-column-text-template-apply')),
          );
          await tester.pump();
          expect(
            tester.widget<TextFormField>(field).controller!.text,
            '#GS1AI2#GS1AI1',
          );
        } else {
          await tester.enterText(field, ' #gs1ai2#GS1AI1|#GS1AI2 ');
        }
        await _tapVisible(
          tester,
          find.byKey(const Key('label-column-property-apply')),
        );
        expect(
          tester.widget<TextFormField>(field).controller!.text,
          '#GS1AI2|#GS1AI1',
        );
        await tester.tap(find.byKey(const Key('label-column-main-save')));
        await tester.pump();
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, '확인').last);
        await tester.pump();
        await tester.pump();
        final updated = saved!.updatedColumns.single.column;
        expect(updated.containColumns, '140794|140792|');
        final statement = LabelColumnSaveDao.buildSaveStatement(
          saved!,
          const LabelColumnSchemaCapabilities(
            hasCoreSchema: true,
            hasMainMissingKeywordCheck: false,
            hasContentEditable: false,
            hasUpdateContent: false,
            hasStatusData: false,
          ),
        );
        expect(
          statement.params['commandXml'],
          contains(
            '<containValues><value>140794</value><value>140792</value></containValues>',
          ),
        );
        final spec = ItemCodeColumnSpec.fromColumn(updated);
        final resolved = ItemCodeDataResolver(
          itemName: 'TEST',
          columns: [
            ItemCodeColumnSpec.fromColumn(ai1),
            ItemCodeColumnSpec.fromColumn(ai2),
            spec,
          ],
          columnValue: (id) => id == ai1.columnId ? '08809357930266' : 'LOT-A',
          gs1Definitions: const {
            '01': Gs1AiDefinition(
              code: '01',
              name: 'GTIN',
              content: '',
              dataFormat: 'N2+N14',
              dataFormatType: 0,
              needsFnc1: false,
            ),
            '10': Gs1AiDefinition(
              code: '10',
              name: 'LOT',
              content: '',
              dataFormat: 'N2+X..20',
              dataFormatType: 0,
              needsFnc1: true,
            ),
          },
        ).resolve(spec);
        expect(resolved.error, isNull);
        expect(resolved.data, '10LOT-A\u001d0108809357930266');
      },
    );
  }

  testWidgets('GS1 adjacent input still rejects an unknown AI keyword', (
    tester,
  ) async {
    TColumnType.datas = [baseType, gs1AiColumnType, gs1BarcodeColumnType];
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'GS1AI1').copyWith(columnType: gs1AiColumnType),
        _column(
          2,
          'GS1BAR',
          order: 2,
        ).copyWith(columnType: gs1BarcodeColumnType),
      ],
    );
    await _tapVisible(tester, find.text('GS1BAR').last);
    final field = find.byKey(const Key('label-column-gs1-contain-keywords'));
    await tester.ensureVisible(field);
    await tester.enterText(field, '#GS1AI1#UNKNOWN');
    await _tapVisible(
      tester,
      find.byKey(const Key('label-column-property-apply')),
    );
    expect(
      find.textContaining('GS1 AI 키워드를 찾을 수 없습니다: #UNKNOWN'),
      findsOneWidget,
    );
  });

  testWidgets('all QR property dropdown arrows are centered', (tester) async {
    TColumnType.datas = [baseType, barcodeColumnType, qrColumnType];
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'QR_A').copyWith(columnType: qrColumnType),
      ],
    );

    final propertyDropdowns = <Finder>[
      find.byType(DropdownMenu<TColumnType>),
      find.byType(DropdownMenu<BarcodeType>),
      find.byType(DropdownMenu<QRCodeCreateType>),
      find.byType(DropdownMenu<QRTextAlignment>),
    ];
    for (final dropdown in propertyDropdowns) {
      expect(dropdown, findsOneWidget);
      final arrows = find.descendant(
        of: dropdown,
        matching: find.byIcon(Icons.arrow_drop_down),
      );
      final centeredTrailingIcons = find.descendant(
        of: dropdown,
        matching: find.byKey(
          const Key('dialog-dropdown-centered-trailing-icon'),
        ),
      );
      expect(arrows, findsNWidgets(2));
      expect(centeredTrailingIcons, findsNWidgets(2));
      for (var index = 0; index < 2; index++) {
        expect(
          tester.getSize(centeredTrailingIcons.at(index)),
          const Size(32, 36),
        );
        expect(
          tester.getCenter(arrows.at(index)),
          offsetMoreOrLessEquals(
            tester.getCenter(centeredTrailingIcons.at(index)),
            epsilon: 0.01,
          ),
        );
      }
    }
  });

  testWidgets('adds and removes candidates through shared commands', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(tester);

    await _tapVisible(tester, find.text('고정 A'));
    await _tapVisible(tester, find.byKey(const Key('label-column-add')));
    await tester.pump();
    final usedFixed = find.descendant(
      of: find.byKey(const Key('label-column-used-table')),
      matching: find.text('FIXED_A'),
    );
    expect(usedFixed, findsOneWidget);

    await _tapVisible(tester, usedFixed);
    await _tapVisible(tester, find.byKey(const Key('label-column-remove')));
    await tester.pump();
    expect(usedFixed, findsNothing);
  });

  testWidgets('used row drop animates before removing the row', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(tester);

    final usedRowTexts = find.descendant(
      of: find.byKey(const Key('label-column-used-table')),
      matching: find.text('BASE_A'),
    );
    final usedRow = usedRowTexts.first;
    final remove = find.byKey(const Key('label-column-remove'));
    await _dragRowTo(tester, usedRow, remove);
    await tester.pump();

    expect(usedRowTexts, findsWidgets);
    expect(
      tester
          .widget<AnimatedScale>(
            find.byKey(const Key('label-column-remove-drop-animation')),
          )
          .scale,
      0.72,
    );

    await tester.pump(const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
    expect(usedRowTexts, findsNothing);
  });

  testWidgets('candidate focus and drag disable command buttons', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(tester);

    final remove = find.byKey(const Key('label-column-remove'));
    final add = find.byKey(const Key('label-column-add'));
    expect(tester.widget<IconButton>(remove).onPressed, isNotNull);

    await _tapVisible(tester, find.text('고정 A'));
    expect(tester.widget<IconButton>(remove).onPressed, isNull);
    expect(tester.widget<IconButton>(add).onPressed, isNotNull);

    await _tapVisible(tester, find.text('BASE_A').last);
    expect(tester.widget<IconButton>(remove).onPressed, isNotNull);

    final source = find.text('고정 A');
    final gesture = await _startRowDrag(tester, source);
    await gesture.moveBy(const Offset(-24, 0));
    await tester.pump();
    expect(tester.widget<IconButton>(remove).onPressed, isNull);
    expect(tester.widget<IconButton>(add).onPressed, isNull);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(add).onPressed, isNotNull);
  });

  testWidgets('pending property disables other regions without confirmation', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(tester);

    await _tapVisible(tester, find.text('바코드 A'));
    await _tapVisible(tester, find.byKey(const Key('label-column-add')));
    await tester.pump();
    expect(
      tester
          .widget<IgnorePointer>(
            find.byKey(const Key('label-column-used-region')),
          )
          .ignoring,
      isTrue,
    );
    expect(
      tester
          .widget<IgnorePointer>(
            find.byKey(const Key('label-column-candidate-region')),
          )
          .ignoring,
      isTrue,
    );
    expect(
      tester
          .widget<IgnorePointer>(
            find.byKey(const Key('label-column-command-region')),
          )
          .ignoring,
      isTrue,
    );
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const Key('label-column-main-cancel')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('label-column-main-save')),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('BASE_A').last);
    await tester.pump();
    expect(find.text('미적용 속성'), findsNothing);

    tester
        .widget<TextButton>(
          find.byKey(const Key('label-column-property-cancel')),
        )
        .onPressed!();
    await tester.pump();
    expect(
      tester
          .widget<IgnorePointer>(
            find.byKey(const Key('label-column-used-region')),
          )
          .ignoring,
      isFalse,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('label-column-used-table')),
        matching: find.text('BARCODE_A'),
      ),
      findsNothing,
    );
  });

  for (final mainChecked in [false, true]) {
  testWidgets('required toggle then property uncheck keeps main=$mainChecked baseline', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final loaded = _column(1, 'TEST').copyWith(
      persistedMainMissingKeywordCheck: mainChecked,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            key: const ValueKey('requiredTableBeforeEdit'),
            width: 350,
            height: 120,
            child: commonLabelRequiredTableForTesting(
              columns: [loaded],
              onRequiredChanged: () {},
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(
      tester.getTopLeft(find.byKey(const ValueKey('requiredTableBeforeEdit'))) +
          const Offset(315, 50),
    );
    await tester.pump();
    expect(loaded.useMissingKeywordCheck, isTrue);
    LabelColumnSaveCommand? saved;
    await _pumpDialog(
      tester,
      columns: [loaded],
      onSave: (command) async => saved = command,
    );
    final missing = find.widgetWithText(CheckboxListTile, '누락 키워드 검사');
    expect(tester.widget<CheckboxListTile>(missing).value, isTrue);
    await _tapVisible(tester, missing);
    await _tapVisible(tester, find.byKey(const Key('label-column-property-apply')));
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();

    expect(saved, isNotNull);
    expect(saved!.originalColumnsById[1]!.column.useMissingKeywordCheck, isFalse);
    expect(
      saved!.originalColumnsById[1]!.column.persistedMainMissingKeywordCheck,
      mainChecked,
    );
    expect(saved!.updatedColumns.single.column.useMissingKeywordCheck, isFalse);
    expect(saved!.changedKeysByColumnId[1], {'check'});
    final statement = LabelColumnSaveDao.buildSaveStatement(
      saved!,
      const LabelColumnSchemaCapabilities(
        hasCoreSchema: true,
        hasMainMissingKeywordCheck: true,
        hasContentEditable: false,
        hasUpdateContent: false,
        hasStatusData: false,
      ),
    );
    final xml = statement.params['commandXml'] as String;
    expect(
      RegExp(r'<originalColumns>(.*?)</originalColumns>', dotAll: true)
          .firstMatch(xml)!.group(1),
      contains('<check>0</check>'),
    );
    expect(
      RegExp(r'<updatedColumns>(.*?)</updatedColumns>', dotAll: true)
          .firstMatch(xml)!.group(1),
      contains('<check>0</check>'),
    );
    expect(statement.sql, contains("THROW 51115,"));
    expect(statement.sql, contains("THROW 51116,"));
    expect(xml, contains('<mainCheck>${mainChecked ? 1 : 0}</mainCheck>'));
    expect(statement.sql, contains('COALESCE(O.MAIN_CHECK_YN, 0)'));
    expect(tester.takeException(), isNull);
  });
  }

  testWidgets('property cancel restores baseline and apply reaches save command', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    LabelColumnSaveCommand? saved;
    await _pumpDialog(tester, onSave: (command) async => saved = command);

    await tester.enterText(find.byKey(const Key('label-column-name')), '취소할 이름');
    tester
        .widget<TextButton>(
          find.byKey(const Key('label-column-property-cancel')),
        )
        .onPressed!();
    await tester.pump();
    final nameEditor = find.descendant(
      of: find.byKey(const Key('label-column-name')),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(nameEditor).controller.text, 'BASE_A');

    await tester.enterText(find.byKey(const Key('label-column-name')), '적용한 이름');
    await tester.pump();
    tester
        .widget<FilledButton>(
          find.byKey(const Key('label-column-property-apply')),
        )
        .onPressed!();
    await tester.pump();
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();

    expect(saved?.updatedColumns.single.column.columnName, '적용한 이름');
  });

  testWidgets('auto increment controls follow the legacy enable relationship', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'SERIAL').copyWith(
          autoInc: false,
          autoIncSize: 2,
          autoIncSave: true,
          autoIncRange: 3,
          autoIncZeroDel: true,
          autoIncUpdate: true,
        ),
      ],
    );

    expect(find.text('증가 단위'), findsOneWidget);
    expect(find.text('자동 저장 여부'), findsOneWidget);
    expect(find.text('증가 자릿수'), findsOneWidget);
    expect(find.text('빈자리 0 제거'), findsOneWidget);
    expect(find.text('증가값 즉시 저장'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('label-column-auto-inc-size')),
          )
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const Key('label-column-auto-inc-save')),
          )
          .onChanged,
      isNull,
    );

    await _tapVisible(
      tester,
      find.byKey(const Key('label-column-auto-inc')),
    );

    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('label-column-auto-inc-size')),
          )
          .enabled,
      isTrue,
    );
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('label-column-auto-inc-size')),
          )
          .initialValue,
      '2',
    );
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const Key('label-column-auto-inc-update')),
          )
          .onChanged,
      isNotNull,
    );
  });

  testWidgets('date range fields explain and persist make-date day bounds', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    TColumnType.datas = [baseType, makeDateColumnType, validDateColumnType];
    LabelColumnSaveCommand? saved;
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'MAKE_DATE').copyWith(
          columnType: makeDateColumnType,
          useDateRange: true,
          dateRange: '2|3',
        ),
      ],
      onSave: (command) async => saved = command,
    );

    expect(find.text('오늘 기준 과거 N일 ~ 미래 M일까지 입력 허용'), findsOneWidget);
    final before = find.byKey(const Key('label-column-date-range-before'));
    final after = find.byKey(const Key('label-column-date-range-after'));
    expect(tester.widget<TextFormField>(before).controller!.text, '2');
    expect(tester.widget<TextFormField>(after).controller!.text, '3');

    await tester.enterText(before, '4');
    await tester.enterText(after, '5');
    await tester.pump();
    tester
        .widget<FilledButton>(
          find.byKey(const Key('label-column-property-apply')),
        )
        .onPressed!();
    await tester.pump();
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();

    expect(saved?.updatedColumns.single.column.dateRange, '4|5');
  });

  testWidgets('invalid legacy date range is shown immediately and blocks apply', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    TColumnType.datas = [baseType, makeDateColumnType, validDateColumnType];
    await _pumpDialog(
      tester,
      columns: [
        _column(1, 'VALID_DATE').copyWith(
          columnType: validDateColumnType,
          useDateRange: true,
          dateRange: '0,10',
        ),
      ],
    );

    expect(find.text('오프셋 -N ~ +M일까지 입력 허용'), findsOneWidget);
    expect(find.text('앞|뒤 형식 또는 UI로 선택해 주세요.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('label-column-name')),
      '변경된 소비기한',
    );
    await tester.pump();

    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('label-column-property-apply')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('reorder cancel restores and apply persists stable-key order', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    LabelColumnSaveCommand? saved;
    await _pumpDialog(
      tester,
      columns: [_column(1, 'A'), _column(2, 'B', order: 2)],
      onSave: (command) async => saved = command,
    );

    await _tapVisible(tester, find.byKey(const Key('label-column-reorder')));
    await _tapVisible(tester, find.byKey(const Key('label-column-move-down')));
    await _tapVisible(tester, find.byKey(const Key('label-column-reorder-cancel')));
    await tester.pump();
    final mainSave = tester.widget<FilledButton>(
      find.byKey(const Key('label-column-main-save')),
    );
    expect(mainSave.onPressed, isNull);

    await _tapVisible(tester, find.byKey(const Key('label-column-reorder')));
    await _tapVisible(tester, find.byKey(const Key('label-column-move-down')));
    await _tapVisible(tester, find.byKey(const Key('label-column-reorder-apply')));
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();

    expect(saved?.orderedKeys, ['column:2', 'column:1']);
  });

  testWidgets('user edit applies in memory and saves from the main footer', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var loadCount = 0;
    LabelColumnSaveCommand? savedLabel;
    CustomerColumnSaveCommand? saved;
    await _pumpDialog(
      tester,
      onSave: (command) async => savedLabel = command,
      saveCustomer: (command) async => saved = command,
      loadCustomer: (_) async {
        loadCount += 1;
        return const [];
      },
    );

    await _tapVisible(tester, find.text('사용자 항목'));
    await _tapVisible(tester, find.byKey(const Key('label-column-user-edit')));
    await tester.pump();
    expect(
      tester.widget<IconButton>(find.byKey(const Key('label-column-reorder'))).onPressed,
      isNull,
    );

    await _tapVisible(tester, find.byKey(const Key('label-column-user-add')));
    await tester.pump();
    expect(
      tester
          .widget(find.byKey(const Key('label-column-user-editor')))
          .runtimeType
          .toString()
          .startsWith('SwipeActionTable<'),
      isTrue,
    );
    await tester.enterText(find.byKey(const ValueKey('customer-keyword:customer-draft:1')), 'new1');
    await tester.enterText(find.byKey(const ValueKey('customer-name:customer-draft:1')), '새 항목');
    await tester.tap(find.byKey(const Key('label-column-user-apply')));
    await tester.pumpAndSettle();

    expect(saved, isNull);
    expect(loadCount, 1);
    expect(find.text('새 항목'), findsOneWidget);
    expect(find.byKey(const Key('label-column-user-editor')), findsNothing);

    await _tapVisible(tester, find.text('새 항목'));
    await _tapVisible(tester, find.byKey(const Key('label-column-add')));
    expect(
      find.descendant(
        of: find.byKey(const Key('label-column-used-table')),
        matching: find.text('NEW1'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();

    expect(saved?.newColumns.single.keyword, 'NEW1');
  expect(savedLabel?.newColumns.single.column.keyword, 'NEW1');
  });

  testWidgets('user rows select, edit on double tap, and delete from the rail', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(tester);

    await _tapVisible(tester, find.text('사용자 항목'));
    await _tapVisible(tester, find.byKey(const Key('label-column-user-edit')));
    await tester.pump();

    final userTable = tester.widget(
      find.byKey(const Key('label-column-user-editor')),
    ) as dynamic;
    expect(userTable.rowHeight, 28);
    expect(userTable.columns.length, 3);
    expect(userTable.scrollToIndex, isNull);
    expect(
      tester.widget<IconButton>(find.byKey(const Key('label-column-remove'))).onPressed,
      isNull,
    );
    expect(
      tester.widget<IconButton>(find.byKey(const Key('label-column-user-add'))).iconSize,
      22,
    );
    expect(
      find.ancestor(
        of: find.byKey(const Key('label-column-used-table')),
        matching: find.byWidgetPredicate(
          (widget) => widget is IgnorePointer && widget.ignoring,
        ),
      ),
      findsOneWidget,
    );

    await _tapVisible(tester, find.text('CUSTOM_A'));
    expect(
      tester.widget<IconButton>(find.byKey(const Key('label-column-remove'))).onPressed,
      isNotNull,
    );
    expect(
      find.byKey(const ValueKey('customer-keyword:customer-column:11')),
      findsNothing,
    );

    await _tapVisible(tester, find.byKey(const Key('label-column-remove')));
    expect(find.text('CUSTOM_A'), findsNothing);

    await _tapVisible(tester, find.byKey(const Key('label-column-user-cancel')));
    await _tapVisible(tester, find.byKey(const Key('label-column-user-edit')));
    await tester.pump();

    await tester.tap(find.text('CUSTOM_A'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('CUSTOM_A'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('customer-keyword:customer-column:11')),
      findsOneWidget,
    );
    final editingTable = tester.widget(
      find.byKey(const Key('label-column-user-editor')),
    ) as dynamic;
    expect(editingTable.scrollToIndex, isNull);

    await _tapVisible(tester, find.byKey(const Key('label-column-user-cancel')));
    await _tapVisible(tester, find.byKey(const Key('label-column-user-edit')));
    await tester.pump();
    final source = find.text('CUSTOM_A');
    final target = find.byKey(const Key('label-column-remove'));
    await _dragRowTo(tester, source, target);
    await tester.pumpAndSettle();
    expect(find.text('CUSTOM_A'), findsNothing);
  });

  testWidgets('customer keyword and name drag delete use row feedback', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(tester);

    await _tapVisible(tester, find.text('사용자 항목'));
    await _tapVisible(tester, find.byKey(const Key('label-column-user-edit')));
    await tester.pump();

    final remove = find.byKey(const Key('label-column-remove'));
    expect(tester.widget<IconButton>(remove).tooltip, '사용자 항목 삭제');

    final keyword = find.byKey(
      const ValueKey('customer-keyword-drag:customer-column:11'),
    );
    final keywordDrag = await _startRowDrag(tester, keyword);
    await keywordDrag.moveBy(const Offset(20, 0));
    await tester.pump();

    final feedback = find.byWidgetPredicate(
      (widget) => widget is Material && widget.elevation == 4,
    );
    expect(feedback, findsOneWidget);
    expect(
      find.descendant(of: feedback, matching: find.text('CUSTOM_A')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: feedback, matching: find.text('사용자 A')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: feedback, matching: find.text('기본')),
      findsWidgets,
    );

    await keywordDrag.moveTo(tester.getCenter(remove));
    await keywordDrag.up();
    await tester.pumpAndSettle();
    expect(keyword, findsNothing);

    await _tapVisible(tester, find.byKey(const Key('label-column-user-cancel')));
    await _tapVisible(tester, find.byKey(const Key('label-column-user-edit')));
    await tester.pump();

    final name = find.byKey(
      const ValueKey('customer-name-drag:customer-column:11'),
    );
    await _dragRowTo(tester, name, remove);
    await tester.pumpAndSettle();
    expect(name, findsNothing);
  });

  testWidgets('adding a user row scrolls to its inline editor', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      loadCustomer: (_) async => [
        for (var index = 0; index < 158; index++)
          CustomerColumnCandidate(
            id: index + 1,
            customerId: 7,
            columnType: baseType,
            keyword: 'CUSTOM_$index',
            columnName: '사용자 $index',
          ),
      ],
    );

    await _tapVisible(tester, find.text('사용자 항목'));
    await _tapVisible(tester, find.byKey(const Key('label-column-user-edit')));
    await _tapVisible(tester, find.byKey(const Key('label-column-user-add')));
    await tester.pumpAndSettle();

    final tableFinder = find.byKey(const Key('label-column-user-editor'));
    final table = tester.widget(tableFinder) as dynamic;
    expect(table.scrollToIndex, 158);
    final verticalLists = tester.widgetList<ListView>(
      find.descendant(of: tableFinder, matching: find.byType(ListView)),
    );
    final verticalPositions = [
      for (final list in verticalLists)
        if (list.controller?.hasClients == true)
          (
            pixels: list.controller!.position.pixels,
            max: list.controller!.position.maxScrollExtent,
          ),
    ];
    expect(
      verticalPositions,
      everyElement(
        isA<({double max, double pixels})>().having(
          (position) => position.max - position.pixels,
          'remaining extent',
          lessThan(1),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey('customer-keyword:customer-draft:1')),
      findsOneWidget,
    );
    final keywordEditor = find.byKey(
      const ValueKey('customer-keyword:customer-draft:1'),
    );
    final nameEditor = find.byKey(
      const ValueKey('customer-name:customer-draft:1'),
    );
    await tester.tap(keywordEditor);
    await tester.pump();
    final editorDecoration = tester.widget<DecoratedBox>(
      find.ancestor(
        of: keywordEditor,
        matching: find.byType(DecoratedBox),
      ).first,
    ).decoration as BoxDecoration;
    expect(editorDecoration.color, const Color(0xFFE3F2FD));
    expect(
      editorDecoration.border,
      Border.all(color: const Color(0xFF0188FB), width: 2),
    );
    expect(
      tester.getSize(
        find.ancestor(
          of: keywordEditor,
          matching: find.byType(DecoratedBox),
        ).first,
      ),
      const Size(105, 27),
    );
    final editorText = tester.widget<EditableText>(
      find.descendant(of: keywordEditor, matching: find.byType(EditableText)),
    );
    expect(editorText.style.fontSize, 14);
    final renderEditable = tester
        .state<EditableTextState>(
          find.descendant(
            of: keywordEditor,
            matching: find.byType(EditableText),
          ),
        )
        .renderEditable;
    final caretRect = renderEditable.getLocalRectForCaret(
      const TextPosition(offset: 0),
    );
    expect(
      caretRect.center.dy,
      moreOrLessEquals(renderEditable.size.height / 2, epsilon: 0.5),
    );
    final editorTextField = tester.widget<TextField>(
      find.descendant(of: keywordEditor, matching: find.byType(TextField)),
    );
    expect(editorTextField.textAlignVertical, TextAlignVertical.center);
    final editorInput = tester.widget<InputDecorator>(
      find.descendant(of: keywordEditor, matching: find.byType(InputDecorator)),
    );
    expect(
      editorInput.decoration.contentPadding,
      const EdgeInsets.symmetric(horizontal: 2),
    );
    final nameDecoration = tester.widget<DecoratedBox>(
      find.ancestor(
        of: nameEditor,
        matching: find.byType(DecoratedBox),
      ).first,
    ).decoration as BoxDecoration;
    expect(nameDecoration.border, isNull);
    final typeEditor = find.descendant(
      of: find.byKey(
        const ValueKey('customer-type:customer-draft:1'),
      ),
      matching: find.byType(DropdownMenu<TColumnType>),
    );
    expect(
      tester
          .widget<DropdownMenu<TColumnType>>(typeEditor)
          .inputDecorationTheme
          ?.border,
      isA<OutlineInputBorder>(),
    );
    final typeEditorDecorations = tester
        .widgetList<DecoratedBox>(
          find.ancestor(of: typeEditor, matching: find.byType(DecoratedBox)),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>();
    expect(
      typeEditorDecorations.where(
        (decoration) =>
            decoration.border ==
            Border.all(color: const Color(0xFF0188FB), width: 2),
      ),
      isEmpty,
    );

    await tester.tap(nameEditor);
    await tester.pump();
    final unfocusedKeywordDecoration = tester.widget<DecoratedBox>(
      find.ancestor(
        of: keywordEditor,
        matching: find.byType(DecoratedBox),
      ).first,
    ).decoration as BoxDecoration;
    final focusedNameDecoration = tester.widget<DecoratedBox>(
      find.ancestor(
        of: nameEditor,
        matching: find.byType(DecoratedBox),
      ).first,
    ).decoration as BoxDecoration;
    expect(unfocusedKeywordDecoration.border, isNull);
    expect(
      focusedNameDecoration.border,
      Border.all(color: const Color(0xFF0188FB), width: 2),
    );
  });

  testWidgets('customer type dropdown stays available and saves changes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    TColumnType.datas = [baseType, barcodeColumnType, longQrColumnType];
    CustomerColumnSaveCommand? saved;
    await _pumpDialog(
      tester,
      saveCustomer: (command) async => saved = command,
      loadCustomer: (_) async => const [
        CustomerColumnCandidate(
          id: 11,
          customerId: 7,
          columnType: baseType,
          keyword: 'CUSTOMA',
          columnName: '사용자 A',
        ),
      ],
    );

    await _tapVisible(tester, find.text('사용자 항목'));
    await _tapVisible(tester, find.byKey(const Key('label-column-user-edit')));
    await tester.pump();

    final typeDropdown = find.descendant(
      of: find.byKey(const Key('label-column-user-editor')),
      matching: find.byType(DropdownMenu<TColumnType>),
    );
    expect(typeDropdown, findsOneWidget);
    final userTable = tester.widget(
      find.byKey(const Key('label-column-user-editor')),
    ) as dynamic;
    expect(
      userTable.columns
          .firstWhere((dynamic column) => column.header == '종류')
          .initialWidth,
      176,
    );
    expect(tester.getSize(typeDropdown).width, 176);
    expect(
      tester.getSize(find.byKey(const Key('label-column-candidate-region'))).width,
      426,
    );
    final horizontalScrollViews = tester.widgetList<SingleChildScrollView>(
      find.descendant(
        of: find.byKey(const Key('label-column-user-editor')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is SingleChildScrollView &&
              widget.scrollDirection == Axis.horizontal,
        ),
      ),
    );
    expect(
      horizontalScrollViews,
      everyElement(
        isA<SingleChildScrollView>().having(
          (view) => view.controller!.position.maxScrollExtent,
          'maxScrollExtent',
          0,
        ),
      ),
    );
    final compactArrow = find.descendant(
      of: typeDropdown,
      matching: find.byIcon(Icons.arrow_drop_down),
    );
    expect(compactArrow, findsNWidgets(2));
    final expectedCompactArrowCenter = Offset(
      tester.getTopRight(typeDropdown).dx - 16,
      tester.getCenter(typeDropdown).dy,
    );
    var visibleArrowIndex = 0;
    var nearestDistance = double.infinity;
    for (var index = 0; index < 2; index++) {
      final distance =
          (tester.getCenter(compactArrow.at(index)) -
                  expectedCompactArrowCenter)
              .distance;
      if (distance < nearestDistance) {
        visibleArrowIndex = index;
        nearestDistance = distance;
      }
    }
    final visibleCompactArrow = compactArrow.at(visibleArrowIndex);
    expect(
      tester.getCenter(visibleCompactArrow).dx,
      closeTo(expectedCompactArrowCenter.dx, 0.01),
    );
    expect(
      tester.getCenter(visibleCompactArrow).dy,
      closeTo(expectedCompactArrowCenter.dy, 0.01),
    );
    await _tapVisible(tester, typeDropdown);
    await tester.pumpAndSettle();
    final longQrMenuItem = find.widgetWithText(
      MenuItemButton,
      '2D 바코드(QR 코드)',
    );
    expect(longQrMenuItem, findsAtLeastNWidgets(1));
    expect(tester.getSize(longQrMenuItem.last).height, 28);
    final longQrMenuLabel = find.descendant(
      of: longQrMenuItem.last,
      matching: find.text('2D 바코드(QR 코드)'),
    );
    final longQrMenuText = tester.widget<Text>(longQrMenuLabel);
    expect(longQrMenuText.maxLines, 1);
    expect(longQrMenuText.softWrap, isFalse);
    await _tapVisible(
      tester,
      find.widgetWithText(MenuItemButton, '바코드').last,
    );
    await tester.pumpAndSettle();

    await _tapVisible(tester, find.byKey(const Key('label-column-user-apply')));
    expect(saved, isNull);
    await _tapVisible(tester, find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await _tapVisible(tester, find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();
    await tester.pump();

    expect(saved?.updatedColumns.single.columnType, barcodeColumnType);
  });

  for (final duplicateRequest in [false, true]) {
    testWidgets('discard confirmation Escape closes once duplicate=$duplicateRequest', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1300, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var closeCount = 0;
      var saveCount = 0;
      await _pumpDialog(
        tester,
        onClose: () => closeCount += 1,
        onDialogSave: (_) async => saveCount += 1,
        loadFixed: (_) async => const [
          FixedColumnCandidate(
            id: 9, typeId: 1, columnType: baseType,
            keyword: 'CONTENTAMT', columnName: '내용량',
          ),
        ],
      );
      await _tapVisible(tester, find.text('내용량'));
      await _tapVisible(tester, find.byKey(const Key('label-column-add')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('label-column-used-table')),
          matching: find.text('CONTENTAMT'),
        ),
        findsOneWidget,
      );
      final baselineBarriers = find.byType(ModalBarrier).evaluate().length;
      final cancel = tester.widget<OutlinedButton>(
        find.byKey(const Key('label-column-main-cancel')),
      ).onPressed!;
      cancel();
      if (duplicateRequest) cancel();
      await tester.pumpAndSettle();
      expect(find.text('변경 내용 취소'), findsOneWidget);
      expect(find.byType(ModalBarrier), findsNWidgets(baselineBarriers + 1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(closeCount, 1);
      expect(saveCount, 0);
      expect(find.text('변경 내용 취소'), findsNothing);
      for (var repeat = 0; repeat < 3; repeat += 1) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pump();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(closeCount, 1);
      expect(saveCount, 0);
      expect(find.text('변경 내용 취소'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('main cancel confirms applied customer changes before closing', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var closed = false;
    var saveCount = 0;
    await _pumpDialog(
      tester,
      onClose: () => closed = true,
      saveCustomer: (_) async => saveCount += 1,
      loadCustomer: (_) async => const [],
    );

    await _tapVisible(tester, find.text('사용자 항목'));
    await _tapVisible(tester, find.byKey(const Key('label-column-user-edit')));
    await _tapVisible(tester, find.byKey(const Key('label-column-user-add')));
    await tester.enterText(
      find.byKey(const ValueKey('customer-keyword:customer-draft:1')),
      'new1',
    );
    await tester.enterText(
      find.byKey(const ValueKey('customer-name:customer-draft:1')),
      '새 항목',
    );
    await _tapVisible(tester, find.byKey(const Key('label-column-user-apply')));
    await _tapVisible(tester, find.byKey(const Key('label-column-main-cancel')));
    await tester.pump();

    expect(find.text('변경 내용 취소'), findsOneWidget);
    expect(closed, isFalse);
    expect(saveCount, 0);

    await tester.tap(find.widgetWithText(TextButton, '취소').last);
    await tester.pumpAndSettle();
    expect(find.text('변경 내용 취소'), findsNothing);
    expect(closed, isFalse);
    expect(saveCount, 0);
    await _tapVisible(tester, find.byKey(const Key('label-column-main-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('변경 내용 취소'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '버리기').last);
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(saveCount, 0);
  });

  testWidgets('user edit stays disabled until customer candidates load', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final customerRows = Completer<List<CustomerColumnCandidate>>();
    await _pumpDialog(
      tester,
      loadCustomer: (_) => customerRows.future,
      settle: false,
    );

    await _tapVisible(tester, find.text('사용자 항목'));
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const Key('label-column-user-edit')),
          )
          .onPressed,
      isNull,
    );

    customerRows.complete(const [
      CustomerColumnCandidate(
        id: 11,
        customerId: 7,
        columnType: baseType,
        keyword: 'CUSTOM_A',
        columnName: '사용자 A',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const Key('label-column-user-edit')),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('fixed candidate failure does not block customer editing', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      loadFixed: (_) async => throw StateError('fixed load failed'),
    );

    expect(find.text('고정 항목 조회 실패'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('사용자 항목'));

    expect(
      tester
          .widget<IconButton>(
            find.byKey(const Key('label-column-user-edit')),
          )
          .onPressed,
      isNotNull,
    );
    expect(find.text('사용자 A'), findsOneWidget);
  });

  testWidgets('initial candidate failures are shown sequentially', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1300, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpDialog(
      tester,
      loadFixed: (_) async => throw StateError('fixed load failed'),
      loadCustomer: (_) async => throw StateError('customer load failed'),
    );

    expect(find.text('고정 항목 조회 실패'), findsOneWidget);
    expect(find.text('사용자 항목 조회 실패'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pumpAndSettle();
    expect(find.text('사용자 항목 조회 실패'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pumpAndSettle();

    await _tapVisible(tester, find.text('사용자 항목'));
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const Key('label-column-user-edit')),
          )
          .onPressed,
      isNull,
    );
  });

  for (final saveFailure in [
    (
      title: '저장 완료',
      error: const LabelColumnSaveCommittedException('화면 갱신 실패'),
    ),
    (
      title: '저장 결과 확인 필요',
      error: const LabelColumnSaveCommittedException(
        '커밋 결과 불명확',
        outcomeUnknown: true,
      ),
    ),
  ]) {
    testWidgets('${saveFailure.title} 안내 후 재저장 없이 닫는다', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1300, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var saveCount = 0;
      var closed = false;
      await _pumpDialog(
        tester,
        onDialogSave: (_) async {
          saveCount += 1;
          throw saveFailure.error;
        },
        onClose: () => closed = true,
      );

      await tester.enterText(find.byKey(const Key('label-column-name')), '변경');
    await tester.pump();
      tester
          .widget<FilledButton>(
            find.byKey(const Key('label-column-property-apply')),
          )
          .onPressed!();
      await tester.pump();
      await _tapVisible(tester, find.byKey(const Key('label-column-main-save')));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '확인').last);
      await tester.pump();
      await tester.pump();

      expect(find.text(saveFailure.title), findsOneWidget);
      expect(saveCount, 1);
      expect(closed, isFalse);

      await tester.tap(find.widgetWithText(FilledButton, '확인').last);
      await tester.pump();
      await tester.pump();
      expect(saveCount, 1);
      expect(closed, isTrue);
    });
  }

  testWidgets('busy disables commands and 900x600 has no overflow', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final saveCompleter = Completer<void>();
    var closed = false;
    await _pumpDialog(
      tester,
      onSave: (_) => saveCompleter.future,
      onClose: () => closed = true,
    );
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byKey(const Key('label-column-name')), '변경');
    await tester.pump();
    tester
        .widget<FilledButton>(
          find.byKey(const Key('label-column-property-apply')),
        )
        .onPressed!();
    await tester.pump();
    await tester.tap(find.byKey(const Key('label-column-main-save')));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '확인').last);
    await tester.pump();

    expect(
      tester.widget<IconButton>(find.byKey(const Key('label-column-reorder'))).onPressed,
      isNull,
    );
    expect(
      tester.widget<OutlinedButton>(find.byKey(const Key('label-column-main-cancel'))).onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);

    saveCompleter.complete();
    await tester.pump();
    await tester.pump();
    expect(closed, isTrue);
  });
}
