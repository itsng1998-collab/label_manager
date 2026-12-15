import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/flutter_zxing.dart' as zxing;
import 'package:fortune_sheet/fortune_sheet.dart' hide Rect;
import 'package:image/image.dart' as image;
import 'package:label_manager/core/barcode.dart';
import 'package:label_manager/features/label_column/domain/column.dart';
import 'package:label_manager/features/label_column/domain/label_column_edit.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';
import 'package:label_manager/features/label_column/domain/natrium_qr.dart';
import 'package:label_manager/features/label_print/domain/item_code_data_resolver.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_barcode_renderer.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_save_codec.dart';
import 'package:label_manager/features/label_sheet/presentation/common_label_manage.dart';
import 'package:label_manager/home_page_manager.dart';
import 'package:label_manager/printing/label_sheet_print_job.dart';
import 'package:zxing_lib/common.dart' as gs1;
import 'package:zxing_lib/zxing.dart' as gs1;

zxing.Code _decodeNativeBarcode(image.Image png, int format) {
  final originalDirectory = Directory.current;
  final decodeDirectory = Directory.systemTemp.createTempSync(
    'label-manager-barcode-decode-',
  );
  try {
    // Debug native DLLs may write threshold images in the CWD.
    Directory.current = decodeDirectory;
    return zxing.zx.readBarcode(
      Uint8List.fromList(png.map((pixel) => pixel.r.toInt()).toList()),
      zxing.DecodeParams(
        width: png.width,
        height: png.height,
        format: format,
        tryHarder: true,
      ),
    );
  } finally {
    Directory.current = originalDirectory;
    decodeDirectory.deleteSync(recursive: true);
  }
}

FortuneSheetPainter _painter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(
      find.descendant(
        of: find.byType(FortuneSheetCanvas),
        matching: find.byType(CustomPaint),
      ),
    )
    .map((paint) => paint.painter)
    .whereType<FortuneSheetPainter>()
    .single;

Finder _input(String name) => find.descendant(
  of: find.byKey(ValueKey('fortune-barcode-$name-input')),
  matching: find.byType(EditableText),
);

Future<void> _enter(WidgetTester tester, String name, String value) async {
  await tester.enterText(_input(name), value);
  await tester.pump();
}

Future<FortuneBarcodeRenderResult?> _renderBarcode(
  FortuneBarcodeRequest request,
) async {
  if (const bool.fromEnvironment('BARCODE_HEIGHT_NATIVE')) {
    return labelSheetBarcodeRenderer(request);
  }
  // Keep unit tests independent of the native encoder, but use production
  // geometry and PNG composition so visible ink height is still measured.
  final size = labelSheetBarcodeOutputSize(request);
  final bodyHeight = request.formatId == 'code128'
      ? labelSheetBarcodeEncodeHeight(request)
      : size.height;
  final body = image.Image(width: size.width, height: bodyHeight);
  for (var y = 0; y < bodyHeight; y++) {
    for (var x = 0; x < size.width; x++) {
      final value = x.isEven ? 0 : 255;
      body.setPixelRgb(x, y, value, value, value);
    }
  }
  final bytes = await labelSheetComposeBarcodePngForTesting(
    request,
    body,
    width: size.width,
    height: size.height,
    bodyHeight: bodyHeight,
  );
  return FortuneBarcodeRenderResult(
    bytes: bytes,
    pixelWidth: size.width,
    pixelHeight: size.height,
    bodyTop: 0,
    bodyHeight: bodyHeight,
  );
}

Future<FortuneSheetController> _pumpCanvas(
  WidgetTester tester,
  List<FortuneBarcodeRequest> requests, {
  bool millimeters = true,
  String format = 'code128',
  bool withPanel = false,
  List<FortuneImage> initialImages = const [],
  FortuneBarcodeRenderer renderer = _renderBarcode,
  List<String>? fontFamilies,
  List<FortuneObjectConnectionOption> connectionOptions = const [],
  List<FortuneBarcodeFormatOption>? formats,
}) async {
  await tester.binding.setSurfaceSize(Size(withPanel ? 1200 : 900, 700));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final controller = FortuneSheetController();
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Row(children: [
      SizedBox(width: 900, child: FortuneSheetCanvas(
        controller: controller,
        workbook: FortuneWorkbook(
          settings: FortuneSettings(
            toolbarItems: const [fortuneToolbarBarcodeCommand],
            fontFamilies: fontFamilies ?? fortuneFontArray,
            fontProvider: fontFamilies == null ? null : () async => fontFamilies,
          ),
          sheets: [
            FortuneSheet(
              id: 'label',
              name: 'Label',
              images: initialImages,
              extraFields: millimeters ? const {
                fortuneSheetGridClientWidthMmKey: 150,
                fortuneSheetGridClientHeightMmKey: 150,
              } : const {},
            ),
          ],
        ),
        barcodeObjectConnectionMode: FortuneObjectConnectionMode.structured,
        barcodeObjectOptions: connectionOptions,
        barcodeFormats: formats ?? [
          FortuneBarcodeFormatOption(
            id: format,
            label: format,
            ratio: format == 'code128' ? 3 : 1,
          ),
        ],
        barcodeRenderer: (request) {
          requests.add(request);
          return renderer(request);
        },
      )),
      if (withPanel)
        SizedBox(width: 300, child: FortuneObjectLayerPanel(
          controller: controller, barcodeObjectOptions: connectionOptions,
          barcodeFormats: formats ?? const [],
        )),
      ]),
    ),
  ));
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _tapDialog(
  WidgetTester tester,
  Rect Function(Rect) control,
) async {
  final topLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
  final rect = fortuneBarcodeDialogRect(const Size(900, 700));
  await tester.tapAt(topLeft + control(rect).center);
  await tester.pump();
}

Future<void> _openDialog(WidgetTester tester) async {
  final button = fortuneVisibleToolbarItemRects(
    900,
    items: const [fortuneToolbarBarcodeCommand],
  ).singleWhere((entry) => entry.key == fortuneToolbarBarcodeCommand);
  await tester.tapAt(
    tester.getTopLeft(find.byType(FortuneSheetCanvas)) + button.value.center,
  );
  await tester.pump();
  expect(_painter(tester).barcodeDialogOpen, isTrue);
  await _enter(tester, 'text', '1234');
}

