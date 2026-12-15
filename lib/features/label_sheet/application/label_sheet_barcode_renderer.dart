import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_zxing/flutter_zxing.dart' as zxing;
import 'package:fortune_sheet/fortune_sheet.dart';
import 'package:image/image.dart' as imglib;
import 'package:label_manager/core/barcode.dart';
import 'package:zxing_lib/common.dart' as gs1;
import 'package:zxing_lib/zxing.dart' as gs1;

const Map<String, int> _labelSheetBarcodeFormatValues = {
  'qrCode': zxing.Format.qrCode,
  'microQRCode': zxing.Format.microQRCode,
  'dataMatrix': zxing.Format.dataMatrix,
  'aztec': zxing.Format.aztec,
  'codabar': zxing.Format.codabar,
  'code39': zxing.Format.code39,
  'code93': zxing.Format.code93,
  'code128': zxing.Format.code128,
  'ean8': zxing.Format.ean8,
  'ean13': zxing.Format.ean13,
  'itf': zxing.Format.itf,
  'upca': zxing.Format.upca,
  'upce': zxing.Format.upce,
};

const Set<String> _labelSheetLinearBarcodeFormatIds = {
  'codabar',
  'code39',
  'code93',
  'code128',
  'ean8',
  'ean13',
  'itf',
  'upca',
  'upce',
};

final List<FortuneBarcodeFormatOption> labelSheetBarcodeFormats = [
  for (final entry in _labelSheetBarcodeFormatValues.entries)
    FortuneBarcodeFormatOption(
      id: entry.key,
      label: entry.value.name,
      ratio: entry.value.ratio,
    ),
];

({int width, int height}) labelSheetBarcodeOutputSize(
  FortuneBarcodeRequest request,
) {
  final geometry = _labelSheetBarcodeGeometry(request);
  return (width: geometry.width, height: geometry.height);
}

Future<FortuneBarcodeRenderResult?> labelSheetBarcodeRenderer(
  FortuneBarcodeRequest request, {
  zxing.Encode Function({
    required String contents,
    required zxing.EncodeParams params,
  })?
  encoder,
}) async {
  if (request.isGs1 && !gs1BarcodeFormats.values.contains(request.formatId)) {
    throw ArgumentError('GS1 바코드는 CODE128, QRCode, DataMatrix만 지원합니다.');
  }
  final format = _labelSheetBarcodeFormatValues[request.formatId];
  if (format == null) {
    return null;
  }
  final geometry = _labelSheetBarcodeGeometry(request);
  final width = geometry.width;
  final height = geometry.height;
  final bodyHeight = geometry.bodyHeight;
  final drawableWidth = geometry.drawableWidth;
  final sourceWidth = labelSheetBarcodeEncodeWidth(request);
  final sourceHeight = labelSheetBarcodeEncodeHeight(request);
  fortuneSheetDebugLog(
    'label barcode render requestFormat=${request.formatId} '
    'gs1=${request.isGs1} '
    'zxingFormat=${format.name} width=${request.width} height=${request.height} '
    'barHeight=${request.barHeight} moduleScale=${request.moduleScale} '
    'textFont=${request.humanReadableFontFamily}/${request.humanReadableFontSize} '
    'output=$width x $height bodyHeight=$bodyHeight '
    'source=$sourceWidth x $sourceHeight drawable=$drawableWidth x $bodyHeight',
  );
  final result = request.isGs1
      ? _labelSheetEncodeGs1Barcode(request, sourceWidth, sourceHeight)
      : (encoder ?? zxing.zx.encodeBarcode)(
          contents: request.text,
          params: zxing.EncodeParams(
            format: format,
            width: sourceWidth,
            height: sourceHeight,
            // Keep the QR quiet zone between the symbol and its caption.
            margin: request.formatId == 'qrCode' ? 4 : 0,
            eccLevel: zxing.EccLevel.low,
          ),
        );
  final data = result.data;
  if (!result.isValid || data == null) {
    return null;
  }
  final encodedWidth = result.width;
  final encodedHeight = result.height;
  if (encodedWidth == null ||
      encodedHeight == null ||
      encodedWidth <= 0 ||
      encodedHeight <= 0 ||
      encodedWidth * encodedHeight != data.length) {
    throw StateError('바코드 인코더가 올바르지 않은 이미지 크기를 반환했습니다.');
  }
  // ZXing can enlarge the bitmap when the requested height cannot hold a QR.
  final barcode = labelSheetDecodeEncodedBarcodeImage(
    data,
    width: encodedWidth,
    height: encodedHeight,
  );
  // Keep every GS1-128 module even when its minimum bitmap exceeds the
  // logical object width. The image is still placed at the requested width.
  final rasterWidth = request.isGs1 && request.formatId == 'code128'
      ? math.max(drawableWidth, encodedWidth)
      : drawableWidth;
  final scaledBarcode = imglib.copyResize(
    barcode,
    width: rasterWidth,
    height: bodyHeight,
    maintainAspect: !_labelSheetLinearBarcodeFormatIds.contains(
      request.formatId,
    ),
    backgroundColor: imglib.ColorRgb8(255, 255, 255),
    interpolation: imglib.Interpolation.nearest,
  );
  final bodyBounds = _labelSheetBarcodeInkVerticalBounds(scaledBarcode);
  final pngBytes = await _labelSheetComposeBarcodePng(
    request,
    scaledBarcode,
    width: rasterWidth,
    height: height,
    bodyHeight: bodyHeight,
    textWidth: width,
  );
  return FortuneBarcodeRenderResult(
    bytes: pngBytes,
    mimeType: 'image/png',
    pixelWidth: rasterWidth,
    pixelHeight: height,
    bodyTop: bodyBounds.top + _labelSheetBarcodeBodyOffset(request, height, bodyHeight),
    bodyHeight: bodyBounds.height,
  );
}

