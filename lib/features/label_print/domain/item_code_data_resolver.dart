import 'package:flutter/foundation.dart';
import 'package:label_manager/features/gs1/domain/gs1_ai_definition.dart';
import 'package:label_manager/core/barcode.dart';
import 'package:label_manager/features/label_column/domain/column.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';
import 'package:label_manager/features/label_column/domain/column_text_template.dart';

@immutable
class ItemCodeColumnSpec {
  const ItemCodeColumnSpec({
    required this.columnId,
    required this.keyword,
    required this.columnName,
    required this.typeCode,
    required this.barcodeType,
    required this.createType,
    required this.userDefineData,
    required this.userDefineText,
    required this.natriumJoinString,
    required this.showBarcodeText,
    required this.showQrText,
    this.gs1Ai = '',
    this.gs1FormatOption = -1,
    this.useGs1Code = false,
    this.containColumnIds = const [],
    this.showGs1Code = false,
    this.barcodeTextTemplate = '',
    this.qrTextAlignment = QRTextAlignment.ALIGN_CENTER,
  });

  factory ItemCodeColumnSpec.fromColumn(TColumn column) => ItemCodeColumnSpec(
    columnId: column.columnId,
    keyword: column.keyword,
    columnName: column.columnName,
    typeCode: column.columnType.code,
    barcodeType: column.barcodeType,
    createType: column.qrCodeCreateType,
    userDefineData: column.userDefineQRData,
    userDefineText: column.userDefineQRText,
    natriumJoinString: column.natriumJoinString,
    showBarcodeText: column.showBarcodeNum,
    showQrText: column.showQRCodeText,
    gs1Ai: column.gs1ai,
    gs1FormatOption: column.formatOption,
    useGs1Code:
        column.columnType.code == TColumnType.TYPE_GS1_BARCODE ||
        column.useGS1Code,
    containColumnIds: _parseColumnIds(column.containColumns),
    showGs1Code: column.showGS1Code,
    barcodeTextTemplate: column.userDefineBarcodeText,
    qrTextAlignment: column.qrTextAlignment,
  );

  final int columnId;
  final String keyword;
  final String columnName;
  final int typeCode;
  final BarcodeType barcodeType;
  final QRCodeCreateType createType;
  final String userDefineData;
  final String userDefineText;
  final String natriumJoinString;
  final bool showBarcodeText;
  final bool showQrText;
  final String gs1Ai;
  final int gs1FormatOption;
  final bool useGs1Code;
  final List<int> containColumnIds;
  final bool showGs1Code;
  final String barcodeTextTemplate;
  final QRTextAlignment qrTextAlignment;

  bool get supportsQrCaption => createType.supportsQrCaption;

  bool get hasBarcodeTextTemplate =>
      typeCode == TColumnType.TYPE_BARCODE && barcodeTextTemplate.isNotEmpty;

  bool get hasBarcodeCaptionTemplate =>
      typeCode == TColumnType.TYPE_BARCODE && userDefineText.trim().isNotEmpty;
}

@immutable
class ItemCodeDataResult {
  const ItemCodeDataResult({
    required this.column,
    required this.data,
    required this.displayText,
    required this.barcodeFormatId,
    required this.barcodeFormatLabel,
    required this.showText,
    this.warning,
    this.error,
  });

  final ItemCodeColumnSpec column;
  final String data;
  final String displayText;
  final String barcodeFormatId;
  final String barcodeFormatLabel;
  final bool showText;
  final String? warning;
  final String? error;

  String? get barcodeDisplayTextOverride => switch (column.typeCode) {
    TColumnType.TYPE_BARCODE
        when column.hasBarcodeTextTemplate || column.hasBarcodeCaptionTemplate =>
      displayText,
    TColumnType.TYPE_GS1_BARCODE => displayText,
    TColumnType.TYPE_QR_CODE
        when column.createType == QRCodeCreateType.QRCODE_TYPE_USER_DEFINE =>
      displayText,
    _ => null,
  };
}

