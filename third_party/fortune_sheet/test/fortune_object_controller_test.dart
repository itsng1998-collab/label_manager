import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fortune_sheet/src/fortune_sheet_canvas.dart';
import 'package:fortune_sheet/src/fortune_sheet_model.dart';
import 'package:fortune_sheet/src/fortune_sheet_codec.dart';
import 'package:fortune_sheet/src/fortune_object_layer_panel.dart';
import 'package:fortune_sheet/src/fortune_sheet_painter.dart';

const _testPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/p9sAAAAASUVORK5CYII=';

FortuneSheetPainter fortuneSheetPainter(WidgetTester tester) {
  return tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<FortuneSheetPainter>()
      .single;
}

Future<void> revealObjectProperty(WidgetTester tester, Finder field) async {
  final list = find.descendant(
    of: find.byType(FortuneObjectLayerPanel),
    matching: find.byType(ListView),
  ).last;
  await tester.drag(list, const Offset(0, 1200));
  await tester.pump();
  await tester.scrollUntilVisible(
    field,
    100,
    scrollable: find.descendant(
      of: list, matching: find.byType(Scrollable),
    ).first,
  );
  await tester.pump();
}

void main() {
  test('barcode input filter follows ZXing writer character sets', () {
    expect(fortuneFilterBarcodeInput('EAN-13', '12A한34'), '1234');
    expect(fortuneFilterBarcodeInput('UPC-A', '0-12 3'), '0123');
    expect(fortuneFilterBarcodeInput('I2OF5', '12AB34'), '1234');
    expect(
      fortuneFilterBarcodeInput('codabar', 'A12B한C/tN*E'),
      'A12BC/N*E',
    );
    expect(fortuneFilterBarcodeInput('code39', 'Ab-12한'), 'Ab-12');
    expect(fortuneFilterBarcodeInput('code93', 'ab_12한'), 'ab_12');
    expect(fortuneFilterBarcodeInput('code128', 'ab\n12한'), 'ab\n12');
    expect(fortuneFilterBarcodeInput('qrCode', '한글-123'), '한글-123');
  });

  test('barcode objects use unfiltered bitmap scaling', () {
    expect(
      fortuneObjectImageFilterQuality(FortuneSheetObjectKind.barcode),
      FilterQuality.none,
    );
    expect(
      fortuneObjectImageFilterQuality(FortuneSheetObjectKind.image),
      FilterQuality.medium,
    );
  });

  test('connection choices dedupe options and mark stale current values', () {
    final choices = fortuneObjectConnectionChoices(
      options: const [
        FortuneObjectConnectionOption(value: ' Logo ', label: '회사 로고'),
        FortuneObjectConnectionOption(value: 'logo', label: '중복'),
      ],
      legacyIds: const [' LOGO ', 'Legacy'],
      currentValue: 'Missing',
    );

    expect(choices.map((choice) => choice.value), [
      '',
      'Logo',
      'Legacy',
      'Missing',
    ]);
    expect(choices[1].label, '회사 로고');
    expect(choices.last.label, '연결 끊김 (Missing)');
    expect(choices.last.stale, isTrue);
  });

  testWidgets('narrow barcode property panel constrains connection dropdown', (
    tester,
  ) async {
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'barcode_1',
              src: 'data:image/png;base64,$_testPngBase64',
              left: 20,
              top: 20,
              width: 120,
              height: 60,
              extraFields: {
                'fortuneBarcode': true,
                fortuneBarcodeObjectIdExtraKey: 'BARCODE_WITH_LONG_ID',
                'barcodeText': '1234567890',
                'barcodeFormatId': 'code128',
              },
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 500,
              height: 600,
              child: FortuneSheetCanvas(
                workbook: workbook,
                controller: controller,
              ),
            ),
            SizedBox(
              width: 160,
              height: 600,
              child: FortuneObjectLayerPanel(
                controller: controller,
                barcodeObjectOptions: const [
                  FortuneObjectConnectionOption(
                    value: 'BARCODE_WITH_LONG_ID',
                    label: '폭보다 긴 바코드 연결 항목',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    controller.selectObject(
      const FortuneSheetObjectKey(
        FortuneSheetObjectKind.barcode,
        'barcode_1',
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey('fortune-object-property-connectionId')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('barcode property regenerates on relink and unlink, preserving object settings', (tester) async {
    final controller = FortuneSheetController();
    final requests = <FortuneBarcodeRequest>[];
    const regenerated =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j1ioAAAAASUVORK5CYII=';
    const formats = [
      FortuneBarcodeFormatOption(id: 'code128', label: 'Code128'),
      FortuneBarcodeFormatOption(id: 'qrCode', label: 'QR'),
      FortuneBarcodeFormatOption(id: 'ean8', label: 'EAN8'),
    ];
    const connections = [
      FortuneObjectConnectionOption(
        value: '#2DBARCODE', label: '2D 바코드 (#2DBARCODE)',
        formatId: 'qrCode', formatLabel: 'QR',
        showHumanReadableText: true,
      ),
    ];
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(showToolbar: false, showFormulaBar: false),
      sheets: [
        FortuneSheet(id: 's1', name: 'Sheet1', images: const [
          FortuneImage(id: 'literal', src: 'data:image/png;base64,$_testPngBase64',
            left: 20.12345, top: 20.54321, width: 120.12345, height: 60.54321,
            extraFields: {
              'fortuneBarcode': true, 'barcodeText': '1234',
              'barcodeFormatId': 'code128', 'barcodeBarHeight': 10,
              'rotation': 15.12345, 'barcodeAspectLocked': false,
              'barcodeLeadingText': '[', 'barcodeTrailingText': ']',
              'barcodeModuleScale': 2.12345,
              'barcodeHumanReadableFontFamily': 'Arial',
              'barcodeHumanReadableFontSize': 12.12345,
            }),
        ]),
      ],
    );
    await tester.pumpWidget(MaterialApp(
      home: Row(children: [
        SizedBox(width: 500, height: 700, child: FortuneSheetCanvas(
          workbook: workbook, controller: controller,
          barcodeFormats: formats, barcodeObjectOptions: connections,
          barcodeRenderer: (request) async {
            requests.add(request);
            return FortuneBarcodeRenderResult(bytes: base64Decode(regenerated));
          },
        )),
        SizedBox(width: 300, height: 700, child: FortuneObjectLayerPanel(
          controller: controller, barcodeFormats: formats,
          barcodeObjectOptions: connections,
        )),
      ]),
    ));
    const key = FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, 'literal');
    controller.selectObject(key);
    await tester.pump();
    final connection = find.byKey(const ValueKey('fortune-object-property-connectionId'));
    await revealObjectProperty(tester, connection);
    await tester.tap(connection);
    await tester.pumpAndSettle();
    await tester.tap(find.text('2D 바코드 (#2DBARCODE)').last);
    await tester.pumpAndSettle();
    final format = find.byKey(const ValueKey('fortune-object-property-barcodeFormatId'));
    await revealObjectProperty(tester, format);
    expect(tester.widget<DropdownButtonFormField<String>>(format).initialValue, 'qrCode');
    final data = find.byKey(const ValueKey('fortune-object-property-barcodeText'));
    await revealObjectProperty(tester, data);
    expect(tester.widget<TextField>(data).controller!.text, 'ITEM');
    expect(requests, isEmpty);
    final apply = find.byKey(const ValueKey('fortune-object-property-apply'));
    await revealObjectProperty(tester, apply);
    tester.widget<FilledButton>(apply).onPressed!();
    await tester.pumpAndSettle();
    final saved = fortuneSheetPainter(tester).workbook;
    final request = requests.single;
    expect((request.formatId, request.text, request.showHumanReadableText), ('qrCode', 'ITEM', true));
    final linked = saved.activeSheet.images.single;
    final original = workbook.activeSheet.images.single;
    expect(linked.src, 'data:image/png;base64,$regenerated');
    expect((linked.left, linked.top, linked.width, linked.height),
      (original.left, original.top, original.width, original.height));
    for (final field in [
      'rotation', 'barcodeAspectLocked', 'barcodeLeadingText', 'barcodeTrailingText',
      'barcodeModuleScale', 'barcodeHumanReadableFontFamily', 'barcodeHumanReadableFontSize',
    ]) {
      expect(linked.extraFields[field], original.extraFields[field], reason: field);
    }
    expect(linked.extraFields[fortuneBarcodeObjectIdExtraKey], '#2DBARCODE');
    expect(linked.extraFields['barcodeFormatId'], 'qrCode');
    expect(linked.extraFields['barcodeText'], 'ITEM');
    expect(linked.extraFields['barcodeShowText'], isTrue);
    final restored = FortuneSheetCodec.workbookFromJson(FortuneSheetCodec.workbookToJson(saved));
    expect(restored.activeSheet.images.single.extraFields[fortuneBarcodeObjectIdExtraKey], '#2DBARCODE');
    await tester.tapAt(tester.getTopLeft(find.byType(FortuneSheetCanvas)) + const Offset(300, 400));
    await tester.pump();
    controller.selectObject(key);
    await tester.pump();
    await revealObjectProperty(tester, connection);
    expect(tester.widget<DropdownButtonFormField<String>>(connection).initialValue, '#2DBARCODE');
    await revealObjectProperty(tester, format);
    await tester.tap(format);
    await tester.pumpAndSettle();
    await tester.tap(find.text('EAN8').last);
    await tester.pumpAndSettle();
    await revealObjectProperty(tester, apply);
    tester.widget<FilledButton>(apply).onPressed!();
    await tester.pumpAndSettle();
    expect((requests.last.formatId, requests.last.text), ('ean8', '1234567'));
    expect(controller.objectSelection.activeImage!.extraFields[fortuneBarcodeObjectIdExtraKey], '#2DBARCODE');
    await revealObjectProperty(tester, connection);
    await tester.tap(connection);
    await tester.pumpAndSettle();
    await tester.tap(find.text('연결 안함').last);
    await tester.pumpAndSettle();
    await revealObjectProperty(tester, apply);
    tester.widget<FilledButton>(apply).onPressed!();
    await tester.pumpAndSettle();
    expect(requests, hasLength(3));
    expect(requests.last.formatId, 'ean8');
    expect(controller.objectSelection.activeImage!.extraFields['barcodeFormatId'], 'ean8');
    expect(controller.objectSelection.activeImage!.extraFields[fortuneBarcodeObjectIdExtraKey], isNull);
    controller.handleUndo();
    await tester.pump();
    expect(controller.objectSelection.activeImage!.extraFields[fortuneBarcodeObjectIdExtraKey], '#2DBARCODE');
    controller.handleRedo();
    await tester.pump();
    expect(controller.objectSelection.activeImage!.extraFields[fortuneBarcodeObjectIdExtraKey], isNull);
  });

  testWidgets('GS1 connection changes regenerate the bitmap and survive undo', (
    tester,
  ) async {
    final controller = FortuneSheetController();
    final requests = <FortuneBarcodeRequest>[];
    const formats = [
      FortuneBarcodeFormatOption(id: 'code128', label: 'CODE128'),
    ];
    const connections = [
      FortuneObjectConnectionOption(value: '#GS1', label: 'GS1', isGs1: true),
      FortuneObjectConnectionOption(value: '#PLAIN', label: 'Plain'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 500,
              height: 700,
              child: FortuneSheetCanvas(
                controller: controller,
                barcodeFormats: formats,
                barcodeObjectOptions: connections,
                barcodeRenderer: (request) async {
                  requests.add(request);
                  return FortuneBarcodeRenderResult(
                    bytes: base64Decode(_testPngBase64),
                  );
                },
                workbook: FortuneWorkbook(
                  settings: const FortuneSettings(
                    showToolbar: false,
                    showFormulaBar: false,
                  ),
                  sheets: [
                    FortuneSheet(
                      id: 's1',
                      name: 'Sheet1',
                      images: const [
                        FortuneImage(
                          id: 'barcode',
                          src: 'data:image/png;base64,$_testPngBase64',
                          left: 20,
                          top: 20,
                          width: 120,
                          height: 60,
                          extraFields: {
                            'fortuneBarcode': true,
                            'barcodeText': '0108809357930266',
                            'barcodeFormatId': 'code128',
                            'barcodeBarHeight': 10,
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 300,
              height: 700,
              child: FortuneObjectLayerPanel(
                controller: controller,
                barcodeFormats: formats,
                barcodeObjectOptions: connections,
              ),
            ),
          ],
        ),
      ),
    );
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, 'barcode'),
    );
    await tester.pump();
    for (final mode in [
      (label: 'GS1', value: '#GS1', gs1: true),
      (label: 'Plain', value: '#PLAIN', gs1: false),
    ]) {
      final connection = find.byKey(
        const ValueKey('fortune-object-property-connectionId'),
      );
      await revealObjectProperty(tester, connection);
      await tester.tap(connection);
      await tester.pumpAndSettle();
      await tester.tap(find.text(mode.label).last);
      await tester.pumpAndSettle();
      final apply = find.byKey(const ValueKey('fortune-object-property-apply'));
      await revealObjectProperty(tester, apply);
      tester.widget<FilledButton>(apply).onPressed!();
      await tester.pumpAndSettle();
      expect(requests.last.isGs1, mode.gs1);
      final image = controller.objectSelection.activeImage!;
      expect(image.extraFields['barcodeGs1'], mode.gs1);
      expect(image.extraFields[fortuneBarcodeObjectIdExtraKey], mode.value);
      final saved = FortuneSheetCodec.workbookFromJson(
        FortuneSheetCodec.workbookToJson(fortuneSheetPainter(tester).workbook),
      );
      expect(
        saved.activeSheet.images.single.extraFields['barcodeGs1'],
        mode.gs1,
      );
    }
    expect(requests, hasLength(2));
    controller.handleUndo();
    await tester.pump();
    expect(
      controller.objectSelection.activeImage!.extraFields['barcodeGs1'],
      isTrue,
    );
    controller.handleRedo();
    await tester.pump();
    expect(
      controller.objectSelection.activeImage!.extraFields['barcodeGs1'],
      isFalse,
    );
  });

  testWidgets('removing barcode property draft does not notify while tree is locked', (tester) async {
    final controller = FortuneSheetController();
    late StateSetter updateHost;
    var showPanel = true;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, setState) {
        updateHost = setState;
        return Column(children: [
          Expanded(child: Row(children: [
            SizedBox(width: 500, child: FortuneSheetCanvas(
              controller: controller,
              workbook: FortuneWorkbook(
                settings: const FortuneSettings(showToolbar: false, showFormulaBar: false),
                sheets: [
                  FortuneSheet(id: 's1', name: 'Sheet1', images: const [
                    FortuneImage(id: 'barcode', src: 'data:image/png;base64,$_testPngBase64',
                      left: 20, top: 20, width: 120, height: 60,
                      extraFields: {'fortuneBarcode': true, 'barcodeText': '1234', 'barcodeFormatId': 'code128'}),
                  ]),
                ],
              ),
            )),
            if (showPanel)
              SizedBox(width: 300, child: FortuneObjectLayerPanel(controller: controller)),
          ])),
          AnimatedBuilder(animation: controller, builder: (context, child) => const Text('Observer')),
        ]);
      }),
    ));
    controller.selectObject(const FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, 'barcode'));
    await tester.pump();
    final text = find.byKey(const ValueKey('fortune-object-property-barcodeText'));
    await revealObjectProperty(tester, text);
    await tester.enterText(text, 'DRAFT');
    await tester.pump();
    updateHost(() => showPanel = false);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(controller.finalizeActiveObjectPropertyDraft(), isTrue);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'controller publishes immutable exact object selection snapshots',
    (tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final controller = FortuneSheetController();
      var notifications = 0;
      controller.addListener(() => notifications += 1);
      final workbook = FortuneWorkbook(
        settings: const FortuneSettings(
          showToolbar: false,
          showFormulaBar: false,
        ),
        sheets: [
          FortuneSheet(
            id: 's1',
            name: 'Sheet1',
            images: const [
              FortuneImage(
                id: 'image_1',
                src: 'data:image/png;base64,',
                left: 120,
                top: 50,
                width: 40,
                height: 30,
                extraFields: {'zOrder': 2.0},
              ),
            ],
            shapes: const [
              FortuneShape(
                id: 'rect_1',
                kind: FortuneShapeKind.rectangle,
                left: 100,
                top: 50,
                width: 80,
                height: 30,
                fillColor: '#FFFFFF',
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 900,
            height: 700,
            child: FortuneSheetCanvas(
              workbook: workbook,
              controller: controller,
            ),
          ),
        ),
      );

      FortuneSheetPainter painter() {
        return tester
            .widgetList<CustomPaint>(
              find.descendant(
                of: find.byType(FortuneSheetCanvas),
                matching: find.byType(CustomPaint),
              ),
            )
            .map((paint) => paint.painter)
            .whereType<FortuneSheetPainter>()
            .single;
      }

      expect(notifications, 1);
      expect(controller.objectSelection.attached, isTrue);
      expect(controller.objectSelection.activeKey, isNull);
      expect(controller.objectSelection.selectedKeys, isEmpty);
      expect(() => controller.dispose(), throwsStateError);

      final topLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
      await tester.tapAt(topLeft + const Offset(156, 85));
      await tester.pump();

      const key = FortuneSheetObjectKey(
        FortuneSheetObjectKind.rectangle,
        'rect_1',
      );
      expect(notifications, 2);
      expect(controller.objectSelection.activeKey, key);
      expect(controller.objectSelection.selectedKeys, {key});
      expect(
        () => controller.objectSelection.selectedKeys.add(key),
        throwsUnsupportedError,
      );

      await tester.tapAt(topLeft + const Offset(186, 85));
      await tester.pump();

      const imageKey = FortuneSheetObjectKey(
        FortuneSheetObjectKind.image,
        'image_1',
      );
      expect(notifications, 3);
      expect(controller.objectSelection.activeKey, imageKey);
      expect(controller.objectSelection.selectedKeys, {imageKey});
      expect(controller.objectSelection.objects.map((object) => object.key), [
        key,
        imageKey,
      ]);
      expect(
        () => controller.objectSelection.objects.clear(),
        throwsUnsupportedError,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(notifications, 4);
      expect(controller.objectSelection.activeKey, key);
      expect(controller.objectSelection.selectedKeys, {key});

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(notifications, 5);
      expect(controller.objectSelection.activeKey, imageKey);
      expect(controller.objectSelection.selectedKeys, {imageKey});

      controller.selectObject(key);
      await tester.pump();
      expect(notifications, 6);
      expect(controller.objectSelection.activeKey, key);

      controller.sendSelectedObjectsToBack();
      await tester.pump();
      expect(notifications, 6);

      controller.bringSelectedObjectsToFront();
      await tester.pump();
      expect(notifications, 7);
      expect(controller.objectSelection.objects.map((object) => object.key), [
        imageKey,
        key,
      ]);

      controller.sendSelectedObjectsToBack();
      await tester.pump();
      expect(notifications, 8);
      expect(controller.objectSelection.objects.map((object) => object.key), [
        key,
        imageKey,
      ]);

      controller.deleteSelectedObjects();
      await tester.pump();
      expect(notifications, 9);
      expect(controller.objectSelection.activeKey, imageKey);
      expect(controller.objectSelection.selectedKeys, {imageKey});
      expect(painter().workbook.activeSheet.shapes, isEmpty);
      expect(painter().workbook.activeSheet.images, hasLength(1));

      await tester.pumpWidget(const SizedBox.shrink());
      expect(notifications, 10);
      expect(controller.objectSelection.attached, isFalse);
      expect(controller.objectSelection.activeKey, isNull);
      controller.dispose();
    },
  );

  testWidgets('object layer panel selects and deletes mixed typed objects', (
    tester,
  ) async {
    String? clipboardText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardText =
              (call.arguments as Map<Object?, Object?>)['text'] as String?;
          return null;
        }
        if (call.method == 'Clipboard.getData') {
          return <String, Object?>{'text': clipboardText};
        }
        return null;
      },
    );
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'image_1',
              src: 'data:image/png;base64,',
              left: 20,
              top: 20,
              width: 30,
              height: 30,
              extraFields: {'zOrder': 2.0},
            ),
          ],
          shapes: const [
            FortuneShape(
              id: 'rect_1',
              kind: FortuneShapeKind.rectangle,
              left: 60,
              top: 20,
              width: 30,
              height: 30,
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 700,
              child: FortuneSheetCanvas(
                workbook: workbook,
                controller: controller,
              ),
            ),
            SizedBox(
              width: 300,
              height: 700,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );

    expect(find.text('이미지 1'), findsOneWidget);
    expect(find.text('사각형 1'), findsOneWidget);
    expect(find.text('이미지 image_1'), findsNothing);
    expect(find.text('사각형 rect_1'), findsNothing);

    await tester.tap(find.text('사각형 1'));
    await tester.pump();
    final propertyTitle = tester.widget<Text>(
      find.byKey(const ValueKey('fortune-object-property-title')),
    );
    final titleSpan = propertyTitle.textSpan! as TextSpan;
    expect(titleSpan.toPlainText(), '사각형 속성 (사각형 1)');
    expect(titleSpan.children![0].style!.fontWeight, FontWeight.w600);
    expect(titleSpan.children![1].style?.fontWeight, isNull);
    expect(
      controller.objectSelection.activeKey,
      const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'rect_1'),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('이미지 1'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(controller.objectSelection.selectedKeys, {
      const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'rect_1'),
      const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1'),
    });

    controller.duplicateSelectedObjects();
    await tester.pump();
    expect(
      controller.objectSelection.objects.map((object) => object.key),
      hasLength(4),
    );
    const duplicateImageKey = FortuneSheetObjectKey(
      FortuneSheetObjectKind.image,
      'image_2',
    );
    const duplicateShapeKey = FortuneSheetObjectKey(
      FortuneSheetObjectKind.rectangle,
      'rect_2',
    );
    expect(find.text('이미지 2'), findsOneWidget);
    expect(find.text('사각형 2'), findsOneWidget);
    expect(controller.objectSelection.selectedKeys, {
      duplicateImageKey,
      duplicateShapeKey,
    });
    expect(controller.objectSelection.activeKey, duplicateImageKey);
    expect(
      controller.objectSelection.objects
          .map((object) => object.key)
          .toList(growable: false),
      [
        const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'rect_1'),
        const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1'),
        duplicateShapeKey,
        duplicateImageKey,
      ],
    );

    await tester.tap(find.byTooltip('선택한 개체 삭제'));
    await tester.pump();
    expect(find.text('사각형 2'), findsNothing);
    expect(find.text('이미지 2'), findsNothing);
    expect(find.text('사각형 1'), findsOneWidget);
    expect(find.text('이미지 1'), findsOneWidget);
    expect(controller.objectSelection.selectedKeys, {
      const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1'),
    });

    await tester.tap(find.text('이미지 1'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.text('이미지 2'), findsOneWidget);
    expect(controller.objectSelection.selectedKeys, {
      const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_2'),
    });

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('object panel splitter resizes panes and hides internal id', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'image_1',
              src: 'data:image/png;base64,',
              left: 20,
              top: 20,
              width: 30,
              height: 30,
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 700,
              child: FortuneSheetCanvas(
                workbook: workbook,
                controller: controller,
              ),
            ),
            SizedBox(
              width: 300,
              height: 700,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('이미지 1'));
    await tester.pump();

    expect(find.text('개체 ID'), findsNothing);
    final rotation = find.byKey(
      const ValueKey('fortune-object-property-rotation'),
    );
    final replacement = find.byKey(
      const ValueKey('fortune-object-property-replace-file'),
    );
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await tester.pump();
    expect(
      tester.getTopLeft(replacement).dy - tester.getBottomLeft(rotation).dy,
      closeTo(10, 0.5),
    );

    final layerPane = find.byKey(
      const ValueKey('fortune-object-panel-layer-pane'),
    );
    final splitter = find.byKey(
      const ValueKey('fortune-object-panel-splitter'),
    );
    final initialHeight = tester.getSize(layerPane).height;
    final gesture = await tester.startGesture(tester.getCenter(splitter));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    final dragStartHeight = tester.getSize(layerPane).height;
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(dragStartHeight, closeTo(initialHeight + 20, 0.1));
    expect(tester.getSize(layerPane).height, closeTo(initialHeight + 80, 0.1));
    await gesture.up();

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('cell selection clears every typed object selection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'image_1',
              src: 'data:image/png;base64,',
              left: 400,
              top: 400,
              width: 30,
              height: 30,
            ),
            FortuneImage(
              id: 'barcode_1',
              src: 'data:image/png;base64,',
              left: 440,
              top: 400,
              width: 30,
              height: 30,
              extraFields: {'fortuneBarcode': true},
            ),
          ],
          lines: const [
            FortuneLine(id: 'line_1', x1: 400, y1: 450, x2: 430, y2: 450),
          ],
          shapes: const [
            FortuneShape(
              id: 'rect_1',
              kind: FortuneShapeKind.rectangle,
              left: 440,
              top: 450,
              width: 30,
              height: 30,
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(workbook: workbook, controller: controller),
        ),
      ),
    );

    const imageKey = FortuneSheetObjectKey(
      FortuneSheetObjectKind.image,
      'image_1',
    );
    controller.selectObject(imageKey);
    await tester.pump();
    await tester.tapAt(const Offset(100, 200));
    await tester.pump();
    expect(controller.objectSelection.selectedKeys, isEmpty);

    const lineKey = FortuneSheetObjectKey(
      FortuneSheetObjectKind.line,
      'line_1',
    );
    controller.selectObject(lineKey);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tapAt(const Offset(120, 220));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(controller.objectSelection.selectedKeys, isEmpty);

    const rectangleKey = FortuneSheetObjectKey(
      FortuneSheetObjectKind.rectangle,
      'rect_1',
    );
    controller.selectObject(rectangleKey);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tapAt(const Offset(140, 240));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.objectSelection.selectedKeys, isEmpty);

    const barcodeKey = FortuneSheetObjectKey(
      FortuneSheetObjectKind.barcode,
      'barcode_1',
    );
    controller.selectObject(barcodeKey);
    await tester.pump();
    await tester.tapAt(const Offset(160, 260));
    await tester.pump();
    expect(controller.objectSelection.selectedKeys, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('object layer panel reorders selected objects', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'image_1',
              src: 'data:image/png;base64,',
              left: 20,
              top: 20,
              width: 30,
              height: 30,
              extraFields: {fortuneSheetObjectZOrderExtraKey: 1.0},
            ),
            FortuneImage(
              id: 'image_2',
              src: 'data:image/png;base64,',
              left: 60,
              top: 20,
              width: 30,
              height: 30,
              extraFields: {fortuneSheetObjectZOrderExtraKey: 2.0},
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 700,
              child: FortuneSheetCanvas(
                workbook: workbook,
                controller: controller,
              ),
            ),
            SizedBox(
              width: 300,
              height: 700,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('이미지 1'));
    await tester.pump();
    expect(
      controller.objectSelection.activeKey,
      const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1'),
    );

    await tester.tap(find.byTooltip('맨 앞으로'));
    await tester.pump();
    expect(
      controller.objectSelection.objects.map((object) => object.key),
      [
        const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_2'),
        const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1'),
      ],
    );

    await tester.tap(find.byTooltip('맨 뒤로'));
    await tester.pump();
    expect(
      controller.objectSelection.objects.map((object) => object.key),
      [
        const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1'),
        const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_2'),
      ],
    );

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('controller commits line and shape properties atomically', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          lines: const [
            FortuneLine(id: 'line_1', x1: 10, y1: 20, x2: 40, y2: 50),
          ],
          shapes: const [
            FortuneShape(
              id: 'round_1',
              kind: FortuneShapeKind.roundedRectangle,
              left: 60,
              top: 20,
              width: 80,
              height: 40,
              fillColor: '#FFFFFF',
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(workbook: workbook, controller: controller),
        ),
      ),
    );

    FortuneWorkbook paintedWorkbook() {
      return tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<FortuneSheetPainter>()
          .single
          .workbook;
    }

    const lineKey = FortuneSheetObjectKey(
      FortuneSheetObjectKind.line,
      'line_1',
    );
    controller.selectObject(lineKey);
    await tester.pump();
    expect(controller.objectSelection.activeLine?.id, 'line_1');
    expect(controller.objectSelection.activeShape, isNull);

    controller.updateSelectedLine(
      x1: 15,
      y1: -4,
      x2: 45,
      y2: 55,
      strokeColor: '#abcdef',
    );
    await tester.pump();
    var line = paintedWorkbook().activeSheet.lines.single;
    expect((line.x1, line.y1, line.x2, line.y2), (15, 0, 45, 55));
    expect(line.strokeColor, '#ABCDEF');

    controller.updateSelectedLine(
      x1: 15,
      y1: 0,
      x2: 45,
      y2: 55,
      strokeColor: '#ABCDEF',
    );
    controller.handleUndo();
    await tester.pump();
    line = paintedWorkbook().activeSheet.lines.single;
    expect((line.x1, line.y1, line.x2, line.y2), (10, 20, 40, 50));

    const shapeKey = FortuneSheetObjectKey(
      FortuneSheetObjectKind.roundedRectangle,
      'round_1',
    );
    controller.selectObject(shapeKey);
    await tester.pump();
    expect(controller.objectSelection.activeLine, isNull);
    expect(controller.objectSelection.activeShape?.id, 'round_1');

    controller.updateSelectedShape(
      top: -3,
      rotationDegrees: -45,
      fillColor: null,
      cornerRadiusMm: 8,
    );
    await tester.pump();
    var shape = paintedWorkbook().activeSheet.shapes.single;
    expect(shape.top, 0);
    expect(shape.rotationDegrees, 315);
    expect(shape.fillColor, isNull);
    expect(shape.cornerRadiusMm, 8);

    controller.updateSelectedShape(width: 1);
    controller.handleUndo();
    await tester.pump();
    shape = paintedWorkbook().activeSheet.shapes.single;
    expect(shape.top, 20);
    expect(shape.rotationDegrees, 0);
    expect(shape.fillColor, '#FFFFFF');
    expect(shape.cornerRadiusMm, 0);
  });

  testWidgets('controller commits image properties atomically', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'image_1',
              src: 'data:image/png;base64,AA==',
              left: 20,
              top: 30,
              width: 80,
              height: 40,
              extraFields: {
                fortuneImageObjectIdExtraKey: 'OLD',
                'crop': {'left': 0.1},
              },
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(workbook: workbook, controller: controller),
        ),
      ),
    );

    const key = FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1');
    controller.selectObject(key);
    controller.updateSelectedImage(
      left: -5,
      top: -3,
      width: 120,
      height: 60,
      rotationDegrees: -45,
      connectionId: ' NEW ',
    );
    await tester.pump();

    final image = controller.objectSelection.activeImage!;
    expect(
      (image.left, image.top, image.width, image.height),
      (-5, 0, 120, 60),
    );
    expect(image.extraFields['rotation'], 315);
    expect(image.extraFields[fortuneImageObjectIdExtraKey], 'NEW');
    expect(image.extraFields['crop'], {'left': 0.1});

    controller.updateSelectedImage(width: 1);
    controller.handleUndo();
    await tester.pump();
    final restored = controller.objectSelection.activeImage!;
    expect(
      (restored.left, restored.top, restored.width, restored.height),
      (20, 30, 80, 40),
    );
    expect(restored.extraFields[fortuneImageObjectIdExtraKey], 'OLD');
    expect(restored.extraFields['crop'], {'left': 0.1});
  });

  testWidgets('controller replaces image file only for the captured owner', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();

    final picker = Completer<FortuneImagePickResult?>();
    var pickerCalls = 0;
    var throwPickerError = true;
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'image_1',
              src: 'old-src',
              left: 20,
              top: 30,
              width: 80,
              height: 40,
              extraFields: {
                fortuneImageObjectIdExtraKey: 'LOGO',
                'rotation': 90,
                'crop': {'left': 0.1},
              },
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            workbook: workbook,
            controller: controller,
            imagePicker: () {
              if (pickerCalls++ == 0) return picker.future;
              if (throwPickerError) throw StateError('picker failed');
              return Future<FortuneImagePickResult?>.value();
            },
          ),
        ),
      ),
    );
    const key = FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1');
    controller.selectObject(key);
    expect(controller.objectSelection.activeImage?.id, 'image_1');
    final replacement = controller.replaceSelectedImageFile();
    final replaced = await tester.runAsync(() async {
      picker.complete(
        FortuneImagePickResult(
          bytes: base64Decode(_testPngBase64),
          fileName: 'new.png',
          mimeType: 'image/png',
          width: 1,
          height: 1,
        ),
      );
      return replacement;
    });
    expect(replaced, isTrue);
    await tester.pump();

    final image = controller.objectSelection.activeImage!;
    expect(image.src, 'data:image/png;base64,$_testPngBase64');
    expect(
      (image.left, image.top, image.width, image.height),
      (20, 30, 80, 40),
    );
    expect(image.extraFields[fortuneImageObjectIdExtraKey], 'LOGO');
    expect(image.extraFields['rotation'], 90);
    expect(image.extraFields['crop'], {'left': 0.1});
    expect(
      (image.extraFields['originWidth'], image.extraFields['originHeight']),
      (1, 1),
    );
    expect(await controller.replaceSelectedImageFile(), isFalse);
    expect(controller.activeImagePickerFailed, isTrue);
    throwPickerError = false;
    expect(await controller.replaceSelectedImageFile(), isFalse);
    expect(controller.activeImagePickerFailed, isFalse);
  });

  testWidgets('image picker rejects an undo redo ABA owner', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final picker = Completer<FortuneImagePickResult?>();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            controller: controller,
            imagePicker: () => picker.future,
            workbook: FortuneWorkbook(
              settings: const FortuneSettings(
                showToolbar: false,
                showFormulaBar: false,
              ),
              sheets: [
                FortuneSheet(
                  id: 's1',
                  name: 'Sheet1',
                  images: const [
                    FortuneImage(
                      id: 'image_1',
                      src: 'old-src',
                      left: 20,
                      top: 30,
                      width: 80,
                      height: 40,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    const key = FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1');
    controller.selectObject(key);
    controller.updateSelectedImage(left: 40);
    await tester.pump();
    final replacement = controller.replaceSelectedImageFile();

    controller.handleUndo();
    await tester.pump();
    controller.handleRedo();
    await tester.pump();
    final result = await tester.runAsync(() async {
      picker.complete(
        FortuneImagePickResult(
          bytes: base64Decode(_testPngBase64),
          fileName: 'new.png',
          mimeType: 'image/png',
        ),
      );
      return replacement;
    });

    expect(result, isFalse);
    expect(controller.objectSelection.activeImage!.src, 'old-src');
  });

  testWidgets('image picker error is ignored after sheet owner changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final picker = Completer<FortuneImagePickResult?>();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            controller: controller,
            imagePicker: () => picker.future,
            workbook: FortuneWorkbook(
              settings: const FortuneSettings(
                showToolbar: false,
                showFormulaBar: false,
              ),
              sheets: [
                for (final id in ['s1', 's2'])
                  FortuneSheet(
                    id: id,
                    name: id,
                    images: const [
                      FortuneImage(
                        id: 'image_1',
                        src: 'image',
                        left: 20,
                        top: 20,
                        width: 40,
                        height: 30,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    const key = FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1');
    controller.selectObject(key);
    final replacement = controller.replaceSelectedImageFile();
    controller.activateSheet(id: 's2');
    controller.selectObject(key);
    await tester.pump();

    final replaced = await tester.runAsync(() async {
      picker.completeError(StateError('picker failed'));
      return replacement;
    });
    await tester.pump();

    expect(replaced, isFalse);
    expect(controller.objectSelection.sheetId, 's2');
    expect(controller.objectSelection.activeKey, key);
    expect(controller.activeImagePickerFailed, isFalse);
  });

  test('detached controller rejects property draft registration', () {
    final controller = FortuneSheetController();
    controller.registerActiveObjectPropertyDraft(
      owner: Object(),
      key: const FortuneSheetObjectKey(
        FortuneSheetObjectKind.rectangle,
        'shape_1',
      ),
      finalize: () => true,
      discard: () {},
      project: () => FortunePropertyDraftProjection.change,
    );

    expect(controller.hasActiveObjectPropertyDraft, isFalse);
    expect(controller.activePropertyDraftKey, isNull);
    expect(
      controller.activePropertyDraftProjection,
      FortunePropertyDraftProjection.noChange,
    );
    expect(controller.projectedCanUndo, isFalse);
  });

  testWidgets('image modifier body and handle toggle without geometry draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            controller: controller,
            workbook: FortuneWorkbook(
              settings: const FortuneSettings(
                showToolbar: false,
                showFormulaBar: false,
              ),
              sheets: [
                FortuneSheet(
                  id: 's1',
                  name: 'Sheet1',
                  images: const [
                    FortuneImage(
                      id: 'image_1',
                      src: '',
                      left: 20,
                      top: 30,
                      width: 80,
                      height: 40,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    const key = FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1');
    controller.selectObject(key);
    await tester.pump();
    final canvasTopLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
    const imageBody = Offset(46 + 60, 20 + 30 + 20);
    const imageHandle = Offset(46 + 20 + 80, 20 + 30 + 40);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tapAt(canvasTopLeft + imageBody);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.objectSelection.activeKey, key);
    expect(controller.objectSelection.activeImage!.left, 20);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final gesture = await tester.startGesture(
      canvasTopLeft + imageHandle,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(20, 20));
    await gesture.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final image = controller.objectSelection.activeImage!;
    expect(controller.objectSelection.activeKey, key);
    expect((image.width, image.height), (80, 40));
  });

  testWidgets('selected member context menu preserves multi selection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            controller: controller,
            workbook: FortuneWorkbook(
              settings: const FortuneSettings(
                showToolbar: false,
                showFormulaBar: false,
              ),
              sheets: [
                FortuneSheet(
                  id: 's1',
                  name: 'Sheet1',
                  shapes: const [
                    FortuneShape(
                      id: 'a',
                      kind: FortuneShapeKind.rectangle,
                      left: 20,
                      top: 20,
                      width: 40,
                      height: 30,
                      fillColor: '#FFFFFF',
                    ),
                    FortuneShape(
                      id: 'b',
                      kind: FortuneShapeKind.rectangle,
                      left: 80,
                      top: 20,
                      width: 40,
                      height: 30,
                      fillColor: '#FFFFFF',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    const a = FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'a');
    const b = FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'b');
    controller.selectObject(a);
    controller.toggleObject(b);
    await tester.pump();
    final canvasTopLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
    final gesture = await tester.startGesture(
      canvasTopLeft + const Offset(46 + 100, 20 + 35),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pump();

    expect(controller.objectSelection.selectedKeys, {a, b});
    expect(controller.objectSelection.activeKey, b);

    final painter = fortuneSheetPainter(tester);
    final editRect = fortuneContextMenuItemRect(
      painter.contextMenuAt!,
      fortuneContextEditRectangleCommand,
      painter.contextMenuItems,
    )!;
    await tester.tapAt(canvasTopLeft + editRect.center);
    await tester.pump();

    expect(controller.objectSelection.selectedKeys, {b});
    expect(controller.objectSelection.activeKey, b);
  });

  testWidgets('read-only object menu disables mutation commands', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            controller: controller,
            workbook: FortuneWorkbook(
              settings: const FortuneSettings(
                allowEdit: false,
                showToolbar: false,
                showFormulaBar: false,
              ),
              sheets: [
                FortuneSheet(
                  id: 's1',
                  name: 'Sheet1',
                  shapes: const [
                    FortuneShape(
                      id: 'shape_1',
                      kind: FortuneShapeKind.rectangle,
                      left: 20,
                      top: 20,
                      width: 40,
                      height: 30,
                      fillColor: '#FFFFFF',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final canvasTopLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
    final gesture = await tester.startGesture(
      canvasTopLeft + const Offset(46 + 40, 20 + 35),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pump();
    final painter = fortuneSheetPainter(tester);

    expect(painter.contextMenuAt, isNotNull);
    expect(
      painter.contextMenuDisabledItems,
      containsAll(<String>{
        fortuneContextEditRectangleCommand,
        fortuneContextDuplicateImageCommand,
        fortuneContextDeleteImageCommand,
        fortuneContextBringToFrontCommand,
        fortuneContextBringForwardCommand,
        fortuneContextSendBackwardCommand,
        fortuneContextSendToBackCommand,
      }),
    );
  });

  testWidgets('empty canvas context menu preserves image selection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            controller: controller,
            workbook: FortuneWorkbook(
              settings: const FortuneSettings(
                showToolbar: false,
                showFormulaBar: false,
              ),
              sheets: [
                FortuneSheet(
                  id: 's1',
                  name: 'Sheet1',
                  images: const [
                    FortuneImage(
                      id: 'image_1',
                      src: 'image',
                      left: 20,
                      top: 20,
                      width: 40,
                      height: 30,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    const key = FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1');
    controller.selectObject(key);
    await tester.pump();

    final canvasTopLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
    final gesture = await tester.startGesture(
      canvasTopLeft + const Offset(400, 300),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pump();

    expect(controller.objectSelection.activeKey, key);
    expect(controller.objectSelection.selectedKeys, {key});
  });

  testWidgets('image context delete applies to the mixed selected set', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            controller: controller,
            workbook: FortuneWorkbook(
              settings: const FortuneSettings(
                showToolbar: false,
                showFormulaBar: false,
              ),
              sheets: [
                FortuneSheet(
                  id: 's1',
                  name: 'Sheet1',
                  images: const [
                    FortuneImage(
                      id: 'image_1',
                      src: 'image',
                      left: 20,
                      top: 20,
                      width: 40,
                      height: 30,
                    ),
                  ],
                  lines: const [
                    FortuneLine(id: 'line_1', x1: 100, y1: 20, x2: 140, y2: 20),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    const imageKey = FortuneSheetObjectKey(
      FortuneSheetObjectKind.image,
      'image_1',
    );
    const lineKey = FortuneSheetObjectKey(
      FortuneSheetObjectKind.line,
      'line_1',
    );
    controller.selectObject(lineKey);
    controller.toggleObject(imageKey);
    await tester.pump();

    final canvasTopLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
    final gesture = await tester.startGesture(
      canvasTopLeft + const Offset(46 + 40, 20 + 35),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pump();
    final painter = fortuneSheetPainter(tester);
    final deleteRect = fortuneContextMenuItemRect(
      painter.contextMenuAt!,
      fortuneContextDeleteImageCommand,
      painter.contextMenuItems,
    )!;
    await tester.tapAt(canvasTopLeft + deleteRect.center);
    await tester.pump();

    expect(controller.objectSelection.objects, isEmpty);
  });

  testWidgets('canvas arrow moves an active image', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            controller: controller,
            workbook: FortuneWorkbook(
              settings: const FortuneSettings(
                showToolbar: false,
                showFormulaBar: false,
              ),
              sheets: [
                FortuneSheet(
                  id: 's1',
                  name: 'Sheet1',
                  images: const [
                    FortuneImage(
                      id: 'image_1',
                      src: 'image',
                      left: 20,
                      top: 20,
                      width: 40,
                      height: 30,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    const key = FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1');
    controller.selectObject(key);
    controller.focusCanvas();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();

    expect(controller.objectSelection.activeImage!.left, 21);
    expect(controller.projectedCanUndo, isTrue);
  });

  testWidgets('read-only property controls stay selectable and immutable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 900,
              child: FortuneSheetCanvas(
                controller: controller,
                workbook: FortuneWorkbook(
                  settings: const FortuneSettings(
                    allowEdit: false,
                    showToolbar: false,
                    showFormulaBar: false,
                  ),
                  sheets: [
                    FortuneSheet(
                      id: 's1',
                      name: 'Sheet1',
                      lines: const [
                        FortuneLine(
                          id: 'line_1',
                          x1: 20,
                          y1: 20,
                          x2: 20,
                          y2: 20,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 300,
              height: 900,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.line, 'line_1'),
    );
    await tester.pump();

    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('fortune-object-property-x1')),
          )
          .readOnly,
      isTrue,
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('fortune-object-property-angle')),
          )
          .readOnly,
      isTrue,
    );
    expect(find.byType(SelectableText), findsWidgets);
  });

  testWidgets('line angle property rotates endpoint while preserving length', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 900,
              child: FortuneSheetCanvas(
                controller: controller,
                workbook: FortuneWorkbook(
                  settings: const FortuneSettings(
                    showToolbar: false,
                    showFormulaBar: false,
                  ),
                  sheets: [
                    FortuneSheet(
                      id: 's1',
                      name: 'Sheet1',
                      lines: const [
                        FortuneLine(
                          id: 'line_1',
                          x1: 20,
                          y1: 20,
                          x2: 50,
                          y2: 20,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 300,
              height: 900,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.line, 'line_1'),
    );
    await tester.pump();

    final angleField = find.byKey(
      const ValueKey('fortune-object-property-angle'),
    );
    final strokeWidthField = find.byKey(
      const ValueKey('fortune-object-property-strokeWidth'),
    );
    expect(tester.widget<TextField>(angleField).controller?.text, '0');
    await tester.enterText(angleField, '90');
    await tester.drag(find.byType(ListView).last, const Offset(0, -600));
    await tester.pump();
    expect(tester.widget<TextField>(strokeWidthField).controller?.text, '1');
    expect(
      tester.widget<TextField>(strokeWidthField).decoration?.suffixText,
      'px',
    );
    await tester.enterText(strokeWidthField, '2');
    await tester.tap(
      find.byKey(const ValueKey('fortune-object-property-apply')),
    );
    await tester.pump();

    final line = controller.objectSelection.activeLine!;
    expect(line.x1, 20);
    expect(line.y1, 20);
    expect(line.x2, closeTo(20, 0.0001));
    expect(line.y2, closeTo(50, 0.0001));
    expect(
      line.strokeWidthMm,
      closeTo(fortuneLogicalPixelsToMillimeters(2), 0.000001),
    );
    expect(controller.projectedCanUndo, isTrue);
  });

  testWidgets('read-only multiple selection actions are disabled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 900,
              child: FortuneSheetCanvas(
                controller: controller,
                workbook: FortuneWorkbook(
                  settings: const FortuneSettings(
                    allowEdit: false,
                    showToolbar: false,
                    showFormulaBar: false,
                  ),
                  sheets: [
                    FortuneSheet(
                      id: 's1',
                      name: 'Sheet1',
                      lines: const [
                        FortuneLine(id: 'a', x1: 20, y1: 20, x2: 40, y2: 20),
                        FortuneLine(id: 'b', x1: 20, y1: 40, x2: 40, y2: 40),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 300,
              height: 900,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.line, 'a'),
    );
    controller.toggleObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.line, 'b'),
    );
    await tester.pump();

    for (final button in tester.widgetList<OutlinedButton>(
      find.byType(OutlinedButton),
    )) {
      expect(button.onPressed, isNull);
    }
  });

  testWidgets('overlay presentation suppresses active object toolbar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          shapes: const [
            FortuneShape(
              id: 'shape_1',
              kind: FortuneShapeKind.rectangle,
              left: 20,
              top: 20,
              width: 40,
              height: 30,
              fillColor: '#FFFFFF',
            ),
          ],
        ),
      ],
    );
    Future<void> pump(FortuneObjectPanelPresentation presentation) {
      return tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 900,
            height: 700,
            child: FortuneSheetCanvas(
              controller: controller,
              workbook: workbook,
              objectPanelPresentation: presentation,
            ),
          ),
        ),
      );
    }

    await pump(FortuneObjectPanelPresentation.hidden);
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'shape_1'),
    );
    await tester.pump();
    expect(fortuneSheetPainter(tester).activeObjectKey, isNotNull);

    await pump(FortuneObjectPanelPresentation.overlay);
    expect(fortuneSheetPainter(tester).activeObjectKey, isNull);
    expect(controller.objectSelection.activeKey, isNotNull);
  });

  testWidgets('object panel toolbar button toggles open and close requests', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    var openRequests = 0;
    var closeRequests = 0;
    const toolbarItems = [fortuneToolbarObjectPanelCommand];
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(toolbarItems: toolbarItems),
      sheets: [FortuneSheet(id: 's1', name: 'Sheet1')],
    );

    Future<void> pump(FortuneObjectPanelPresentation presentation) =>
        tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 900,
              height: 700,
              child: FortuneSheetCanvas(
                workbook: workbook,
                objectPanelPresentation: presentation,
                onOpenObjectPanelRequest: (_) => openRequests += 1,
                onCloseObjectPanelRequest: () => closeRequests += 1,
              ),
            ),
          ),
        );

    final toolbarRect = fortuneVisibleToolbarItemRects(
      900,
      items: toolbarItems,
    ).single.value;
    await pump(FortuneObjectPanelPresentation.hidden);
    final topLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
    await tester.tapAt(topLeft + toolbarRect.center);
    await tester.pump();
    expect(openRequests, 1);
    expect(closeRequests, 0);

    await pump(FortuneObjectPanelPresentation.overlay);
    await tester.tapAt(topLeft + toolbarRect.center);
    await tester.pump();
    expect(openRequests, 1);
    expect(closeRequests, 1);
  });

  testWidgets('selected image has no active object toolbar hit target', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final panelRequests = <FortuneObjectPanelOpenRequest>[];
    final workbook = FortuneWorkbook(
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'image_1',
              src: 'image',
              left: 20,
              top: 20,
              width: 40,
              height: 30,
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            controller: controller,
            workbook: workbook,
            onOpenObjectPanelRequest: panelRequests.add,
          ),
        ),
      ),
    );
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1'),
    );
    await tester.pump();
    final topLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
    final painter = fortuneSheetPainter(tester);
    final imageRect = ui.Rect.fromLTWH(46 + 20, 20 + 20, 40, 30);
    final toggleRect = fortuneActiveImageToolbarItemRect(
      imageRect,
      const Size(900, 700),
      fortuneContextToggleLayerPanelCommand,
      fortuneActiveImageToolbarItems(
        painter.workbook.activeSheet.images.single,
      ),
    )!;
    await tester.tapAt(topLeft + toggleRect.center);
    await tester.pump();

    expect(panelRequests, isEmpty);
  });

  testWidgets(
    'image right click exposes all object commands',
    (tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final controller = FortuneSheetController();
      final workbook = FortuneWorkbook(
        settings: const FortuneSettings(
          showToolbar: false,
          showFormulaBar: false,
        ),
        sheets: [
          FortuneSheet(
            id: 's1',
            name: 'Sheet1',
            images: const [
              FortuneImage(
                id: 'image_1',
                src: 'image',
                left: 20,
                top: 20,
                width: 40,
                height: 30,
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 900,
            height: 700,
            child: FortuneSheetCanvas(
              controller: controller,
              workbook: workbook,
            ),
          ),
        ),
      );
      final topLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
      final contextGesture = await tester.startGesture(
        topLeft + const Offset(86, 55),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await contextGesture.up();
      await tester.pump();

      expect(fortuneSheetPainter(tester).contextMenuItems, [
        fortuneContextEditImageCommand,
        '|',
        fortuneContextDuplicateImageCommand,
        fortuneContextDeleteImageCommand,
        '|',
        fortuneContextBringToFrontCommand,
        fortuneContextBringForwardCommand,
        fortuneContextSendBackwardCommand,
        fortuneContextSendToBackCommand,
      ]);
    },
  );

  testWidgets('multiple object selection remains active without toolbar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            controller: controller,
            workbook: FortuneWorkbook(
              settings: const FortuneSettings(
                showToolbar: false,
                showFormulaBar: false,
              ),
              sheets: [
                FortuneSheet(
                  id: 's1',
                  name: 'Sheet1',
                  lines: const [
                    FortuneLine(id: 'a', x1: 20, y1: 20, x2: 40, y2: 20),
                    FortuneLine(id: 'b', x1: 20, y1: 40, x2: 40, y2: 40),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.line, 'a'),
    );
    controller.toggleObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.line, 'b'),
    );
    await tester.pump();

    expect(fortuneSheetPainter(tester).activeObjectKey, isNull);
  });

  test('selected object layer enablement uses the whole selected set', () {
    final sheet = FortuneSheet(
      id: 's1',
      name: 'Sheet1',
      lines: const [
        FortuneLine(id: 'front', x1: 0, y1: 0, x2: 10, y2: 0, zOrder: 3),
        FortuneLine(id: 'middle', x1: 0, y1: 10, x2: 10, y2: 10, zOrder: 2),
        FortuneLine(id: 'back', x1: 0, y1: 20, x2: 10, y2: 20, zOrder: 1),
      ],
    );
    final selected = <FortuneSheetObjectKey>{
      const FortuneSheetObjectKey(FortuneSheetObjectKind.line, 'front'),
      const FortuneSheetObjectKey(FortuneSheetObjectKind.line, 'back'),
    };

    expect(
      fortuneSelectedObjectCommandEnabled(
        sheet,
        selected,
        fortuneContextBringForwardCommand,
      ),
      isTrue,
    );
    expect(
      fortuneSelectedObjectCommandEnabled(
        sheet,
        selected,
        fortuneContextBringToFrontCommand,
      ),
      isTrue,
    );
  });

  testWidgets('public capture finalizes active property draft first', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 1200,
              child: FortuneSheetCanvas(
                controller: controller,
                workbook: FortuneWorkbook(
                  settings: const FortuneSettings(
                    showToolbar: false,
                    showFormulaBar: false,
                  ),
                  sheets: [
                    FortuneSheet(
                      id: 's1',
                      name: 'Sheet1',
                      shapes: const [
                        FortuneShape(
                          id: 'shape_1',
                          kind: FortuneShapeKind.rectangle,
                          left: 10,
                          top: 10,
                          width: 40,
                          height: 20,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 300,
              height: 1200,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('사각형 1'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('fortune-object-property-width')),
      '75',
    );

    final capture = await tester.runAsync(
      () => controller.captureRangeAsPng(
        const FortuneRange(
          rowStart: 0,
          rowEnd: 0,
          columnStart: 0,
          columnEnd: 0,
        ),
      ),
    );

    expect(capture, isNotNull);
    expect(capture!.sheet.shapes.single.width, 75);
    expect(controller.hasActiveObjectPropertyDraft, isFalse);
  });

  testWidgets('controller renders selected barcode properties atomically', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    FortuneBarcodeRequest? request;
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'barcode_1',
              src: 'old-src',
              left: 20,
              top: 30,
              width: 80,
              height: 40,
              extraFields: {
                'fortuneBarcode': true,
                fortuneBarcodeObjectIdExtraKey: 'OLD',
                'barcodeText': 'OLD-TEXT',
                'custom': {'keep': true},
              },
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            workbook: workbook,
            controller: controller,
            barcodeFormats: const [
              FortuneBarcodeFormatOption(id: 'CODE128', label: 'Code 128'),
            ],
            barcodeRenderer: (value) async {
              request = value;
              return FortuneBarcodeRenderResult(
                bytes: base64Decode(_testPngBase64),
                pixelWidth: 120,
                pixelHeight: 60,
                bodyTop: 2,
                bodyHeight: 44,
              );
            },
          ),
        ),
      ),
    );
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, 'barcode_1'),
    );
    final rendered = await controller.renderSelectedBarcode(
      text: '12345',
      formatId: 'CODE128',
      left: -5,
      top: -3,
      width: 120,
      height: 60,
      rotationDegrees: 405,
      moduleScale: 4,
      barHeight: 22,
      leadingText: 'L',
      trailingText: 'R',
      showHumanReadableText: true,
      humanReadableFontFamily: 'Pretendard',
      humanReadableFontSize: 16,
      connectionId: ' NEW ',
      preserveTemplateFormat: true,
    );
    await tester.pump();

    expect(rendered, isTrue);
    expect(
      (request?.text, request?.formatId, request?.rotation),
      ('12345', 'CODE128', 45),
    );
    expect((request?.moduleScale, request?.barHeight), (4, 22));
    expect((request?.leadingText, request?.trailingText), ('L', 'R'));
    expect(request?.showHumanReadableText, isTrue);
    expect(request?.humanReadableFontFamily, 'Pretendard');
    expect(request?.humanReadableFontSize, 16);

    var image = controller.objectSelection.activeImage!;
    expect(
      (image.left, image.top, image.width, image.height),
      (-5, 0, 120, 60),
    );
    expect(image.extraFields[fortuneBarcodeObjectIdExtraKey], 'NEW');
    expect(image.extraFields['barcodeFormatLabel'], 'Code 128');
    expect(image.extraFields['preserveTemplateBarcodeFormat'], isTrue);
    expect(image.extraFields['custom'], {'keep': true});
    expect(
      image.extraFields[fortuneBarcodeBodyRatioExtraKey],
      closeTo(44 / 60, 0.0001),
    );

    controller.handleUndo();
    await tester.pump();
    image = controller.objectSelection.activeImage!;
    expect(
      (image.left, image.top, image.width, image.height),
      (20, 30, 80, 40),
    );
    expect(image.extraFields['barcodeText'], 'OLD-TEXT');
  });

  testWidgets('barcode property render blocks a second pending request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final mutationEnablement = <bool>[];
    controller.addListener(() {
      mutationEnablement.add(controller.objectMutationEnabled);
    });
    final renders = <Completer<FortuneBarcodeRenderResult?>>[];
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'barcode_1',
              src: 'old-src',
              left: 20,
              top: 30,
              width: 80,
              height: 40,
              extraFields: {'fortuneBarcode': true, 'barcodeText': 'OLD'},
            ),
          ],
          lines: const [
            FortuneLine(id: 'line_1', x1: 10, y1: 10, x2: 30, y2: 10),
          ],
        ),
        FortuneSheet(id: 's2', name: 'Sheet2'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            workbook: workbook,
            controller: controller,
            barcodeRenderer: (_) {
              final completer = Completer<FortuneBarcodeRenderResult?>();
              renders.add(completer);
              return completer.future;
            },
          ),
        ),
      ),
    );
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, 'barcode_1'),
    );

    Future<bool> render(String text) => controller.renderSelectedBarcode(
      text: text,
      formatId: 'CODE128',
      left: 20,
      top: 30,
      width: 80,
      height: 40,
      rotationDegrees: 0,
      moduleScale: 3,
      barHeight: 10,
      leadingText: '',
      trailingText: '',
      showHumanReadableText: false,
      humanReadableFontFamily: null,
      humanReadableFontSize: 14,
      connectionId: '',
      preserveTemplateFormat: false,
    );

    final first = render('FIRST');
    final second = render('SECOND');
    expect(await second, isFalse);
    expect(renders, hasLength(1));
    expect(controller.barcodePropertyRenderPending, isTrue);
    expect(controller.objectMutationEnabled, isFalse);
    expect(controller.projectedCanUndo, isFalse);
    expect(controller.projectedCanRedo, isFalse);
    expect(mutationEnablement, contains(false));
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.line, 'line_1'),
    );
    expect(
      controller.objectSelection.activeKey,
      const FortuneSheetObjectKey(FortuneSheetObjectKind.line, 'line_1'),
    );
    controller.updateSelectedImage(top: 99);
    controller.duplicateSelectedObjects();
    controller.handleUndo();
    controller.setCellValue(0, 0, 'blocked');
    controller.addSheet(id: 's3', name: 'Blocked');
    controller.activateSheet(id: 's2');
    controller.setZoomRatio(2);
    expect(controller.getSheet(id: 's1')!.images.single.top, 30);
    expect(controller.getSheet(id: 's1')!.cells, isEmpty);
    expect(controller.getSheet(id: 's3'), isNull);
    expect(controller.objectSelection.sheetId, 's1');
    expect(controller.getSheet(id: 's1')!.zoomRatio, 1);
    renders[0].complete(
      FortuneBarcodeRenderResult(bytes: base64Decode(_testPngBase64)),
    );
    expect(await first, isTrue);
    expect(controller.barcodePropertyRenderPending, isFalse);
    expect(controller.objectMutationEnabled, isTrue);
    expect(mutationEnablement.last, isTrue);
    await tester.pump();

    expect(
      controller
          .getSheet(id: 's1')!
          .images
          .single
          .extraFields['barcodeText'],
      'FIRST',
    );
  });

  testWidgets(
    'barcode property format uses insert formats and initial selection',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final controller = FortuneSheetController();
      final workbook = FortuneWorkbook(
        settings: const FortuneSettings(
          showToolbar: false,
          showFormulaBar: false,
        ),
        sheets: [
          FortuneSheet(
            id: 's1',
            name: 'Sheet1',
            images: const [
              FortuneImage(
                id: 'barcode_1',
                src: 'old-src',
                left: 20,
                top: 30,
                width: 80,
                height: 40,
                extraFields: {
                  'fortuneBarcode': true,
                  'barcodeText': '123456789012',
                  'barcodeFormatId': 'code128',
                  'barcodeFormatLabel': 'Code128',
                },
              ),
            ],
          ),
        ],
      );
      const formats = [
        FortuneBarcodeFormatOption(id: 'code128', label: 'Code128'),
        FortuneBarcodeFormatOption(id: 'ean13', label: 'EAN13'),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Row(
            children: [
              SizedBox(
                width: 600,
                height: 1200,
                child: FortuneSheetCanvas(
                  workbook: workbook,
                  controller: controller,
                  barcodeFormats: formats,
                ),
              ),
              SizedBox(
                width: 300,
                height: 1200,
                child: FortuneObjectLayerPanel(
                  controller: controller,
                  barcodeFormats: formats,
                ),
              ),
            ],
          ),
        ),
      );

      controller.selectObject(
        const FortuneSheetObjectKey(
          FortuneSheetObjectKind.barcode,
          'barcode_1',
        ),
      );
      await tester.pump();

      final formatField = find.byKey(
        const ValueKey('fortune-object-property-barcodeFormatId'),
      );
      final dropdown = tester.widget<DropdownButtonFormField<String>>(
        formatField,
      );
      expect(dropdown.initialValue, 'code128');
      expect(find.text('Code128'), findsOneWidget);
      await tester.tap(formatField);
      await tester.pumpAndSettle();
      expect(find.text('Code128'), findsNWidgets(2));
      expect(find.text('EAN13'), findsOneWidget);
    },
  );

  testWidgets(
    'barcode property draft and error survive selection changes by object key',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final controller = FortuneSheetController();
      final render = Completer<FortuneBarcodeRenderResult?>();
      final workbook = FortuneWorkbook(
        settings: const FortuneSettings(
          showToolbar: false,
          showFormulaBar: false,
        ),
        sheets: [
          FortuneSheet(
            id: 's1',
            name: 'Sheet1',
            images: const [
              FortuneImage(
                id: 'barcode_a',
                src: 'old-a',
                left: 20,
                top: 30,
                width: 80,
                height: 40,
                extraFields: {
                  'fortuneBarcode': true,
                  'barcodeText': 'OLD-A',
                  'barcodeFormatId': 'CODE128',
                },
              ),
              FortuneImage(
                id: 'barcode_b',
                src: 'old-b',
                left: 120,
                top: 30,
                width: 80,
                height: 40,
                extraFields: {
                  'fortuneBarcode': true,
                  'barcodeText': 'OLD-B',
                  'barcodeFormatId': 'CODE128',
                },
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Row(
            children: [
              SizedBox(
                width: 700,
                height: 1200,
                child: FortuneSheetCanvas(
                  workbook: workbook,
                  controller: controller,
                  barcodeFormats: const [
                    FortuneBarcodeFormatOption(
                      id: 'CODE128',
                      label: 'Code 128',
                    ),
                    FortuneBarcodeFormatOption(
                      id: 'ean13',
                      label: 'EAN13',
                    ),
                  ],
                  barcodeRenderer: (_) => render.future,
                ),
              ),
              SizedBox(
                width: 300,
                height: 1200,
                child: FortuneObjectLayerPanel(
                  controller: controller,
                  barcodeFormats: const [
                    FortuneBarcodeFormatOption(
                      id: 'CODE128',
                      label: 'Code 128',
                    ),
                    FortuneBarcodeFormatOption(
                      id: 'ean13',
                      label: 'EAN13',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      controller.selectObject(
        const FortuneSheetObjectKey(
          FortuneSheetObjectKind.barcode,
          'barcode_a',
        ),
      );
      await tester.pump();
      final barcodeTextField = find.byKey(
        const ValueKey('fortune-object-property-barcodeText'),
      );
      final formatField = find.byKey(
        const ValueKey('fortune-object-property-barcodeFormatId'),
      );
      await tester.tap(formatField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('EAN13').last);
      await tester.pumpAndSettle();
      await revealObjectProperty(tester, barcodeTextField);
      expect(
        tester.widget<TextField>(barcodeTextField).controller?.text,
        isEmpty,
      );
      await revealObjectProperty(tester, formatField);
      await tester.tap(formatField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Code 128').last);
      await tester.pumpAndSettle();
      await revealObjectProperty(tester, barcodeTextField);
      await tester.enterText(
        barcodeTextField,
        'DRAFT-A한',
      );
      expect(
        tester.widget<TextField>(barcodeTextField).controller?.text,
        'DRAFT-A',
      );
      final propertyList = find.byType(ListView).last;
      await tester.drag(propertyList, const Offset(0, -900));
      await tester.pump();
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('fortune-object-property-apply')),
          )
          .onPressed!();
      await tester.pump();

      controller.selectObject(
        const FortuneSheetObjectKey(
          FortuneSheetObjectKind.barcode,
          'barcode_b',
        ),
      );
      await tester.pump();
      render.complete(null);
      while (controller.barcodePropertyRenderPending) {
        await tester.pump();
      }
      await tester.pump();
      controller.selectObject(
        const FortuneSheetObjectKey(
          FortuneSheetObjectKind.barcode,
          'barcode_a',
        ),
      );
      await tester.pump();

      await tester.drag(propertyList, const Offset(0, 900));
      await tester.pump();
      await revealObjectProperty(tester, barcodeTextField);

      expect(
        tester
            .widget<TextField>(
              find.byKey(
                const ValueKey('fortune-object-property-barcodeText'),
              ),
            )
            .controller
            ?.text,
        'DRAFT-A',
      );
      await tester.drag(propertyList, const Offset(0, -900));
      await tester.pump();
      expect(find.text('바코드를 생성하지 못했습니다.'), findsOneWidget);

      await tester.drag(propertyList, const Offset(0, 900));
      await tester.pump();
      await revealObjectProperty(tester, barcodeTextField);
      await tester.enterText(
        find.byKey(const ValueKey('fortune-object-property-barcodeText')),
        'DRAFT-A-REVISED',
      );
      await tester.pump();
      expect(find.text('바코드를 생성하지 못했습니다.'), findsNothing);
    },
  );

  testWidgets(
    'allowEdit downgrade keeps stale barcode completion discarded in panel',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final controller = FortuneSheetController();
      final render = Completer<FortuneBarcodeRenderResult?>();
      var settings = const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      );
      late StateSetter updateHost;
      final workbook = FortuneWorkbook(
        settings: settings,
        sheets: [
          FortuneSheet(
            id: 's1',
            name: 'Sheet1',
            images: const [
              FortuneImage(
                id: 'barcode_1',
                src: 'old-src',
                left: 20,
                top: 30,
                width: 80,
                height: 40,
                extraFields: {
                  'fortuneBarcode': true,
                  'barcodeText': 'OLD',
                  'barcodeFormatId': 'CODE128',
                },
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              updateHost = setState;
              return Row(
                children: [
                  SizedBox(
                    width: 700,
                    height: 1200,
                    child: FortuneSheetCanvas(
                      workbook: workbook,
                      settings: settings,
                      controller: controller,
                      barcodeRenderer: (_) => render.future,
                    ),
                  ),
                  SizedBox(
                    width: 300,
                    height: 1200,
                    child: FortuneObjectLayerPanel(controller: controller),
                  ),
                ],
              );
            },
          ),
        ),
      );
      controller.selectObject(
        const FortuneSheetObjectKey(
          FortuneSheetObjectKind.barcode,
          'barcode_1',
        ),
      );
      await tester.pump();
      await revealObjectProperty(tester, find.byKey(
        const ValueKey('fortune-object-property-barcodeText'),
      ));
      await tester.enterText(
        find.byKey(const ValueKey('fortune-object-property-barcodeText')),
        'DISCARDED',
      );
      final propertyList = find.byType(ListView).last;
      await tester.drag(propertyList, const Offset(0, -900));
      await tester.pump();
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('fortune-object-property-apply')),
          )
          .onPressed!();
      await tester.pump();

      updateHost(() {
        settings = settings.copyWith(allowEdit: false);
      });
      await tester.pump();
      render.complete(null);
      await tester.pump();
      updateHost(() {
        settings = settings.copyWith(allowEdit: true);
      });
      await tester.pump();
      await tester.drag(propertyList, const Offset(0, 900));
      await tester.pump();
      await revealObjectProperty(tester, find.byKey(
        const ValueKey('fortune-object-property-barcodeText'),
      ));

      expect(
        tester
            .widget<TextField>(
              find.byKey(
                const ValueKey('fortune-object-property-barcodeText'),
              ),
            )
            .controller
            ?.text,
        'OLD',
      );
      expect(find.text('바코드를 생성하지 못했습니다.'), findsNothing);
    },
  );

  testWidgets('allowEdit downgrade invalidates a pending barcode render', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final render = Completer<FortuneBarcodeRenderResult?>();
    var settings = const FortuneSettings(
      showToolbar: false,
      showFormulaBar: false,
    );
    late StateSetter updateHost;
    final workbook = FortuneWorkbook(
      settings: settings,
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'barcode_1',
              src: 'old-src',
              left: 20,
              top: 30,
              width: 80,
              height: 40,
              extraFields: {'fortuneBarcode': true, 'barcodeText': 'OLD'},
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            updateHost = setState;
            return SizedBox(
              width: 900,
              height: 700,
              child: FortuneSheetCanvas(
                workbook: workbook,
                settings: settings,
                controller: controller,
                barcodeRenderer: (_) => render.future,
              ),
            );
          },
        ),
      ),
    );
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.barcode, 'barcode_1'),
    );
    final pending = controller.renderSelectedBarcode(
      text: 'NEW',
      formatId: 'CODE128',
      left: 20,
      top: 30,
      width: 80,
      height: 40,
      rotationDegrees: 0,
      moduleScale: 3,
      barHeight: 10,
      leadingText: '',
      trailingText: '',
      showHumanReadableText: false,
      humanReadableFontFamily: null,
      humanReadableFontSize: 14,
      connectionId: '',
      preserveTemplateFormat: false,
    );
    expect(controller.barcodePropertyRenderPending, isTrue);

    updateHost(() {
      settings = settings.copyWith(allowEdit: false);
    });
    await tester.pump();
    updateHost(() {
      settings = settings.copyWith(allowEdit: true);
    });
    await tester.pump();
    render.complete(
      FortuneBarcodeRenderResult(bytes: base64Decode(_testPngBase64)),
    );

    expect(await pending, isFalse);
    expect(controller.barcodePropertyRenderPending, isFalse);
    expect(
      controller.getSheet(id: 's1')!.images.single.extraFields['barcodeText'],
      'OLD',
    );
    expect(controller.projectedCanUndo, isFalse);
  });

  testWidgets('external workbook replacement invalidates barcode render', (
    tester,
  ) async {
    final controller = FortuneSheetController();
    final render = Completer<FortuneBarcodeRenderResult?>();
    var workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'barcode_1',
              src: 'old-src',
              left: 20,
              top: 30,
              width: 80,
              height: 40,
              extraFields: {'fortuneBarcode': true, 'barcodeText': 'OLD'},
            ),
          ],
        ),
      ],
    );
    late StateSetter updateHost;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            updateHost = setState;
            return FortuneSheetCanvas(
              workbook: workbook,
              controller: controller,
              barcodeRenderer: (_) => render.future,
            );
          },
        ),
      ),
    );

    controller.selectObject(
      const FortuneSheetObjectKey(
        FortuneSheetObjectKind.barcode,
        'barcode_1',
      ),
    );
    final pending = controller.renderSelectedBarcode(
      text: 'NEW',
      formatId: 'CODE128',
      left: 20,
      top: 30,
      width: 80,
      height: 40,
      rotationDegrees: 0,
      moduleScale: 3,
      barHeight: 10,
      leadingText: '',
      trailingText: '',
      showHumanReadableText: false,
      humanReadableFontFamily: null,
      humanReadableFontSize: 14,
      connectionId: '',
      preserveTemplateFormat: false,
    );
    expect(controller.barcodePropertyRenderPending, isTrue);

    updateHost(() {
      workbook = workbook.copyWith(
        sheets: [workbook.activeSheet.copyWith(name: 'External')],
      );
    });
    await tester.pump();
    render.complete(
      FortuneBarcodeRenderResult(bytes: base64Decode(_testPngBase64)),
    );

    expect(await pending, isFalse);
    expect(controller.barcodePropertyRenderPending, isFalse);
    expect(controller.getSheet(id: 's1')!.name, 'External');
    expect(
      controller.getSheet(id: 's1')!.images.single.extraFields['barcodeText'],
      'OLD',
    );
    expect(controller.projectedCanUndo, isFalse);
  });

  testWidgets(
    'settings-only allowEdit changes notify command state without onChange',
    (tester) async {
      final controller = FortuneSheetController();
      var settings = const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      );
      var controllerNotifications = 0;
      var workbookChanges = 0;
      controller.addListener(() => controllerNotifications += 1);
      late StateSetter updateHost;
      var workbook = FortuneWorkbook(
        settings: settings,
        sheets: [FortuneSheet(id: 's1', name: 'Sheet1')],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              updateHost = setState;
              return FortuneSheetCanvas(
                workbook: workbook,
                settings: settings,
                controller: controller,
                onChange: (_) => workbookChanges += 1,
              );
            },
          ),
        ),
      );
      await tester.pump();
      controllerNotifications = 0;
      workbookChanges = 0;

      updateHost(() {
        settings = settings.copyWith(allowEdit: false);
      });
      await tester.pump();
      expect(workbookChanges, 0);
      expect(controllerNotifications, 1);

      controllerNotifications = 0;
      updateHost(() {
        settings = settings.copyWith(allowEdit: true);
      });
      await tester.pump();
      expect(workbookChanges, 0);
      expect(controllerNotifications, 1);

      controllerNotifications = 0;
      updateHost(() {
        workbook = workbook.copyWith();
        settings = settings.copyWith(allowEdit: false);
      });
      await tester.pump();
      expect(workbookChanges, 0);
      expect(controllerNotifications, 1);

      controllerNotifications = 0;
      updateHost(() {
        settings = settings.copyWith(
          allowEdit: true,
          showSheetTabs: false,
        );
      });
      await tester.pump();
      expect(workbookChanges, 1);
    },
  );

  testWidgets('controller copies cuts and pastes mixed selected objects', (
    tester,
  ) async {
    String? clipboardText;
    var delayClipboardWrites = false;
    var failNextClipboardWrite = false;
    final clipboardWrites = <Completer<void>>[];
    var clipboardReads = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            final text =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
            if (failNextClipboardWrite) {
              failNextClipboardWrite = false;
              throw PlatformException(code: 'clipboard-write-failed');
            }
            if (delayClipboardWrites) {
              final completer = Completer<void>();
              clipboardWrites.add(completer);
              await completer.future;
            }
            clipboardText = text;
            return null;
          case 'Clipboard.getData':
            clipboardReads += 1;
            return clipboardText == null
                ? null
                : <String, Object?>{'text': clipboardText};
        }
        return null;
      },
    );
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'image_1',
              src: 'data:image/png;base64,AA==',
              left: 10,
              top: 20,
              width: 30,
              height: 40,
              extraFields: {
                fortuneImageObjectIdExtraKey: 'LOGO',
                fortuneSheetObjectZOrderExtraKey: 1.0,
              },
            ),
          ],
          lines: const [
            FortuneLine(
              id: 'line_1',
              x1: 20,
              y1: 30,
              x2: 50,
              y2: 60,
              zOrder: 2,
            ),
          ],
          shapes: const [
            FortuneShape(
              id: 'rect_1',
              kind: FortuneShapeKind.rectangle,
              left: 30,
              top: 40,
              width: 50,
              height: 60,
              zOrder: 3,
            ),
          ],
        ),
        FortuneSheet(
          id: 's2',
          name: 'Sheet2',
          images: const [
            FortuneImage(
              id: 'image_1',
              src: 'data:image/png;base64,AA==',
              left: 100,
              top: 100,
              width: 20,
              height: 20,
            ),
          ],
          lines: const [
            FortuneLine(id: 'line_1', x1: 100, y1: 100, x2: 120, y2: 120),
          ],
          shapes: const [
            FortuneShape(
              id: 'rect_1',
              kind: FortuneShapeKind.rectangle,
              left: 100,
              top: 100,
              width: 20,
              height: 20,
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            workbook: workbook,
            controller: controller,
            imageObjectConnectionMode: FortuneObjectConnectionMode.structured,
          ),
        ),
      ),
    );
    controller.selectAllObjects();
    expect(await controller.copySelectedObjects(), isTrue);
    expect(await controller.pasteObjects(), isTrue);
    await tester.pump();

    final snapshot = controller.objectSelection;
    expect(snapshot.selectedKeys, hasLength(3));
    expect(snapshot.selectedKeys.map((key) => key.kind).toSet(), {
      FortuneSheetObjectKind.image,
      FortuneSheetObjectKind.line,
      FortuneSheetObjectKind.rectangle,
    });
    FortuneSheetPainter painter() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<FortuneSheetPainter>()
        .single;
    final sheet = painter().workbook.activeSheet;
    expect(sheet.images, hasLength(2));
    expect(sheet.lines, hasLength(2));
    expect(sheet.shapes, hasLength(2));
    expect((sheet.images.last.left, sheet.images.last.top), (22, 32));
    expect(sheet.images.last.extraFields[fortuneImageObjectIdExtraKey], 'LOGO');
    expect(
      (
        sheet.lines.last.x1,
        sheet.lines.last.y1,
        sheet.lines.last.x2,
        sheet.lines.last.y2,
      ),
      (32, 42, 62, 72),
    );
    expect((sheet.shapes.last.left, sheet.shapes.last.top), (42, 52));

    controller.handleUndo();
    await tester.pump();
    expect(painter().workbook.activeSheet.images, hasLength(1));
    expect(painter().workbook.activeSheet.lines, hasLength(1));
    expect(painter().workbook.activeSheet.shapes, hasLength(1));

    controller.selectAllObjects();
    expect(await controller.cutSelectedObjects(), isTrue);
    await tester.pump();
    expect(painter().workbook.activeSheet.images, isEmpty);
    expect(painter().workbook.activeSheet.lines, isEmpty);
    expect(painter().workbook.activeSheet.shapes, isEmpty);
    expect(await controller.pasteObjects(), isTrue);
    await tester.pump();
    final restored = painter().workbook.activeSheet;
    expect(restored.images.single.id, 'image_1');
    expect((restored.images.single.left, restored.images.single.top), (10, 20));
    expect(restored.lines.single.id, 'line_1');
    expect((restored.lines.single.x1, restored.lines.single.y1), (20, 30));
    expect(restored.shapes.single.id, 'rect_1');
    expect((restored.shapes.single.left, restored.shapes.single.top), (30, 40));
    expect(await controller.pasteObjects(), isFalse);

    delayClipboardWrites = true;
    final firstCopy = controller.copySelectedObjects();
    final secondCopy = controller.copySelectedObjects();
    await tester.pump();
    expect(clipboardWrites, hasLength(1));
    clipboardWrites[0].complete();
    expect(await firstCopy, isFalse);
    await tester.pump();
    expect(clipboardWrites, hasLength(2));
    clipboardWrites[1].complete();
    expect(await secondCopy, isTrue);
    final stableMarker = clipboardText;

    final staleCopy = controller.copySelectedObjects();
    final failingCopy = controller.copySelectedObjects();
    await tester.pump();
    expect(clipboardWrites, hasLength(3));
    clipboardWrites[2].complete();
    expect(await staleCopy, isFalse);
    await tester.pump();
    expect(clipboardWrites, hasLength(4));
    delayClipboardWrites = false;
    clipboardWrites[3].completeError(
      PlatformException(code: 'clipboard-write-failed'),
    );
    expect(await failingCopy, isFalse);
    expect(clipboardText, stableMarker);
    expect(await controller.pasteObjects(), isTrue);

    clipboardText = null;
    delayClipboardWrites = true;
    final nullBaselineStaleCopy = controller.copySelectedObjects();
    final nullBaselineFailingCopy = controller.copySelectedObjects();
    await tester.pump();
    expect(clipboardWrites, hasLength(5));
    delayClipboardWrites = false;
    failNextClipboardWrite = true;
    clipboardWrites[4].complete();
    expect(await nullBaselineStaleCopy, isFalse);
    expect(await nullBaselineFailingCopy, isFalse);
    expect(clipboardText, isEmpty);

    clipboardText = 'external cell text';
    final readsBeforeFallback = clipboardReads;
    expect(await controller.pasteObjects(), isFalse);
    await tester.pump();
    expect(clipboardReads, readsBeforeFallback + 1);
    expect(
      painter().workbook.activeSheet.cells[const FortuneCellCoord(0, 0)]?.value,
      'external cell text',
    );

    controller.selectAllObjects();
    expect(await controller.cutSelectedObjects(), isTrue);
    await tester.pump();
    controller.handleUndo();
    await tester.pump();
    final restoredAfterUndo = painter().workbook.activeSheet;
    final imageCount = restoredAfterUndo.images.length;
    final lineCount = restoredAfterUndo.lines.length;
    final shapeCount = restoredAfterUndo.shapes.length;
    expect(await controller.pasteObjects(), isFalse);
    await tester.pump();
    expect(painter().workbook.activeSheet.images, hasLength(imageCount));
    expect(painter().workbook.activeSheet.lines, hasLength(lineCount));
    expect(painter().workbook.activeSheet.shapes, hasLength(shapeCount));

    controller.selectAllObjects();
    expect(await controller.cutSelectedObjects(), isTrue);
    controller.activateSheet(id: 's2');
    await tester.pump();
    expect(await controller.pasteObjects(), isTrue);
    await tester.pump();
    final crossSheet = painter().workbook.activeSheet;
    expect(crossSheet.id, 's2');
    expect(crossSheet.images.first.id, 'image_1');
    expect(
      (crossSheet.images.first.left, crossSheet.images.first.top),
      (100, 100),
    );
    expect(
      crossSheet.images.map((image) => image.id).toSet(),
      hasLength(imageCount + 1),
    );
    expect(
      crossSheet.lines.map((line) => line.id).toSet(),
      hasLength(lineCount + 1),
    );
    expect(
      crossSheet.shapes.map((shape) => shape.id).toSet(),
      hasLength(shapeCount + 1),
    );
    expect((crossSheet.images[1].left, crossSheet.images[1].top), (10, 20));
  });

  testWidgets('structured duplicate preserves connection id with no options', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'image_1',
              src: 'data:image/png;base64,',
              left: 20,
              top: 20,
              width: 30,
              height: 30,
              extraFields: {fortuneImageObjectIdExtraKey: 'logo'},
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            workbook: workbook,
            controller: controller,
            imageObjectConnectionMode: FortuneObjectConnectionMode.structured,
          ),
        ),
      ),
    );
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1'),
    );
    controller.duplicateSelectedObjects();
    await tester.pump();

    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<FortuneSheetPainter>()
        .single;
    expect(painter.workbook.activeSheet.images, hasLength(2));
    expect(
      painter
          .workbook
          .activeSheet
          .images
          .last
          .extraFields[fortuneImageObjectIdExtraKey],
      'logo',
    );
  });

  testWidgets('object layer panel applies selected shape properties', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          shapes: const [
            FortuneShape(
              id: 'round_1',
              kind: FortuneShapeKind.roundedRectangle,
              left: 20,
              top: 20,
              width: 60,
              height: 40,
              fillColor: '#FFFFFF',
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 2000,
              child: FortuneSheetCanvas(
                workbook: workbook,
                controller: controller,
              ),
            ),
            SizedBox(
              width: 300,
              height: 2000,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('둥근 사각형 1'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('fortune-object-property-top')),
      '-5',
    );
    await tester.enterText(
      find.byKey(const ValueKey('fortune-object-property-rotation')),
      '405',
    );
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('fortune-object-property-no-fill')),
        matching: find.byType(Checkbox),
      ),
    );
    await tester.pump();
    expect(
      controller.objectSelection.activeKey,
      const FortuneSheetObjectKey(
        FortuneSheetObjectKind.roundedRectangle,
        'round_1',
      ),
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('fortune-object-property-top')),
          )
          .controller
          ?.text,
      '-5',
    );
    String propertyText(String name) {
      return tester
          .widget<TextField>(
            find.byKey(ValueKey('fortune-object-property-$name')),
          )
          .controller!
          .text;
    }

    expect(propertyText('left'), '20');
    expect(propertyText('width'), '60');
    expect(propertyText('height'), '40');
    expect(propertyText('rotation'), '405');
    expect(propertyText('strokeWidth'), '1');
    final strokeWidthField = find.byKey(
      const ValueKey('fortune-object-property-strokeWidth'),
    );
    expect(tester.widget<TextField>(strokeWidthField).decoration?.suffixText, 'px');
    await tester.enterText(strokeWidthField, '3');
    expect(propertyText('strokeColor'), '#000000');
    expect(propertyText('cornerRadius'), '0');
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('fortune-object-property-no-fill')),
          )
          .value,
      isTrue,
    );
    tester
        .widget<FilledButton>(
          find.byKey(const ValueKey('fortune-object-property-apply')),
        )
        .onPressed!();
    await tester.pump();

    final shape = controller.objectSelection.activeShape!;
    expect(shape.top, 0);
    expect(shape.rotationDegrees, 45);
    expect(
      shape.strokeWidthMm,
      closeTo(fortuneLogicalPixelsToMillimeters(3), 0.000001),
    );
    expect(shape.fillColor, isNull);
  });

  testWidgets('object layer panel applies selected image properties', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          images: const [
            FortuneImage(
              id: 'image_1',
              src: 'data:image/png;base64,AA==',
              left: 20,
              top: 30,
              width: 80,
              height: 40,
              extraFields: {
                fortuneImageObjectIdExtraKey: 'OLD',
                'crop': {'left': 0.1},
              },
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 2000,
              child: FortuneSheetCanvas(
                workbook: workbook,
                controller: controller,
              ),
            ),
            SizedBox(
              width: 300,
              height: 2000,
              child: FortuneObjectLayerPanel(
                controller: controller,
                imageObjectIds: const ['NEW'],
              ),
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('이미지 1'));
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('fortune-object-property-aspect-lock')),
    );
    await tester.pump();
    tester
        .widget<DropdownButtonFormField<String>>(
          find.byKey(const ValueKey('fortune-object-property-connectionId')),
        )
        .onChanged!('NEW');
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('fortune-object-property-top')),
      '-5',
    );
    await tester.enterText(
      find.byKey(const ValueKey('fortune-object-property-width')),
      '120',
    );
    await tester.enterText(
      find.byKey(const ValueKey('fortune-object-property-rotation')),
      '405',
    );
    tester
        .widget<FilledButton>(
          find.byKey(const ValueKey('fortune-object-property-apply')),
        )
        .onPressed!();
    await tester.pump();

    final image = controller.objectSelection.activeImage!;
    expect((image.top, image.width, image.height), (0, 120, 40));
    expect(image.extraFields['rotation'], 45);
    expect(image.extraFields[fortuneImageObjectIdExtraKey], 'NEW');
    expect(image.extraFields['crop'], {'left': 0.1});
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('fortune-object-property-aspect-lock')),
          )
          .value,
      isFalse,
    );

    await tester.tap(
      find.byKey(const ValueKey('fortune-object-property-aspect-lock')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('fortune-object-property-width')),
      '150',
    );
    tester
        .widget<FilledButton>(
          find.byKey(const ValueKey('fortune-object-property-apply')),
        )
        .onPressed!();
    await tester.pump();

    expect(
      (
        controller.objectSelection.activeImage!.width,
        controller.objectSelection.activeImage!.height,
      ),
      (150, 50),
    );
  });

  testWidgets('controller finalizes or discards the active property draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 1200,
              child: FortuneSheetCanvas(
                workbook: FortuneWorkbook(
                  settings: const FortuneSettings(
                    showToolbar: false,
                    showFormulaBar: false,
                  ),
                  sheets: [
                    FortuneSheet(
                      id: 's1',
                      name: 'Sheet1',
                      shapes: const [
                        FortuneShape(
                          id: 'shape_1',
                          kind: FortuneShapeKind.rectangle,
                          left: 10,
                          top: 10,
                          width: 40,
                          height: 20,
                        ),
                        FortuneShape(
                          id: 'shape_2',
                          kind: FortuneShapeKind.rectangle,
                          left: 70,
                          top: 10,
                          width: 30,
                          height: 20,
                        ),
                      ],
                    ),
                  ],
                ),
                controller: controller,
              ),
            ),
            SizedBox(
              width: 300,
              height: 1200,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('사각형 1'));
    await tester.pump();
    final widthField = find.byKey(
      const ValueKey('fortune-object-property-width'),
    );
    await tester.enterText(widthField, '75');
    expect(controller.hasActiveObjectPropertyDraft, isTrue);
    expect(
      controller.activePropertyDraftProjection,
      FortunePropertyDraftProjection.change,
    );
    expect(controller.projectedCanUndo, isTrue);
    expect(controller.projectedCanRedo, isFalse);

    expect(controller.finalizeActiveObjectPropertyDraft(), isTrue);
    await tester.pump();
    expect(controller.objectSelection.activeShape!.width, 75);
    expect(controller.hasActiveObjectPropertyDraft, isFalse);
    expect(controller.projectedCanUndo, isTrue);

    await tester.enterText(widthField, 'invalid');
    expect(
      controller.activePropertyDraftProjection,
      FortunePropertyDraftProjection.invalid,
    );
    expect(controller.projectedCanUndo, isTrue);
    expect(controller.projectedCanRedo, isFalse);
    expect(controller.finalizeActiveObjectPropertyDraft(), isTrue);
    await tester.pump();
    expect(controller.objectSelection.activeShape!.width, 75);
    expect(tester.widget<TextField>(widthField).controller!.text, '75');
    expect(controller.hasActiveObjectPropertyDraft, isFalse);

    controller.handleUndo();
    await tester.pump();
    expect(controller.objectSelection.activeShape!.width, 40);
    expect(controller.projectedCanUndo, isFalse);
    expect(controller.projectedCanRedo, isTrue);

    await tester.enterText(widthField, '80');
    expect(controller.projectedCanUndo, isTrue);
    expect(controller.projectedCanRedo, isFalse);

    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'shape_2'),
    );
    await tester.pump();
    expect(controller.hasActiveObjectPropertyDraft, isFalse);
    expect(controller.objectSelection.activeShape!.id, 'shape_2');
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'shape_1'),
    );
    await tester.pump();
    expect(controller.objectSelection.activeShape!.width, 80);
    await tester.enterText(widthField, 'invalid');
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'shape_2'),
    );
    await tester.pump();
    expect(controller.hasActiveObjectPropertyDraft, isFalse);
    expect(controller.objectSelection.activeShape!.id, 'shape_2');
    controller.selectObject(
      const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'shape_1'),
    );
    await tester.pump();
    expect(controller.objectSelection.activeShape!.width, 80);
  });

  testWidgets('property Escape discards draft and ignores delayed submit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    var changeCount = 0;
    var opCount = 0;
    final listenerStates = <String>[];
    controller.addListener(() {
      listenerStates.add(
        '${controller.hasActiveObjectPropertyDraft}/'
        '${controller.activePropertyDraftProjection}',
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 1200,
              child: FortuneSheetCanvas(
                workbook: FortuneWorkbook(
                  settings: const FortuneSettings(
                    showToolbar: false,
                    showFormulaBar: false,
                  ),
                  sheets: [
                    FortuneSheet(
                      id: 's1',
                      name: 'Sheet1',
                      shapes: const [
                        FortuneShape(
                          id: 'shape_1',
                          kind: FortuneShapeKind.rectangle,
                          left: 10,
                          top: 10,
                          width: 40,
                          height: 20,
                        ),
                      ],
                    ),
                  ],
                ),
                controller: controller,
                onChange: (_) => changeCount += 1,
                onOp: (_) => opCount += 1,
              ),
            ),
            SizedBox(
              width: 300,
              height: 1200,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('사각형 1'));
    await tester.pump();
    final widthField = find.byKey(
      const ValueKey('fortune-object-property-width'),
    );

    await tester.enterText(widthField, '80');
    await tester.pump();
    changeCount = 0;
    opCount = 0;
    listenerStates.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(tester.widget<TextField>(widthField).controller!.text, '40');
    expect(controller.hasActiveObjectPropertyDraft, isFalse);
    expect(controller.objectSelection.activeShape!.width, 40);
    expect(controller.projectedCanUndo, isFalse);
    expect(changeCount, 0);
    expect(opCount, 0);
    expect(listenerStates, isEmpty);

    await tester.enterText(widthField, 'invalid');
    await tester.pump();
    final delayedSubmit = tester.widget<TextField>(widthField).onSubmitted!;
    listenerStates.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(tester.widget<TextField>(widthField).controller!.text, '40');
    final editable = tester.widget<EditableText>(
      find.descendant(of: widthField, matching: find.byType(EditableText)),
    );
    expect(editable.focusNode.hasFocus, isTrue);

    delayedSubmit('invalid');
    await tester.pump();
    expect(tester.widget<TextField>(widthField).controller!.text, '40');
    expect(controller.hasActiveObjectPropertyDraft, isFalse);
    expect(controller.objectSelection.activeShape!.width, 40);
    expect(controller.projectedCanUndo, isFalse);
    expect(changeCount, 0);
    expect(opCount, 0);
    expect(listenerStates, isEmpty);
  });

  testWidgets('object layer rows drag selected objects by exact drop side', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          shapes: const [
            FortuneShape(
              id: 'rect_1',
              kind: FortuneShapeKind.rectangle,
              left: 10,
              top: 10,
              width: 20,
              height: 20,
              zOrder: 1,
            ),
            FortuneShape(
              id: 'rect_2',
              kind: FortuneShapeKind.rectangle,
              left: 40,
              top: 10,
              width: 20,
              height: 20,
              zOrder: 2,
            ),
            FortuneShape(
              id: 'rect_3',
              kind: FortuneShapeKind.rectangle,
              left: 70,
              top: 10,
              width: 20,
              height: 20,
              zOrder: 3,
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 700,
              child: FortuneSheetCanvas(
                workbook: workbook,
                controller: controller,
              ),
            ),
            SizedBox(
              width: 300,
              height: 700,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );

    final source = find.byKey(
      const ValueKey('fortune-object-row-rectangle-rect_3'),
    );
    final target = find.byKey(
      const ValueKey('fortune-object-row-rectangle-rect_1'),
    );
    await tester.tap(source);
    await tester.pump();
    final gesture = await tester.startGesture(tester.getCenter(source));
    await gesture.moveTo(tester.getBottomLeft(target) + const Offset(40, -2));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(controller.objectSelection.objects.map((object) => object.key), [
      const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'rect_3'),
      const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'rect_1'),
      const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'rect_2'),
    ]);
  });

  testWidgets('shape context menu opens the selected property panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    FortuneObjectPanelOpenRequest? panelOpenRequest;
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          shapes: const [
            FortuneShape(
              id: 'rect_1',
              kind: FortuneShapeKind.rectangle,
              left: 100,
              top: 50,
              width: 80,
              height: 30,
              fillColor: '#FFFFFF',
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            workbook: workbook,
            onOpenObjectPanelRequest: (request) => panelOpenRequest = request,
          ),
        ),
      ),
    );

    FortuneSheetPainter painter() {
      return tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<FortuneSheetPainter>()
          .single;
    }

    final canvasTopLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
    final contextGesture = await tester.startGesture(
      canvasTopLeft + const Offset(186, 85),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await contextGesture.up();
    await tester.pump();

    expect(painter().contextMenuItems, [
      fortuneContextEditRectangleCommand,
      '|',
      fortuneContextDuplicateImageCommand,
      fortuneContextDeleteImageCommand,
      '|',
      fortuneContextBringToFrontCommand,
      fortuneContextBringForwardCommand,
      fortuneContextSendBackwardCommand,
      fortuneContextSendToBackCommand,
    ]);
    final editRect = fortuneContextMenuItemRect(
      painter().contextMenuAt!,
      fortuneContextEditRectangleCommand,
      painter().contextMenuItems,
    )!;
    await tester.tapAt(canvasTopLeft + editRect.center);
    await tester.pump();

    expect(panelOpenRequest?.propertyField, 'left');
    expect(panelOpenRequest?.sheetId, 's1');
    expect(
      panelOpenRequest?.objectKey,
      const FortuneSheetObjectKey(FortuneSheetObjectKind.rectangle, 'rect_1'),
    );
    expect(painter().contextMenuAt, isNull);
  });

  testWidgets('image context edit requests the property panel once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final panelRequests = <FortuneObjectPanelOpenRequest>[];
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            workbook: FortuneWorkbook(
              settings: const FortuneSettings(
                showToolbar: false,
                showFormulaBar: false,
              ),
              sheets: [
                FortuneSheet(
                  id: 's1',
                  name: 'Sheet1',
                  images: const [
                    FortuneImage(
                      id: 'image_1',
                      src: 'image',
                      left: 100,
                      top: 50,
                      width: 80,
                      height: 30,
                    ),
                  ],
                ),
              ],
            ),
            onOpenObjectPanelRequest: panelRequests.add,
          ),
        ),
      ),
    );
    final canvasTopLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
    final contextGesture = await tester.startGesture(
      canvasTopLeft + const Offset(186, 85),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await contextGesture.up();
    await tester.pump();
    final painter = fortuneSheetPainter(tester);
    final editRect = fortuneContextMenuItemRect(
      painter.contextMenuAt!,
      fortuneContextEditImageCommand,
      painter.contextMenuItems,
    )!;
    await tester.tapAt(canvasTopLeft + editRect.center);
    await tester.pump();

    expect(panelRequests, hasLength(1));
    expect(panelRequests.single.propertyField, 'connectionId');
    expect(panelRequests.single.sheetId, 's1');
    expect(
      panelRequests.single.objectKey,
      const FortuneSheetObjectKey(FortuneSheetObjectKind.image, 'image_1'),
    );
    expect(painter.imageInsertDialogOpen, isFalse);
  });

  testWidgets('shape context duplicate finalizes property draft first', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = FortuneSheetController();
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            SizedBox(
              width: 600,
              height: 700,
              child: FortuneSheetCanvas(
                workbook: FortuneWorkbook(
                  settings: const FortuneSettings(
                    showToolbar: false,
                    showFormulaBar: false,
                  ),
                  sheets: [
                    FortuneSheet(
                      id: 's1',
                      name: 'Sheet1',
                      shapes: const [
                        FortuneShape(
                          id: 'rect_1',
                          kind: FortuneShapeKind.rectangle,
                          left: 100,
                          top: 50,
                          width: 80,
                          height: 30,
                          fillColor: '#FFFFFF',
                        ),
                      ],
                    ),
                  ],
                ),
                controller: controller,
              ),
            ),
            SizedBox(
              width: 300,
              height: 700,
              child: FortuneObjectLayerPanel(controller: controller),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('사각형 1'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('fortune-object-property-width')),
      '90',
    );

    FortuneSheetPainter painter() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<FortuneSheetPainter>()
        .single;

    final canvasTopLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
    await tester.sendEventToBinding(
      PointerDownEvent(
        position: canvasTopLeft + const Offset(186, 85),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();
    final duplicateRect = fortuneContextMenuItemRect(
      painter().contextMenuAt!,
      fortuneContextDuplicateImageCommand,
      painter().contextMenuItems,
    )!;
    await tester.tapAt(canvasTopLeft + duplicateRect.center);
    await tester.pump();

    expect(controller.getSheet()!.shapes.map((shape) => shape.width), [90, 90]);
    controller.handleUndo();
    await tester.pump();
    expect(controller.getSheet()!.shapes.map((shape) => shape.width), [90]);
    controller.handleUndo();
    await tester.pump();
    expect(controller.getSheet()!.shapes.map((shape) => shape.width), [80]);
  });

  testWidgets(
    'shape active toolbar edit is no-op without request callback',
    (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final workbook = FortuneWorkbook(
      settings: const FortuneSettings(
        showToolbar: false,
        showFormulaBar: false,
      ),
      sheets: [
        FortuneSheet(
          id: 's1',
          name: 'Sheet1',
          shapes: const [
            FortuneShape(
              id: 'rect_1',
              kind: FortuneShapeKind.rectangle,
              left: 100,
              top: 50,
              width: 80,
              height: 30,
              fillColor: '#FFFFFF',
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 900,
          height: 700,
          child: FortuneSheetCanvas(
            workbook: workbook,
          ),
        ),
      ),
    );

    FortuneSheetPainter painter() {
      return tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<FortuneSheetPainter>()
          .single;
    }

    final canvasTopLeft = tester.getTopLeft(find.byType(FortuneSheetCanvas));
    await tester.tapAt(canvasTopLeft + const Offset(186, 85));
    await tester.pump();

    const key = FortuneSheetObjectKey(
      FortuneSheetObjectKind.rectangle,
      'rect_1',
    );
    expect(painter().activeObjectKey, key);
    final legacyToolbarItems = fortuneActiveTypedObjectToolbarItems(key);
    final legacyEditRect = fortuneActiveImageToolbarItemRect(
      ui.Rect.fromLTWH(146, 70, 80, 30),
      const Size(900, 700),
      fortuneContextEditRectangleCommand,
      legacyToolbarItems,
    )!;
    await tester.tapAt(canvasTopLeft + legacyEditRect.center);
    await tester.pump();

    expect(painter().activeObjectKey, key);
  });
}