zxing.Encode _labelSheetEncodeGs1Barcode(
  FortuneBarcodeRequest request,
  int width,
  int height,
) {
  final format = switch (request.formatId) {
    'code128' => gs1.BarcodeFormat.code128,
    'qrCode' => gs1.BarcodeFormat.qrCode,
    'dataMatrix' => gs1.BarcodeFormat.dataMatrix,
    _ => throw ArgumentError('지원하지 않는 GS1 바코드 형식입니다.'),
  };
  var contents = request.text;
  if (request.formatId == 'code128') {
    contents = '\u00f1${contents.replaceAll('\u001d', '\u00f1')}';
  } else if (request.formatId == 'qrCode' &&
      RegExp(r'^[0-9A-Z $%*+\-./:]+$').hasMatch(contents)) {
    // FNC1 alphanumeric mode uses %% for a literal %, unlike byte mode.
    contents = contents.replaceAll('%', '%%');
  }
  var matrix = gs1.MultiFormatWriter().encode(
    contents,
    format,
    request.formatId == 'dataMatrix' ? 0 : width,
    request.formatId == 'dataMatrix' ? 0 : height,
    const gs1.EncodeHint(gs1Format: true, dataMatrixCompact: true, margin: 4),
  );
  if (request.formatId == 'dataMatrix') {
    // DataMatrixWriter ignores margin hints; reserve one quiet module.
    final multiple = math.max(
      1,
      math.min(width ~/ (matrix.width + 2), height ~/ (matrix.height + 2)),
    );
    final padded = gs1.BitMatrix(
      math.max(width, (matrix.width + 2) * multiple),
      math.max(height, (matrix.height + 2) * multiple),
    );
    final left = (padded.width - matrix.width * multiple) ~/ 2;
    final top = (padded.height - matrix.height * multiple) ~/ 2;
    for (var y = 0; y < matrix.height; y++) {
      for (var x = 0; x < matrix.width; x++) {
        if (matrix.get(x, y)) {
          padded.setRegion(
            left + x * multiple,
            top + y * multiple,
            multiple,
            multiple,
          );
        }
      }
    }
    matrix = padded;
  }
  if (matrix.width > 4096 || matrix.height > 4096) {
    throw ArgumentError('GS1 바코드 데이터가 이미지 최대 크기를 초과합니다.');
  }
  final data = Uint8List(matrix.width * matrix.height);
  for (var y = 0; y < matrix.height; y++) {
    for (var x = 0; x < matrix.width; x++) {
      data[y * matrix.width + x] = matrix.get(x, y) ? 0 : 255;
    }
  }
  return zxing.Encode(
    true,
    null,
    request.text,
    data,
    data.length,
    null,
    width: matrix.width,
    height: matrix.height,
  );
}