Future<void> _confirm(WidgetTester tester) async {
  final controller = tester
      .widget<FortuneSheetCanvas>(find.byType(FortuneSheetCanvas))
      .controller!;
  final count = controller.getSheet(id: 'label')!.images.length;
  await tester.runAsync(() async {
    await _tapDialog(tester, fortuneBarcodeConfirmButtonRect);
    final timer = Stopwatch()..start();
    while (controller.getSheet(id: 'label')!.images.length == count) {
      if (timer.elapsed > const Duration(seconds: 5)) {
        fail('Barcode insertion did not complete.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  });
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

int _inkHeight(FortuneImage barcode) {
  final png = image.decodePng(base64Decode(barcode.src.split(',').last))!;
  var rows = 0;
  for (var y = 0; y < png.height; y++) {
    for (var x = 0; x < png.width; x++) {
      final pixel = png.getPixel(x, y);
      if (pixel.a > 0 && pixel.r < 128) {
        rows++;
        break;
      }
    }
  }
  return rows;
}

Future<void> _revealProperty(WidgetTester tester, Finder field) async {
  final list = find.descendant(
    of: find.byType(FortuneObjectLayerPanel),
    matching: find.byType(ListView),
  ).last;
  await tester.drag(list, const Offset(0, 1200));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    field, 100,
    scrollable: find.descendant(
      of: list, matching: find.byType(Scrollable),
    ).first,
  );
  await tester.pumpAndSettle();
}

Future<void> _applyProperties(WidgetTester tester, FortuneSheetController controller) async {
  final apply = find.byKey(const ValueKey('fortune-object-property-apply'));
  await _revealProperty(tester, apply);
  await tester.runAsync(() async {
    await tester.tap(apply);
    final timer = Stopwatch()..start();
    while (controller.barcodePropertyRenderPending) {
      if (timer.elapsed > const Duration(seconds: 5)) {
        fail('Barcode property render did not finish.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  });
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('GS1 PNG identifies C1 Q3 d2 and preserves AI separators', (
    tester,
  ) async {
    for (final format in [
      (id: 'code128', aim: ']C1', native: zxing.Format.code128),
      (id: 'qrCode', aim: ']Q3', native: zxing.Format.qrCode),
      (id: 'dataMatrix', aim: ']d2', native: zxing.Format.dataMatrix),
    ]) {
      for (final entry in [
        (data: '0108809357930266', caption: '(01)08809357930266'),
        (
          data: '010880935793026610LOT-A\u001d211234',
          caption: '(01)08809357930266(10)LOT-A(21)1234',
        ),
        (
          data: '010880935793026610LOT%XYZ',
          caption: '(01)08809357930266(10)LOT%XYZ',
        ),
      ]) {
        final payload = entry.data;
        final rendered = await tester.runAsync(
          () => labelSheetBarcodeRenderer(
            FortuneBarcodeRequest(
              text: payload,
              formatId: format.id,
              width: 480,
              height: 180,
              rotation: 0,
              barHeight: 70,
              showHumanReadableText: true,
              humanReadableText: entry.caption,
              isGs1: true,
            ),
          ),
        );
        expect(rendered, isNotNull);
        final png = image.decodePng(rendered!.bytes)!;
        final padded = image.Image(
          width: png.width + 40,
          height: png.height + 40,
        )..clear(image.ColorRgb8(255, 255, 255));
        image.compositeImage(padded, png, dstX: 20, dstY: 20);
        final decoded = gs1.MultiFormatReader().decode(
          gs1.BinaryBitmap(
            gs1.HybridBinarizer(
              gs1.RGBLuminanceSource.orig(
                padded.width,
                padded.height,
                Uint8List.fromList(
                  padded.map((pixel) => pixel.r.toInt()).toList(),
                ),
              ),
            ),
          ),
          const gs1.DecodeHint(assumeGs1: true, tryHarder: true),
        );
        expect(
          decoded.resultMetadata?[gs1.ResultMetadataType.symbologyIdentifier],
          format.aim,
        );
        final expected = switch (format.id) {
          'code128' => ']C1$payload',
          'dataMatrix' => '\u001d$payload',
          _ => payload,
        };
        expect(decoded.text, expected);
        if (const bool.fromEnvironment('BARCODE_HEIGHT_NATIVE')) {
          final native = _decodeNativeBarcode(padded, format.native);
          expect(native.isValid, isTrue);
        }
      }
    }
  });

  testWidgets('native GS1 and ordinary formats preserve trailing percent text', (
    tester,
  ) async {
    const payload = '010880935793026610LOT%X';
    for (final format in [
      (
        id: 'code128',
        gs1Aim: ']C1',
        plainAim: ']C0',
        native: zxing.Format.code128,
      ),
      (
        id: 'qrCode',
        gs1Aim: ']Q3',
        plainAim: ']Q1',
        native: zxing.Format.qrCode,
      ),
      (
        id: 'dataMatrix',
        gs1Aim: ']d2',
        plainAim: ']d1',
        native: zxing.Format.dataMatrix,
      ),
    ]) {
      for (final isGs1 in [false, true]) {
        final rendered = await tester.runAsync(
          () => labelSheetBarcodeRenderer(
            FortuneBarcodeRequest(
              text: payload,
              formatId: format.id,
              width: 480,
              height: 180,
              rotation: 0,
              barHeight: 70,
              isGs1: isGs1,
            ),
          ),
        );
        final png = image.decodePng(rendered!.bytes)!;
        final padded = image.Image(
          width: png.width + 40,
          height: png.height + 40,
        )..clear(image.ColorRgb8(255, 255, 255));
        image.compositeImage(padded, png, dstX: 20, dstY: 20);
        final decoded = gs1.MultiFormatReader().decode(
          gs1.BinaryBitmap(
            gs1.HybridBinarizer(
              gs1.RGBLuminanceSource.orig(
                padded.width,
                padded.height,
                Uint8List.fromList(
                  padded.map((pixel) => pixel.r.toInt()).toList(),
                ),
              ),
            ),
          ),
          const gs1.DecodeHint(assumeGs1: true, tryHarder: true),
        );
        expect(
          decoded.resultMetadata?[gs1.ResultMetadataType.symbologyIdentifier],
          isGs1 ? format.gs1Aim : format.plainAim,
        );
        // The Dart reader drops a final character after %% in GS1 alpha mode;
        // use the independent native reader for the complete payload contract.
        final native = _decodeNativeBarcode(padded, format.native);
        expect(native.isValid, isTrue);
        expect(native.text, isGs1 ? '(01)08809357930266(10)LOT%X' : payload);
      }
    }
  }, skip: !const bool.fromEnvironment('BARCODE_HEIGHT_NATIVE'));

  testWidgets('native sodium preview QR scans the complete comparison URL', (tester) async {
    final url = natriumQrUrl((field) => switch (field) {
      NatriumQrField.product => '테스트 면',
      NatriumQrField.sodium => '259',
      NatriumQrField.serving => '100 g',
      NatriumQrField.comparison => '300',
      NatriumQrField.producer => 'A&B',
      NatriumQrField.productType => '면류',
    });
    final rendered = await tester.runAsync(() => labelSheetBarcodeRenderer(
      FortuneBarcodeRequest(
        text: url, formatId: 'qrCode', width: 160, height: 160,
        rotation: 0, barHeight: 160, showHumanReadableText: false,
      ),
    ));
    final png = image.decodePng(rendered!.bytes)!;
    final background = image.Image(width: png.width, height: png.height)
      ..clear(image.ColorRgb8(255, 255, 255));
    image.compositeImage(background, png);
    final decoded = _decodeNativeBarcode(background, zxing.Format.qrCode);
    expect(decoded.isValid, isTrue);
    expect(decoded.text, url);
  }, skip: !const bool.fromEnvironment('BARCODE_HEIGHT_NATIVE'));

  test(
    'GS1 renderer rejects non GS1 formats instead of ordinary encoding',
    () async {
      for (final format in [
        'ean13',
        'ean8',
        'itf',
        'upca',
        'code39',
        'code93',
        'microQRCode',
        'aztec',
        'codabar',
        'upce',
      ]) {
        await expectLater(
          labelSheetBarcodeRenderer(
            FortuneBarcodeRequest(
              text: '0108809357930266',
              formatId: format,
              width: 480,
              height: 180,
              rotation: 0,
              isGs1: true,
            ),
          ),
          throwsArgumentError,
        );
      }
    },
  );

  testWidgets(
    'GS1 reported 120px label geometry remains decodable',
    (tester) async {
      for (final format in ['code128', 'qrCode', 'dataMatrix']) {
        final request = FortuneBarcodeRequest(
          text: '0108809357930266',
          formatId: format,
          width: 120,
          height: 60.01889763779528,
          barHeight: 38,
          rotation: 0,
          isGs1: true,
          showHumanReadableText: true,
          humanReadableText: '(01)08809357930266',
        );
        expect(labelSheetBarcodeOutputSize(request), (width: 120, height: 60));
        final result = await tester.runAsync(
          () => labelSheetBarcodeRenderer(request),
        );
        final png = image.decodePng(result!.bytes)!;
        expect(png.height, 60);
        expect(png.width, format == 'code128' ? greaterThan(120) : 120);
        if (format == 'code128') {
          expect(result.bodyHeight, 38);
        }
        final padded = image.Image(
          width: png.width + 40,
          height: png.height + 40,
        )..clear(image.ColorRgb8(255, 255, 255));
        image.compositeImage(padded, png, dstX: 20, dstY: 20);
        // The independent native reader verifies the complete captioned image.
        final native = _decodeNativeBarcode(padded, switch (format) {
          'code128' => zxing.Format.code128,
          'qrCode' => zxing.Format.qrCode,
          _ => zxing.Format.dataMatrix,
        });
        expect(native.isValid, isTrue, reason: format);
        expect(native.text, '(01)08809357930266', reason: format);
      }
    },
    skip: !const bool.fromEnvironment('BARCODE_HEIGHT_NATIVE'),
  );

  testWidgets('QR caption keeps the complete square bitmap above its text', (
    tester,
  ) async {
    const native = bool.fromEnvironment('BARCODE_HEIGHT_NATIVE');
    for (final format in ['qrCode', 'dataMatrix']) {
      for (final requestedHeight in [74.0, 0.0]) {
        for (final showText in [false, true]) {
          final request = FortuneBarcodeRequest(
            text: 'ITEM',
            formatId: format,
            width: 120,
            height: requestedHeight,
            rotation: 0,
            moduleScale: 3,
            barHeight: 46.6,
            showHumanReadableText: showText,
            humanReadableFontSize: 17.266,
          );
          final textPainter = TextPainter(
            text: const TextSpan(
              text: 'ITEM',
              style: TextStyle(fontSize: 17.266, height: 1),
            ),
            maxLines: 1,
            textDirection: TextDirection.ltr,
          )..layout();
          final captionHeight = showText ? textPainter.height.ceil() : 0;
          final expectedHeight = requestedHeight > 0 ? 74 : 120 + captionHeight;
          final bodyHeight = expectedHeight - captionHeight;
          textPainter.dispose();
          final result = await tester.runAsync(
            () => labelSheetBarcodeRenderer(
              request,
              encoder: ({required contents, required params}) {
                if (requestedHeight > 0) {
                  expect(params.width, greaterThan(params.height));
                }
                if (native) {
                  final encoded = zxing.zx.encodeBarcode(
                    contents: contents,
                    params: params,
                  );
                  expect(encoded.isValid, isTrue);
                  expect(encoded.width, greaterThanOrEqualTo(params.width));
                  expect(encoded.height, greaterThanOrEqualTo(params.height));
                  if (format == 'qrCode' && showText && requestedHeight > 0) {
                    expect(encoded.height, greaterThan(params.height));
                  }
                  expect(
                    encoded.data!.length,
                    encoded.width! * encoded.height!,
                  );
                  return encoded;
                }
                // A square matrix larger than the requested height, with distinct
                // top/bottom markers so truncation cannot pass as a valid body.
                final data = Uint8List(40 * 40)..fillRange(0, 40 * 40, 255);
                data.fillRange(0, 4 * 40, 0);
                data.fillRange(36 * 40, 40 * 40, 0);
                return zxing.Encode(
                  true,
                  params.format,
                  contents,
                  data,
                  data.length,
                  null,
                  width: 40,
                  height: 40,
                );
              },
            ),
          );
          expect(result, isNotNull);
          expect(result!.pixelWidth, 120);
          expect(result.pixelHeight, expectedHeight);
          final png = image.decodePng(result.bytes)!;
          var left = png.width;
          var right = -1;
          var top = bodyHeight;
          var bottom = -1;
          for (var y = 0; y < bodyHeight; y++) {
            for (var x = 0; x < png.width; x++) {
              final pixel = png.getPixel(x, y);
              if (pixel.a > 0 && pixel.r < 128) {
                if (x < left) left = x;
                if (x > right) right = x;
                if (y < top) top = y;
                if (y > bottom) bottom = y;
              }
            }
          }
          expect(bottom, greaterThanOrEqualTo(top));
          expect(right - left + 1, closeTo(bottom - top + 1, 1));
          expect(result.bodyTop, top);
          expect(result.bodyHeight, bottom - top + 1);
          if (!native) {
            expect(top, 0);
            expect(bottom, bodyHeight - 1);
          }
          expect(
            png.any(
              (pixel) => pixel.y >= bodyHeight && pixel.a > 0 && pixel.r < 128,
            ),
            showText,
          );
          if (native) {
            final padded = image.Image(
              width: png.width + 40,
              height: png.height + 40,
            )..clear(image.ColorRgb8(255, 255, 255));
            image.compositeImage(padded, png, dstX: 20, dstY: 20);
            final decoded = _decodeNativeBarcode(padded,
              format == 'qrCode' ? zxing.Format.qrCode : zxing.Format.dataMatrix);
            expect(
              decoded.isValid,
              isTrue,
              reason:
                  '$format height=$requestedHeight showText=$showText '
                  'body=$left,$top..$right,$bottom: $decoded',
            );
            expect(decoded.text, 'ITEM');
          }
        }
      }
    }
  });

  test(
    'barcode renderer rejects missing or inconsistent native dimensions',
    () async {
      for (final dimensions in [
        (width: null, height: null),
        (width: 0, height: 1),
        (width: 40, height: 40),
      ]) {
        await expectLater(
          labelSheetBarcodeRenderer(
            const FortuneBarcodeRequest(
              text: 'ITEM',
              formatId: 'qrCode',
              width: 120,
              height: 74,
              rotation: 0,
            ),
            encoder: ({required contents, required params}) => zxing.Encode(
              true,
              params.format,
              contents,
              Uint8List(1),
              1,
              null,
              width: dimensions.width,
              height: dimensions.height,
            ),
          ),
          throwsStateError,
        );
      }
    },
  );

  testWidgets('barcode font combo selects installed fonts and preserves typed legacy font', (tester) async {
    final requests = <FortuneBarcodeRequest>[];
    final controller = await _pumpCanvas(tester, requests, withPanel: true,
      fontFamilies: ['Arial', 'Courier New']);
    await _openDialog(tester);
    await _confirm(tester);
    final original = controller.getSheet(id: 'label')!.images.single;
    controller.selectObject(FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, original.id));
    await tester.pumpAndSettle();
    final font = find.byKey(const ValueKey('fortune-object-property-fontFamily'));
    await _revealProperty(tester, font);
    final combo = tester.widget<DropdownMenu<String>>(font);
    expect(combo.dropdownMenuEntries.map((entry) => entry.value),
      containsAll(['Arial', 'Courier New']));
    await tester.tap(font);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Courier New').last);
    await tester.pumpAndSettle();
    await _applyProperties(tester, controller);
    expect(requests.last.humanReadableFontFamily, 'Courier New');
    expect(controller.objectSelection.activeImage!.extraFields['barcodeHumanReadableFontFamily'], 'Courier New');
    final show = find.byKey(const ValueKey('fortune-object-property-barcode-show-text'));
    await _revealProperty(tester, show);
    await tester.tap(show);
    await tester.pumpAndSettle();
    final aspect = find.byKey(const ValueKey('fortune-object-property-aspect-lock'));
    await _revealProperty(tester, aspect);
    await tester.tap(aspect);
    await tester.pumpAndSettle();
    await _revealProperty(tester, font);
    await tester.enterText(font, 'Legacy custom font');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await _applyProperties(tester, controller);
    expect(requests.last.humanReadableFontFamily, 'Legacy custom font');
    expect(requests.last.showHumanReadableText, isTrue);
    final updated = controller.objectSelection.activeImage!;
    expect(updated.extraFields['barcodeAspectLocked'], isFalse);
    expect(updated.extraFields['barcodeShowText'], isTrue);
    final restored = labelSheetDecodeWorkbookSave(
      labelSheetBuildSavePayload(_painter(tester).workbook).encodedWorkbook,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final reloaded = await _pumpCanvas(tester, requests, withPanel: true,
      fontFamilies: ['Arial', 'Courier New'],
      initialImages: restored.activeSheet.images);
    reloaded.selectObject(FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, original.id));
    await tester.pumpAndSettle();
    await _revealProperty(tester, font);
    final reopened = tester.widget<DropdownMenu<String>>(font);
    expect(reopened.controller!.text, 'Legacy custom font');
    expect(reopened.dropdownMenuEntries.map((entry) => entry.value), contains('Legacy custom font'));
    await tester.enterText(font, '');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await _applyProperties(tester, reloaded);
    expect(requests.last.humanReadableFontFamily, isNull);
    expect(tester.takeException(), isNull);
  });

  for (final showText in [false, true]) {
    testWidgets('linked 2D insertion uses the column text setting ($showText)', (
      tester,
    ) async {
      final column = LabelColumnDraft.fromCandidate(
        draftKey: '2d',
        labelSizeId: 10,
        order: 1,
        columnType: const TColumnType(
          code: TColumnType.TYPE_QR_CODE,
          name: '2D 바코드',
          order: 9,
        ),
        keyword: '2DBARCODE',
        columnName: '2D 바코드',
      ).column.copyWith(
        barcodeType: BarcodeType.QrCode,
        showQRCodeText: showText,
        showBarcodeNum: !showText,
        qrTextFontName: 'Courier New',
        qrTextFontSize: 16,
      );
      final requests = <FortuneBarcodeRequest>[];
      final controller = await _pumpCanvas(
        tester,
        requests,
        millimeters: false,
        fontFamilies: ['Arial', 'Courier New'],
        formats: labelSheetBarcodeFormats,
        connectionOptions: commonLabelBarcodeObjectOptionsFromColumns([column]),
      );
      await _openDialog(tester);
      await _tapDialog(tester, fortuneBarcodeObjectIdInputRect);
      await _tapDialog(tester, (rect) {
        final menu = fortuneBarcodeObjectIdMenuRect(rect, 2);
        return Rect.fromLTWH(
          menu.left, menu.top + fortuneContextMenuRowHeight,
          menu.width, fortuneContextMenuRowHeight,
        );
      });
      expect(_painter(tester).barcodeShowHumanReadableText, showText);
      await _enter(tester, 'width', '120');
      await _enter(tester, 'height', '120');
      await _confirm(tester);

      final barcode = controller.getSheet(id: 'label')!.images.single;
      expect(barcode.extraFields[fortuneBarcodeObjectIdExtraKey], '#2DBARCODE');
      expect(barcode.extraFields['barcodeShowText'], showText);
      expect(requests.single.formatId, 'qrCode');
      expect(requests.single.showHumanReadableText, showText);
      expect(requests.single.humanReadableFontFamily, 'Courier New');
      expect(requests.single.humanReadableFontSize, 16);
      if (const bool.fromEnvironment('BARCODE_HEIGHT_NATIVE')) {
        final png = image.decodePng(base64Decode(barcode.src.split(',').last))!;
        final bodyHeight =
            (barcode.extraFields[fortuneBarcodeBodyHeightExtraKey] as num).round();
        final captionInk = png.any(
          (pixel) => pixel.y >= bodyHeight && pixel.a > 0 && pixel.r < 128,
        );
        expect(captionInk, showText);
        final padded = image.Image(width: png.width + 40, height: png.height + 40)
          ..clear(image.ColorRgb8(255, 255, 255));
        image.compositeImage(padded, png, dstX: 20, dstY: 20);
        expect(_decodeNativeBarcode(padded, zxing.Format.qrCode).text, 'ITEM');
      }
    });
  }

  for (final is2D in [false, true]) {
    testWidgets('linked ${is2D ? '2D' : '1D'} insertion saves the chosen caption settings', (tester) async {
      final column = LabelColumnDraft.fromCandidate(
        draftKey: 'linked', labelSizeId: 10, order: 1,
        columnType: TColumnType(
          code: is2D ? TColumnType.TYPE_QR_CODE : TColumnType.TYPE_BARCODE,
          name: '바코드', order: 1,
        ),
        keyword: 'LINKED', columnName: '연결 항목',
      ).column.copyWith(
        barcodeType: is2D ? BarcodeType.QrCode : BarcodeType.Code128,
        showQRCodeText: false,
        showBarcodeNum: true,
      );
      final requests = <FortuneBarcodeRequest>[];
      final controller = await _pumpCanvas(
        tester, requests, millimeters: false, formats: labelSheetBarcodeFormats,
        fontFamilies: ['Arial', 'Courier New'],
        connectionOptions: commonLabelBarcodeObjectOptionsFromColumns([column]),
      );
      await _openDialog(tester);
      await _tapDialog(tester, fortuneBarcodeObjectIdInputRect);
      await _tapDialog(tester, (rect) {
        final menu = fortuneBarcodeObjectIdMenuRect(rect, 2);
        return Rect.fromLTWH(
          menu.left, menu.top + fortuneContextMenuRowHeight,
          menu.width, fortuneContextMenuRowHeight,
        );
      });

      expect(_painter(tester).barcodeShowHumanReadableText, !is2D);
      await _tapDialog(tester, fortuneBarcodeShowTextCheckboxRect);
      expect(_painter(tester).barcodeShowHumanReadableText, is2D);
      if (is2D) {
        await _tapDialog(tester, fortuneBarcodeTextFontComboRect);
        final fonts = _painter(tester);
        expect(fonts.barcodeTextFontMenuOpen, isTrue);
        final fontIndex = fonts.barcodeTextFontFamilyOptions.indexOf('Courier New');
        expect(fontIndex, isNonNegative);
        await _tapDialog(tester, (rect) {
          final menu = fortuneBarcodeTextFontMenuRect(
            rect, fonts.barcodeTextFontFamilyOptions.length,
            labels: fonts.barcodeTextFontFamilyOptions,
          );
          return Rect.fromLTWH(
            menu.left,
            menu.top + fontIndex * fortuneContextMenuRowHeight -
                fonts.barcodeTextFontMenuScrollOffset,
            menu.width, fortuneContextMenuRowHeight,
          );
        });
        await _tapDialog(tester, fortuneBarcodeTextFontSizeComboRect);
        final sizes = _painter(tester);
        expect(sizes.barcodeTextFontSizeMenuOpen, isTrue);
        final sizeIndex = sizes.barcodeTextFontSizeOptions.indexOf('12');
        expect(sizeIndex, isNonNegative);
        await _tapDialog(tester, (rect) {
          final menu = fortuneBarcodeTextFontSizeMenuRect(rect, sizes.barcodeTextFontSizeOptions.length);
          return Rect.fromLTWH(
            menu.left,
            menu.top + sizeIndex * fortuneContextMenuRowHeight -
                sizes.barcodeTextFontSizeMenuScrollOffset,
            menu.width, fortuneContextMenuRowHeight,
          );
        });
      }
      await _enter(tester, 'width', '120');
      await _enter(tester, 'height', '120');
      await _confirm(tester);

      final request = requests.single;
      expect(request.showHumanReadableText, is2D);
      expect(request.formatId, is2D ? 'qrCode' : 'code128');
      final barcode = controller.getSheet(id: 'label')!.images.single;
      final workbook = labelSheetDecodeWorkbookSave(
        labelSheetBuildSavePayload(_painter(tester).workbook).encodedWorkbook,
      );
      final restored = workbook.activeSheet.images.single;
      expect(restored.id, barcode.id);
      expect(restored.extraFields[fortuneBarcodeObjectIdExtraKey], '#LINKED');
      expect(restored.extraFields['barcodeShowText'], is2D);
      if (is2D) {
        expect(request.humanReadableFontFamily, 'Courier New');
        expect(request.humanReadableFontSize, 12);
        expect(restored.extraFields['barcodeHumanReadableFontFamily'], 'Courier New');
        expect(restored.extraFields['barcodeHumanReadableFontSize'], 12);
      }
    });
  }

  testWidgets('QR caption properties survive movement, resize, and workbook reload', (tester) async {
    final requests = <FortuneBarcodeRequest>[];
    final controller = await _pumpCanvas(tester, requests,
      withPanel: true, millimeters: false, format: 'qrCode',
      initialImages: [
        FortuneImage(
          id: 'qr', src: '', left: 30, top: 40, width: 120, height: 120,
          extraFields: const {
            'fortuneBarcode': true, 'barcodeText': '1234',
            'barcodeFormatId': 'qrCode', 'barcodeShowText': true,
            fortuneBarcodeObjectIdExtraKey: '#QR',
          },
        ),
      ],
      connectionOptions: const [
        FortuneObjectConnectionOption(
          value: '#QR', label: 'QR', formatId: 'qrCode',
          captionAlignment: TextAlign.left,
        ),
      ],
    );
    controller.selectObject(const FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, 'qr'));
    await tester.pumpAndSettle();
    final alignment = find.byKey(const ValueKey('fortune-object-property-captionAlignment'));
    await _revealProperty(tester, alignment);
    await tester.tap(alignment);
    await tester.pumpAndSettle();
    await tester.tap(find.text('오른쪽').last);
    await tester.pumpAndSettle();
    final gap = find.byKey(const ValueKey('fortune-object-property-captionGap'));
    await _revealProperty(tester, gap);
    await tester.enterText(gap, '8');
    final position = find.byKey(const ValueKey('fortune-object-property-captionPosition'));
    await _revealProperty(tester, position);
    await tester.tap(position);
    await tester.pumpAndSettle();
    await tester.tap(find.text('QR 위').last);
    await tester.pumpAndSettle();
    await _applyProperties(tester, controller);
    expect(requests.last.captionGap, 8);
    expect(requests.last.captionAbove, isTrue);
    expect(requests.last.captionAlignment, TextAlign.right);

    final x = find.byKey(const ValueKey('fortune-object-property-left'));
    await _revealProperty(tester, x);
    await tester.enterText(x, '50');
    final width = find.byKey(const ValueKey('fortune-object-property-width'));
    await _revealProperty(tester, width);
    await tester.enterText(width, '150');
    await _applyProperties(tester, controller);
    expect(requests.last.captionGap, 8);
    expect(requests.last.captionAbove, isTrue);
    final restored = labelSheetDecodeWorkbookSave(
      labelSheetBuildSavePayload(_painter(tester).workbook).encodedWorkbook,
    ).activeSheet.images.single;
    expect((restored.left, restored.width, restored.height), (50, 150, 150));
    expect(restored.extraFields['barcodeCaptionGap'], 8);
    expect(restored.extraFields['barcodeCaptionAbove'], isTrue);
    expect(restored.extraFields['barcodeCaptionAlignmentOverride'], 'right');
    final linkedSpec = ItemCodeColumnSpec(
      columnId: 1, keyword: 'QR', columnName: 'QR', typeCode: TColumnType.TYPE_QR_CODE,
      barcodeType: BarcodeType.QrCode, createType: QRCodeCreateType.QRCODE_TYPE_PLAIN_TEXT,
      userDefineData: '', userDefineText: '', natriumJoinString: '',
      showBarcodeText: true, showQrText: true, qrTextAlignment: QRTextAlignment.ALIGN_LEFT,
    );
    final resolved = ItemCodeDataResolver(
      itemName: '', columns: [linkedSpec], columnValue: (_) => '1234',
    ).resolve(linkedSpec);
    expect(itemCodeBarcodeMetadata(
      restored.extraFields, resolved, preserveTemplateBarcodeFormat: true,
    )['barcodeCaptionAlignment'], 'right');
    final scaled = fortuneImageResizeExtraFieldsForMetadata(
      restored, width: 300, height: 300, usesMillimeters: false,
    );
    expect(scaled['barcodeCaptionGap'], 16);
    expect(scaled['barcodeCaptionAbove'], isTrue);
  });

  testWidgets('item preview renders aligned QR caption without changing scan data', (tester) async {
    await tester.runAsync(() async {
      final column = LabelColumnDraft.fromCandidate(
        draftKey: 'qr', labelSizeId: 10, order: 1,
        columnType: const TColumnType(
          code: TColumnType.TYPE_QR_CODE, name: 'QR', order: 1,
        ),
        keyword: 'QR', columnName: 'QR',
      ).column.copyWith(
        barcodeType: BarcodeType.QrCode,
        qrCodeCreateType: QRCodeCreateType.QRCODE_TYPE_USER_DEFINE,
        userDefineQRData: '1234', userDefineQRText: '#ITEMNAME',
        qrTextAlignment: QRTextAlignment.ALIGN_RIGHT,
        showQRCodeText: true,
      );
      int? zeroGapBodyHeight;
      String? baselinePng;
      for (final (above, gap, legacyFields) in [
        (false, 0, false), (false, 0, true), (true, 0, false), (true, 12, false),
      ]) {
        final spec = ItemCodeColumnSpec.fromColumn(legacyFields
            ? column.copyWith(useUserDefineQRData: true, pixelSize: 7, qrCodeScalePercent: 75)
            : column);
        final result = ItemCodeDataResolver(
          itemName: '9876', columns: [spec], columnValue: (_) => '',
        ).resolveObject('#QR')!;
        final extra = itemCodeBarcodeMetadata({
          'fortuneBarcode': true,
          'itemCodePreviewResolved': true,
          'barcodeCaptionGap': gap,
          'barcodeCaptionAbove': above,
          'barcodeModuleScale': 1,
        }, result, preserveTemplateBarcodeFormat: false);
        final workbook = FortuneWorkbook(sheets: [
          FortuneSheet(id: 'label', name: 'Label', images: [
            FortuneImage(id: 'qr', src: '', left: 5, top: 7, width: 160, height: 160,
              extraFields: extra),
          ]),
        ]);
        FortuneBarcodeRequest? renderedRequest;
        final preview = await debugRenderItemOutputPreviewBarcodesForTesting(
          workbook,
          renderer: (request) {
            renderedRequest = request;
            return labelSheetBarcodeRenderer(request);
          },
        );
        final request = renderedRequest!;
        expect(request.text, '1234');
        expect(request.humanReadableText, '9876');
        expect(request.captionAlignment, TextAlign.right);
        final bodyHeight = labelSheetBarcodeEncodeHeight(request);
        zeroGapBodyHeight ??= bodyHeight;
        expect(bodyHeight, zeroGapBodyHeight - gap);
        final barcode = preview.activeSheet.images.single;
        if (!above && !legacyFields) baselinePng = barcode.src;
        if (legacyFields) expect(barcode.src, baselinePng);
        final png = image.decodePng(base64Decode(barcode.src.split(',').last))!;
        final bodyTop = (barcode.extraFields[fortuneBarcodeBodyTopExtraKey] as num).round();
        final bodyBottom = bodyTop +
            (barcode.extraFields[fortuneBarcodeBodyHeightExtraKey] as num).round();
        final caption = png.where((p) => p.a > 0 && p.r < 128 &&
          (above ? p.y < bodyTop : p.y >= bodyBottom))
            .map((p) => (x: p.x, y: p.y)).toList();
        expect(caption, isNotEmpty);
        expect(caption.every((p) => p.x >= png.width / 2), isTrue);
        if (above && gap > 0) {
          final lastCaptionRow = caption.map((p) => p.y).reduce((a, b) => a > b ? a : b);
          expect(bodyTop - lastCaptionRow - 1, greaterThanOrEqualTo(gap));
        }
        final padded = image.Image(width: png.width + 40, height: png.height + 40)
          ..clear(image.ColorRgb8(255, 255, 255));
        image.compositeImage(padded, png, dstX: 20, dstY: 20);
        expect(_decodeNativeBarcode(padded, zxing.Format.qrCode).text, '1234');
      }
    });
  }, skip: !const bool.fromEnvironment('BARCODE_HEIGHT_NATIVE'));

  testWidgets('GS1 insertion filters formats and cannot toggle hidden format preservation', (tester) async {
    final requests = <FortuneBarcodeRequest>[];
    final controller = await _pumpCanvas(tester, requests,
      formats: labelSheetBarcodeFormats,
      connectionOptions: const [
        FortuneObjectConnectionOption(value: '#GS1', label: 'GS1', formatId: 'code128',
          isGs1: true,
          excludedFormatIds: {'code39', 'microQRCode', 'code93', 'ean13',
            'ean8', 'itf', 'upca', 'upce', 'aztec', 'codabar'}),
      ]);
    await _openDialog(tester);
    await _tapDialog(tester, fortuneBarcodeObjectIdInputRect);
    await _tapDialog(tester, (rect) {
      final menu = fortuneBarcodeObjectIdMenuRect(rect, 2);
      return Rect.fromLTWH(menu.left, menu.top + fortuneContextMenuRowHeight,
        menu.width, fortuneContextMenuRowHeight);
    });
    final expected = labelSheetBarcodeFormats
        .where((format) => const {'code128', 'qrCode', 'dataMatrix'}.contains(format.id))
        .map((format) => format.label).toList();
    expect(_painter(tester).barcodeFormatOptions, expected);
    expect(_painter(tester).barcodePreserveTemplateFormat, isTrue);
    await _tapDialog(tester, fortuneBarcodePreserveFormatCheckboxRect);
    expect(_painter(tester).barcodePreserveTemplateFormat, isTrue);
    await _confirm(tester);
    final barcode = controller.getSheet(id: 'label')!.images.single;
    expect(barcode.extraFields[fortuneBarcodeObjectIdExtraKey], '#GS1');
    expect(barcode.extraFields['barcodeFormatId'], 'code128');
    expect(barcode.extraFields['barcodeGs1'], isTrue);
    expect(requests.last.isGs1, isTrue);
    expect(barcode.extraFields['preserveTemplateBarcodeFormat'], isTrue);
  });

  testWidgets('linked GS1 controls exclude unsupported formats and keep 1D module disabled', (tester) async {
    final requests = <FortuneBarcodeRequest>[];
    final controller = await _pumpCanvas(tester, requests, withPanel: true,
      formats: labelSheetBarcodeFormats,
      connectionOptions: const [
        FortuneObjectConnectionOption(value: '#GS1', label: 'GS1', formatId: 'code128',
          isGs1: true,
          excludedFormatIds: {'code39', 'microQRCode', 'code93', 'ean13',
            'ean8', 'itf', 'upca', 'upce', 'aztec', 'codabar'}),
      ],
      initialImages: const [
        FortuneImage(id: 'legacy', src: '', left: 10, top: 10, width: 120, height: 60,
          extraFields: {
            'fortuneBarcode': true, fortuneBarcodeObjectIdExtraKey: '#GS1',
            'barcodeText': '00123412341234123412', 'barcodeFormatId': 'code128',
            'preserveTemplateBarcodeFormat': false,
          }),
      ]);
    controller.selectObject(const FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, 'legacy'));
    await tester.pumpAndSettle();
    final format = find.byKey(const ValueKey('fortune-object-property-barcodeFormatId'));
    await _revealProperty(tester, format);
    final items = tester.widget<DropdownButton<String>>(
      find.descendant(of: format, matching: find.byType(DropdownButton<String>)),
    ).items!.map((item) => item.value);
    expect(items, unorderedEquals(['code128', 'qrCode', 'dataMatrix']));
    final module = find.byKey(const ValueKey('fortune-object-property-moduleScale'));
    await _revealProperty(tester, module);
    expect(tester.widget<TextField>(module).enabled, isFalse);
    final left = find.byKey(const ValueKey('fortune-object-property-left'));
    await _revealProperty(tester, left);
    await tester.enterText(left, '11');
    await _applyProperties(tester, controller);
    expect(controller.objectSelection.activeImage!.extraFields['preserveTemplateBarcodeFormat'], isTrue);
    expect(requests.last.formatId, 'code128');
    expect(requests.last.isGs1, isTrue);
    expect(controller.objectSelection.activeImage!.extraFields['barcodeGs1'], isTrue);
    controller.handleUndo();
    await tester.pumpAndSettle();
    expect(controller.objectSelection.activeImage!.extraFields['barcodeFormatId'], 'code128');
    controller.handleRedo();
    await tester.pumpAndSettle();
    expect(controller.objectSelection.activeImage!.extraFields['preserveTemplateBarcodeFormat'], isTrue);
  });

  for (final format in ['code128', 'qrCode']) {
    testWidgets('barcode $format module controls and forced hidden format preservation', (tester) async {
      final requests = <FortuneBarcodeRequest>[];
      final controller = await _pumpCanvas(tester, requests,
        format: format, withPanel: true);
      await _openDialog(tester);
      await _confirm(tester);
      final original = controller.getSheet(id: 'label')!.images.single;
      expect(original.extraFields['preserveTemplateBarcodeFormat'], isTrue);
      controller.selectObject(FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, original.id));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fortune-object-property-barcode-preserve-template')), findsNothing);
      final module = find.byKey(const ValueKey('fortune-object-property-moduleScale'));
      await _revealProperty(tester, module);
      expect(tester.widget<TextField>(module).enabled, format == 'qrCode');
      if (format == 'qrCode') await tester.enterText(module, '4');
      await _applyProperties(tester, controller);
      final saved = labelSheetDecodeWorkbookSave(
        labelSheetBuildSavePayload(_painter(tester).workbook).encodedWorkbook,
      );
      expect(saved.activeSheet.images.single.extraFields['preserveTemplateBarcodeFormat'], isTrue);
      expect(saved.activeSheet.images.single.extraFields['barcodeFormatId'], format);
    });
  }

  for (final option in [
    (name: 'show-text', field: 'barcode-show-text', metadata: 'barcodeShowText'),
  ]) {
    testWidgets('barcode ${option.name} checkbox-only change applies and saves', (tester) async {
      final requests = <FortuneBarcodeRequest>[];
      final controller = await _pumpCanvas(tester, requests, withPanel: true);
      await _openDialog(tester);
      await _confirm(tester);
      final original = controller.getSheet(id: 'label')!.images.single;
      controller.selectObject(FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, original.id));
      await tester.pumpAndSettle();
      final checkbox = find.byKey(ValueKey('fortune-object-property-${option.field}'));
      await _revealProperty(tester, checkbox);
      expect(tester.widget<CheckboxListTile>(checkbox).value, isFalse);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
      final before = requests.length;
      await _applyProperties(tester, controller);
      expect(requests.length, before + 1);
      final updated = controller.objectSelection.activeImage!;
      expect(updated.extraFields[option.metadata], isTrue);
      if (option.name == 'show-text') {
        expect(requests.last.showHumanReadableText, isTrue);
        expect(updated.src, isNot(original.src));
      }
      expect(updated.extraFields['barcodeText'], '1234');
      expect((updated.width, updated.height), (original.width, original.height));
      final saved = labelSheetDecodeWorkbookSave(
        labelSheetBuildSavePayload(_painter(tester).workbook).encodedWorkbook,
      );
      expect(saved.activeSheet.images.single.extraFields[option.metadata], isTrue);
      controller.handleUndo();
      await tester.pumpAndSettle();
      await _revealProperty(tester, checkbox);
      expect(tester.widget<CheckboxListTile>(checkbox).value, isFalse);
      controller.handleRedo();
      await tester.pumpAndSettle();
      await _revealProperty(tester, checkbox);
      expect(tester.widget<CheckboxListTile>(checkbox).value, isTrue);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
      await _applyProperties(tester, controller);
      expect(controller.objectSelection.activeImage!.extraFields[option.metadata], isFalse);
      if (option.name == 'show-text') {
        expect(requests.last.showHumanReadableText, isFalse);
      }
    });
  }

  testWidgets('failed aspect-only apply keeps original metadata and retryable checkbox draft', (tester) async {
    final requests = <FortuneBarcodeRequest>[];
    var failRender = false;
    final controller = await _pumpCanvas(tester, requests, withPanel: true,
      renderer: (request) async => failRender ? null : await _renderBarcode(request));
    await _openDialog(tester);
    await _confirm(tester);
    final original = controller.getSheet(id: 'label')!.images.single;
    expect(original.extraFields['barcodeAspectLocked'], isTrue);
    controller.selectObject(FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, original.id));
    await tester.pumpAndSettle();
    final lock = find.byKey(const ValueKey('fortune-object-property-aspect-lock'));
    await _revealProperty(tester, lock);
    await tester.tap(lock);
    await tester.pumpAndSettle();
    failRender = true;
    await _applyProperties(tester, controller);
    expect(find.text('바코드를 생성하지 못했습니다.'), findsOneWidget);
    expect(controller.objectSelection.activeImage!.extraFields['barcodeAspectLocked'], isTrue);
    await _revealProperty(tester, lock);
    expect(tester.widget<CheckboxListTile>(lock).value, isFalse);
    failRender = false;
    await _applyProperties(tester, controller);
    expect(controller.objectSelection.activeImage!.extraFields['barcodeAspectLocked'], isFalse);
    expect(controller.objectSelection.activeImage!.width, original.width);
    expect(controller.objectSelection.activeImage!.height, original.height);
  });

  for (final format in ['code128', 'qrCode']) {
    for (final millimeters in [true, false]) {
      for (final locked in [true, false]) {
        testWidgets('insertion aspect=$locked persists for $format in ${millimeters ? 'mm' : 'px'}', (tester) async {
          final requests = <FortuneBarcodeRequest>[];
          final controller = await _pumpCanvas(tester, requests,
            format: format, millimeters: millimeters, withPanel: true);
          await _openDialog(tester);
          if (!locked) await _tapDialog(tester, fortuneBarcodeLinkButtonRect);
          await _enter(tester, 'width', '20');
          await _enter(tester, 'height', '10');
          await _confirm(tester);
          final original = controller.getSheet(id: 'label')!.images.single;
          controller.selectObject(FortuneSheetObjectKey(
            FortuneSheetObjectKind.barcode, original.id));
          await tester.pumpAndSettle();
          final lock = find.byKey(const ValueKey('fortune-object-property-aspect-lock'));
          await _revealProperty(tester, lock);
          expect(tester.widget<CheckboxListTile>(lock).value, locked);
          final width = find.byKey(const ValueKey('fortune-object-property-width'));
          await _revealProperty(tester, width);
          await tester.enterText(width, '40');
          await tester.pump();
          await _applyProperties(tester, controller);
          final updated = controller.objectSelection.activeImage!;
          final expectedWidth = millimeters ? fortuneMillimetersToLogicalPixels(40) : 40.0;
          expect(updated.width, closeTo(expectedWidth, 0.005));
          expect(updated.height, closeTo(locked
              ? expectedWidth * original.height / original.width
              : original.height, 0.005));
          final restored = labelSheetDecodeWorkbookSave(
            labelSheetBuildSavePayload(_painter(tester).workbook).encodedWorkbook,
          ).activeSheet.images.single;
          expect(restored.extraFields['barcodeAspectLocked'], locked);
          expect(restored.extraFields['barcodeBarHeight'], updated.extraFields['barcodeBarHeight']);
        });
      }
    }
  }

  testWidgets('inserted unlocked barcode keeps aspect state in properties and saved workbook', (tester) async {
    final requests = <FortuneBarcodeRequest>[];
    final controller = await _pumpCanvas(tester, requests, withPanel: true);
    await _openDialog(tester);
    await _tapDialog(tester, fortuneBarcodeLinkButtonRect);
    await _enter(tester, 'width', '20');
    await _enter(tester, 'height', '10');
    await _confirm(tester);
    final barcode = controller.getSheet(id: 'label')!.images.single;
    controller.selectObject(FortuneSheetObjectKey(
      FortuneSheetObjectKind.barcode, barcode.id,
    ));
    await tester.pumpAndSettle();
    final lock = find.byKey(const ValueKey('fortune-object-property-aspect-lock'));
    await _revealProperty(tester, lock);
    expect(tester.widget<CheckboxListTile>(lock).value, isFalse);
    expect(barcode.extraFields['barcodeAspectLocked'], isFalse);
    await tester.tap(find.byTooltip('선택한 개체 복제'));
    await tester.pumpAndSettle();
    final duplicate = controller.objectSelection.activeImage!;
    expect(duplicate.id, isNot(barcode.id));
    expect(duplicate.extraFields['barcodeAspectLocked'], isFalse);
    controller.selectObject(FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, barcode.id));
    await tester.pumpAndSettle();
    controller.selectObject(FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, duplicate.id));
    await tester.pumpAndSettle();
    await _revealProperty(tester, lock);
    expect(tester.widget<CheckboxListTile>(lock).value, isFalse);
    await tester.tap(lock);
    await tester.pumpAndSettle();
    expect(controller.objectSelection.activeImage!.extraFields['barcodeAspectLocked'], isFalse);
    await _applyProperties(tester, controller);
    expect(controller.objectSelection.activeImage!.extraFields['barcodeAspectLocked'], isTrue);
    expect(controller.getSheet(id: 'label')!.images.first.extraFields['barcodeAspectLocked'], isFalse);
    controller.handleUndo();
    await tester.pumpAndSettle();
    await _revealProperty(tester, lock);
    expect(tester.widget<CheckboxListTile>(lock).value, isFalse);
    controller.handleRedo();
    await tester.pumpAndSettle();
    await _revealProperty(tester, lock);
    expect(tester.widget<CheckboxListTile>(lock).value, isTrue);
    final restored = labelSheetDecodeWorkbookSave(
      labelSheetBuildSavePayload(_painter(tester).workbook).encodedWorkbook,
    );
    expect(restored.activeSheet.images.first.extraFields['barcodeAspectLocked'], isFalse);
    expect(restored.activeSheet.images.last.extraFields['barcodeAspectLocked'], isTrue);
    final legacy = barcode.copyWith(
      id: 'legacy',
      extraFields: Map<String, Object?>.from(barcode.extraFields)..remove('barcodeAspectLocked'),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final reloaded = await _pumpCanvas(tester, requests, withPanel: true,
      initialImages: [...restored.activeSheet.images, legacy]);
    for (final entry in {barcode.id: false, duplicate.id: true, 'legacy': true}.entries) {
      reloaded.selectObject(FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, entry.key));
      await tester.pumpAndSettle();
      await _revealProperty(tester, lock);
      expect(tester.widget<CheckboxListTile>(lock).value, entry.value);
    }
  });

  testWidgets('custom caption changes PNG text but not barcode ink or payload', (tester) async {
    FortuneBarcodeRequest request(String? caption) => FortuneBarcodeRequest(
      text: '12345679123', formatId: 'code128',
      width: 300, height: 150, rotation: 0, barHeight: 100,
      showHumanReadableText: true, humanReadableText: caption,
    );
    await tester.runAsync(() async {
      final original = await _renderBarcode(request(null));
      final custom = await _renderBarcode(request('2345'));
      final before = image.decodePng(original!.bytes)!;
      final after = image.decodePng(custom!.bytes)!;
      expect(after.width, before.width);
      expect(after.height, before.height);
      expect(custom.bodyHeight, original.bodyHeight);
      var captionDifferences = 0;
      for (var y = 0; y < after.height; y++) {
        for (var x = 0; x < after.width; x++) {
          final changed = after.getPixel(x, y).r != before.getPixel(x, y).r ||
              after.getPixel(x, y).a != before.getPixel(x, y).a;
          if (y < 100) {
            expect(changed, isFalse, reason: 'barcode body pixel $x,$y');
          } else if (changed) {
            captionDifferences++;
          }
        }
      }
      expect(captionDifferences, greaterThan(0));
    });
  });

  for (final millimeters in [true, false]) {
    testWidgets('property height sync keeps explicit overrides in ${millimeters ? 'mm' : 'px'}', (tester) async {
      final requests = <FortuneBarcodeRequest>[];
      final controller = await _pumpCanvas(
        tester, requests, millimeters: millimeters, withPanel: true,
      );
      await _openDialog(tester);
      await _tapDialog(tester, fortuneBarcodeLinkButtonRect);
      await _enter(tester, 'width', '20');
      await _enter(tester, 'height', '10');
      await _confirm(tester);
      final original = controller.getSheet(id: 'label')!.images.single;
      controller.selectObject(FortuneSheetObjectKey(
        FortuneSheetObjectKind.barcode, original.id,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('선택한 개체 복제'));
      await tester.pumpAndSettle();
      final lock = find.byKey(const ValueKey('fortune-object-property-aspect-lock'));
      await _revealProperty(tester, lock);
      expect(tester.widget<CheckboxListTile>(lock).value, isFalse);

      Finder field(String name) => find.byKey(
        ValueKey('fortune-object-property-$name'),
      );
      Future<void> enter(String name, String value) async {
        await _revealProperty(tester, field(name));
        await tester.enterText(field(name), value);
        await tester.pumpAndSettle();
      }
      Future<void> expectBarText(String value) async {
        await _revealProperty(tester, field('barHeight'));
        expect(tester.widget<TextField>(field('barHeight')).controller!.text, value);
      }
      double pixels(double value) =>
          millimeters ? fortuneMillimetersToLogicalPixels(value) : value;
      void expectRendered(double width, double height, double bars) {
        final updated = controller.objectSelection.activeImage!;
        expect(updated.width, closeTo(pixels(width), 0.005));
        expect(updated.height, closeTo(pixels(height), 0.005));
        expect(requests.last.barHeight, closeTo(pixels(bars), 0.005));
        expect(updated.extraFields['barcodeBarHeight'], bars);
        expect(_inkHeight(updated), pixels(bars).round());
        expect(controller.getSheet(id: 'label')!.images.first.src, original.src);
      }

      await enter('height', '15');
      await expectBarText('15');
      await _applyProperties(tester, controller);
      expectRendered(20, 15, 15);
      await enter('height', '20');
      await enter('barHeight', '7');
      await _applyProperties(tester, controller);
      expectRendered(20, 20, 7);
      for (final invalid in ['', '0', '-1', 'NaN']) {
        await enter('height', invalid);
        await expectBarText('7');
      }
      await enter('height', '25');
      await expectBarText('25');
      await enter('barHeight', '8');
      await _applyProperties(tester, controller);
      expectRendered(20, 25, 8);
      await enter('width', '40');
      await expectBarText('8');
      await _applyProperties(tester, controller);
      expectRendered(40, 25, 8);

      await enter('width', '60');
      await _revealProperty(tester, lock);
      await tester.tap(lock);
      await tester.pumpAndSettle();
      await expectBarText('37.5');
      await _revealProperty(tester, lock);
      await tester.tap(lock);
      await tester.pumpAndSettle();
      await expectBarText('25');
      await _revealProperty(tester, lock);
      await tester.tap(lock);
      await tester.pumpAndSettle();
      await enter('barHeight', '9');
      await _applyProperties(tester, controller);
      expectRendered(60, 37.5, 9);
    });
  }

  for (final format in ['code128', 'qrCode']) {
    for (final millimeters in [true, false]) {
      testWidgets('barcode property aspect lock supports $format in ${millimeters ? 'mm' : 'px'}', (tester) async {
        final requests = <FortuneBarcodeRequest>[];
        final controller = await _pumpCanvas(
          tester, requests, format: format, millimeters: millimeters, withPanel: true,
        );
        await _openDialog(tester);
        await _tapDialog(tester, fortuneBarcodeLinkButtonRect);
        await _enter(tester, 'width', '20');
        await _enter(tester, 'height', '10');
        await _confirm(tester);
        final original = _painter(tester).workbook.activeSheet.images.single;
        controller.selectObject(FortuneSheetObjectKey(
          FortuneSheetObjectKind.barcode, original.id,
        ));
        await tester.pumpAndSettle();
        final lock = find.byKey(const ValueKey('fortune-object-property-aspect-lock'));
        await _revealProperty(tester, lock);
        expect(tester.widget<CheckboxListTile>(lock).value, isFalse);
        await tester.tap(lock);
        await tester.pumpAndSettle();
        expect(tester.widget<CheckboxListTile>(lock).value, isTrue);
        expect(tester.widget<CheckboxListTile>(lock).onChanged, isNotNull);

        Future<void> change(String name, String value, double width, double height) async {
          final field = find.byKey(ValueKey('fortune-object-property-$name'));
          await _revealProperty(tester, field);
          await tester.enterText(field, value);
          await tester.pumpAndSettle();
          await _applyProperties(tester, controller);
          double pixels(double size) => millimeters
              ? fortuneMillimetersToLogicalPixels(size) : size;
          final updated = controller.objectSelection.activeImage!;
          expect(updated.width, closeTo(pixels(width), 0.005));
          expect(updated.height, closeTo(pixels(height), 0.005));
          expect(requests.last.width, closeTo(pixels(width), 0.005));
          expect(requests.last.height, closeTo(pixels(height), 0.005));
          expect(updated.extraFields['barcodeBarHeight'],
              format == 'code128' ? height : 10);
          expect(requests.last.moduleScale, 3);
          expect(updated.extraFields['barcodeFormatId'], format);
        }

        await change('width', '40', 40, 20);
        await change('height', '15', 30, 15);
        await _revealProperty(tester, lock);
        final rendersBeforeToggle = requests.length;
        await tester.tap(lock);
        await tester.pumpAndSettle();
        expect(tester.widget<CheckboxListTile>(lock).value, isFalse);
        expect(requests.length, rendersBeforeToggle);
        await change('width', '50', 50, 15);
        await _revealProperty(tester, lock);
        expect(tester.widget<CheckboxListTile>(lock).value, isFalse);
        await change('height', '25', 50, 25);
        await _revealProperty(tester, lock);
        await tester.tap(lock);
        await tester.pumpAndSettle();
        await change('width', '60', 60, 30);
        await change('rotation', '1', 60, 30);
        final payload = labelSheetBuildSavePayload(_painter(tester).workbook);
        final saved = labelSheetDecodeWorkbookSave(payload.encodedWorkbook).activeSheet.images.single;
        expect(saved.width, closeTo(requests.last.width, 0.005));
        expect(saved.height, closeTo(requests.last.height, 0.005));
        expect(saved.extraFields['rotation'], 1);
        controller.handleUndo();
        await tester.pumpAndSettle();
        expect(controller.objectSelection.activeImage!.extraFields['rotation'], 0);
        controller.handleRedo();
        await tester.pumpAndSettle();
        expect(controller.objectSelection.activeImage!.extraFields['rotation'], 1);
      });
    }
  }

  for (final imported in [false, true]) {
    test('barcode height units match preview and native print${imported ? ' for RTF import' : ''}', () async {
      final height = fortuneMillimetersToLogicalPixels(10);
      final barcode = FortuneImage(
        id: 'barcode',
        src: '',
        left: 10,
        top: 10,
        width: fortuneMillimetersToLogicalPixels(20),
        height: height,
        extraFields: {
          'fortuneBarcode': true,
          'barcodeText': '1234',
          'barcodeFormatId': 'code128',
          'barcodeBarHeight': imported ? height : 10,
          'rtfBarcodeDecoded': imported,
          'itemCodePreviewResolved': true,
          'barcodeShowText': false,
        },
      );
      final sheet = FortuneSheet(
        id: 'label',
        name: 'Label',
        extraFields: const {
          fortuneSheetGridClientWidthMmKey: 150,
          fortuneSheetGridClientHeightMmKey: 150,
        },
        images: [barcode],
      );
      expect(fortuneBarcodeBarHeightInLogicalPixels(barcode, geometryUsesMillimeters: true),
          closeTo(height, 0.001));
      FortuneBarcodeRequest? request;
      await debugRenderItemOutputPreviewBarcodesForTesting(
        FortuneWorkbook(sheets: [sheet]),
        renderer: (value) async {
          request = value;
          return _renderBarcode(value);
        },
      );
      expect(request!.barHeight, closeTo(height, 0.001));
      final preparation = prepareLabelSheetEzplPrint(
        sheet: sheet,
        settings: const FortuneSettings(),
        physicalSize: const FortuneSheetGridClientPhysicalSize(widthMm: 150, heightMm: 150),
        metrics: const LabelSheetPrintPageMetrics(labelWidthMm: 150, labelHeightMm: 150, dpi: 203.2),
        options: const LabelSheetPrintOptions(
          copies: 1, leftMarginMm: 0, topMarginMm: 0, extraAreaMm: 0,
          autoSpacingPercent: null, orientation: LabelSheetPrintOrientation.horizontal,
        ),
      );
      final command = preparation.descriptors.single.command;
      expect(command, contains(',80,0,0,1234\r\n'));
    });
  }

  for (final mode in ['mm', 'px', 'rtf']) {
    testWidgets('duplicated barcode rotation preserves ink and resize updates it in $mode', (tester) async {
      final millimeters = mode != 'px';
      final requests = <FortuneBarcodeRequest>[];
      final initialImages = <FortuneImage>[];
      if (mode == 'rtf') {
        final width = fortuneMillimetersToLogicalPixels(20);
        final height = fortuneMillimetersToLogicalPixels(10);
        final rendered = await tester.runAsync(() => _renderBarcode(FortuneBarcodeRequest(
          text: '1234', formatId: 'code128', width: width, height: height,
          rotation: 0, barHeight: height,
        )));
        initialImages.add(FortuneImage(
          id: 'rtf_barcode', src: 'data:image/png;base64,${base64Encode(rendered!.bytes)}',
          left: 10, top: 10, width: width, height: height,
          extraFields: {
            'fortuneBarcode': true, 'rtfBarcodeDecoded': true,
            'barcodeText': '1234', 'barcodeFormatId': 'code128',
            'barcodeBarHeight': height,
          },
        ));
      }
      final controller = await _pumpCanvas(
        tester, requests, millimeters: millimeters, withPanel: true,
        initialImages: initialImages,
      );
      if (initialImages.isEmpty) {
        await _openDialog(tester);
        await _tapDialog(tester, fortuneBarcodeLinkButtonRect);
        await _enter(tester, 'width', '20');
        await _enter(tester, 'height', '10');
        await _confirm(tester);
      }
      final original = _painter(tester).workbook.activeSheet.images.single;
      controller.selectObject(FortuneSheetObjectKey(
        FortuneSheetObjectKind.barcode, original.id,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('선택한 개체 복제'));
      await tester.pumpAndSettle();
      final duplicate = controller.objectSelection.activeImage!;
      expect(duplicate.id, isNot(original.id));
      expect(duplicate.src, original.src);
      for (final angle in [1, 2]) {
        final list = find.descendant(
          of: find.byType(FortuneObjectLayerPanel), matching: find.byType(ListView),
        ).last;
        await tester.drag(list, const Offset(0, 1200));
        await tester.pumpAndSettle();
        final rotation = find.byKey(const ValueKey('fortune-object-property-rotation'));
        await tester.scrollUntilVisible(rotation, 100, scrollable: find.descendant(
          of: list, matching: find.byType(Scrollable),
        ).first);
        await tester.enterText(rotation, '$angle');
        await tester.pumpAndSettle();
        final apply = find.byKey(const ValueKey('fortune-object-property-apply'));
        await tester.drag(list, const Offset(0, -900));
        await tester.pumpAndSettle();
        await tester.ensureVisible(apply);
        await tester.pump();
        await tester.runAsync(() async {
          await tester.tap(apply);
          final timer = Stopwatch()..start();
          while (controller.barcodePropertyRenderPending) {
            if (timer.elapsed > const Duration(seconds: 5)) {
              fail('Barcode property render did not finish.');
            }
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        await tester.pumpAndSettle();
        expect(requests.last.barHeight, closeTo(original.height, 0.001));
        final updated = controller.objectSelection.activeImage!;
        expect(updated.extraFields['rotation'], angle);
        expect((updated.width, updated.height), (original.width, original.height));
        expect(updated.extraFields['barcodeBarHeight'],
            closeTo(mode == 'rtf' ? original.height : 10, 0.001));
        expect(_inkHeight(updated), _inkHeight(original));
        final payload = labelSheetBuildSavePayload(_painter(tester).workbook);
        final saved = labelSheetDecodeWorkbookSave(payload.encodedWorkbook);
        expect(_inkHeight(saved.activeSheet.images.last), _inkHeight(original));
        expect(saved.activeSheet.images.first.src, original.src);
      }
      controller.handleUndo();
      await tester.pumpAndSettle();
      expect(controller.objectSelection.activeImage!.extraFields['rotation'], 1);
      controller.handleRedo();
      await tester.pumpAndSettle();
      expect(controller.objectSelection.activeImage!.extraFields['rotation'], 2);
      expect(_inkHeight(controller.objectSelection.activeImage!), _inkHeight(original));
      final heightField = find.byKey(
        const ValueKey('fortune-object-property-height'),
      );
      await _revealProperty(tester, heightField);
      await tester.enterText(heightField, '15');
      await tester.pumpAndSettle();
      await _applyProperties(tester, controller);
      final resized = controller.objectSelection.activeImage!;
      final expectedHeight = millimeters
          ? fortuneMillimetersToLogicalPixels(15) : 15.0;
      expect(requests.last.barHeight, closeTo(expectedHeight, 0.005));
      expect(resized.height, closeTo(expectedHeight, 0.005));
      expect(resized.width, closeTo(
        original.extraFields['barcodeAspectLocked'] == false
            ? original.width : expectedHeight * 2, 0.005));
      expect(resized.extraFields['barcodeBarHeight'],
          closeTo(mode == 'rtf' ? expectedHeight : 15, 0.005));
      final unrotated = image.decodePng(base64Decode(resized.src.split(',').last))!;
      expect(unrotated.height, expectedHeight.round());
      expect(_inkHeight(resized), expectedHeight.round());
      expect(resized.extraFields['rotation'], 2);
      final savedResize = labelSheetDecodeWorkbookSave(
        labelSheetBuildSavePayload(_painter(tester).workbook).encodedWorkbook,
      );
      expect(_inkHeight(savedResize.activeSheet.images.last), expectedHeight.round());
      expect(savedResize.activeSheet.images.first.src, original.src);
      controller.handleUndo();
      await tester.pumpAndSettle();
      expect(_inkHeight(controller.objectSelection.activeImage!), _inkHeight(original));
      controller.handleRedo();
      await tester.pumpAndSettle();
      expect(_inkHeight(controller.objectSelection.activeImage!), expectedHeight.round());
      expect(tester.takeException(), isNull);
    });
  }

  for (final millimeters in [true, false]) {
    testWidgets(
      'barcode insertion renders distinct 10 and 20 heights in ${millimeters ? 'mm' : 'px'}',
      (tester) async {
        final requests = <FortuneBarcodeRequest>[];
        final controller = await _pumpCanvas(
          tester, requests, millimeters: millimeters,
        );
        double pixels(double size) =>
            millimeters ? fortuneMillimetersToLogicalPixels(size) : size;
        for (final height in [10, 20]) {
          await _openDialog(tester);
          await _tapDialog(tester, fortuneBarcodeLinkButtonRect);
          await _enter(tester, 'width', '20');
          await _enter(tester, 'height', '$height');
          expect(
            tester.widget<EditableText>(_input('bar-height')).controller.text,
            '$height',
          );
          await _confirm(tester);
          final inserted = _painter(tester).workbook.activeSheet.images.last;
          expect(inserted.width, closeTo(pixels(20), 0.001));
          expect(inserted.height, closeTo(pixels(height.toDouble()), 0.001));
          expect(inserted.extraFields['barcodeBarHeight'], height);
          expect(inserted.extraFields[fortuneBarcodeObjectIdExtraKey], isNull);
          expect(requests.last.barHeight, closeTo(inserted.height, 0.001));
          expect(_inkHeight(inserted), pixels(height.toDouble()).round());
        }
        final workbook = _painter(tester).workbook;
        expect(workbook.activeSheet.images, hasLength(2));
        final payload = labelSheetBuildSavePayload(workbook);
        final saved = labelSheetDecodeWorkbookSave(payload.encodedWorkbook);
        for (var index = 0; index < 2; index++) {
          final barcode = saved.activeSheet.images[index];
          expect(barcode.extraFields['barcodeBarHeight'], (index + 1) * 10);
          expect(_inkHeight(barcode), pixels((index + 1) * 10.0).round());
        }
        controller.handleUndo();
        await tester.pumpAndSettle();
        expect(_painter(tester).workbook.activeSheet.images, hasLength(1));
        controller.handleRedo();
        await tester.pumpAndSettle();
        expect(_painter(tester).workbook.activeSheet.images, hasLength(2));
        expect(_inkHeight(_painter(tester).workbook.activeSheet.images.last),
            pixels(20).round());
      },
    );
  }

  testWidgets('aspect-linked dimensions sync bar height but explicit height wins', (
    tester,
  ) async {
    final requests = <FortuneBarcodeRequest>[];
    await _pumpCanvas(tester, requests);
    await _openDialog(tester);
    await _enter(tester, 'width', '60');
    expect(tester.widget<EditableText>(_input('height')).controller.text, '20');
    expect(tester.widget<EditableText>(_input('bar-height')).controller.text, '20');
    await _enter(tester, 'height', '30');
    expect(tester.widget<EditableText>(_input('width')).controller.text, '90');
    expect(tester.widget<EditableText>(_input('bar-height')).controller.text, '30');
    await _tapDialog(tester, fortuneBarcodeLinkButtonRect);
    await _enter(tester, 'width', '20');
    expect(tester.widget<EditableText>(_input('bar-height')).controller.text, '30');
    await _enter(tester, 'height', '20');
    await _enter(tester, 'bar-height', '7');
    await _enter(tester, 'height', '');
    await _enter(tester, 'height', '0');
    expect(tester.widget<EditableText>(_input('bar-height')).controller.text, '7');
    await _enter(tester, 'height', '20');
    await _enter(tester, 'bar-height', '7');
    await _confirm(tester);
    expect(requests.single.height, closeTo(fortuneMillimetersToLogicalPixels(20), 0.001));
    expect(requests.single.barHeight, closeTo(fortuneMillimetersToLogicalPixels(7), 0.001));
    final barcode = _painter(tester).workbook.activeSheet.images.single;
    expect(barcode.extraFields['barcodeBarHeight'], 7);
    expect(_inkHeight(barcode), fortuneMillimetersToLogicalPixels(7).round());
  });

  testWidgets('explicit bar height and human readable text survive save reload', (
    tester,
  ) async {
    final requests = <FortuneBarcodeRequest>[];
    await _pumpCanvas(tester, requests);
    await _openDialog(tester);
    await _tapDialog(tester, fortuneBarcodeLinkButtonRect);
    await _enter(tester, 'width', '20');
    await _enter(tester, 'height', '20');
    await _enter(tester, 'bar-height', '7');
    await _tapDialog(tester, fortuneBarcodeShowTextCheckboxRect);
    await _confirm(tester);
    expect(requests.single.showHumanReadableText, isTrue);
    expect(requests.single.barHeight, closeTo(fortuneMillimetersToLogicalPixels(7), 0.001));
    final payload = labelSheetBuildSavePayload(_painter(tester).workbook);
    final saved = labelSheetDecodeWorkbookSave(payload.encodedWorkbook);
    final barcode = saved.activeSheet.images.single;
    expect(barcode.extraFields['barcodeBarHeight'], 7);
    expect(barcode.extraFields['barcodeShowText'], isTrue);
    expect(barcode.extraFields['heightMm'], 20);
    expect(barcode.extraFields[fortuneBarcodeBodyHeightExtraKey],
        fortuneMillimetersToLogicalPixels(7).round());
    expect(barcode.extraFields[fortuneBarcodeBodyRatioExtraKey], lessThan(1));
    expect(image.decodePng(base64Decode(barcode.src.split(',').last))!.height,
        fortuneMillimetersToLogicalPixels(20).round());
  });

  testWidgets('QR dimensions preserve module scale without a bar height input', (
    tester,
  ) async {
    final requests = <FortuneBarcodeRequest>[];
    await _pumpCanvas(tester, requests, format: 'qrCode');
    await _openDialog(tester);
    await _enter(tester, 'width', '20');
    await _enter(tester, 'height', '30');
    expect(_input('bar-height'), findsNothing);
    expect(tester.widget<EditableText>(_input('width')).controller.text, '30');
    expect(tester.widget<EditableText>(_input('module-scale')).controller.text, '3');
    await _confirm(tester);
    final request = requests.single;
    expect(request.width, closeTo(fortuneMillimetersToLogicalPixels(30), 0.001));
    expect(request.height, request.width);
    expect(request.moduleScale, 3);
    expect(request.barHeight, closeTo(fortuneMillimetersToLogicalPixels(10), 0.001));
  });
}