String itemCodeTokenColumnValue({
  required ItemCodeColumnSpec column,
  required List<ItemCodeColumnSpec> columns,
  required String Function(int columnId) columnValue,
  required DateTime referenceAt,
}) {
  final raw = columnValue(column.columnId);
  if (column.typeCode == TColumnType.TYPE_GS1_AI &&
      column.showGs1Code &&
      column.gs1Ai.isNotEmpty) {
    return '(${column.gs1Ai})$raw';
  }
  if (column.typeCode != TColumnType.TYPE_VALIDDATE) return raw;
  final offset = int.tryParse(raw.trim());
  if (offset == null) return raw;

  final current = referenceAt;
  var baseDate = DateTime(current.year, current.month, current.day);
  for (final candidate in columns) {
    if (candidate.typeCode != TColumnType.TYPE_MAKEDATE) continue;
    final value = columnValue(candidate.columnId).trim();
    if (!RegExp(r'^\d{8}$').hasMatch(value)) break;
    final year = int.parse(value.substring(0, 4));
    final month = int.parse(value.substring(4, 6));
    final day = int.parse(value.substring(6, 8));
    final parsed = DateTime(year, month, day);
    if (parsed.year == year && parsed.month == month && parsed.day == day) {
      baseDate = parsed;
    }
    break;
  }
  final validDate = baseDate.add(Duration(days: offset));
  return '${validDate.year.toString().padLeft(4, '0')}'
      '${validDate.month.toString().padLeft(2, '0')}'
      '${validDate.day.toString().padLeft(2, '0')}';
}

class ItemCodeDataResolver {
  const ItemCodeDataResolver({
    required this.itemName,
    required this.columns,
    required this.columnValue,
    this.tokenColumnValue,
    this.gs1Definitions = const {},
  });

  final String itemName;
  final List<ItemCodeColumnSpec> columns;
  final String Function(int columnId) columnValue;

  /// Allows callers to supply DATE_FORMAT_NONE values for date-like tokens.
  final String Function(ItemCodeColumnSpec column)? tokenColumnValue;
  final Map<String, Gs1AiDefinition> gs1Definitions;

  List<ItemCodeDataResult> resolveViewerData() => [
    for (final column in columns)
      if (_isViewerColumn(column)) resolve(column),
  ];

  ItemCodeDataResult? resolveObject(
    String objectId, {
    String? templateFormatId,
    bool preserveTemplateBarcodeFormat = true,
  }) {
    final normalized = objectId.trim().toLowerCase();
    for (final column in columns) {
      if (!_isBarcodeColumn(column)) continue;
      final keyword = column.keyword.trim();
      final candidate = (keyword.startsWith('#') ? keyword : '#$keyword')
          .toLowerCase();
      if (candidate != normalized) continue;
      return resolve(
        column,
        templateFormatId: templateFormatId,
        preserveTemplateBarcodeFormat: preserveTemplateBarcodeFormat,
      );
    }
    return null;
  }

  ItemCodeDataResult resolve(
    ItemCodeColumnSpec column, {
    String? templateFormatId,
    bool preserveTemplateBarcodeFormat = true,
  }) {
    if (column.typeCode == TColumnType.TYPE_GS1_BARCODE) {
      return _resolveGs1(column, templateFormatId: templateFormatId);
    }
    final missingConfiguration = _missingQrConfiguration(column);
    final raw = missingConfiguration == null
        ? ''
        : columnValue(column.columnId);
    final payload = missingConfiguration == null
        ? _payload(column)
        : (
            data: raw,
            text:
                column.createType == QRCodeCreateType.QRCODE_TYPE_USER_DEFINE &&
                    column.userDefineText.isNotEmpty
                ? _replaceTokens(column.userDefineText)
                : raw,
          );
    final sourceWarning = missingConfiguration != null && raw.isNotEmpty
        ? '${column.columnName}의 $missingConfiguration이 비어 있어 품목의 2D 바코드 값을 사용합니다. 항목 편집의 생성 방식을 확인하세요.'
        : null;
    final sourceError = missingConfiguration != null && raw.isEmpty
        ? '${column.columnName}의 $missingConfiguration과 품목의 2D 바코드 값이 모두 비어 있습니다.'
        : null;
    final requestedFormat = templateFormatId?.isNotEmpty == true
        ? templateFormatId!
        : _formatId(column);
    final emptyBarcodeTemplate =
        column.hasBarcodeTextTemplate && payload.data.trim().isEmpty;
    final normalized = emptyBarcodeTemplate
        ? null
        : _normalize(requestedFormat, payload.data);
    if (normalized != null) {
      return _result(
        column,
        data: normalized,
        displayText: payload.text,
        formatId: requestedFormat,
        warning: sourceWarning,
      );
    }
    final String error;
    if (emptyBarcodeTemplate) {
      error = '${column.columnName}: 사용자 정의 text의 결과가 비어 있습니다. '
          '참조한 품목 값을 확인하세요.';
    } else if (column.typeCode == TColumnType.TYPE_BARCODE &&
        column.createType == QRCodeCreateType.QRCODE_TYPE_PLAIN_TEXT &&
        payload.data.isEmpty) {
      error = '${column.columnName}의 스캔 원본값이 비어 있습니다. '
          '품목의 바코드 값을 입력하세요.';
    } else {
      error = sourceError ??
          '${column.columnName} 데이터를 $requestedFormat 형식으로 표시할 수 없습니다.';
    }
    return _result(
      column,
      data: payload.data,
      displayText: payload.text,
      formatId: requestedFormat,
      warning: sourceWarning,
      error: error,
    );
  }