({int top, int height}) _labelSheetBarcodeInkVerticalBounds(
  imglib.Image barcode,
) {
  var top = -1;
  var bottom = -1;
  for (var y = 0; y < barcode.height; y += 1) {
    var hasInk = false;
    for (var x = 0; x < barcode.width; x += 1) {
      if (barcode.getPixel(x, y).r < 128) {
        hasInk = true;
        break;
      }
    }
    if (hasInk) {
      top = top < 0 ? y : top;
      bottom = y;
    }
  }
  if (top < 0 || bottom < top) {
    return (top: 0, height: math.max(1, barcode.height));
  }
  return (top: top, height: math.max(1, bottom - top + 1));
}

@visibleForTesting
int labelSheetBarcodeEncodeWidth(FortuneBarcodeRequest request) {
  final geometry = _labelSheetBarcodeGeometry(request);
  return geometry.sourceWidth;
}

@visibleForTesting
int labelSheetBarcodeEncodeHeight(FortuneBarcodeRequest request) =>
    _labelSheetBarcodeGeometry(request).sourceHeight;

@visibleForTesting
imglib.Image labelSheetDecodeEncodedBarcodeImage(
  Uint8List data, {
  required int width,
  required int height,
  bool inferWidthFromLength = false,
}) {
  final decodedWidth =
      inferWidthFromLength && height > 0 && data.lengthInBytes % height == 0
      ? math.max(1, data.lengthInBytes ~/ height)
      : width;
  return imglib.Image.fromBytes(
    width: decodedWidth,
    height: height,
    bytes: Uint8List.fromList(data).buffer,
    numChannels: 1,
  );
}

String _labelSheetBarcodeDisplayText(FortuneBarcodeRequest request) {
  return '${request.leadingText}${request.humanReadableText ?? request.text}${request.trailingText}';
}

bool _labelSheetHasBarcodeCaption(FortuneBarcodeRequest request) =>
    request.showHumanReadableText && _labelSheetBarcodeDisplayText(request).isNotEmpty;

bool _labelSheetCaptionAbove(FortuneBarcodeRequest request) =>
    _labelSheetHasBarcodeCaption(request) &&
    !_labelSheetLinearBarcodeFormatIds.contains(request.formatId) &&
    request.captionAbove;

int _labelSheetBarcodeBodyOffset(FortuneBarcodeRequest request, int height, int bodyHeight) =>
    _labelSheetCaptionAbove(request) ? height - bodyHeight : 0;

