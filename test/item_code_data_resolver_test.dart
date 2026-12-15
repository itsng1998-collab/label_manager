import 'package:flutter_test/flutter_test.dart';
import 'package:label_manager/features/gs1/data/gs1_ai_dao.dart';
import 'package:label_manager/features/gs1/domain/gs1_ai_definition.dart';
import 'package:label_manager/core/barcode.dart';
import 'package:label_manager/features/label_column/domain/column.dart';
import 'package:label_manager/features/label_column/domain/barcode_caption_settings.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';
import 'package:label_manager/features/label_print/domain/item_code_data_resolver.dart';

void main() {
  test('caption priority is per dimension and limited to the selected customer', () {
    const scope = (customerId: 1, brandId: 2, labelSizeId: 3);
    final settings = <BarcodeCaptionScope, BarcodeCaptionValues>{
      scope: (oneD: '라벨', twoD: ' '),
      (customerId: 1, brandId: 2, labelSizeId: null): (oneD: '', twoD: '브랜드'),
      (customerId: 1, brandId: null, labelSizeId: null): (oneD: '거래처', twoD: ''),
      (customerId: 9, brandId: 2, labelSizeId: 3): (oneD: '다른 거래처', twoD: ''),
    };
    final layers = barcodeCaptionLayers(settings, scope);
    expect(resolveBarcodeCaption(layers, twoD: false, individual: '개별'),
      (text: '개별', source: BarcodeCaptionSource.individual));
    expect(resolveBarcodeCaption(layers, twoD: false),
      (text: '라벨', source: BarcodeCaptionSource.labelSize));
    expect(resolveBarcodeCaption(layers, twoD: true),
      (text: '브랜드', source: BarcodeCaptionSource.brand));
    expect(resolveBarcodeCaption(barcodeCaptionLayers(settings, scope, includeSelf: false),
      twoD: false), (text: '거래처', source: BarcodeCaptionSource.customer));
    expect(resolveBarcodeCaption(barcodeCaptionLayers(settings,
      (customerId: 2, brandId: 2, labelSizeId: 3)), twoD: false),
      (text: null, source: BarcodeCaptionSource.barcode));
  });

  test('basic QR inherits a caption without changing the scan value', () {
    final qr = _column(id: 1, keyword: 'QR', name: 'QR',
      type: TColumnType.TYPE_QR_CODE, text: '숨긴 개별값');
    final result = ItemCodeDataResolver(
      itemName: '품목',
      columns: [qr],
      columnValue: (_) => '원본',
      captionLayers: (labelSize: null, brand: (oneD: '1D', twoD: '브랜드 #ITEMNAME'), customer: null),
    ).resolve(qr);
    expect(result.data, '원본');
    expect(result.barcodeDisplayTextOverride, '브랜드 품목');
  });

  for (final format in [
    BarcodeType.QrCode,
    BarcodeType.MicroQrCode,
    BarcodeType.DataMatrix,
  ]) {
    for (final createType in [
      QRCodeCreateType.QRCODE_TYPE_USER_DEFINE,
      QRCodeCreateType.QRCODE_TYPE_NATRIUM,
    ]) {
      test(
        'empty QR configuration uses item data with warning for $format/$createType',
        () {
          final column = _column(
            id: 141679,
            keyword: '2DBARCODE',
            name: '2D 바코드',
            type: TColumnType.TYPE_QR_CODE,
            barcodeType: format,
            createType: createType,
          );
          final resolver = ItemCodeDataResolver(
            itemName: 'TEST1',
            columns: [column],
            columnValue: (_) => '001234567891',
          );
          final result = resolver.resolveObject('#2DBARCODE')!;
          expect(result.data, '001234567891');
          expect(result.error, isNull);
          expect(result.warning, contains('품목의 2D 바코드 값'));
          expect(resolver.resolveViewerData().single.data, result.data);
          expect(resolver.resolveViewerData().single.warning, result.warning);
          expect(result.barcodeFormatId, switch (format) {
            BarcodeType.QrCode => 'qrCode',
            BarcodeType.MicroQrCode => 'microQRCode',
            _ => 'dataMatrix',
          });
        },
      );
    }
  }

  test('QR raw-data fallback keeps an explicitly configured display text', () {
    final column = _column(
      id: 1,
      keyword: 'QR',
      name: 'QR',
      type: TColumnType.TYPE_QR_CODE,
      createType: QRCodeCreateType.QRCODE_TYPE_USER_DEFINE,
      text: '#품목',
    );
    final result = ItemCodeDataResolver(
      itemName: 'TEST1',
      columns: [column],
      columnValue: (_) => '1234567891',
    ).resolve(column);
    expect(result.data, '1234567891');
    expect(result.displayText, 'TEST1');
    final metadata = itemCodeBarcodeMetadata(
      {'itemCodeError': 'old error', 'barcodeGs1': true},
      result,
      preserveTemplateBarcodeFormat: false,
    );
    expect(metadata['itemCodeError'], isNull);
    expect(metadata['barcodeGs1'], isFalse);
    expect(metadata['itemCodeWarning'], result.warning);
    expect(metadata['barcodeDisplayText'], 'TEST1');
  });

  test('QR without a visible custom data field ignores stored templates', () {
    for (final mode in [
      QRCodeCreateType.QRCODE_TYPE_PLAIN_TEXT,
      QRCodeCreateType.BARCODE_TEXT_LINK,
    ]) {
      final column = _column(
        id: 1, keyword: 'QR', name: 'QR', type: TColumnType.TYPE_QR_CODE,
        createType: mode, data: 'IGNORED SCAN', text: 'IGNORED CAPTION',
      );
      final result = ItemCodeDataResolver(
        itemName: '', columns: [column], columnValue: (_) => '1234',
      ).resolve(column);
      expect((result.data, result.displayText), ('1234', '1234'));
    }
  });

  test(
    'configured whitespace QR payload is not replaced and clears stale warning',
    () {
      final column = _column(
        id: 1,
        keyword: 'QR',
        name: 'QR',
        type: TColumnType.TYPE_QR_CODE,
        createType: QRCodeCreateType.QRCODE_TYPE_USER_DEFINE,
        data: ' ',
      );
      final result = ItemCodeDataResolver(
        itemName: '',
        columns: [column],
        columnValue: (_) => '1234567891',
      ).resolve(column);
      expect(result.data, ' ');
      expect(result.warning, isNull);
      final metadata = itemCodeBarcodeMetadata(
        {'itemCodeWarning': 'old warning', 'itemCodeError': 'old error'},
        result,
        preserveTemplateBarcodeFormat: false,
      );
      expect(metadata.containsKey('itemCodeWarning'), isFalse);
      expect(metadata.containsKey('itemCodeError'), isFalse);
      expect(metadata['barcodeDisplayText'], '');
    },
  );

  test('empty QR configuration never claims to use missing item data', () {
    final column = _column(
      id: 1,
      keyword: 'QR',
      name: '2D 바코드',
      type: TColumnType.TYPE_QR_CODE,
      createType: QRCodeCreateType.QRCODE_TYPE_USER_DEFINE,
    );
    final result = ItemCodeDataResolver(
      itemName: '',
      columns: [column],
      columnValue: (_) => '',
    ).resolve(column);
    expect(result.error, isNotNull);
    expect(result.warning, isNull);
  });

  test(
    'configured QR templates and invalid sodium settings never fall back to raw item data',
    () {
      for (final column in [
        _column(
          id: 1,
          keyword: 'QR',
          name: 'QR',
          type: TColumnType.TYPE_QR_CODE,
          createType: QRCodeCreateType.QRCODE_TYPE_USER_DEFINE,
          data: '#EMPTY',
        ),
        _column(
          id: 1,
          keyword: 'QR',
          name: 'QR',
          type: TColumnType.TYPE_QR_CODE,
          createType: QRCodeCreateType.QRCODE_TYPE_NATRIUM,
          natrium: 'invalid',
        ),
      ]) {
        final result = ItemCodeDataResolver(
          itemName: '',
          columns: [
            column,
            _column(id: 2, keyword: 'EMPTY', name: '빈값'),
          ],
          columnValue: (id) => id == 1 ? '1234567891' : '',
        ).resolve(column);
        expect(result.data, isEmpty);
        expect(result.error, isNotNull);
        expect(result.warning, isNull);
      }
    },
  );

  test('barcode custom text supplies scan data and caption from the current item', () {
    final barcode = _column(
      id: 1, keyword: 'BARCODE', name: '바코드',
      type: TColumnType.TYPE_BARCODE,
      caption: '#TEXT1/#TEXT10/#ITEMNAME',
    );
    final columns = [
      barcode,
      _column(id: 2, keyword: 'TEXT1', name: '테스트1'),
      _column(id: 3, keyword: 'TEXT10', name: '테스트10'),
    ];
    var values = {1: '12345679123', 2: '2345', 3: '0010'};
    final resolver = ItemCodeDataResolver(
      itemName: 'TEST1', columns: columns,
      columnValue: (id) => values[id] ?? '',
    );
    final first = resolver.resolveObject('#BARCODE')!;
    expect(first.data, '2345/0010/TEST1');
    expect(first.displayText, '2345/0010/TEST1');
    final metadata = itemCodeBarcodeMetadata(
      {'rotation': 90, 'barcodeDisplayText': 'stale'},
      first, preserveTemplateBarcodeFormat: true,
    );
    expect(metadata['barcodeText'], '2345/0010/TEST1');
    expect(metadata['barcodeDisplayText'], '2345/0010/TEST1');
    expect(metadata['rotation'], 90);
    values = {1: '12345679123', 2: '', 3: '#TEXT1'};
    expect(resolver.resolve(barcode).data, '/#TEXT1/TEST1');
  });

  for (final raw in ['', '123']) {
    test('barcode scans the custom keyword value when raw BARCODE is "$raw"', () {
      final barcode = _column(
        id: 1, keyword: 'BARCODE', name: '바코드',
        type: TColumnType.TYPE_BARCODE, caption: '#TEST',
      );
      final result = ItemCodeDataResolver(
        itemName: '', columns: [
          barcode, _column(id: 2, keyword: 'TEST', name: '기본'),
        ],
        columnValue: (id) => id == 1 ? raw : '1238',
      ).resolve(barcode);

      expect(result.data, '1238');
      expect(result.displayText, '1238');
      expect(result.error, isNull);
    });
  }

  test('empty or invalid custom barcode data does not fall back to raw data', () {
    final barcode = _column(
      id: 1, keyword: 'BARCODE', name: '바코드',
      type: TColumnType.TYPE_BARCODE, barcodeType: BarcodeType.CodeEAN8,
      caption: '#TEST',
    );
    for (final (value, error) in [
      ('', '사용자 정의 text의 결과가 비어 있습니다'),
      (' ', '사용자 정의 text의 결과가 비어 있습니다'),
      ('ABC', 'ean8 형식으로 표시할 수 없습니다'),
    ]) {
      final result = ItemCodeDataResolver(
        itemName: '', columns: [
          barcode, _column(id: 2, keyword: 'TEST', name: '기본'),
        ],
        columnValue: (id) => id == 1 ? '1234567' : value,
      ).resolve(barcode);
      expect(result.data, value);
      expect(result.error, contains(error));
    }
  });

  test('barcode without custom text still reports missing raw data', () {
    final barcode = _column(
      id: 1, keyword: 'BARCODE', name: '바코드', type: TColumnType.TYPE_BARCODE,
    );
    final result = ItemCodeDataResolver(
      itemName: '', columns: [barcode], columnValue: (_) => '',
    ).resolve(barcode);
    expect(result.error, contains('스캔 원본값이 비어 있습니다'));
  });

  test('custom barcode supports checksum normalization without changing legacy links', () {
    for (final (template, expected) in [
      ('', '76543210'),
      ('#TEST', '12345670'),
    ]) {
      final barcode = _column(
        id: 1, keyword: 'BARCODE', name: '바코드',
        type: TColumnType.TYPE_BARCODE, barcodeType: BarcodeType.CodeEAN8,
        createType: QRCodeCreateType.BARCODE_TEXT_LINK,
        data: '7654321', caption: template,
      );
      final result = ItemCodeDataResolver(
        itemName: '', columns: [
          barcode, _column(id: 2, keyword: 'TEST', name: '기본'),
        ],
        columnValue: (id) => id == 1 ? '' : '1234567',
      ).resolve(barcode);
      expect(result.error, isNull);
      expect(result.data, expected);
    }
  });

  test('barcode template supports literals and token boundaries', () {
    final barcode = _column(
      id: 1, keyword: 'BARCODE', name: '바코드',
      type: TColumnType.TYPE_BARCODE,
      caption: 'LOT #TEXT1 #TEXT100',
    );
    final result = ItemCodeDataResolver(
      itemName: '', columns: [
        barcode, _column(id: 2, keyword: 'TEXT1', name: '테스트1'),
      ],
      columnValue: (id) => id == 1 ? '1234' : '0012',
    ).resolve(barcode);
    expect(result.data, 'LOT 0012 #TEXT100');
    expect(result.displayText, 'LOT 0012 #TEXT100');
  });
  test('1D caption template changes display text without changing scan data', () {
    for (final (scanTemplate, scanValue) in [('', '1234'), ('#SCAN', '5678')]) {
      final barcode = _column(
        id: 1, keyword: 'BARCODE', name: '바코드',
        type: TColumnType.TYPE_BARCODE,
        caption: scanTemplate, text: 'LOT #LOT',
      );
      final result = ItemCodeDataResolver(
        itemName: '품목',
        columns: [
          barcode,
          _column(id: 2, keyword: 'SCAN', name: '스캔값'),
          _column(id: 3, keyword: 'LOT', name: '로트'),
        ],
        columnValue: (id) => {1: '1234', 2: '5678', 3: '0012'}[id]!,
      ).resolveObject('#BARCODE')!;
      expect(result.data, scanValue);
      expect(result.displayText, 'LOT 0012');
      final metadata = itemCodeBarcodeMetadata(
        {}, result, preserveTemplateBarcodeFormat: false,
      );
      expect(metadata['barcodeText'], scanValue);
      expect(metadata['barcodeDisplayText'], 'LOT 0012');
    }
  });

  test('removing custom caption clears stale output override', () {
    final barcode = _column(
      id: 1, keyword: 'BARCODE', name: '바코드',
      type: TColumnType.TYPE_BARCODE, barcodeType: BarcodeType.CodeEAN8,
    );
    final result = ItemCodeDataResolver(
      itemName: '', columns: [barcode], columnValue: (_) => '1234567',
    ).resolve(barcode);
    final metadata = itemCodeBarcodeMetadata(
      {'barcodeDisplayText': 'old'}, result,
      preserveTemplateBarcodeFormat: false,
    );
    expect(metadata.containsKey('barcodeDisplayText'), isFalse);
    expect(metadata['barcodeText'], BarcodeDataHelper.ean8('1234567'));
  });
  group('[QR viewer][barcode/output preview]', () {
    test('maps GS1 AI database flags from string values', () {
      final definition = gs1AiDefinitionFromRow(const {
        'GS1_AI_CODE': '10',
        'GS1_AI_NAME': '로트 번호',
        'GS1_AI_CONTENT': '로트',
        'GS1_DATA_FORMAT': 'X..20',
        'GS1_DATA_FORMAT_TYPE': '1',
        'GS1_NEED_FNC1': '1',
      });

      expect(definition.code, '10');
      expect(definition.dataFormatType, 1);
      expect(definition.needsFnc1, isTrue);
    });

    test('resolves user-defined QR tokens from current row values', () {
      final columns = [
        _column(
          id: 1,
          keyword: 'QR',
          name: 'QR 데이터',
          type: TColumnType.TYPE_QR_CODE,
          barcodeType: BarcodeType.Code128,
          createType: QRCodeCreateType.QRCODE_TYPE_USER_DEFINE,
          data: '#품목/#CODE',
          text: '#ITEMNAME',
        ),
        _column(id: 2, keyword: 'CODE', name: '코드'),
      ];
      final resolver = ItemCodeDataResolver(
        itemName: '딸기잼',
        columns: columns,
        columnValue: (id) => {1: 'unused', 2: '00123'}[id] ?? '',
      );

      final result = resolver.resolveViewerData().single;
      expect(result.data, '딸기잼/00123');
      expect(result.displayText, '딸기잼');
      expect(result.barcodeFormatId, 'qrCode');
      expect(result.showText, isTrue);
    });

    test('resolves valid-date token with DATE_FORMAT_NONE calculation', () {
      final columns = [
        _column(
          id: 1,
          keyword: 'QR',
          name: 'QR 데이터',
          type: TColumnType.TYPE_QR_CODE,
          createType: QRCodeCreateType.QRCODE_TYPE_USER_DEFINE,
          data: '#유통기한',
        ),
        _column(
          id: 2,
          keyword: '제조일자',
          name: '제조일자',
          type: TColumnType.TYPE_MAKEDATE,
        ),
        _column(
          id: 3,
          keyword: '유통기한',
          name: '유통기한',
          type: TColumnType.TYPE_VALIDDATE,
        ),
      ];
      String value(int id) => {2: '20260711', 3: '3'}[id] ?? '';
      final resolver = ItemCodeDataResolver(
        itemName: '품목',
        columns: columns,
        columnValue: value,
        tokenColumnValue: (column) => itemCodeTokenColumnValue(
          column: column,
          columns: columns,
          columnValue: value,
          referenceAt: DateTime(2026, 1, 1),
        ),
      );

      expect(resolver.resolveViewerData().single.data, '20260714');
    });

    test('prefixes GS1 AI code when display is enabled', () {
      final hidden = _column(
        id: 1,
        keyword: 'GS1AI',
        name: 'GS1 AI',
        type: TColumnType.TYPE_GS1_AI,
        gs1Ai: '01',
      );
      final shown = _column(
        id: 1,
        keyword: 'GS1AI',
        name: 'GS1 AI',
        type: TColumnType.TYPE_GS1_AI,
        gs1Ai: '01',
        showGs1: true,
      );
      String value(int _) => '12341234123412';

      expect(
        itemCodeTokenColumnValue(
          column: hidden,
          columns: [hidden],
          columnValue: value,
          referenceAt: DateTime(2026),
        ),
        '12341234123412',
      );
      expect(
        itemCodeTokenColumnValue(
          column: shown,
          columns: [shown],
          columnValue: value,
          referenceAt: DateTime(2026),
        ),
        '(01)12341234123412',
      );
    });

    test('normalizes valid EAN-8 but never changes invalid data to CODE128', () {
      final column = _column(
        id: 1,
        keyword: 'BARCODE',
        name: '바코드',
        type: TColumnType.TYPE_BARCODE,
        barcodeType: BarcodeType.CodeEAN8,
      );
      var value = '1234567';
      final resolver = ItemCodeDataResolver(
        itemName: '품목',
        columns: [column],
        columnValue: (_) => value,
      );

      expect(resolver.resolve(column).data, BarcodeDataHelper.ean8(value));
      expect(resolver.resolve(column).barcodeFormatId, 'ean8');

      value = '123456';
      for (final preserve in [true, false]) {
        final invalid = resolver.resolve(column, preserveTemplateBarcodeFormat: preserve);
        expect(invalid.data, '123456');
        expect(invalid.barcodeFormatId, 'ean8');
        expect(invalid.warning, isNull);
        expect(invalid.error, isNotNull);
      }
    });

    test('preserves template format instead of applying fallback', () {
      final column = _column(
        id: 1,
        keyword: 'BARCODE',
        name: '바코드',
        type: TColumnType.TYPE_BARCODE,
      );
      final result =
          ItemCodeDataResolver(
            itemName: '품목',
            columns: [column],
            columnValue: (_) => '123456',
          ).resolve(
            column,
            templateFormatId: 'ean8',
            preserveTemplateBarcodeFormat: true,
          );

      expect(result.barcodeFormatId, 'ean8');
      expect(result.warning, isNull);
      expect(result.error, isNotNull);
    });

    test('updates barcode metadata while preserving template geometry', () {
      final column = _column(
        id: 1,
        keyword: 'BARCODE',
        name: '바코드',
        type: TColumnType.TYPE_BARCODE,
        barcodeType: BarcodeType.CodeEAN8,
      );
      final resolver = ItemCodeDataResolver(
        itemName: '품목',
        columns: [column],
        columnValue: (_) => '1234567',
      );
      final result = resolver.resolveObject('#BARCODE')!;
      final metadata = itemCodeBarcodeMetadata(
        const {
          'barcodeFormatId': 'code128',
          'barcodeModuleScale': 2,
          'rotation': 90,
        },
        result,
        preserveTemplateBarcodeFormat: false,
      );

      expect(metadata['barcodeText'], BarcodeDataHelper.ean8('1234567'));
      expect(metadata['barcodeFormatId'], 'ean8');
      expect(metadata['barcodeFormatLabel'], 'EAN-8');
      expect(metadata['barcodeShowText'], isTrue);
      expect(metadata['barcodeModuleScale'], 2);
      expect(metadata['rotation'], 90);

      final preserved = itemCodeBarcodeMetadata(
        metadata,
        result,
        preserveTemplateBarcodeFormat: true,
      );
      expect(preserved['barcodeFormatId'], 'ean8');
      expect(preserved['barcodeModuleScale'], 2);
    });

    test('builds legacy sodium URL from six serialized records', () {
      final columns = [
        _column(
          id: 1,
          keyword: 'QR',
          name: '나트륨 QR',
          type: TColumnType.TYPE_QR_CODE,
          barcodeType: BarcodeType.QrCode,
          createType: QRCodeCreateType.QRCODE_TYPE_NATRIUM,
          data: 'IGNORED SCAN', text: 'IGNORED CAPTION',
          natrium:
              '제품명-품목-/나트륨mg-NA-/제공량-AMOUNT-/비교표준값-AVG-/제조원-MAKER-/제품유형-TYPE-',
        ),
        _column(id: 2, keyword: 'NA', name: '나트륨'),
        _column(id: 3, keyword: 'AMOUNT', name: '제공량'),
        _column(id: 4, keyword: 'AVG', name: '비교값'),
        _column(id: 5, keyword: 'MAKER', name: '제조원'),
        _column(id: 6, keyword: 'TYPE', name: '유형'),
      ];
      final values = {2: '259', 3: '100 g', 4: '300', 5: 'A&B', 6: '면류'};
      final result = ItemCodeDataResolver(
        itemName: '매운 면',
        columns: columns,
        columnValue: (id) => values[id] ?? '',
        captionLayers: (labelSize: (oneD: '1D', twoD: '숨김'), brand: null, customer: null),
      ).resolveViewerData().single;

      expect(result.data, contains('i=%EB%A7%A4%EC%9A%B4%20%EB%A9%B4'));
      expect(result.data, contains('p=A%09B'));
      expect(result.data, contains('&n=259&t=100%20g&nn=86'));
      expect(result.showText, isFalse);
      expect(result.barcodeDisplayTextOverride, isNull);
      final metadata = itemCodeBarcodeMetadata(
        {'barcodeShowText': true, 'barcodeCaptionAlignment': 'right'},
        result, preserveTemplateBarcodeFormat: true,
      );
      expect(metadata['barcodeShowText'], isFalse);
      expect(metadata['barcodeCaptionAlignment'], 'center');
      expect(metadata['barcodeDisplayText'], isNull);
      expect(result.data, contains('it=%EB%A9%B4%EB%A5%98'));
      values[4] = '0';
      final zero = ItemCodeDataResolver(
        itemName: '매운 면', columns: columns,
        columnValue: (id) => values[id] ?? '',
      ).resolveViewerData().single;
      expect(Uri.parse(zero.data).queryParameters['nn'], '');
    });

    test('builds GS1 data in contain-column order with FNC1', () {
      final gs1 = _column(
        id: 10,
        keyword: 'GS1',
        name: 'GS1 바코드',
        type: TColumnType.TYPE_GS1_BARCODE,
        useGs1: true,
        containIds: const [2, 1, 3],
        showGs1: true,
      );
      final columns = [
        gs1,
        _column(id: 1, keyword: 'GTIN', name: '상품코드', gs1Ai: '01'),
        _column(id: 2, keyword: 'LOT', name: '로트', gs1Ai: '10'),
        _column(
          id: 3,
          keyword: 'DATE',
          name: '유통기한',
          gs1Ai: '3102',
          gs1FormatOption: 2,
        ),
      ];
      final resolver = ItemCodeDataResolver(
        itemName: '품목',
        columns: columns,
        columnValue: (id) => {1: '123', 2: 'LOT-A', 3: 'display-date'}[id] ?? '',
        tokenColumnValue: (column) => column.columnId == 3
            ? '250101'
            : {1: '123', 2: 'LOT-A'}[column.columnId] ?? '',
        gs1Definitions: const {
          '01': Gs1AiDefinition(
            code: '01',
            name: '',
            content: '',
            dataFormat: '',
            dataFormatType: 0,
            needsFnc1: false,
          ),
          '10': Gs1AiDefinition(
            code: '10',
            name: '',
            content: '',
            dataFormat: '',
            dataFormatType: 0,
            needsFnc1: true,
          ),
          '310': Gs1AiDefinition(
            code: '310',
            name: '',
            content: '',
            dataFormat: '',
            dataFormatType: 0,
            needsFnc1: false,
          ),
        },
      );

      final result = resolver.resolve(gs1);
      expect(result.error, isNull);
      final inheritedResolver = ItemCodeDataResolver(
        itemName: resolver.itemName, columns: columns,
        columnValue: resolver.columnValue, tokenColumnValue: resolver.tokenColumnValue,
        gs1Definitions: resolver.gs1Definitions,
        captionLayers: (labelSize: (oneD: '1D #ITEMNAME', twoD: '2D #ITEMNAME'),
          brand: null, customer: null),
      );
      for (final (format, expected) in [('code128', '1D 품목'), ('qrCode', '2D 품목'),
        ('dataMatrix', '2D 품목')]) {
        final inherited = inheritedResolver.resolve(gs1, templateFormatId: format);
        expect(inherited.data, result.data);
        expect(inherited.barcodeDisplayTextOverride, expected);
      }
      expect(result.data, '10LOT-A${String.fromCharCode(29)}011233102250101');
      expect(result.displayText, '(10)LOT-A(01)123(3102)250101');
    });

    for (final showCode in [true, false]) {
      test('SSCC uses raw 18 digits with display code $showCode and legacy GS1 disabled', () {
        final source = _column(
          id: 1, keyword: 'GS1AI', name: 'GS1AI',
          type: TColumnType.TYPE_GS1_AI, gs1Ai: '00', showGs1: showCode,
        );
        final gs1 = _column(
          id: 2, keyword: 'GS1BARCODE', name: 'GS1바코드',
          type: TColumnType.TYPE_GS1_BARCODE,
          containIds: const [1], useGs1: false,
        );
        final columns = [source, gs1];
        var value = '123412341234123412';
        final resolver = ItemCodeDataResolver(
          itemName: 'TEST', columns: columns, columnValue: (_) => value,
          tokenColumnValue: (column) => itemCodeTokenColumnValue(
            column: column, columns: columns, columnValue: (_) => value,
            referenceAt: DateTime(2026, 10, 26),
          ),
          gs1Definitions: const {
            '00': Gs1AiDefinition(
              code: '00', name: 'SSCC', content: '', dataFormat: '00+N18',
              dataFormatType: 0, needsFnc1: false,
            ),
          },
        );
        final result = resolver.resolveObject('#GS1BARCODE')!;
        expect(result.error, isNull);
        expect(result.data, '00$value');
        expect(result.displayText, '(00)$value');
        expect(itemCodeTokenColumnValue(
          column: source, columns: columns, columnValue: (_) => value,
          referenceAt: DateTime(2026, 10, 26),
        ), showCode ? '(00)$value' : value);
        for (final invalid in ['12341234123412341', '1234123412341234123', '(00)123412341234123412']) {
          value = invalid;
          expect(resolver.resolve(gs1).error, contains('GS1 AI 00 형식'));
        }
        for (final format in ['code39', 'microQRCode', 'code93', 'ean13',
          'ean8', 'itf', 'upca', 'aztec', 'codabar', 'upce']) {
          expect(resolver.resolve(gs1, templateFormatId: format).error, contains('지원하지 않습니다'));
        }
      });
    }

    test('reports missing GS1 AI definitions without fallback', () {
      final gs1 = _column(
        id: 10,
        keyword: 'GS1',
        name: 'GS1 바코드',
        type: TColumnType.TYPE_GS1_BARCODE,
        useGs1: true,
        containIds: const [1],
      );
      final result = ItemCodeDataResolver(
        itemName: '품목',
        columns: [
          gs1,
          _column(id: 1, keyword: 'LOT', name: '로트', gs1Ai: '10'),
        ],
        columnValue: (_) => 'A',
      ).resolve(gs1);

      expect(result.data, isEmpty);
      expect(result.warning, isNull);
      expect(result.error, contains('GS1 AI 10'));
    });

    test('reports GS1 source values outside the AI data format', () {
      final source = _column(id: 1, keyword: 'GTIN', name: 'GTIN', gs1Ai: '01');
      final gs1 = _column(
        id: 2,
        keyword: 'GS1',
        name: 'GS1',
        type: TColumnType.TYPE_GS1_BARCODE,
        useGs1: true,
        containIds: const [1],
      );
      final resolver = ItemCodeDataResolver(
        itemName: '품목',
        columns: [source, gs1],
        columnValue: (_) => '1234',
        gs1Definitions: const {
          '01': Gs1AiDefinition(
            code: '01',
            name: 'GTIN',
            content: '',
            dataFormat: '01+N14',
            dataFormatType: 0,
            needsFnc1: false,
          ),
        },
      );

      expect(resolver.resolve(gs1).error, contains('GS1 AI 01 형식'));
    });
  });
}

ItemCodeColumnSpec _column({
  required int id,
  required String keyword,
  required String name,
  int type = TColumnType.TYPE_BASE,
  BarcodeType barcodeType = BarcodeType.Code128,
  QRCodeCreateType createType = QRCodeCreateType.QRCODE_TYPE_PLAIN_TEXT,
  String data = '',
  String text = '',
  String natrium = '',
  String gs1Ai = '',
  int gs1FormatOption = -1,
  bool useGs1 = false,
  List<int> containIds = const [],
  bool showGs1 = false,
  String caption = '',
}) => ItemCodeColumnSpec(
  columnId: id,
  keyword: keyword,
  columnName: name,
  typeCode: type,
  barcodeType: barcodeType,
  createType: createType,
  userDefineData: data,
  userDefineText: text,
  natriumJoinString: natrium,
  showBarcodeText: true,
  showQrText: true,
  gs1Ai: gs1Ai,
  gs1FormatOption: gs1FormatOption,
  useGs1Code: useGs1,
  containColumnIds: containIds,
  showGs1Code: showGs1,
  barcodeTextTemplate: caption,
);