  ItemCodeDataResult _resolveGs1(
    ItemCodeColumnSpec column, {
    String? templateFormatId,
  }) {
    final formatId = templateFormatId?.isNotEmpty == true
        ? templateFormatId!
        : _formatId(column);
    if (!gs1BarcodeFormats.values.contains(formatId)) {
      return _result(
        column,
        data: '',
        displayText: '',
        formatId: formatId,
        error: '${column.columnName}의 $formatId 형식은 GS1 바코드에서 지원하지 않습니다.',
      );
    }
    if (column.containColumnIds.isEmpty) {
      return _result(
        column,
        data: '',
        displayText: '',
        formatId: formatId,
        error: '${column.columnName}의 GS1 포함 컬럼 설정이 없습니다.',
      );
    }

    final parts = <String>[];
    final displayParts = <String>[];
    for (var index = 0; index < column.containColumnIds.length; index++) {
      final source = _columnById(column.containColumnIds[index]);
      if (source == null || source.gs1Ai.isEmpty) {
        return _result(
          column,
          data: '',
          displayText: '',
          formatId: formatId,
          error: '${column.columnName}의 GS1 포함 컬럼 정보를 찾을 수 없습니다.',
        );
      }
      if (source.gs1FormatOption != -1 && source.gs1Ai.length < 2) {
        return _result(
          column,
          data: '',
          displayText: '',
          formatId: formatId,
          error: '${source.columnName}의 GS1 AI 설정이 올바르지 않습니다.',
        );
      }
      final definitionCode = source.gs1FormatOption == -1
          ? source.gs1Ai
          : source.gs1Ai.substring(0, source.gs1Ai.length - 1);
      final definition = gs1Definitions[definitionCode];
      if (definition == null) {
        return _result(
          column,
          data: '',
          displayText: '',
          formatId: formatId,
          error: 'GS1 AI $definitionCode 정의를 찾을 수 없습니다.',
        );
      }
      final sourceValue = source.typeCode == TColumnType.TYPE_GS1_AI
          ? columnValue(source.columnId)
          : tokenColumnValue?.call(source) ?? columnValue(source.columnId);
      if (!definition.accepts(sourceValue)) {
        return _result(
          column,
          data: '',
          displayText: '',
          formatId: formatId,
          error: '${source.columnName} 값이 GS1 AI ${source.gs1Ai} 형식과 맞지 않습니다.',
        );
      }
      parts
        ..add(source.gs1Ai)
        ..add(sourceValue);
      displayParts.add('(${source.gs1Ai})$sourceValue');
      if (definition.needsFnc1 && index < column.containColumnIds.length - 1) {
        parts.add(String.fromCharCode(29));
      }
    }
    final data = parts.join();
    return _result(
      column,
      data: data,
      displayText: displayParts.join(),
      formatId: formatId,
    );
  }

  ItemCodeColumnSpec? _columnById(int columnId) {
    for (final column in columns) {
      if (column.columnId == columnId) return column;
    }
    return null;
  }

