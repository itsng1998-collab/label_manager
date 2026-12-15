import 'package:label_manager/core/barcode.dart';
import 'package:label_manager/features/label_column/domain/column.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';

typedef BarcodeCaptionScope = ({
  int customerId,
  int? brandId,
  int? labelSizeId,
});
typedef BarcodeCaptionValues = ({String oneD, String twoD});
typedef BarcodeCaptionLayers = ({
  BarcodeCaptionValues? labelSize,
  BarcodeCaptionValues? brand,
  BarcodeCaptionValues? customer,
});
typedef BarcodeCaptionChoice = ({String? text, BarcodeCaptionSource source});

const BarcodeCaptionValues emptyBarcodeCaptionValues = (oneD: '', twoD: '');
const BarcodeCaptionLayers emptyBarcodeCaptionLayers = (
  labelSize: null,
  brand: null,
  customer: null,
);
const maxBarcodeCaptionLength = 200;

enum BarcodeCaptionSource {
  individual('개별'),
  labelSize('라벨크기'),
  brand('브랜드'),
  customer('아이디(거래처)'),
  barcode('바코드 값');

  const BarcodeCaptionSource(this.label);
  final String label;
}

BarcodeCaptionLayers barcodeCaptionLayers(
  Map<BarcodeCaptionScope, BarcodeCaptionValues> settings,
  BarcodeCaptionScope scope, {
  bool includeSelf = true,
}) => (
  labelSize: includeSelf && scope.labelSizeId != null ? settings[scope] : null,
  brand: scope.brandId != null && (includeSelf || scope.labelSizeId != null)
      ? settings[(
          customerId: scope.customerId,
          brandId: scope.brandId,
          labelSizeId: null,
        )]
      : null,
  customer: includeSelf || scope.brandId != null
      ? settings[(
          customerId: scope.customerId,
          brandId: null,
          labelSizeId: null,
        )]
      : null,
);

BarcodeCaptionChoice resolveBarcodeCaption(
  BarcodeCaptionLayers layers, {
  required bool twoD,
  String individual = '',
}) {
  String? forDimension(BarcodeCaptionValues? values) =>
      twoD ? values?.twoD : values?.oneD;
  for (final (text, source) in [
    (individual, BarcodeCaptionSource.individual),
    (forDimension(layers.labelSize), BarcodeCaptionSource.labelSize),
    (forDimension(layers.brand), BarcodeCaptionSource.brand),
    (forDimension(layers.customer), BarcodeCaptionSource.customer),
  ]) {
    if (text != null && text.trim().isNotEmpty)
      return (text: text, source: source);
  }
  return (text: null, source: BarcodeCaptionSource.barcode);
}

bool barcodeCaptionIsTwoDFormat(String formatId) => switch (formatId) {
  'qrCode' || 'microQRCode' || 'dataMatrix' || 'aztec' => true,
  _ => false,
};

bool? barcodeCaptionDimension(TColumn column) =>
    switch (column.columnType.code) {
      TColumnType.TYPE_BARCODE => false,
      TColumnType.TYPE_QR_CODE when column.qrCodeCreateType.supportsQrCaption =>
        true,
      TColumnType.TYPE_GS1_BARCODE
          when gs1BarcodeFormats.containsKey(column.barcodeType) =>
        barcodeCaptionIsTwoDFormat(gs1BarcodeFormats[column.barcodeType]!),
      _ => null,
    };

String individualBarcodeCaption(TColumn column) =>
    switch (column.columnType.code) {
      TColumnType.TYPE_BARCODE => column.userDefineQRText,
      TColumnType.TYPE_QR_CODE
          when column.qrCodeCreateType ==
              QRCodeCreateType.QRCODE_TYPE_USER_DEFINE =>
        column.userDefineQRText,
      _ => '',
    };
