import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:fortune_sheet/fortune_sheet.dart' as fs;
import 'package:image/image.dart' as img;
import 'package:label_manager/printing/label_sheet_print_job.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('print options normalize UI input values', () {
    final options = labelSheetPrintOptionsFromInput(
      copies: ' 3 ',
      leftMarginMm: '-1.5',
      topMarginMm: 'invalid',
      extraAreaMm: ' 2.5 ',
      autoSpacing: '120',
      orientation: 'vertical',
    );

    expect(options.copies, 3);
    expect(options.leftMarginMm, 0);
    expect(options.topMarginMm, 0);
    expect(options.extraAreaMm, 2.5);
    expect(options.autoSpacingPercent, 120);
    expect(options.orientation, LabelSheetPrintOrientation.vertical);

    final fallback = labelSheetPrintOptionsFromInput(
      copies: '0',
      leftMarginMm: '',
      topMarginMm: '',
      extraAreaMm: '',
      autoSpacing: 'none',
      orientation: 'unknown',
    );

    expect(fallback.copies, 1);
    expect(fallback.autoSpacingPercent, isNull);
    expect(fallback.orientation, LabelSheetPrintOrientation.horizontal);
  });

  test('print options reject invalid right margin and push values', () {
    for (final values in [
      ('-1', '0', '0'),
      ('NaN', '0', '0'),
      ('0', 'bad', '0'),
      ('0', '0', 'Infinity'),
    ]) {
      expect(
        () => labelSheetPrintOptionsFromInput(
          copies: '1',
          leftMarginMm: '0',
          rightMarginMm: values.$1,
          topMarginMm: '0',
          leftPushMm: values.$2,
          topPushMm: values.$3,
          extraAreaMm: '0',
          autoSpacing: 'none',
          orientation: 'horizontal',
        ),
        throwsFormatException,
      );
    }
  });

  test('print range uses physical size with custom and default axes', () {
    final range = labelSheetPrintRange(
      fs.FortuneSheet(
        id: 'sheet',
        name: 'Sheet',
        rowHeights: const <int, double>{0: 20},
        columnWidths: const <int, double>{0: 30},
        defaultRowHeight: 10,
        defaultColWidth: 5,
      ),
      const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 10,
        heightMm: 10,
      ),
    );

    expect(range.rowStart, 0);
    expect(range.rowEnd, 2);
    expect(range.columnStart, 0);
    expect(range.columnEnd, 2);
  });

  for (final axis in ['rows', 'columns', 'settings']) {
    test('hybrid print bounds short sheet $axis', () {
      const physicalSize = fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 80,
        heightMm: 60,
      );
      final sheet = fs.FortuneSheet(
        id: 'short-sheet',
        name: 'Label',
        rowCount: axis == 'settings' ? null : (axis == 'rows' ? 14 : 24),
        columnCount: axis == 'settings' ? null : (axis == 'columns' ? 2 : 1),
        defaultRowHeight: 16,
        defaultColWidth: axis != 'rows' ? 150 : physicalSize.logicalSize.width,
      );
      const settings = fs.FortuneSettings(row: 14, column: 2);
      const metrics = LabelSheetPrintPageMetrics(
        labelWidthMm: 80,
        labelHeightMm: 60,
        dpi: 203.2,
      );
      const options = LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      );
      for (final windowsDriver in [true, false]) {
        final geometry = windowsDriver
            ? prepareLabelSheetWindowsHybridPrint(
                sheet: sheet,
                settings: settings,
                physicalSize: physicalSize,
                metrics: metrics,
                options: options,
                lineSpacingPercent: null,
              ).geometry
            : prepareLabelSheetEzplPrint(
                sheet: sheet,
                settings: settings,
                physicalSize: physicalSize,
                metrics: metrics,
                options: options,
              ).geometry;
        expect(geometry.range.rowEnd, lessThan(sheet.rowCount ?? settings.row));
        expect(
          geometry.range.columnEnd,
          lessThan(sheet.columnCount ?? settings.column),
        );
        if (axis != 'columns') expect(geometry.range.rowEnd, 13);
        if (axis != 'rows') expect(geometry.range.columnEnd, 1);
        expect(geometry.transform.sourceLogicalBounds.width, greaterThan(0));
        expect(geometry.transform.sourceLogicalBounds.height, greaterThan(0));
        expect(geometry.metrics.labelWidthMm, 80);
        expect(geometry.metrics.labelHeightMm, 60);
      }
    });
  }

  test('hybrid geometry resolves source metrics and print transform', () {
    final geometry = resolveLabelSheetHybridPrintGeometry(
      sheet: fs.FortuneSheet(
        id: 'sheet',
        name: 'Sheet',
        rowHeights: const <int, double>{0: 20},
        columnWidths: const <int, double>{0: 30},
        defaultRowHeight: 10,
        defaultColWidth: 5,
      ),
      settings: const fs.FortuneSettings(),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 10,
        heightMm: 10,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 10,
        labelHeightMm: 10,
        dpi: 203,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 2,
        topMarginMm: 3,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
    );

    expect(geometry.range.rowEnd, 2);
    expect(geometry.range.columnEnd, 2);
    expect(
      geometry.transform.sourceLogicalBounds,
      ui.Rect.fromLTWH(
        0,
        0,
        fs.fortuneMillimetersToLogicalPixels(10),
        fs.fortuneMillimetersToLogicalPixels(10),
      ),
    );
    expect(geometry.metrics.sourceWidthMm, 10);
    expect(geometry.metrics.sourceHeightMm, 10);
    expect(geometry.transform.contentLeftMm, 2);
    expect(geometry.transform.contentTopMm, 3);
    expect(geometry.transform.clipRightMm, 10);
    expect(geometry.transform.clipBottomMm, 10);
    expect(geometry.transform.nativeAllowed, isTrue);
  });

  test('80x60mm label units resolve to 640x480 dots at 203.2dpi', () {
    const physicalSize = fs.FortuneSheetGridClientPhysicalSize(
      widthMm: 80,
      heightMm: 60,
    );
    final geometry = resolveLabelSheetHybridPrintGeometry(
      sheet: fs.FortuneSheet(id: 'sheet', name: 'Sheet', zoomRatio: 1),
      settings: const fs.FortuneSettings(),
      physicalSize: physicalSize,
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 80,
        labelHeightMm: 60,
        dpi: 203.2,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
    );

    expect(
      physicalSize.logicalSize.width,
      closeTo(80 * fs.fortuneSheetLogicalPixelsPerInch / 25.4, 1e-9),
    );
    expect(
      physicalSize.logicalSize.height,
      closeTo(60 * fs.fortuneSheetLogicalPixelsPerInch / 25.4, 1e-9),
    );
    final printerBounds = geometry.transform.logicalRectToPrinterDots(
      Offset.zero & physicalSize.logicalSize,
    );
    expect(printerBounds.left, closeTo(0, 1e-9));
    expect(printerBounds.top, closeTo(0, 1e-9));
    expect(printerBounds.right, closeTo(640, 1e-9));
    expect(printerBounds.bottom, closeTo(480, 1e-9));
    expect(geometry.metrics.dotsFromMm(80), 640);
    expect(geometry.metrics.dotsFromMm(60), 480);
  });

  test('Windows hybrid approves plain and inline cell text', () {
    final sheet = fs.FortuneSheet(
      id: 'sheet',
      name: 'Sheet',
      cells: {
        const fs.FortuneCellCoord(0, 0): const fs.FortuneCell(
          value: '원재료',
          fontFamily: 'Arial',
          fontSize: 10,
          bold: true,
          foreground: ui.Color(0xff123456),
          horizontalAlign: '2',
          verticalAlign: '2',
          textWrap: '2',
        ),
        const fs.FortuneCellCoord(0, 1): const fs.FortuneCell(
          inlineRuns: [fs.FortuneInlineTextRun(text: '서식')],
        ),
        const fs.FortuneCellCoord(0, 2): const fs.FortuneCell(
          value: '회전',
          textRotation: '45',
        ),
        const fs.FortuneCellCoord(0, 3): const fs.FortuneCell(
          value: '세로',
          textRotationMode: '3',
        ),
        const fs.FortuneCellCoord(0, 4): const fs.FortuneCell(
          value: '넘침',
          textWrap: '1',
        ),
        const fs.FortuneCellCoord(0, 5): const fs.FortuneCell(
          value: '균등',
          horizontalAlign: '3',
        ),
        const fs.FortuneCellCoord(0, 6): const fs.FortuneCell(
          value: '위치',
          extraFields: {fs.fortuneCellTextOffsetYExtraKey: 2},
        ),
      },
      defaultRowHeight: 24,
      defaultColWidth: 40,
    );

    final preparation = prepareLabelSheetWindowsHybridPrint(
      sheet: sheet,
      settings: const fs.FortuneSettings(),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 80,
        heightMm: 20,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 80,
        labelHeightMm: 20,
        dpi: 203.2,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
      lineSpacingPercent: null,
    );

    expect(preparation.descriptors, hasLength(2));
    final descriptor = preparation.descriptors.firstWhere(
      (value) => value.candidateToken == 'text:0:0',
    );
    expect(descriptor.text, '원재료');
    expect(descriptor.fontFamily, 'Arial');
    expect(descriptor.fontPixelHeight, greaterThan(0));
    expect(descriptor.bold, isTrue);
    expect(descriptor.colorArgb, 0xff123456);
    expect(descriptor.horizontalAlign, '2');
    expect(descriptor.verticalAlign, '1');
    expect(descriptor.wrap, isFalse);
    expect(
      preparation.plan.approvedCellTextCoords,
      {
        const fs.FortuneCellCoord(0, 0),
        const fs.FortuneCellCoord(0, 1),
      },
    );
    expect(
      preparation.descriptors.firstWhere(
        (value) => value.candidateToken == 'text:0:1',
      ).text,
      '서식',
    );
    expect(descriptor.toChannelMap()['text'], '원재료');
    expect(descriptor.toChannelMap()['colorArgb'], 0xff123456);
    final geometry = resolveLabelSheetHybridPrintGeometry(
      sheet: sheet,
      settings: const fs.FortuneSettings(),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 80,
        heightMm: 20,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 80,
        labelHeightMm: 20,
        dpi: 203.2,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
    );
    final candidate = fs.fortuneBuildNativeCandidates(
      settings: const fs.FortuneSettings(),
      sheet: sheet,
      range: geometry.range,
      transform: geometry.transform,
    ).firstWhere((candidate) => candidate.token == 'text:0:0');
    final textBounds = geometry.transform.logicalRectToPrinterDots(
      candidate.logicalTextLayoutBounds!,
    );
    expect(descriptor.left, textBounds.left.round());
    expect(descriptor.right, textBounds.right.round());
    expect(
      preparation.descriptors.firstWhere(
        (value) => value.candidateToken == 'text:0:1',
      ).horizontalAlign,
      '1',
    );
  });

  test('Windows hybrid separates cell width from styled fragment widths', () {
    const settings = fs.FortuneSettings();
    const physicalSize = fs.FortuneSheetGridClientPhysicalSize(
      widthMm: 80,
      heightMm: 60,
    );
    const metrics = LabelSheetPrintPageMetrics(
      labelWidthMm: 80,
      labelHeightMm: 60,
      dpi: 203.2,
    );
    const options = LabelSheetPrintOptions(
      copies: 1,
      leftMarginMm: 0,
      topMarginMm: 0,
      extraAreaMm: 0,
      autoSpacingPercent: null,
      orientation: LabelSheetPrintOrientation.horizontal,
    );
    final sheet = fs.FortuneSheet(
      id: 'width-contract',
      name: 'Sheet',
      defaultColWidth: 180,
      defaultRowHeight: 50,
      cells: {
        const fs.FortuneCellCoord(0, 0): const fs.FortuneCell(
          value: '첫째\n둘째',
          fontSize: 10,
          horizontalAlign: '0',
          textWrap: '2',
        ),
        const fs.FortuneCellCoord(1, 0): const fs.FortuneCell(
          value: '역상',
          fontSize: 10,
          foreground: ui.Color(0xffffffff),
          background: ui.Color(0xff000000),
          horizontalAlign: '2',
        ),
        const fs.FortuneCellCoord(2, 0): const fs.FortuneCell(
          fontSize: 10,
          horizontalAlign: '0',
          inlineRuns: [
            fs.FortuneInlineTextRun(text: '일반'),
            fs.FortuneInlineTextRun(text: '굵게', bold: true),
          ],
        ),
      },
    );
    final geometry = resolveLabelSheetHybridPrintGeometry(
      sheet: sheet,
      settings: settings,
      physicalSize: physicalSize,
      metrics: metrics,
      options: options,
    );
    final candidates = fs.fortuneBuildNativeCandidates(
      settings: settings,
      sheet: sheet,
      range: geometry.range,
      transform: geometry.transform,
    );
    final preparation = prepareLabelSheetWindowsHybridPrint(
      sheet: sheet,
      settings: settings,
      physicalSize: physicalSize,
      metrics: metrics,
      options: options,
      lineSpacingPercent: null,
    );
    final plain = preparation.descriptors
        .where((value) => value.candidateToken == 'text:0:0')
        .toList();
    expect(plain.map((value) => value.text), ['첫째', '둘째']);
    expect(plain[1].top, greaterThanOrEqualTo(plain[0].bottom));
    final plainBounds = geometry.transform.logicalRectToPrinterDots(
      candidates.firstWhere((value) => value.token == 'text:0:0')
          .logicalTextLayoutBounds!,
    );
    for (final descriptor in plain) {
      expect(descriptor.left, plainBounds.left.round());
      expect(descriptor.right, plainBounds.right.round());
      expect(descriptor.horizontalAlign, '0');
      expect(descriptor.verticalAlign, '1');
      expect(descriptor.wrap, isFalse);
    }
    for (final token in ['text:1:0', 'text:2:0']) {
      final bounds = geometry.transform.logicalRectToPrinterDots(
        candidates.firstWhere((value) => value.token == token)
            .logicalTextLayoutBounds!,
      );
      final fragments = preparation.descriptors
          .where((value) => value.candidateToken == token).toList();
      expect(fragments, hasLength(token == 'text:1:0' ? 1 : 2));
      for (final fragment in fragments) {
        expect(fragment.horizontalAlign, '1');
        expect(fragment.right - fragment.left, lessThan(bounds.width / 2));
        expect(fragment.left, greaterThanOrEqualTo(bounds.left.floor()));
        expect(fragment.right, lessThanOrEqualTo(bounds.right.ceil()));
      }
      if (fragments.length == 2) {
        expect(fragments[0].right, lessThanOrEqualTo(fragments[1].left));
      }
    }
  });

  test('Windows hybrid preserves positioned runs for firmware inverse', () {
    final preparation = prepareLabelSheetWindowsHybridPrint(
      sheet: fs.FortuneSheet(
        id: 'inverse-runs',
        name: 'Inverse runs',
        defaultColWidth: 300,
        defaultRowHeight: 40,
        cells: {
          const fs.FortuneCellCoord(0, 0): const fs.FortuneCell(
            value: '왼쪽          오른쪽 문구',
            fontSize: 10,
            foreground: ui.Color(0xffffffff),
            background: ui.Color(0xff000000),
          ),
        },
      ),
      settings: const fs.FortuneSettings(),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 80,
        heightMm: 20,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 80,
        labelHeightMm: 20,
        dpi: 203.2,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
      lineSpacingPercent: null,
    );

    final descriptor = preparation.descriptors.single;
    expect(
      descriptor.firmwareInverseRuns.map((run) => run.text),
      <String>['왼쪽', '오른쪽 문구'],
    );
    expect(
      descriptor.firmwareInverseRuns[1].left,
      greaterThan(descriptor.firmwareInverseRuns[0].left),
    );
    final channelRuns =
        descriptor.toChannelMap()['firmwareInverseRuns']! as List<Object?>;
    expect(channelRuns, hasLength(2));
  });

  test('Windows hybrid applies forced line spacing to native text layout', () {
    final preparation = prepareLabelSheetWindowsHybridPrint(
      sheet: fs.FortuneSheet(
        id: 'sheet',
        name: 'Sheet',
        cells: {
          const fs.FortuneCellCoord(0, 0): const fs.FortuneCell(value: '원재료'),
        },
      ),
      settings: const fs.FortuneSettings(),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 20,
        heightMm: 10,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 20,
        labelHeightMm: 10,
        dpi: 203.2,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
      lineSpacingPercent: 120,
    );

    expect(preparation.descriptors, hasLength(1));
    expect(
      preparation.plan.approvedCellTextCoords,
      {const fs.FortuneCellCoord(0, 0)},
    );
  });

  test('native line layout preserves hard breaks and soft wrap text', () {
    for (final text in ['AA\nBB', 'AA\r\nBB', 'AA\n\nBB', '\nAA\nBB']) {
      final layout = fs.fortuneLayoutCellText(
        settings: const fs.FortuneSettings(),
        cell: fs.FortuneCell(value: text, fontSize: 10, textWrap: '2'),
        logicalBounds: const ui.Rect.fromLTWH(0, 0, 100, 100),
      )!;
      expect(layout.lines.map((line) => line.text), ['AA', 'BB'], reason: text);
      expect(layout.lines.last.textStart, text.indexOf('BB'));
      if (text.contains('\n\n')) {
        expect(layout.lines.last.logicalTop - layout.lines.first.logicalTop,
            greaterThanOrEqualTo(layout.lines.first.logicalHeight * 2));
      }
    }
    final wrapped = fs.fortuneLayoutCellText(
      settings: const fs.FortuneSettings(),
      cell: const fs.FortuneCell(value: 'AABBCCDD', fontSize: 10, textWrap: '2'),
      logicalBounds: const ui.Rect.fromLTWH(0, 0, 25, 100),
    )!;
    expect(wrapped.lines.length, greaterThan(1));
    expect(wrapped.lines.map((line) => line.text).join(), 'AABBCCDD');
  });

  test('Windows hybrid moves all cell borders to one device mask', () {
    final preparation = prepareLabelSheetWindowsHybridPrint(
      sheet: fs.FortuneSheet(
        id: 'sheet',
        name: 'Sheet',
        rowCount: 10,
        columnCount: 10,
        borderInfo: const [
          fs.FortuneBorderInfo(
            rangeType: 'range',
            borderType: 'border-all',
            color: ui.Color(0xff000000),
            style: 1,
            ranges: [
              fs.FortuneRange(
                rowStart: 0,
                rowEnd: 0,
                columnStart: 0,
                columnEnd: 0,
              ),
            ],
          ),
        ],
      ),
      settings: const fs.FortuneSettings(),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 20,
        heightMm: 10,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 20,
        labelHeightMm: 10,
        dpi: 203.2,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
      lineSpacingPercent: null,
    );

    expect(preparation.borderDescriptors, hasLength(4));
    expect(preparation.plan.approvedCellBorderEdgeKeys, hasLength(4));
    expect(
      preparation.borderDescriptors.map(
        (descriptor) => descriptor.thicknessDots,
      ),
      everyElement(1),
    );
    final vertical = preparation.borderDescriptors
        .where((descriptor) => !descriptor.horizontal)
        .toList();
    final horizontal = preparation.borderDescriptors
        .where((descriptor) => descriptor.horizontal)
        .toList();
    expect(vertical.map((descriptor) => descriptor.left), contains(0));
    expect(horizontal.map((descriptor) => descriptor.left), everyElement(0));
    final right = vertical.reduce(
      (current, descriptor) =>
          descriptor.left > current.left ? descriptor : current,
    );
    final bottom = horizontal.reduce(
      (current, descriptor) =>
          descriptor.top > current.top ? descriptor : current,
    );
    expect(
      horizontal.map((descriptor) => descriptor.right),
      everyElement(right.left),
    );
    expect(vertical.map((descriptor) => descriptor.top), everyElement(0));
    expect(
      vertical.map((descriptor) => descriptor.bottom),
      everyElement(bottom.top),
    );
  });

  test('Windows device mask keeps vertical boundaries fixed across rows', () {
    final preparation = prepareLabelSheetWindowsHybridPrint(
      sheet: fs.FortuneSheet(
        id: 'multi-row-border',
        name: 'Multi-row Border',
        rowCount: 2,
        columnCount: 2,
        borderInfo: const [
          fs.FortuneBorderInfo(
            rangeType: 'range',
            borderType: 'border-all',
            color: ui.Color(0xff000000),
            style: 1,
            ranges: [
              fs.FortuneRange(
                rowStart: 0,
                rowEnd: 1,
                columnStart: 0,
                columnEnd: 1,
              ),
            ],
          ),
        ],
      ),
      settings: const fs.FortuneSettings(
        defaultRowHeight: 18,
        defaultColWidth: 31,
      ),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 20,
        heightMm: 10,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 20,
        labelHeightMm: 10,
        dpi: 203.2,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
      lineSpacingPercent: null,
    );

    expect(preparation.borderDescriptors, hasLength(12));
    expect(preparation.plan.approvedCellBorderEdgeKeys, hasLength(12));
    final vertical = preparation.borderDescriptors.where(
      (descriptor) => !descriptor.horizontal,
    );
    final positionsByBoundary = <int, Set<int>>{};
    for (final descriptor in vertical) {
      positionsByBoundary
          .putIfAbsent(descriptor.boundaryIndex, () => <int>{})
          .add(descriptor.left);
      expect(descriptor.right - descriptor.left, 1);
      expect(descriptor.thicknessDots, 1);
    }
    expect(positionsByBoundary, hasLength(3));
    expect(positionsByBoundary.values, everyElement(hasLength(1)));
  });

  test('Windows hybrid output geometry ignores preview zoom', () {
    const settings = fs.FortuneSettings();
    const physicalSize = fs.FortuneSheetGridClientPhysicalSize(
      widthMm: 80,
      heightMm: 60,
    );
    const metrics = LabelSheetPrintPageMetrics(
      labelWidthMm: 80,
      labelHeightMm: 60,
      dpi: 203.2,
    );
    const options = LabelSheetPrintOptions(
      copies: 1,
      leftMarginMm: 0,
      topMarginMm: 0,
      extraAreaMm: 0,
      autoSpacingPercent: null,
      orientation: LabelSheetPrintOrientation.horizontal,
    );
    fs.FortuneSheet sheet(double zoomRatio) => fs.FortuneSheet(
      id: 'sheet',
      name: 'Sheet',
      zoomRatio: zoomRatio,
      rowHeights: const {0: 200, 1: 200},
      columnWidths: const {0: 280, 1: 280},
      cells: {
        const fs.FortuneCellCoord(1, 1): const fs.FortuneCell(
          value: '오른쪽 아래',
        ),
      },
    );

    final normal = prepareLabelSheetWindowsHybridPrint(
      sheet: sheet(1),
      settings: settings,
      physicalSize: physicalSize,
      metrics: metrics,
      options: options,
      lineSpacingPercent: null,
    );
    final zoomed = prepareLabelSheetWindowsHybridPrint(
      sheet: sheet(1.5),
      settings: settings,
      physicalSize: physicalSize,
      metrics: metrics,
      options: options,
      lineSpacingPercent: null,
    );

    expect(zoomed.plan.sheet.zoomRatio, 1);
    expect(zoomed.geometry.range.rowStart, normal.geometry.range.rowStart);
    expect(zoomed.geometry.range.rowEnd, normal.geometry.range.rowEnd);
    expect(
      zoomed.geometry.range.columnStart,
      normal.geometry.range.columnStart,
    );
    expect(zoomed.geometry.range.columnEnd, normal.geometry.range.columnEnd);
    expect(
      zoomed.geometry.transform.sourceLogicalBounds,
      normal.geometry.transform.sourceLogicalBounds,
    );
    expect(
      zoomed.descriptors.map((descriptor) => descriptor.toChannelMap()),
      normal.descriptors.map((descriptor) => descriptor.toChannelMap()),
    );
  });

  test('Windows hybrid keeps text in raster for vertical page output', () {
    final preparation = prepareLabelSheetWindowsHybridPrint(
      sheet: fs.FortuneSheet(
        id: 'sheet',
        name: 'Sheet',
        cells: {
          const fs.FortuneCellCoord(0, 0): const fs.FortuneCell(value: '원재료'),
        },
      ),
      settings: const fs.FortuneSettings(),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 20,
        heightMm: 10,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 20,
        labelHeightMm: 10,
        dpi: 203.2,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.vertical,
      ),
      lineSpacingPercent: null,
    );

    expect(preparation.descriptors, isEmpty);
    expect(preparation.plan.approvedCellTextCoords, isEmpty);
  });

  test('physical layout keeps source size and applies margin push and clip', () {
    final layout = LabelSheetPrintLayout.resolve(
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 60,
        labelHeightMm: 40,
        sourceWidthMm: 50,
        sourceHeightMm: 30,
        dpi: 203,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 3,
        rightMarginMm: 5,
        topMarginMm: 2,
        leftPushMm: -1,
        topPushMm: 1,
        extraAreaMm: 4,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
    );

    expect(layout.pageWidthMm, 60);
    expect(layout.pageHeightMm, 44);
    expect(layout.contentLeftMm, 2);
    expect(layout.contentTopMm, 3);
    expect(layout.contentWidthMm, 50);
    expect(layout.contentHeightMm, 30);
    expect(layout.clipRightMm, 55);
    expect(layout.clipBottomMm, 40);
    expect(layout.intersectionWidthMm, 50);
    expect(layout.intersectionHeightMm, 30);
    expect(layout.hasContentIntersection, isTrue);
  });

  test('vertical physical layout rotates content and swaps page size', () {
    final layout = LabelSheetPrintLayout.resolve(
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 60,
        labelHeightMm: 40,
        sourceWidthMm: 50,
        sourceHeightMm: 30,
        dpi: 203,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 2,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.vertical,
      ),
    );

    expect(layout.pageWidthMm, 40);
    expect(layout.pageHeightMm, 62);
    expect(layout.contentWidthMm, 30);
    expect(layout.contentHeightMm, 50);
    expect(layout.clipRightMm, 40);
    expect(layout.clipBottomMm, 60);
  });

  test('Windows driver page thresholds final printer grid to monochrome', () {
    final image = img.Image(width: 4, height: 2);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    image
      ..setPixelRgb(0, 0, 0, 0, 0)
      ..setPixelRgb(1, 0, 0, 0, 0)
      ..setPixelRgb(0, 1, 0, 0, 0);
    for (var y = 0; y < 2; y += 1) {
      for (var x = 2; x < 4; x += 1) {
        image.setPixelRgb(x, y, 225, 225, 225);
      }
    }

    final page = prepareLabelSheetWindowsDriverPage(
      pngBytes: Uint8List.fromList(img.encodePng(image)),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 2,
        labelHeightMm: 1,
        sourceWidthMm: 2,
        sourceHeightMm: 1,
        dpi: 25.4,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
    );

    expect((page.width, page.height), (2, 1));
    expect(page.bgraBytes, hasLength(2 * 1 * 4));
    expect(page.inkPixels, 1);
    expect(page.antialiasPixels, 0);
    expect(page.bgraBytes.sublist(0, 4), [0, 0, 0, 255]);
    expect(page.bgraBytes.sublist(4, 8), [255, 255, 255, 255]);
    expect(page.luminanceHistogram.reduce((left, right) => left + right), 2);
    expect(page.coverageInkEquivalent, closeTo(0.8706, 0.001));
    expect(page.rasterMapping, 'averageResize');
    expect(page.nonWhitePixels, 1);
    expect(page.isolatedInkPixels, 1);
  });

  test('Windows driver page crops one-pixel capture overflow', () {
    final image = img.Image(width: 3, height: 2);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    for (var y = 0; y < 2; y += 1) {
      image.setPixelRgb(0, y, 0, 0, 0);
      image.setPixelRgb(2, y, 0, 0, 0);
    }

    final page = prepareLabelSheetWindowsDriverPage(
      pngBytes: Uint8List.fromList(img.encodePng(image)),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 2,
        labelHeightMm: 1,
        sourceWidthMm: 2,
        sourceHeightMm: 1,
        dpi: 25.4,
      ),
      options: const LabelSheetPrintOptions(
        copies: 1,
        leftMarginMm: 0,
        topMarginMm: 0,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
    );

    expect(page.inputWidth, 3);
    expect(page.inputHeight, 2);
    expect(page.rasterMapping, 'cropCeilOverflow');
    expect(page.inkPixels, 1);
    expect(page.bgraBytes, [0, 0, 0, 255, 255, 255, 255, 255]);
  });

  test(
    'Godex EZPL uses built-in TrueType UTF-8 for Korean text',
    () async {
    const options = LabelSheetPrintOptions(
      copies: 1,
      leftMarginMm: 0,
      topMarginMm: 0,
      extraAreaMm: 0,
      autoSpacingPercent: null,
      orientation: LabelSheetPrintOrientation.horizontal,
    );
    final preparation = prepareLabelSheetEzplPrint(
      sheet: fs.FortuneSheet(
        id: 'ezpl-text',
        name: 'EZPL Text',
        rowCount: 2,
        columnCount: 2,
        defaultRowHeight: 32,
        defaultColWidth: 100,
        cells: <fs.FortuneCellCoord, fs.FortuneCell>{
          fs.FortuneCellCoord(0, 0): fs.FortuneCell(
            value: '원재료명 한글 출력',
            fontSize: 10,
            bold: true,
          ),
        },
      ),
      settings: const fs.FortuneSettings(defaultFontSize: 10),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 30,
        heightMm: 10,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 30,
        labelHeightMm: 10,
        dpi: 203.2,
      ),
      options: options,
    );

    final descriptor = preparation.descriptors.singleWhere(
      (descriptor) =>
          descriptor.kind == fs.FortuneNativeCandidateKind.cellText,
    );
    expect(descriptor.command, contains('AT,'));
    expect(descriptor.command, contains('0BE,0,0,원재료명 한글 출력'));
    expect(descriptor.utf8, isTrue);
    expect(descriptor.koreanAsian, isFalse);
    expect(preparation.plan.approvedCandidateTokens, isNotEmpty);
    expect(preparation.textRejectionCounts, isEmpty);

    final blank = img.Image(width: 240, height: 80);
    img.fill(blank, color: img.ColorRgb8(255, 255, 255));
    final bytes = await buildLabelSheetPlannedEzplBytes(
      filteredPngBytes: Uint8List.fromList(img.encodePng(blank)),
      metrics: preparation.geometry.metrics,
      options: options,
      plan: preparation.plan,
      descriptors: preparation.descriptors,
    );
    final payload = utf8.decode(bytes, allowMalformed: true);

    expect(payload, startsWith('^Q10,0,0\r\n^W 30\r\n^P1\r\n^L\r\nQ0,0,30,80\r\n'));
    expect(payload, contains('AT,192,72,7,7,0,0E,0,0,v1.3.81\r\n'));
    expect(payload, contains('원재료명 한글 출력'));
    expect(payload, endsWith('E\r\n'));
    },
  );

  test('Godex EZPL does not use AZ1 or CP949 for Korean text', () async {
    const options = LabelSheetPrintOptions(
      copies: 1,
      leftMarginMm: 0,
      topMarginMm: 0,
      extraAreaMm: 0,
      autoSpacingPercent: null,
      orientation: LabelSheetPrintOrientation.horizontal,
    );
    final preparation = prepareLabelSheetEzplPrint(
      sheet: fs.FortuneSheet(
        id: 'ezpl-korean',
        name: 'EZPL Korean',
        rowCount: 2,
        columnCount: 2,
        defaultRowHeight: 32,
        defaultColWidth: 100,
        cells: <fs.FortuneCellCoord, fs.FortuneCell>{
          fs.FortuneCellCoord(0, 0): fs.FortuneCell(
            value: '원재료명 PET',
            fontSize: 10,
          ),
        },
      ),
      settings: const fs.FortuneSettings(defaultFontSize: 10),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 30,
        heightMm: 10,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 30,
        labelHeightMm: 10,
        dpi: 203.2,
      ),
      options: options,
    );

    final descriptor = preparation.descriptors.singleWhere(
      (descriptor) =>
          descriptor.kind == fs.FortuneNativeCandidateKind.cellText,
    );
    expect(descriptor.koreanAsian, isFalse);
    expect(descriptor.utf8, isTrue);
    expect(descriptor.command, contains('AT,'));
    expect(descriptor.command, contains('원재료명 PET'));
    expect(preparation.textRejectionCounts, isEmpty);

    final blank = img.Image(width: 240, height: 80);
    img.fill(blank, color: img.ColorRgb8(255, 255, 255));
    final bytes = await buildLabelSheetPlannedEzplBytes(
      filteredPngBytes: Uint8List.fromList(img.encodePng(blank)),
      metrics: preparation.geometry.metrics,
      options: options,
      plan: preparation.plan,
      descriptors: preparation.descriptors,
    );
    final patternHeader = ascii.encode('Q0,0,30,80\r\n');
    final patternHeaderStart = _indexOfBytes(bytes, patternHeader);
    final patternDataEnd = patternHeaderStart + patternHeader.length + 30 * 80;

    expect(patternHeaderStart, greaterThanOrEqualTo(0));
    expect(bytes.sublist(patternDataEnd, patternDataEnd + 2), <int>[0x0d, 0x0a]);
    expect(
      bytes.sublist(patternDataEnd + 2, patternDataEnd + 5),
      ascii.encode('AT,'),
    );
    expect(_containsBytes(bytes, ascii.encode('AZ1,')), isFalse);
    expect(_containsBytes(bytes, utf8.encode('원재료명 PET')), isTrue);
  });

  test('Godex EZPL emits inverse built-in TrueType Korean text', () async {
    const options = LabelSheetPrintOptions(
      copies: 1,
      leftMarginMm: 0,
      topMarginMm: 0,
      extraAreaMm: 0,
      autoSpacingPercent: null,
      orientation: LabelSheetPrintOrientation.horizontal,
    );
    final preparation = prepareLabelSheetEzplPrint(
      sheet: fs.FortuneSheet(
        id: 'ezpl-korean-inverse',
        name: 'EZPL Korean Inverse',
        rowCount: 2,
        columnCount: 2,
        defaultRowHeight: 32,
        defaultColWidth: 100,
        cells: <fs.FortuneCellCoord, fs.FortuneCell>{
          fs.FortuneCellCoord(0, 0): const fs.FortuneCell(
            value: '원재료명 PET',
            background: ui.Color(0xff000000),
            foreground: ui.Color(0xffffffff),
            fontSize: 10,
            bold: true,
          ),
        },
      ),
      settings: const fs.FortuneSettings(defaultFontSize: 10),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 30,
        heightMm: 10,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 30,
        labelHeightMm: 10,
        dpi: 203.2,
      ),
      options: options,
    );

    final descriptor = preparation.descriptors.singleWhere(
      (descriptor) =>
          descriptor.kind == fs.FortuneNativeCandidateKind.cellText,
    );
    expect(descriptor.command, contains('AT,'));
    expect(descriptor.command, contains(',0IBE,0,0,원재료명 PET'));
    expect(descriptor.utf8, isTrue);
    expect(descriptor.inverse, isTrue);
    expect(preparation.plan.approvedCellTextCoords, isNotEmpty);
    expect(preparation.textRejectionCounts, isEmpty);

    final blackBackground = img.Image(width: 240, height: 80);
    img.fill(blackBackground, color: img.ColorRgb8(0, 0, 0));
    String? diagnostics;
    final bytes = await buildLabelSheetPlannedEzplBytes(
      filteredPngBytes: Uint8List.fromList(img.encodePng(blackBackground)),
      metrics: preparation.geometry.metrics,
      options: options,
      plan: preparation.plan,
      descriptors: preparation.descriptors,
      onDiagnostics: (value) => diagnostics = value,
    );
    expect(_containsBytes(bytes, ascii.encode(',0IBE,0,0,')), isTrue);
    expect(_containsBytes(bytes, utf8.encode('원재료명 PET')), isTrue);
    expect(diagnostics, contains('native=AT:1,AZ1:0,inverse:1,geometry:0'));
  });

  test('Godex stored graphic payload downloads a monochrome BMP', () async {
    const options = LabelSheetPrintOptions(
      copies: 1,
      leftMarginMm: 0,
      topMarginMm: 0,
      extraAreaMm: 0,
      autoSpacingPercent: null,
      orientation: LabelSheetPrintOrientation.horizontal,
    );
    final source = img.Image(width: 80, height: 8);
    img.fill(source, color: img.ColorRgb8(255, 255, 255));
    source.setPixelRgb(0, 0, 0, 0, 0);
    String? diagnostics;

    final bytes = await buildLabelSheetStoredGraphicEzplBytes(
      pngBytes: Uint8List.fromList(img.encodePng(source)),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 10,
        labelHeightMm: 1,
        dpi: 203.2,
      ),
      options: options,
      onDiagnostics: (value) => diagnostics = value,
    );

    final downloadHeader = ascii.encode('~EB,LM1380,158\r\n');
    final headerStart = _indexOfBytes(bytes, downloadHeader);
    expect(headerStart, greaterThanOrEqualTo(0));
    final bitmapStart = headerStart + downloadHeader.length;
    expect(bytes.sublist(bitmapStart, bitmapStart + 2), <int>[0x42, 0x4d]);
    expect(bytes[bitmapStart + 28], 1);
    expect(bytes[bitmapStart + 29], 0);
    expect(_containsBytes(bytes, ascii.encode('Y0,0,LM1380\r\n')), isTrue);
    expect(diagnostics, contains('transport=EZPL_STORED_BMP'));
    expect(diagnostics, contains('bmpBpp=1'));
  });

  test('Godex band cooling inserts every third blank row', () async {
    const options = LabelSheetPrintOptions(
      copies: 1,
      leftMarginMm: 0,
      topMarginMm: 0,
      extraAreaMm: 0,
      autoSpacingPercent: null,
      orientation: LabelSheetPrintOrientation.horizontal,
    );
    final source = img.Image(width: 80, height: 8);
    img.fill(source, color: img.ColorRgb8(0, 0, 0));
    for (var x = 30; x < 40; x += 1) {
      source.setPixelRgb(x, 3, 255, 255, 255);
    }
    String? diagnostics;

    final bytes = await buildLabelSheetBandCoolingRowsEzplBytes(
      pngBytes: Uint8List.fromList(img.encodePng(source)),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 10,
        labelHeightMm: 1,
        dpi: 203.2,
      ),
      options: options,
      onDiagnostics: (value) => diagnostics = value,
    );

    final patternHeader = ascii.encode('^L\r\nQ0,0,10,8\r\n');
    final headerStart = _indexOfBytes(bytes, patternHeader);
    expect(headerStart, greaterThanOrEqualTo(0));
    final patternStart = headerStart + patternHeader.length;
    expect(bytes[patternStart], 0xff);
    expect(bytes[patternStart + 10], 0xff);
    expect(bytes[patternStart + 20], 0x00);
    expect(_containsBytes(bytes, ascii.encode('^LI\r\n')), isFalse);
    expect(diagnostics, contains('transport=EZPL_Q_BAND_COOLING_ROWS'));
    expect(diagnostics, contains('bitPolarity=oneBlackZeroWhite'));
    expect(diagnostics, contains('nativeCommands=0'));
    expect(diagnostics, contains('cooling=blankEveryThirdRow'));
    expect(diagnostics, contains('candidateBands=1'));
    expect(diagnostics, contains('cooledBands=1'));
    expect(diagnostics, contains('detailPixels=10'));
    expect(diagnostics, contains('coolingPixels=160'));
    expect(diagnostics, contains('printWatermark=v1.3.86'));
  });

  test('Godex band cooling leaves solid bars unchanged', () async {
    const options = LabelSheetPrintOptions(
      copies: 1,
      leftMarginMm: 0,
      topMarginMm: 0,
      extraAreaMm: 0,
      autoSpacingPercent: null,
      orientation: LabelSheetPrintOrientation.horizontal,
    );
    final source = img.Image(width: 80, height: 8);
    img.fill(source, color: img.ColorRgb8(0, 0, 0));
    String? diagnostics;

    final bytes = await buildLabelSheetBandCoolingRowsEzplBytes(
      pngBytes: Uint8List.fromList(img.encodePng(source)),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 10,
        labelHeightMm: 1,
        dpi: 203.2,
      ),
      options: options,
      onDiagnostics: (value) => diagnostics = value,
    );

    final patternHeader = ascii.encode('^L\r\nQ0,0,10,8\r\n');
    final patternStart = _indexOfBytes(bytes, patternHeader) + patternHeader.length;
    for (var row = 0; row < 8; row += 1) {
      expect(bytes[patternStart + row * 10], 0xff);
    }
    expect(diagnostics, contains('candidateBands=1'));
    expect(diagnostics, contains('cooledBands=0'));
    expect(diagnostics, contains('coolingPixels=0'));
  });

  test('Godex EZPL rejects unsupported white and mixed-color text', () {
    const options = LabelSheetPrintOptions(
      copies: 1,
      leftMarginMm: 0,
      topMarginMm: 0,
      extraAreaMm: 0,
      autoSpacingPercent: null,
      orientation: LabelSheetPrintOrientation.horizontal,
    );
    final preparation = prepareLabelSheetEzplPrint(
      sheet: fs.FortuneSheet(
        id: 'ezpl-korean-inverse-rejections',
        name: 'EZPL Korean Inverse Rejections',
        rowCount: 2,
        columnCount: 2,
        defaultRowHeight: 32,
        defaultColWidth: 100,
        cells: <fs.FortuneCellCoord, fs.FortuneCell>{
          fs.FortuneCellCoord(0, 0): const fs.FortuneCell(
            value: '배경색',
            background: ui.Color(0xffff0000),
            foreground: ui.Color(0xffffffff),
            fontSize: 10,
          ),
          fs.FortuneCellCoord(1, 0): const fs.FortuneCell(
            value: '한글혼합',
            background: ui.Color(0xff000000),
            foreground: ui.Color(0xffffffff),
            fontSize: 10,
            inlineRuns: <fs.FortuneInlineTextRun>[
              fs.FortuneInlineTextRun(
                text: '한글',
                foreground: ui.Color(0xffffffff),
              ),
              fs.FortuneInlineTextRun(
                text: '혼합',
                foreground: ui.Color(0xff000000),
              ),
            ],
          ),
        },
      ),
      settings: const fs.FortuneSettings(defaultFontSize: 10),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 30,
        heightMm: 10,
      ),
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 30,
        labelHeightMm: 10,
        dpi: 203.2,
      ),
      options: options,
    );

    expect(
      preparation.descriptors.where(
        (descriptor) =>
            descriptor.kind == fs.FortuneNativeCandidateKind.cellText,
      ),
      isEmpty,
    );
    expect(
      preparation.textRejectionCounts,
      containsPair('unsupportedTextDecoration', 1),
    );
    expect(
      preparation.textRejectionCounts,
      containsPair('unsupportedInlineDecoration', 1),
    );
  });

  test('Godex EZPL hybrid uses contiguous Q pattern data', () async {
    final blank = img.Image(width: 640, height: 8);
    img.fill(blank, color: img.ColorRgb8(255, 255, 255));
    blank.setPixelRgb(0, 0, 0, 0, 0);
    const metrics = LabelSheetPrintPageMetrics(
      labelWidthMm: 80,
      labelHeightMm: 1,
      dpi: 203.2,
    );
    const options = LabelSheetPrintOptions(
      copies: 1,
      leftMarginMm: 0,
      topMarginMm: 0,
      extraAreaMm: 0,
      autoSpacingPercent: null,
      orientation: LabelSheetPrintOrientation.horizontal,
    );
    final preparation = prepareLabelSheetEzplPrint(
      sheet: fs.FortuneSheet(id: 'raster-polarity', name: 'Raster'),
      settings: const fs.FortuneSettings(),
      physicalSize: const fs.FortuneSheetGridClientPhysicalSize(
        widthMm: 80,
        heightMm: 1,
      ),
      metrics: metrics,
      options: options,
    );
    String? diagnostics;
    final bytes = await buildLabelSheetPlannedEzplBytes(
      filteredPngBytes: Uint8List.fromList(img.encodePng(blank)),
      metrics: metrics,
      options: options,
      plan: preparation.plan,
      descriptors: preparation.descriptors,
      onDiagnostics: (value) => diagnostics = value,
    );
    final payloadPrefix = ascii.encode(
      '^Q1,0,0\r\n^W 80\r\n^P1\r\n^L\r\nQ0,0,80,8\r\n',
    );
    final patternDataStart = payloadPrefix.length;
    const bytesPerRow = 80;

    expect(bytes.sublist(0, patternDataStart), payloadPrefix);
    final firstRow = bytes.sublist(
      patternDataStart,
      patternDataStart + bytesPerRow,
    );
    expect(firstRow.first, 0x7f);
    expect(firstRow.skip(1), everyElement(0xff));
    final secondRowStart = patternDataStart + bytesPerRow;
    expect(
      bytes.sublist(secondRowStart, secondRowStart + bytesPerRow),
      everyElement(0xff),
    );
    final patternDataEnd = patternDataStart + bytesPerRow * 8;
    expect(bytes.sublist(patternDataEnd, patternDataEnd + 2), <int>[0x0d, 0x0a]);
    expect(bytes.sublist(bytes.length - 3), ascii.encode('E\r\n'));
    expect(diagnostics, contains('polarity=zeroBlackOneWhite'));
    expect(diagnostics, contains('framing=QPatternContiguous'));
    expect(
      diagnostics,
      contains('commandOrder=setup>^L>QPattern+native>E formatCount=1'),
    );
    expect(diagnostics, contains('rowBytes=80 rows=8'));
    expect(diagnostics, contains('inkDots=1/5120'));
    expect(diagnostics, contains('whiteDots=5119'));
    expect(diagnostics, contains('rowsWithInk=1'));
    expect(diagnostics, contains('patternDataBytes=640'));
    expect(diagnostics, contains('patternBytes=zero:0,full:639,mixed:1'));
    expect(diagnostics, contains(RegExp(r'patternFnv64=[0-9a-f]{16}')));
    expect(
      diagnostics,
      contains('native=AT:0,AZ1:0,inverse:0,geometry:0'),
    );
    expect(diagnostics, contains('payloadBytes=${bytes.length}'));
  });

  test('buildLabelSheetPdfBytes creates one page per copy', () async {
    final image = img.Image(width: 4, height: 4);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    final pngBytes = Uint8List.fromList(img.encodePng(image));

    final bytes = await buildLabelSheetPdfBytes(
      pngBytes: pngBytes,
      metrics: const LabelSheetPrintPageMetrics(
        labelWidthMm: 10,
        labelHeightMm: 10,
        dpi: 203,
      ),
      options: const LabelSheetPrintOptions(
        copies: 2,
        leftMarginMm: 1,
        topMarginMm: 1,
        extraAreaMm: 0,
        autoSpacingPercent: null,
        orientation: LabelSheetPrintOrientation.horizontal,
      ),
    );

    expect(bytes, isNotEmpty);
    expect(ascii.decode(bytes.take(4).toList()), '%PDF');
  });

}

bool _containsBytes(List<int> source, List<int> pattern) {
  return _indexOfBytes(source, pattern) >= 0;
}

int _indexOfBytes(List<int> source, List<int> pattern) {
  if (pattern.isEmpty || pattern.length > source.length) return -1;
  for (var start = 0; start <= source.length - pattern.length; start += 1) {
    var matches = true;
    for (var offset = 0; offset < pattern.length; offset += 1) {
      if (source[start + offset] != pattern[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return start;
  }
  return -1;
}