  ItemCodeDataResult _result(
    ItemCodeColumnSpec column, {
    required String data,
    required String displayText,
    required String formatId,
    String? warning,
    String? error,
  }) => ItemCodeDataResult(
    column: column,
    data: data,
    displayText: column.hasBarcodeCaptionTemplate
        ? _replaceTokens(column.userDefineText)
        : displayText,
    barcodeFormatId: formatId,
    barcodeFormatLabel: _formatLabel(formatId),
    showText: _isQrColumn(column)
        ? column.supportsQrCaption && column.showQrText
        : column.showBarcodeText,
    warning: warning,
    error: error,
  );

  String? _missingQrConfiguration(ItemCodeColumnSpec column) {
    if (!_isQrColumn(column)) return null;
    return switch (column.createType) {
      QRCodeCreateType.QRCODE_TYPE_USER_DEFINE
          when column.userDefineData.isEmpty =>
        '사용자 정의 QR data 설정',
      QRCodeCreateType.QRCODE_TYPE_NATRIUM
          when column.natriumJoinString.isEmpty =>
        '나트륨 조합 설정',
      _ => null,
    };
  }

  ({String data, String text}) _payload(ItemCodeColumnSpec column) {
    if (column.hasBarcodeTextTemplate) {
      final text = _replaceTokens(column.barcodeTextTemplate);
      return (data: text, text: text);
    }
    final raw = columnValue(column.columnId);
    return switch (column.createType) {
      QRCodeCreateType.QRCODE_TYPE_USER_DEFINE => (
        data: _replaceTokens(column.userDefineData),
        text: _replaceTokens(column.userDefineText),
      ),
      QRCodeCreateType.QRCODE_TYPE_NATRIUM => (
        data: _natriumUrl(column.natriumJoinString),
        text: _natriumUrl(column.natriumJoinString),
      ),
      QRCodeCreateType.BARCODE_TEXT_LINK when !_isQrColumn(column) => (
        data: _replaceTokens(column.userDefineData),
        text: _replaceTokens(column.userDefineData),
      ),
      QRCodeCreateType.BARCODE_TEXT_LINK ||
      QRCodeCreateType.QRCODE_TYPE_PLAIN_TEXT => (data: raw, text: raw),
    };
  }

  String _replaceTokens(String template) {
    return replaceLabelColumnTextTokens(template, {
      for (final column in columns)
        if (column.keyword.trim().isNotEmpty)
          column.keyword:
              tokenColumnValue?.call(column) ?? columnValue(column.columnId),
      '품목': itemName,
      'ITEMNAME': itemName,
    });
  }

  String _natriumUrl(String serialized) {
    final records = serialized.split('/');
    if (records.length == 7 && records.last.isEmpty) records.removeLast();
    if (records.length != 6) return '';
    final values = <String>[];
    for (final record in records) {
      final separator = record.indexOf('-');
      if (separator <= 0) return '';
      final keyword = record
          .substring(separator + 1)
          .replaceFirst(RegExp(r'-$'), '');
      values.add(
        keyword == '품목' || keyword == '#품목'
            ? itemName
            : _valueForKeyword(keyword),
      );
    }
    final sodium = int.tryParse(values[1]) ?? 0;
    final comparison = int.tryParse(values[3]) ?? 0;
    final rate = comparison == 0
        ? ''
        : '${(sodium / comparison * 100).truncate()}';
    return 'http://www.itsng.co.kr/na3.php'
        '?i=${_legacyUriValue(values[0])}'
        '&p=${_legacyUriValue(values[4])}'
        '&n=$sodium'
        '&t=${_legacyUriValue(values[2])}'
        '&nn=$rate'
        '&it=${Uri.encodeComponent(values[5])}';
  }

  String _valueForKeyword(String keyword) {
    final normalized = keyword.startsWith('#') ? keyword.substring(1) : keyword;
    for (final column in columns) {
      final columnKeyword = column.keyword.startsWith('#')
          ? column.keyword.substring(1)
          : column.keyword;
      if (columnKeyword == normalized) {
        return tokenColumnValue?.call(column) ?? columnValue(column.columnId);
      }
    }
    return '';
  }
}

