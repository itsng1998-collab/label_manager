import 'package:label_manager/features/label_column/domain/column.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';
import 'package:label_manager/features/label_column/domain/label_column_edit.dart';

enum LabelColumnDisplayMode {
  visible(0, '보임'),
  readOnly(1, '읽기 전용'),
  hidden(2, '숨김');

  const LabelColumnDisplayMode(this.code, this.label);
  final int code;
  final String label;
}

enum LabelColumnDisplayField {
  title('제목'),
  visible('표시'),
  missingKeywordCheck('누락 키워드 검사'),
  autoIncrement('자동 증가'),
  searchPrint('검색 출력'),
  customText('사용자 정의 text'),
  dateRange('날짜 범위 사용'),
  barcodeType('바코드 종류'),
  checkDigit('체크디지트 사용'),
  barcodeNumber('번호 표시'),
  timeBarcode('타임바코드'),
  caption('하단 text'),
  qrCreation('생성 방식'),
  qrData('사용자 정의 data'),
  sodium('나트륨 조합'),
  qrCaptionVisible('하단 text 표시'),
  qrAlignment('정렬'),
  qrFont('텍스트 글꼴'),
  qrFontSize('텍스트 크기'),
  gs1Ai('AI code'),
  gs1Format('Format option'),
  gs1ShowCode('GS1 code 표시'),
  gs1Contents('포함 항목');

  const LabelColumnDisplayField(this.label);
  final String label;

  String defaultHint(TColumn column) {
    String toggle(bool value) => value ? '켜짐' : '꺼짐';
    String text(String value) => value.isEmpty ? '비어 있음' : value;
    return switch (this) {
      title => text(column.title),
      visible => toggle(column.visible),
      missingKeywordCheck => toggle(column.useMissingKeywordCheck),
      autoIncrement =>
        '${toggle(column.autoInc)} (단위 ${column.autoIncSize}, '
            '자동 저장 ${toggle(column.autoIncSave)}, 자릿수 ${column.autoIncRange}, '
            '빈자리 0 제거 ${toggle(column.autoIncZeroDel)}, '
            '즉시 저장 ${toggle(column.autoIncUpdate)})',
      searchPrint => toggle(column.searchPrint),
      customText => text(column.userDefineBarcodeText),
      dateRange => toggle(column.useDateRange),
      barcodeType => column.barcodeType.dbName,
      checkDigit => toggle(column.useBarcodeCheckDigit),
      barcodeNumber => toggle(column.showBarcodeNum),
      timeBarcode => labelColumnTimeBarcodeOptions[column.timeBarcodeType]!,
      caption => text(column.userDefineQRText),
      qrCreation => labelColumnQrCreateTypeLabels[column.qrCodeCreateType]!,
      qrData => text(column.userDefineQRData),
      sodium => text(column.natriumJoinString),
      qrCaptionVisible => toggle(column.showQRCodeText),
      qrAlignment => column.qrTextAlignment.label,
      qrFont => column.qrTextFontName.isEmpty ? '기본 글꼴' : column.qrTextFontName,
      qrFontSize => '${column.qrTextFontSize}',
      gs1Ai => column.gs1ai,
      gs1Format => column.formatOption < 0 ? '해당 없음' : '${column.formatOption}',
      gs1ShowCode => toggle(column.showGS1Code),
      gs1Contents => text(column.containColumns),
    };
  }
}

typedef LabelColumnDisplayKey = ({int type, LabelColumnDisplayField field});
typedef LabelColumnDisplaySettings =
    Map<LabelColumnDisplayKey, LabelColumnDisplayMode>;

const labelColumnDisplayTypeNames = {
  TColumnType.TYPE_BASE: '기본',
  TColumnType.TYPE_VALIDDATE: '소비기한',
  TColumnType.TYPE_VALIDTIME: '소비시한',
  TColumnType.TYPE_BARCODE: '1D 바코드',
  TColumnType.TYPE_IMAGE: '이미지',
  TColumnType.TYPE_FIX: '고정',
  TColumnType.TYPE_MAKEDATE: '제조일자',
  TColumnType.TYPE_MAKETIME: '제조시한',
  TColumnType.TYPE_NUT: '영양성분',
  TColumnType.TYPE_QR_CODE: '2D 바코드',
  TColumnType.TYPE_PRINTCOUNT: '매수',
  TColumnType.TYPE_GS1_AI: 'GS1 AI',
  TColumnType.TYPE_GS1_BARCODE: 'GS1 바코드',
};

typedef _Field = LabelColumnDisplayField;

List<LabelColumnDisplayField> labelColumnDisplayFields(int type) => [
  _Field.title,
  _Field.visible,
  _Field.missingKeywordCheck,
  ...switch (type) {
    TColumnType.TYPE_BASE ||
    TColumnType.TYPE_FIX ||
    TColumnType.TYPE_NUT ||
    TColumnType.TYPE_PRINTCOUNT => const [
      _Field.autoIncrement,
      _Field.searchPrint,
      _Field.customText,
    ],
    TColumnType.TYPE_VALIDDATE ||
    TColumnType.TYPE_MAKEDATE => const [_Field.autoIncrement, _Field.dateRange],
    TColumnType.TYPE_VALIDTIME ||
    TColumnType.TYPE_MAKETIME => const [_Field.autoIncrement],
    TColumnType.TYPE_BARCODE => const [
      _Field.barcodeType,
      _Field.checkDigit,
      _Field.barcodeNumber,
      _Field.timeBarcode,
      _Field.autoIncrement,
      _Field.customText,
      _Field.caption,
    ],
    TColumnType.TYPE_QR_CODE => const [
      _Field.barcodeType,
      _Field.qrCreation,
      _Field.qrData,
      _Field.caption,
      _Field.sodium,
      _Field.qrCaptionVisible,
      _Field.qrAlignment,
      _Field.qrFont,
      _Field.qrFontSize,
      _Field.autoIncrement,
    ],
    TColumnType.TYPE_GS1_AI => const [
      _Field.gs1Ai,
      _Field.gs1Format,
      _Field.gs1ShowCode,
    ],
    TColumnType.TYPE_GS1_BARCODE => const [
      _Field.barcodeType,
      _Field.gs1Contents,
    ],
    _ => const <LabelColumnDisplayField>[],
  },
];