Future<Uint8List> _labelSheetComposeBarcodePng(
  FortuneBarcodeRequest request,
  imglib.Image scaledBarcode, {
  required int width,
  required int height,
  required int bodyHeight,
  int? textWidth,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final bodyOffset = _labelSheetBarcodeBodyOffset(request, height, bodyHeight);
  final barPaint = Paint()
    ..color = Colors.black
    ..style = PaintingStyle.fill;

  for (var y = 0; y < bodyHeight; y += 1) {
    var runStart = -1;
    for (var x = 0; x < width; x += 1) {
      final isBlack = scaledBarcode.getPixel(x, y).r < 128;
      if (isBlack && runStart < 0) {
        runStart = x;
      } else if (!isBlack && runStart >= 0) {
        canvas.drawRect(
          ui.Rect.fromLTWH(
            runStart.toDouble(),
            (y + bodyOffset).toDouble(),
            (x - runStart).toDouble(),
            1,
          ),
          barPaint,
        );
        runStart = -1;
      }
    }
    if (runStart >= 0) {
      canvas.drawRect(
        ui.Rect.fromLTWH(
          runStart.toDouble(),
          (y + bodyOffset).toDouble(),
          (width - runStart).toDouble(),
          1,
        ),
        barPaint,
      );
    }
  }

  if (_labelSheetHasBarcodeCaption(request)) {
    final textPainter = _labelSheetBarcodeTextPainter(request)..layout();
    final logicalTextWidth = textWidth ?? width;
    final remaining = math.max(0.0, logicalTextWidth - textPainter.width);
    final left = switch (request.captionAlignment) {
      TextAlign.left => 0.0,
      TextAlign.right => remaining,
      _ => remaining / 2,
    };
    final top = _labelSheetCaptionAbove(request)
        ? 0.0
        : math.max(bodyHeight.toDouble(), height - textPainter.height);
    canvas.save();
    canvas.scale(width / logicalTextWidth, 1);
    textPainter.paint(canvas, ui.Offset(left, top));
    canvas.restore();
    textPainter.dispose();
  }

  final picture = recorder.endRecording();
  try {
    final rendered = await picture.toImage(width, height);
    try {
      final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
      return bytes!.buffer.asUint8List();
    } finally {
      rendered.dispose();
    }
  } finally {
    picture.dispose();
  }
}

@visibleForTesting
Future<Uint8List> labelSheetComposeBarcodePngForTesting(
  FortuneBarcodeRequest request,
  imglib.Image scaledBarcode, {
  required int width,
  required int height,
  required int bodyHeight,
}) {
  return _labelSheetComposeBarcodePng(
    request,
    scaledBarcode,
    width: width,
    height: height,
    bodyHeight: bodyHeight,
  );
}

TextPainter _labelSheetBarcodeTextPainter(FortuneBarcodeRequest request) {
  final fontFamily = request.humanReadableFontFamily?.trim();
  return TextPainter(
    text: TextSpan(
      text: _labelSheetBarcodeDisplayText(request),
      style: TextStyle(
        color: Colors.black,
        fontFamily: fontFamily == null || fontFamily.isEmpty
            ? null
            : fontFamily,
        fontSize: request.humanReadableFontSize.clamp(1, 256).toDouble(),
        height: 1,
      ),
    ),
    maxLines: 1,
    textDirection: TextDirection.ltr,
  );
}

({int width, int height}) _labelSheetBarcodeTextMetrics(
  FortuneBarcodeRequest request,
) {
  final textPainter = _labelSheetBarcodeTextPainter(request)..layout();
  final size = (
    width: math.max(1, textPainter.width.ceil()),
    height: math.max(1, textPainter.height.ceil()),
  );
  textPainter.dispose();
  return size;
}

_LabelSheetBarcodeGeometry _labelSheetBarcodeGeometry(
  FortuneBarcodeRequest request,
) {
  final isLinear = _labelSheetLinearBarcodeFormatIds.contains(request.formatId);
  final moduleScale = request.moduleScale.round().clamp(1, 16);
  final hasCaption = _labelSheetHasBarcodeCaption(request);
  final textMetrics = hasCaption
      ? _labelSheetBarcodeTextMetrics(request)
      : (width: 0, height: 0);
  final textHeight = textMetrics.height;
  final contentWidth = math.max(1, request.text.length * 10 * moduleScale);
  final displayTextWidth = textMetrics.width;
  final gap = hasCaption && !isLinear
      ? request.captionGap.clamp(0, 4095).round()
      : 0;
  final requestedWidth = request.width.round();
  final requestedHeight = request.height.round();
  final barcodeHeight = isLinear
      ? request.barHeight.round().clamp(1, 4096)
      : (requestedHeight > 0
            ? requestedHeight
            : requestedWidth > 0
            ? requestedWidth
            : contentWidth).clamp(1, 4096);
  final width = requestedWidth > 0
      ? requestedWidth.clamp(1, 4096)
      : math.min(4096, math.max(contentWidth, displayTextWidth));
  final height = requestedHeight > 0
      ? requestedHeight.clamp(1, 4096)
      : math.min(
          4096,
          barcodeHeight + textHeight + gap,
        );
  final bodyHeight = math.max(
    1,
    math.min(
      barcodeHeight,
      height - textHeight - gap,
    ),
  );
  final drawableWidth = math.max(1, width);
    final sourceWidth = isLinear
      ? drawableWidth
      : math.max(1, (drawableWidth / moduleScale).round());
    final sourceHeight = isLinear
      ? bodyHeight
      : math.max(1, (bodyHeight / moduleScale).round());
  return _LabelSheetBarcodeGeometry(
    width: width,
    height: height,
    bodyHeight: bodyHeight,
    drawableWidth: drawableWidth,
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
  );
}

class _LabelSheetBarcodeGeometry {
  const _LabelSheetBarcodeGeometry({
    required this.width,
    required this.height,
    required this.bodyHeight,
    required this.drawableWidth,
    required this.sourceWidth,
    required this.sourceHeight,
  });

  final int width;
  final int height;
  final int bodyHeight;
  final int drawableWidth;
  final int sourceWidth;
  final int sourceHeight;
}