Map<String, Object?> itemCodeBarcodeMetadata(
  Map<String, Object?> current,
  ItemCodeDataResult result, {
  required bool preserveTemplateBarcodeFormat,
}) {
  final next = Map<String, Object?>.from(current)
    ..['preserveTemplateBarcodeFormat'] = true
    ..['barcodeGs1'] = result.column.typeCode == TColumnType.TYPE_GS1_BARCODE
    ..['barcodeText'] = result.data;
  final caption = result.barcodeDisplayTextOverride;
  if (caption != null) {
    next['barcodeDisplayText'] = caption;
  } else {
    next.remove('barcodeDisplayText');
  }
  if (_isQrColumn(result.column)) {
    next['barcodeCaptionAlignment'] =
        next['barcodeCaptionAlignmentOverride'] ??
        (result.column.supportsQrCaption
            ? result.column.qrTextAlignment.textAlign.name
            : 'center');
    if (!result.column.supportsQrCaption) next['barcodeShowText'] = false;
  }
  if (!preserveTemplateBarcodeFormat) {
    next
      ..['barcodeFormatId'] = result.barcodeFormatId
      ..['barcodeFormatLabel'] = result.barcodeFormatLabel
      ..['barcodeShowText'] = result.showText;
  }
  next
    ..remove('itemCodeWarning')
    ..remove('itemCodeError');
  if (result.warning != null) next['itemCodeWarning'] = result.warning;
  if (result.error != null) next['itemCodeError'] = result.error;
  return next;
}

bool _isViewerColumn(ItemCodeColumnSpec column) =>
    column.typeCode == TColumnType.TYPE_QR_CODE ||
    (column.typeCode == TColumnType.TYPE_BASE &&
        column.createType == QRCodeCreateType.QRCODE_TYPE_USER_DEFINE) ||
    (column.typeCode == TColumnType.TYPE_BARCODE &&
        column.createType == QRCodeCreateType.BARCODE_TEXT_LINK);

bool _isBarcodeColumn(ItemCodeColumnSpec column) =>
    column.typeCode == TColumnType.TYPE_BARCODE ||
    column.typeCode == TColumnType.TYPE_QR_CODE ||
    column.typeCode == TColumnType.TYPE_GS1_BARCODE;

bool _isQrColumn(ItemCodeColumnSpec column) =>
    column.typeCode == TColumnType.TYPE_QR_CODE;

String _formatId(ItemCodeColumnSpec column) {
  if (_isQrColumn(column) &&
      column.barcodeType != BarcodeType.QrCode &&
      column.barcodeType != BarcodeType.MicroQrCode &&
      column.barcodeType != BarcodeType.DataMatrix) {
    return 'qrCode';
  }
  return switch (column.barcodeType) {
    BarcodeType.CodeEAN13 => 'ean13',
    BarcodeType.Code128 => 'code128',
    BarcodeType.Itf => 'itf',
    BarcodeType.DataMatrix => 'dataMatrix',
    BarcodeType.Code39 => 'code39',
    BarcodeType.QrCode => 'qrCode',
    BarcodeType.MicroQrCode => 'microQRCode',
    BarcodeType.UpcA => 'upca',
    BarcodeType.Code93 => 'code93',
    BarcodeType.CodeEAN8 => 'ean8',
  };
}

String? _normalize(String formatId, String raw) {
  if (raw.isEmpty) return null;
  final type = switch (formatId) {
    'ean13' => BarcodeType.CodeEAN13,
    'ean8' => BarcodeType.CodeEAN8,
    'upca' => BarcodeType.UpcA,
    'itf' => BarcodeType.Itf,
    _ => null,
  };
  return type == null
      ? raw
      : BarcodeDataHelper.normalizeMeaningPreservingForPrint(type, raw);
}

String _formatLabel(String formatId) => switch (formatId) {
  'ean13' => 'EAN-13',
  'ean8' => 'EAN-8',
  'upca' => 'UPC-A',
  'itf' => 'ITF',
  'dataMatrix' => 'Data Matrix',
  'qrCode' => 'QR Code',
  'microQRCode' => 'Micro QR Code',
  'code39' => 'Code 39',
  'code93' => 'Code 93',
  _ => 'Code 128',
};

String _legacyUriValue(String value) =>
    Uri.encodeComponent(value).replaceAll('%26', '%09');

List<int> _parseColumnIds(String value) => [
  for (final token in value.split('|')) ?int.tryParse(token.trim()),
];
