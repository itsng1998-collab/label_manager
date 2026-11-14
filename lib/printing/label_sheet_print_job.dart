import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:fortune_sheet/fortune_sheet.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

const num _labelSheetEzplInkLuminanceThreshold = 200;
const num _labelSheetWindowsInkLuminanceThreshold = 200;
const String _labelSheetPrintTestWatermark = 'v1.3.81';

class LabelSheetWindowsDriverPage {
  const LabelSheetWindowsDriverPage({
    required this.bgraBytes,
    required this.width,
    required this.height,
    required this.inputWidth,
    required this.inputHeight,
    required this.rasterMapping,
    required this.inkPixels,
    required this.nonWhitePixels,
    required this.antialiasPixels,
    required this.luminanceHistogram,
    required this.coverageInkEquivalent,
    required this.isolatedInkPixels,
  });

  final Uint8List bgraBytes;
  final int width;
  final int height;
  final int inputWidth;
  final int inputHeight;
  final String rasterMapping;
  final int inkPixels;
  final int nonWhitePixels;
  final int antialiasPixels;
  final List<int> luminanceHistogram;
  final double coverageInkEquivalent;
  final int isolatedInkPixels;

  int get totalPixels => width * height;
  double get inkPercent => totalPixels == 0 ? 0 : inkPixels * 100 / totalPixels;
  double get antialiasPercent =>
      totalPixels == 0 ? 0 : antialiasPixels * 100 / totalPixels;
}

LabelSheetWindowsDriverPage prepareLabelSheetWindowsDriverPage({
  required Uint8List pngBytes,
  required LabelSheetPrintPageMetrics metrics,
  required LabelSheetPrintOptions options,
}) {
  final source = img.decodePng(pngBytes);
  if (source == null) {
    throw StateError('라벨 이미지를 Windows 프린터 출력 이미지로 변환할 수 없습니다.');
  }
  final layout = LabelSheetPrintLayout.resolve(
    metrics: metrics,
    options: options,
  );
  int renderDots(num millimeters) =>
      math.max(0, (millimeters * metrics.dpi / 25.4).round());
  final page = img.Image(
    width: renderDots(layout.pageWidthMm),
    height: renderDots(layout.pageHeightMm),
  );
  img.fill(page, color: img.ColorRgb8(255, 255, 255));
  final oriented = options.rotateQuarterTurns
      ? img.copyRotate(source, angle: 90)
      : source;
  final contentWidth = renderDots(layout.contentWidthMm);
  final contentHeight = renderDots(layout.contentHeightMm);
  late final img.Image content;
  late final String rasterMapping;
  if (oriented.width == contentWidth && oriented.height == contentHeight) {
    content = oriented;
    rasterMapping = 'direct';
  } else if (oriented.width >= contentWidth &&
      oriented.width <= contentWidth + 1 &&
      oriented.height >= contentHeight &&
      oriented.height <= contentHeight + 1) {
    content = img.copyCrop(
      oriented,
      x: 0,
      y: 0,
      width: contentWidth,
      height: contentHeight,
    );
    rasterMapping = 'cropCeilOverflow';
  } else {
    content = img.copyResize(
      oriented,
      width: contentWidth,
      height: contentHeight,
      interpolation: img.Interpolation.average,
    );
    rasterMapping = 'averageResize';
  }
  img.compositeImage(
    page,
    content,
    dstX: (layout.contentLeftMm * metrics.dpi / 25.4).round(),
    dstY: (layout.contentTopMm * metrics.dpi / 25.4).round(),
  );
  final clipRight = renderDots(layout.clipRightMm);
  if (clipRight < page.width) {
    img.fillRect(
      page,
      x1: math.max(0, clipRight),
      y1: 0,
      x2: page.width - 1,
      y2: page.height - 1,
      color: img.ColorRgb8(255, 255, 255),
    );
  }
  final clipBottom = renderDots(layout.clipBottomMm);
  if (clipBottom < page.height) {
    img.fillRect(
      page,
      x1: 0,
      y1: math.max(0, clipBottom),
      x2: page.width - 1,
      y2: page.height - 1,
      color: img.ColorRgb8(255, 255, 255),
    );
  }
  final pixelCount = page.width * page.height;
  final bgraBytes = Uint8List(pixelCount * 4);
  var antialiasPixels = 0;
  var nonWhitePixels = 0;
  final luminanceHistogram = List<int>.filled(8, 0);
  var coverageInkEquivalent = 0.0;
  var inkPixels = 0;
  var pixelIndex = 0;
  for (final pixel in page) {
    final luminance = img.getLuminance(pixel);
    final value = luminance <= _labelSheetWindowsInkLuminanceThreshold
        ? 0
        : 255;
    if (value > 0 && value < 255) antialiasPixels += 1;
    if (value < 255) nonWhitePixels += 1;
    luminanceHistogram[math.min(7, luminance.toInt() ~/ 32)] += 1;
    coverageInkEquivalent += (255 - luminance) / 255;
    if (value == 0) {
      inkPixels += 1;
    }
    final offset = pixelIndex * 4;
    bgraBytes[offset] = value;
    bgraBytes[offset + 1] = value;
    bgraBytes[offset + 2] = value;
    bgraBytes[offset + 3] = 255;
    pixelIndex += 1;
  }
  var isolatedInkPixels = 0;
  bool isInk(int x, int y) => bgraBytes[(y * page.width + x) * 4] == 0;
  for (var y = 0; y < page.height; y += 1) {
    for (var x = 0; x < page.width; x += 1) {
      if (!isInk(x, y)) continue;
      var hasInkNeighbor = false;
      for (
        var neighborY = math.max(0, y - 1);
        neighborY <= math.min(page.height - 1, y + 1);
        neighborY += 1
      ) {
        for (
          var neighborX = math.max(0, x - 1);
          neighborX <= math.min(page.width - 1, x + 1);
          neighborX += 1
        ) {
          if ((neighborX != x || neighborY != y) &&
              isInk(neighborX, neighborY)) {
            hasInkNeighbor = true;
          }
        }
      }
      if (!hasInkNeighbor) isolatedInkPixels += 1;
    }
  }
  return LabelSheetWindowsDriverPage(
    bgraBytes: bgraBytes,
    width: page.width,
    height: page.height,
    inputWidth: oriented.width,
    inputHeight: oriented.height,
    rasterMapping: rasterMapping,
    inkPixels: inkPixels,
    nonWhitePixels: nonWhitePixels,
    antialiasPixels: antialiasPixels,
    luminanceHistogram: List<int>.unmodifiable(luminanceHistogram),
    coverageInkEquivalent: coverageInkEquivalent,
    isolatedInkPixels: isolatedInkPixels,
  );
}

class LabelSheetPrintOptions {
  const LabelSheetPrintOptions({
    required this.copies,
    required this.leftMarginMm,
    this.rightMarginMm = 0,
    required this.topMarginMm,
    this.leftPushMm = 0,
    this.topPushMm = 0,
    required this.extraAreaMm,
    this.widthAppendMm = 0,
    required this.autoSpacingPercent,
    required this.orientation,
  });

  final int copies;
  final double leftMarginMm;
  final double rightMarginMm;
  final double topMarginMm;
  final double leftPushMm;
  final double topPushMm;
  final double extraAreaMm;
  final double widthAppendMm;
  final int? autoSpacingPercent;
  final LabelSheetPrintOrientation orientation;

  bool get rotateQuarterTurns =>
      orientation == LabelSheetPrintOrientation.vertical;
}

enum LabelSheetPrintOrientation { horizontal, vertical }

FortuneSheet labelSheetWithOutputLineSpacing({
  required FortuneSheet sheet,
  required FortuneSettings settings,
  required int? percent,
}) => _labelSheetWithOutputTextLayout(
  sheet: sheet,
  settings: settings,
  percent: percent,
);

FortuneSheet labelSheetWithOutputFormatting({
  required FortuneSheet sheet,
  required FortuneSettings settings,
  required LabelSheetPrintPageMetrics metrics,
  required LabelSheetPrintOptions options,
  required int? lineSpacingPercent,
}) {
  if (![options.leftMarginMm, options.rightMarginMm, options.topMarginMm]
      .every((value) => value.isFinite && value >= 0)) {
    throw const FormatException('여백은 0 이상의 유효한 숫자여야 합니다.');
  }
  final width = metrics.pageWidthMm(options) -
      options.leftMarginMm - options.rightMarginMm;
  final height = metrics.pageHeightMm(options) -
      math.max(0, options.extraAreaMm) - options.topMarginMm;
  if (width <= 0 || height <= 0) {
    throw const FormatException('여백을 제외한 인쇄 영역이 없습니다.');
  }
  final reduction = options.rotateQuarterTurns
      ? options.topMarginMm
      : options.leftMarginMm + options.rightMarginMm;
  if (reduction == 0) {
    return labelSheetWithOutputLineSpacing(
      sheet: sheet,
      settings: settings,
      percent: lineSpacingPercent,
    );
  }
  final availableWidth = metrics.labelWidthMm - reduction;
  if (!metrics.effectiveSourceWidthMm.isFinite ||
      metrics.effectiveSourceWidthMm <= 0) {
    throw const FormatException('원본 라벨 폭이 올바르지 않습니다.');
  }
  final scale = availableWidth / metrics.effectiveSourceWidthMm;
  double columnWidth(double width) => math.max(0.01, (width + 1) * scale - 1);
  return _labelSheetWithOutputTextLayout(
    sheet: sheet.copyWith(
      defaultColWidth: columnWidth(sheet.defaultColWidth ?? 73),
      columnWidths: {
        for (final entry in sheet.columnWidths.entries)
          entry.key: columnWidth(entry.value),
      },
    ),
    settings: settings,
    percent: lineSpacingPercent,
    reflowParagraphs: true,
  );
}

FortuneSheet _labelSheetWithOutputTextLayout({
  required FortuneSheet sheet,
  required FortuneSettings settings,
  required int? percent,
  bool reflowParagraphs = false,
}) {
  final useSpacing = percent != null && percent != 0;
  if (!useSpacing && !reflowParagraphs) return sheet;
  if (useSpacing && (percent < 30 || percent > 300)) {
    throw ArgumentError.value(percent, 'percent', 'Expected 30..300 or none');
  }
  final source = sheet.copyWith(zoomRatio: 1);
  final metrics = source.metrics(settings);
  final rows = <int, List<MapEntry<FortuneCellCoord, FortuneCell>>>{};
  final tableRows = FortuneBorderCompute.compute(source)
      .keys
      .map((coord) => coord.row)
      .toSet();
  for (final entry in source.cells.entries) {
    if (source.hiddenRows.contains(entry.key.row) ||
        source.hiddenColumns.contains(entry.key.column)) {
      continue;
    }
    final merge = entry.value.merge;
    if (entry.value.extraFields['labelRtfTableCell'] == true ||
        (merge?.rowSpan ?? 1) > 1) {
      for (
        var row = entry.key.row;
        row < entry.key.row + (merge?.rowSpan ?? 1);
        row++
      ) {
        tableRows.add(row);
      }
    }
    if (entry.value.renderedText.isEmpty) continue;
    rows.putIfAbsent(entry.key.row, () => []).add(entry);
  }
  final heights = Map<int, double>.from(sheet.rowHeights);
  final cells = Map<FortuneCellCoord, FortuneCell>.from(sheet.cells);
  final deltas = <int, double>{};
  for (final row in rows.entries) {
    // RichEdit applies 115% inside tables, independent of automatic spacing.
    final table = tableRows.contains(row.key) || row.value.length > 1;
    final multiplier = table ? 1.15 : (percent ?? 100) / 100;
    var height = 0.0;
    for (final entry in row.value) {
      final cell = !useSpacing ? entry.value : entry.value.copyWith(
        extraFields: {...entry.value.extraFields, 'lineHeight': multiplier},
        inlineRuns: entry.value.inlineRuns
            ?.map((run) => run.copyWith(
              extraFields: {...run.extraFields, 'lineHeight': multiplier},
            ))
            .toList(),
      );
      cells[entry.key] = cell;
      if (table) continue;
      final columnEnd = math.min(
        entry.key.column + (cell.merge?.columnSpan ?? 1) - 1,
        metrics.visibleDataColumns.length - 1,
      );
      final width = metrics.columnEnd(columnEnd) -
          metrics.columnStart(entry.key.column);
      final layout = fortuneLayoutCellText(
        settings: settings,
        cell: cell,
        logicalBounds: ui.Rect.fromLTWH(0, 0, width, double.maxFinite),
        textSpan: _labelSheetCellTextSpan(cell, settings),
      );
      if (layout != null) height = math.max(height, layout.painter.height);
    }
    if (table || height <= 0) continue;
    final previous = metrics.rowEnd(row.key) - metrics.rowStart(row.key) - 1;
    heights[row.key] = math.max(useSpacing ? 1 : previous, height);
    deltas[row.key] = heights[row.key]! - previous;
  }
  double anchoredTop(double top) =>
      top +
      deltas.entries
          .where((entry) => metrics.rowEnd(entry.key) <= top)
          .fold<double>(0, (sum, entry) => sum + entry.value);
  return sheet.copyWith(
    cells: cells,
    rowHeights: heights,
    images: sheet.images
        .map((image) =>
          image.extraFields['rtfPicture'] == true ||
                  image.extraFields['rtfBarcodeDecoded'] == true
              ? image.copyWith(top: anchoredTop(image.top))
              : image,
        )
        .toList(),
  );
}

LabelSheetPrintOptions labelSheetPrintOptionsFromInput({
  required String copies,
  required String leftMarginMm,
  String rightMarginMm = '0',
  required String topMarginMm,
  String leftPushMm = '0',
  String topPushMm = '0',
  required String extraAreaMm,
  String widthAppendMm = '0',
  required String autoSpacing,
  required String orientation,
}) {
  double nonNegativeDouble(String value) =>
      math.max(0, double.tryParse(value.trim()) ?? 0);

  final right = double.tryParse(rightMarginMm.trim());
  final leftPush = double.tryParse(leftPushMm.trim());
  final topPush = double.tryParse(topPushMm.trim());
  if (right == null || !right.isFinite || right < 0 ||
      leftPush == null || !leftPush.isFinite ||
      topPush == null || !topPush.isFinite) {
    throw const FormatException('오른쪽 여백 및 밀기 값을 확인해 주세요.');
  }

  return LabelSheetPrintOptions(
    copies: math.max(1, int.tryParse(copies.trim()) ?? 1),
    leftMarginMm: nonNegativeDouble(leftMarginMm),
    rightMarginMm: right,
    topMarginMm: nonNegativeDouble(topMarginMm),
    leftPushMm: leftPush,
    topPushMm: topPush,
    extraAreaMm: nonNegativeDouble(extraAreaMm),
    widthAppendMm: nonNegativeDouble(widthAppendMm),
    autoSpacingPercent: autoSpacing == 'none'
        ? null
        : int.tryParse(autoSpacing),
    orientation: orientation == 'vertical'
        ? LabelSheetPrintOrientation.vertical
        : LabelSheetPrintOrientation.horizontal,
  );
}

class LabelSheetPrintPageMetrics {
  const LabelSheetPrintPageMetrics({
    required this.labelWidthMm,
    required this.labelHeightMm,
    required this.dpi,
    this.sourceWidthMm,
    this.sourceHeightMm,
  });

  final int labelWidthMm;
  final int labelHeightMm;
  final double dpi;
  final double? sourceWidthMm;
  final double? sourceHeightMm;

  double pageWidthMm(LabelSheetPrintOptions options) =>
      options.rotateQuarterTurns
      ? labelHeightMm.toDouble()
      : labelWidthMm.toDouble();
  double get effectiveSourceWidthMm => sourceWidthMm ?? labelWidthMm.toDouble();
  double get effectiveSourceHeightMm =>
      sourceHeightMm ?? labelHeightMm.toDouble();
  double pageHeightMm(LabelSheetPrintOptions options) =>
      (options.rotateQuarterTurns ? labelWidthMm : labelHeightMm).toDouble() +
      math.max(0, options.extraAreaMm);

  int dotsFromMm(num millimeters) =>
      math.max(0, (millimeters * dpi / 25.4).round());

  int signedDotsFromMm(num millimeters) => (millimeters * dpi / 25.4).round();
}

FortuneRange labelSheetPrintRange(
  FortuneSheet sheet,
  FortuneSheetGridClientPhysicalSize physicalSize, {
  FortuneSettings settings = const FortuneSettings(),
}) {
  final logicalSize = physicalSize.logicalSize;
  return FortuneRange(
    rowStart: 0,
    rowEnd: _lastPrintIndexForExtent(
      logicalSize.height,
      axisCount: sheet.rowCount ?? settings.row,
      lengthForIndex: (row) =>
          sheet.rowHeights[row] ?? sheet.defaultRowHeight ?? 19,
    ),
    columnStart: 0,
    columnEnd: _lastPrintIndexForExtent(
      logicalSize.width,
      axisCount: sheet.columnCount ?? settings.column,
      lengthForIndex: (column) =>
          sheet.columnWidths[column] ?? sheet.defaultColWidth ?? 73,
    ),
  );
}

int _lastPrintIndexForExtent(
  double extent, {
  required int axisCount,
  required double Function(int index) lengthForIndex,
}) {
  if (extent <= 0) {
    return 0;
  }
  var offset = 0.0;
  var index = 0;
  while (offset < extent && index < axisCount - 1) {
    offset += lengthForIndex(index);
    if (offset >= extent) {
      return index;
    }
    index += 1;
  }
  return index;
}

class LabelSheetHybridPrintGeometry {
  const LabelSheetHybridPrintGeometry({
    required this.range,
    required this.metrics,
    required this.transform,
  });

  final FortuneRange range;
  final LabelSheetPrintPageMetrics metrics;
  final FortunePrintTransform transform;
}

class LabelSheetEzplNativeDescriptor {
  const LabelSheetEzplNativeDescriptor({
    required this.candidateToken,
    required this.command,
    required this.predictedPaintedFootprint,
    required this.kind,
    this.utf8 = false,
    this.koreanAsian = false,
    this.inverse = false,
    this.textCharacters = 0,
    this.fontHeightDots,
    this.lineCount = 0,
    this.textLineFootprints = const <ui.Rect>[],
  });

  final String candidateToken;
  final String command;
  final ui.Rect predictedPaintedFootprint;
  final FortuneNativeCandidateKind kind;
  final bool utf8;
  final bool koreanAsian;
  final bool inverse;
  final int textCharacters;
  final int? fontHeightDots;
  final int lineCount;
  final List<ui.Rect> textLineFootprints;

  FortuneNativeCandidateApproval get approval => FortuneNativeCandidateApproval(
    candidateToken: candidateToken,
    predictedPaintedFootprint: predictedPaintedFootprint,
  );
}

class LabelSheetEzplPrintPreparation {
  const LabelSheetEzplPrintPreparation({
    required this.geometry,
    required this.descriptors,
    required this.plan,
    required this.renderedTextCells,
    required this.dynamicTextMaterialized,
    required this.textCandidateExclusionCounts,
    required this.textCandidateExclusions,
    required this.textRejectionCounts,
  });

  final LabelSheetHybridPrintGeometry geometry;
  final List<LabelSheetEzplNativeDescriptor> descriptors;
  final FortuneHybridRenderPlan plan;
  final int renderedTextCells;
  final int dynamicTextMaterialized;
  final Map<String, int> textCandidateExclusionCounts;
  final List<FortuneNativeCellTextExclusion> textCandidateExclusions;
  final Map<String, int> textRejectionCounts;
}

LabelSheetEzplPrintPreparation prepareLabelSheetEzplPrint({
  required FortuneSheet sheet,
  required FortuneSettings settings,
  required FortuneSheetGridClientPhysicalSize physicalSize,
  required LabelSheetPrintPageMetrics metrics,
  required LabelSheetPrintOptions options,
  int? lineSpacingPercent,
}) {
  final materializedSheet = fortuneSheetMaterializeDynamicComputedText(sheet);
  final printSheet = labelSheetWithOutputFormatting(
    sheet: materializedSheet,
    settings: settings,
    metrics: metrics,
    options: options,
    lineSpacingPercent: lineSpacingPercent,
  ).copyWith(
    zoomRatio: 1,
    rawZoomRatio: null,
    hasRawZoomRatio: false,
  );
  final dynamicTextMaterialized = printSheet.cells.entries.where((entry) {
    return sheet.cells[entry.key]?.renderedText != entry.value.renderedText;
  }).length;
  final geometry = resolveLabelSheetHybridPrintGeometry(
    sheet: printSheet,
    settings: settings,
    physicalSize: physicalSize,
    metrics: metrics,
    options: options,
  );
  final candidateDiagnostics = FortuneNativeCandidateDiagnostics();
  final candidates = fortuneBuildNativeCandidates(
    settings: settings,
    sheet: printSheet,
    range: geometry.range,
    transform: geometry.transform,
    diagnostics: candidateDiagnostics,
  );
  final textRejectionCounts = <String, int>{};
  final descriptors = _preflightLabelSheetEzplCandidates(
    sheet: printSheet,
    settings: settings,
    transform: geometry.transform,
    candidates: candidates,
    lineSpacingPercent: null,
    textRejectionCounts: textRejectionCounts,
  );
  final plan = fortuneFinalizeHybridRenderPlan(
    settings: settings,
    sheet: printSheet,
    range: geometry.range,
    transform: geometry.transform,
    candidates: candidates,
    approvals: descriptors.map((descriptor) => descriptor.approval),
  );
  return LabelSheetEzplPrintPreparation(
    geometry: geometry,
    descriptors: descriptors,
    plan: plan,
    renderedTextCells: printSheet.cells.values
        .where((cell) => cell.renderedText.isNotEmpty)
        .length,
    dynamicTextMaterialized: dynamicTextMaterialized,
    textCandidateExclusionCounts: candidateDiagnostics.cellTextExcluded,
    textCandidateExclusions: candidateDiagnostics.cellTextExclusions,
    textRejectionCounts: Map.unmodifiable(textRejectionCounts),
  );
}

LabelSheetHybridPrintGeometry resolveLabelSheetHybridPrintGeometry({
  required FortuneSheet sheet,
  required FortuneSettings settings,
  required FortuneSheetGridClientPhysicalSize physicalSize,
  required LabelSheetPrintPageMetrics metrics,
  required LabelSheetPrintOptions options,
}) {
  final range = labelSheetPrintRange(sheet, physicalSize, settings: settings);
  final sheetMetrics = sheet.metrics(settings);
  final rowStart = math.min(range.rowStart, range.rowEnd);
  final rowEnd = math.max(range.rowStart, range.rowEnd);
  final columnStart = math.min(range.columnStart, range.columnEnd);
  final columnEnd = math.max(range.columnStart, range.columnEnd);
  final padMarginArea = options.leftMarginMm > 0 ||
      options.rightMarginMm > 0 || options.topMarginMm > 0;
  final sourceBounds = ui.Rect.fromLTRB(
    sheetMetrics.columnStart(columnStart),
    sheetMetrics.rowStart(rowStart),
    padMarginArea ? physicalSize.logicalSize.width
        : math.min(sheetMetrics.columnEnd(columnEnd), physicalSize.logicalSize.width),
    padMarginArea ? physicalSize.logicalSize.height
        : math.min(sheetMetrics.rowEnd(rowEnd), physicalSize.logicalSize.height),
  );
  final resolvedMetrics = LabelSheetPrintPageMetrics(
    labelWidthMm: metrics.labelWidthMm,
    labelHeightMm: metrics.labelHeightMm,
    dpi: metrics.dpi,
    sourceWidthMm: physicalSize.widthMm.toDouble(),
    sourceHeightMm: physicalSize.heightMm.toDouble(),
  );
  final layout = LabelSheetPrintLayout.resolve(
    metrics: resolvedMetrics,
    options: options,
  );
  return LabelSheetHybridPrintGeometry(
    range: range,
    metrics: resolvedMetrics,
    transform: FortunePrintTransform(
      sourceLogicalBounds: sourceBounds,
      dpi: resolvedMetrics.dpi,
      contentLeftMm: layout.contentLeftMm,
      contentTopMm: layout.contentTopMm,
      clipRightMm: layout.clipRightMm,
      clipBottomMm: layout.clipBottomMm,
      nativeAllowed: !options.rotateQuarterTurns,
    ),
  );
}

class LabelSheetPrintLayout {
  const LabelSheetPrintLayout({
    required this.pageWidthMm,
    required this.pageHeightMm,
    required this.contentLeftMm,
    required this.contentTopMm,
    required this.contentWidthMm,
    required this.contentHeightMm,
    required this.clipRightMm,
    required this.clipBottomMm,
  });

  factory LabelSheetPrintLayout.resolve({
    required LabelSheetPrintPageMetrics metrics,
    required LabelSheetPrintOptions options,
  }) {
    final rotated = options.rotateQuarterTurns;
    final pageWidthMm = metrics.pageWidthMm(options);
    final pageHeightMm = metrics.pageHeightMm(options);
    return LabelSheetPrintLayout(
      pageWidthMm: pageWidthMm,
      pageHeightMm: pageHeightMm,
      contentLeftMm: options.leftMarginMm + options.leftPushMm,
      contentTopMm: options.topMarginMm + options.topPushMm,
      contentWidthMm: rotated
          ? metrics.effectiveSourceHeightMm
          : metrics.effectiveSourceWidthMm,
      contentHeightMm: rotated
          ? metrics.effectiveSourceWidthMm
          : metrics.effectiveSourceHeightMm,
      clipRightMm: pageWidthMm - options.rightMarginMm,
      clipBottomMm: rotated
          ? metrics.labelWidthMm.toDouble()
          : metrics.labelHeightMm.toDouble(),
    );
  }

  final double pageWidthMm;
  final double pageHeightMm;
  final double contentLeftMm;
  final double contentTopMm;
  final double contentWidthMm;
  final double contentHeightMm;
  final double clipRightMm;
  final double clipBottomMm;

  double get intersectionWidthMm => math.max(
    0,
    math.min(contentLeftMm + contentWidthMm, clipRightMm) -
        math.max(contentLeftMm, 0),
  );

  double get intersectionHeightMm => math.max(
    0,
    math.min(contentTopMm + contentHeightMm, clipBottomMm) -
        math.max(contentTopMm, 0),
  );

  bool get hasContentIntersection =>
      clipRightMm > 0 && intersectionWidthMm > 0 && intersectionHeightMm > 0;
}

class LabelSheetRenderedPage {
  const LabelSheetRenderedPage({
    required this.pngBytes,
    required this.metrics,
    required this.options,
  });

  final Uint8List pngBytes;
  final LabelSheetPrintPageMetrics metrics;
  final LabelSheetPrintOptions options;
}

class LabelSheetWindowsTextDescriptor {
  const LabelSheetWindowsTextDescriptor({
    required this.candidateToken,
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.fontFamily,
    required this.fontPixelHeight,
    required this.bold,
    required this.italic,
    required this.underline,
    required this.strikeThrough,
    required this.colorArgb,
    required this.horizontalAlign,
    required this.verticalAlign,
    required this.wrap,
    required this.predictedPaintedFootprint,
    this.firmwareInverseRuns = const <LabelSheetWindowsFirmwareTextRun>[],
  });

  final String candidateToken;
  final String text;
  final int left;
  final int top;
  final int right;
  final int bottom;
  final String fontFamily;
  final int fontPixelHeight;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikeThrough;
  final int colorArgb;
  final String horizontalAlign;
  final String verticalAlign;
  final bool wrap;
  final ui.Rect predictedPaintedFootprint;
  final List<LabelSheetWindowsFirmwareTextRun> firmwareInverseRuns;

  FortuneNativeCandidateApproval get approval => FortuneNativeCandidateApproval(
    candidateToken: candidateToken,
    predictedPaintedFootprint: predictedPaintedFootprint,
  );

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'text': text,
    'left': left,
    'top': top,
    'right': right,
    'bottom': bottom,
    'fontFamily': fontFamily,
    'fontPixelHeight': fontPixelHeight,
    'bold': bold,
    'italic': italic,
    'underline': underline,
    'strikeThrough': strikeThrough,
    'colorArgb': colorArgb,
    'horizontalAlign': horizontalAlign,
    'verticalAlign': verticalAlign,
    'wrap': wrap,
    'firmwareInverseRuns': [
      for (final run in firmwareInverseRuns) run.toChannelMap(),
    ],
  };
}

class LabelSheetWindowsFirmwareTextRun {
  const LabelSheetWindowsFirmwareTextRun({
    required this.text,
    required this.left,
    required this.top,
  });

  final String text;
  final int left;
  final int top;

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'text': text,
    'left': left,
    'top': top,
  };
}

class LabelSheetWindowsHybridPreparation {
  const LabelSheetWindowsHybridPreparation({
    required this.geometry,
    required this.descriptors,
    required this.borderDescriptors,
    required this.plan,
  });

  final LabelSheetHybridPrintGeometry geometry;
  final List<LabelSheetWindowsTextDescriptor> descriptors;
  final List<LabelSheetWindowsBorderDescriptor> borderDescriptors;
  final FortuneHybridRenderPlan plan;
}

class LabelSheetWindowsBorderDescriptor {
  const LabelSheetWindowsBorderDescriptor({
    required this.candidateToken,
    required this.horizontal,
    required this.boundaryIndex,
    required this.thicknessDots,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.predictedPaintedFootprint,
  });

  final String candidateToken;
  final bool horizontal;
  final int boundaryIndex;
  final int thicknessDots;
  final int left;
  final int top;
  final int right;
  final int bottom;
  final ui.Rect predictedPaintedFootprint;

  Map<String, Object?> toChannelMap() => <String, Object?>{
    'horizontal': horizontal,
    'thicknessDots': thicknessDots,
    'left': left,
    'top': top,
    'right': right,
    'bottom': bottom,
  };
}

LabelSheetWindowsHybridPreparation prepareLabelSheetWindowsHybridPrint({
  required FortuneSheet sheet,
  required FortuneSettings settings,
  required FortuneSheetGridClientPhysicalSize physicalSize,
  required LabelSheetPrintPageMetrics metrics,
  required LabelSheetPrintOptions options,
  required int? lineSpacingPercent,
}) {
  final printSheet = labelSheetWithOutputFormatting(
    sheet: sheet,
    settings: settings,
    metrics: metrics,
    options: options,
    lineSpacingPercent: lineSpacingPercent,
  ).copyWith(
    zoomRatio: 1,
    rawZoomRatio: null,
    hasRawZoomRatio: false,
  );
  final geometry = resolveLabelSheetHybridPrintGeometry(
    sheet: printSheet,
    settings: settings,
    physicalSize: physicalSize,
    metrics: metrics,
    options: options,
  );
  final candidates = fortuneBuildNativeCandidates(
    settings: settings,
    sheet: printSheet,
    range: geometry.range,
    transform: geometry.transform,
  );
  final descriptors = <LabelSheetWindowsTextDescriptor>[];
  final borderDescriptors = <LabelSheetWindowsBorderDescriptor>[];
  final approvedTextCandidates = <String, FortuneNativeCandidate>{};
  if (options.orientation == LabelSheetPrintOrientation.horizontal) {
    for (final candidate in candidates) {
      if (candidate.kind != FortuneNativeCandidateKind.cellBorder) continue;
      final edge = candidate.cellBorderEdgeKey!;
      final horizontal = edge.axis == FortuneCellBorderEdgeAxis.horizontal;
      final footprint = geometry.transform.logicalRectToPrinterDots(
        candidate.logicalPaintedFootprint,
      );
      final left = horizontal
          ? footprint.left.round()
          : footprint.center.dx.round();
      final top = horizontal
          ? footprint.center.dy.round()
          : footprint.top.round();
      final right = horizontal ? footprint.right.round() : left + 1;
      final bottom = horizontal ? top + 1 : footprint.bottom.round();
      if (right <= left || bottom <= top) continue;
      borderDescriptors.add(
        LabelSheetWindowsBorderDescriptor(
          candidateToken: candidate.token,
          horizontal: horizontal,
          boundaryIndex: horizontal ? edge.row : edge.column,
          thicknessDots: 1,
          left: left,
          top: top,
          right: right,
          bottom: bottom,
          predictedPaintedFootprint: candidate.printerPaintedFootprint,
        ),
      );
    }
  }
  if (options.orientation == LabelSheetPrintOrientation.horizontal) {
    for (final candidate in candidates) {
      if (candidate.kind != FortuneNativeCandidateKind.cellText ||
          candidate.cellCoord == null) {
        continue;
      }
      final cell = printSheet.cells[candidate.cellCoord!];
      if (cell == null ||
          cell.renderedText.isEmpty ||
          !_windowsInlineRunsSupported(cell) ||
          cell.isVerticalText ||
          cell.normalizedTextRotation != 0 ||
          cell.normalizedTextWrap == '1' ||
          cell.normalizedHorizontalAlign == '3' ||
          cell.extraFields[fortuneCellTextOffsetYExtraKey] != null) {
        continue;
      }
      final layout = fortuneLayoutCellText(
        settings: settings,
        cell: cell,
        logicalBounds:
            candidate.logicalTextLayoutBounds ??
            candidate.logicalPaintedFootprint,
        textSpan: _labelSheetCellTextSpan(
          cell,
          settings,
        ),
      );
      if (layout == null || layout.painter.didExceedMaxLines) continue;
      final fragments = _labelSheetTextFragments(cell, layout, settings);
      if (fragments.isEmpty) continue;
      final useCellTextWidth =
          (cell.inlineRuns == null || cell.inlineRuns!.isEmpty) &&
          cell.foreground.toARGB32() != 0xffffffff;
        final textBounds =
          candidate.logicalTextLayoutBounds ??
          candidate.logicalPaintedFootprint;
      for (final fragment in fragments) {
        final target = geometry.transform.logicalRectToPrinterDots(
          ui.Rect.fromLTWH(
            useCellTextWidth ? textBounds.left : fragment.logicalLeft,
            fragment.logicalTop,
            useCellTextWidth ? textBounds.width : fragment.logicalWidth,
            fragment.logicalHeight,
          ),
        );
        final left = target.left.round();
        final top = target.top.round();
        final right = target.right.round();
        final bottom = target.bottom.round();
        if (right <= left || bottom <= top) continue;
        final firmwareInverseRuns = <LabelSheetWindowsFirmwareTextRun>[];
        if (fragment.colorArgb == 0xffffffff) {
          final runPattern = RegExp(r'\S(?:.*?\S)?(?=\s{2,}|$)');
          for (final match in runPattern.allMatches(fragment.text)) {
            final boxes = layout.painter.getBoxesForSelection(
              TextSelection(
                baseOffset: fragment.textStart + match.start,
                extentOffset: fragment.textStart + match.end,
              ),
              boxHeightStyle: ui.BoxHeightStyle.strut,
              boxWidthStyle: ui.BoxWidthStyle.tight,
            );
            if (boxes.isEmpty) continue;
            final runLeft = boxes.map((box) => box.left).reduce(math.min);
            final runTop = boxes.map((box) => box.top).reduce(math.min);
            final runTarget = geometry.transform.logicalRectToPrinterDots(
              ui.Rect.fromLTWH(
                layout.paintOffset.dx + runLeft,
                layout.paintOffset.dy + runTop,
                1,
                1,
              ),
            );
            firmwareInverseRuns.add(
              LabelSheetWindowsFirmwareTextRun(
                text: match.group(0)!,
                left: runTarget.left.round(),
                top: runTarget.top.round(),
              ),
            );
          }
        }
        descriptors.add(
          LabelSheetWindowsTextDescriptor(
            candidateToken: candidate.token,
            text: fragment.text,
            left: left,
            top: top,
            right: right,
            bottom: bottom,
            fontFamily: fragment.fontFamily,
            fontPixelHeight: math.max(
              1,
              (fragment.fontSize * geometry.transform.dotsPerLogicalPixel)
                  .round(),
            ),
            bold: fragment.bold,
            italic: fragment.italic,
            underline: fragment.underline,
            strikeThrough: fragment.strikeThrough,
            colorArgb: fragment.colorArgb,
            horizontalAlign:
                useCellTextWidth ? cell.normalizedHorizontalAlign : '1',
            verticalAlign: '1',
            wrap: false,
            predictedPaintedFootprint: candidate.printerPaintedFootprint,
            firmwareInverseRuns: firmwareInverseRuns,
          ),
        );
      }
      if (descriptors.any(
        (descriptor) => descriptor.candidateToken == candidate.token,
      )) {
        approvedTextCandidates[candidate.token] = candidate;
      }
    }
  }
  final plan = fortuneFinalizeHybridRenderPlan(
    settings: settings,
    sheet: printSheet,
    range: geometry.range,
    transform: geometry.transform,
    candidates: candidates,
    approvals: <FortuneNativeCandidateApproval>[
      ...approvedTextCandidates.values.map(
        (candidate) => FortuneNativeCandidateApproval(
          candidateToken: candidate.token,
          predictedPaintedFootprint: candidate.printerPaintedFootprint,
        ),
      ),
      ...borderDescriptors.map(
        (descriptor) => FortuneNativeCandidateApproval(
          candidateToken: descriptor.candidateToken,
          predictedPaintedFootprint: descriptor.predictedPaintedFootprint,
        ),
      ),
    ],
  );
  return LabelSheetWindowsHybridPreparation(
    geometry: geometry,
    descriptors: List.unmodifiable(descriptors),
    borderDescriptors: List.unmodifiable(borderDescriptors),
    plan: plan,
  );
}

bool _windowsInlineRunsSupported(FortuneCell cell) {
  final runs = cell.inlineRuns;
  if (runs == null || runs.isEmpty) return true;
  if (runs.map((run) => run.text).join() != cell.renderedText) return false;
  return runs.every(
    (run) =>
        run.extraFields['bg'] == null &&
        run.extraFields['script'] == null &&
        run.extraFields['fontScale'] == null &&
        run.extraFields['letterSpacing'] == null &&
        (run.fontSize == null || (run.fontSize!.isFinite && run.fontSize! > 0)),
  );
}

InlineSpan _labelSheetCellTextSpan(
  FortuneCell cell,
  FortuneSettings settings, {
  double? outputLineHeightMultiplier,
}) {
  final fontSize = cell.fontSize ?? settings.defaultFontSize;
  final cellLineHeight = _labelSheetOutputLineHeight(
    cell.extraFields,
    outputLineHeightMultiplier,
  );
  final resolvedFamily = fortuneResolveFontFamily(
    cell.fontFamily,
    settings.fontFamilies,
  );
  final baseStyle = TextStyle(
    fontSize: fontSize,
    fontFamily: resolvedFamily,
    fontWeight: cell.bold ? FontWeight.w700 : FontWeight.w400,
    fontStyle: cell.italic ? FontStyle.italic : FontStyle.normal,
    height: cellLineHeight,
  );
  final runs = cell.inlineRuns;
  if (runs == null || runs.isEmpty) {
    return TextSpan(text: cell.renderedText, style: baseStyle);
  }
  return TextSpan(
    style: baseStyle,
    children: [
      for (final run in runs)
        TextSpan(
          text: run.text,
          style: baseStyle.copyWith(
            fontSize: run.fontSize ?? fontSize,
            fontFamily: fortuneResolveFontFamily(
              run.fontFamily,
              settings.fontFamilies,
              fallback: resolvedFamily,
            ),
            fontWeight: (run.bold ?? cell.bold)
                ? FontWeight.w700
                : FontWeight.w400,
            fontStyle: (run.italic ?? cell.italic)
                ? FontStyle.italic
                : FontStyle.normal,
            height: _labelSheetOutputLineHeight(
              run.extraFields,
              outputLineHeightMultiplier,
              fallback: cellLineHeight,
            ),
          ),
        ),
    ],
  );
}

double? _labelSheetOutputLineHeight(
  Map<String, Object?> extraFields,
  double? override, {
  double? fallback,
}) {
  if (override != null && override.isFinite && override > 0) return override;
  final raw = extraFields['lineHeight'];
  final stored = raw is num ? raw.toDouble() : double.tryParse('$raw');
  return stored != null && stored.isFinite && stored > 0 ? stored : fallback;
}

class _LabelSheetTextFragment {
  const _LabelSheetTextFragment({
    required this.text,
    required this.logicalLeft,
    required this.logicalTop,
    required this.logicalWidth,
    required this.logicalHeight,
    required this.fontSize,
    required this.bold,
    required this.italic,
    required this.underline,
    required this.strikeThrough,
    required this.fontFamily,
    required this.colorArgb,
    required this.textStart,
    required this.textEnd,
  });

  final String text;
  final double logicalLeft;
  final double logicalTop;
  final double logicalWidth;
  final double logicalHeight;
  final double fontSize;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikeThrough;
  final String fontFamily;
  final int colorArgb;
  final int textStart;
  final int textEnd;
}

List<_LabelSheetTextFragment> _labelSheetTextFragments(
  FortuneCell cell,
  FortuneNativeCellTextLayout layout,
  FortuneSettings settings,
) {
  final runs = cell.inlineRuns;
  if (runs == null || runs.isEmpty) {
    return [
      for (final line in layout.lines)
        _LabelSheetTextFragment(
          text: line.text,
          logicalLeft: line.logicalLeft,
          logicalTop: line.logicalTop,
          logicalWidth: line.logicalWidth,
          logicalHeight: line.logicalHeight,
          fontSize: layout.fontSize,
          bold: cell.bold,
          italic: cell.italic,
          underline: cell.underline,
          strikeThrough: cell.strikeThrough,
          fontFamily: fortuneResolveFontFamily(
            cell.fontFamily,
            settings.fontFamilies,
          ),
          colorArgb: cell.foreground.toARGB32(),
          textStart: line.textStart,
          textEnd: line.textEnd,
        ),
    ];
  }
  final fragments = <_LabelSheetTextFragment>[];
  var runStart = 0;
  for (final run in runs) {
    final runEnd = runStart + run.text.length;
    for (final line in layout.lines) {
      final start = math.max(runStart, line.textStart);
      var end = math.min(runEnd, line.textEnd);
      while (end > start &&
          (cell.renderedText.codeUnitAt(end - 1) == 0x0a ||
              cell.renderedText.codeUnitAt(end - 1) == 0x0d)) {
        end -= 1;
      }
      if (end <= start) continue;
      final boxes = layout.painter.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: end),
        boxHeightStyle: ui.BoxHeightStyle.strut,
        boxWidthStyle: ui.BoxWidthStyle.tight,
      );
      if (boxes.isEmpty) continue;
      final left = boxes.map((box) => box.left).reduce(math.min);
      final top = boxes.map((box) => box.top).reduce(math.min);
      final right = boxes.map((box) => box.right).reduce(math.max);
      final bottom = boxes.map((box) => box.bottom).reduce(math.max);
      fragments.add(
        _LabelSheetTextFragment(
          text: cell.renderedText.substring(start, end),
          logicalLeft: layout.paintOffset.dx + left,
          logicalTop: layout.paintOffset.dy + top,
          logicalWidth: right - left,
          logicalHeight: bottom - top,
          fontSize: run.fontSize ?? cell.fontSize ?? layout.fontSize,
          bold: run.bold ?? cell.bold,
          italic: run.italic ?? cell.italic,
          underline: run.underline ?? cell.underline,
          strikeThrough: run.strikeThrough ?? cell.strikeThrough,
          fontFamily: fortuneResolveFontFamily(
            run.fontFamily ?? cell.fontFamily,
            settings.fontFamilies,
          ),
          colorArgb: (run.foreground ?? cell.foreground).toARGB32(),
          textStart: start,
          textEnd: end,
        ),
      );
    }
    runStart = runEnd;
  }
  return fragments;
}

List<LabelSheetEzplNativeDescriptor> _preflightLabelSheetEzplCandidates({
  required FortuneSheet sheet,
  required FortuneSettings settings,
  required FortunePrintTransform transform,
  required Iterable<FortuneNativeCandidate> candidates,
  required int? lineSpacingPercent,
  required Map<String, int> textRejectionCounts,
}) {
  void reject(String reason) => textRejectionCounts.update(
    reason,
    (count) => count + 1,
    ifAbsent: () => 1,
  );

  final descriptors = <LabelSheetEzplNativeDescriptor>[];
  for (final candidate in candidates) {
    if (candidate.kind == FortuneNativeCandidateKind.cellText) {
      final coord = candidate.cellCoord;
      final cell = coord == null ? null : sheet.cells[coord];
      if (cell == null || cell.renderedText.isEmpty) {
        reject('missingOrEmptyText');
        continue;
      }
      if (!_windowsInlineRunsSupported(cell)) {
        reject('unsupportedInlineStyle');
        continue;
      }
      if (cell.isVerticalText || cell.normalizedTextRotation != 0) {
        reject('rotatedText');
        continue;
      }
      if (cell.normalizedTextWrap == '1' ||
          cell.normalizedHorizontalAlign == '3') {
        reject('unsupportedTextLayout');
        continue;
      }
      final firmwareInverse =
          cell.background?.toARGB32() == 0xff000000 &&
          cell.foreground.toARGB32() == 0xffffffff;
      if (cell.strikeThrough ||
          (cell.foreground.toARGB32() != 0xff000000 && !firmwareInverse)) {
        reject('unsupportedTextDecoration');
        continue;
      }
      if (cell.extraFields[fortuneCellTextOffsetYExtraKey] != null) {
        reject('customOffsetY');
        continue;
      }
      final layout = fortuneLayoutCellText(
        settings: settings,
        cell: cell,
        logicalBounds:
            candidate.logicalTextLayoutBounds ??
            candidate.logicalPaintedFootprint,
        textSpan: _labelSheetCellTextSpan(
          cell,
          settings,
          outputLineHeightMultiplier: lineSpacingPercent == null
              ? null
              : lineSpacingPercent / 100,
        ),
        outputLineHeightMultiplier: lineSpacingPercent == null
            ? null
            : lineSpacingPercent / 100,
      );
      if (layout == null || layout.painter.didExceedMaxLines) {
        reject('textLayout');
        continue;
      }
      final fragments = _labelSheetTextFragments(cell, layout, settings);
      if (fragments.isEmpty ||
          fragments.any(
            (fragment) =>
                fragment.strikeThrough ||
                fragment.colorArgb !=
                    (firmwareInverse ? 0xffffffff : 0xff000000),
          )) {
        reject('unsupportedInlineDecoration');
        continue;
      }
      final command = StringBuffer();
      final footprints = <ui.Rect>[];
      for (final fragment in fragments) {
        final footprint = transform.logicalRectToPrinterDots(
          ui.Rect.fromLTWH(
            fragment.logicalLeft,
            fragment.logicalTop,
            fragment.logicalWidth,
            fragment.logicalHeight,
          ),
        );
        final fontDots = math.max(
          8,
          (fragment.fontSize * transform.dotsPerLogicalPixel).round(),
        );
        final style = StringBuffer('0');
        if (firmwareInverse) style.write('I');
        if (fragment.bold) style.write('B');
        if (fragment.italic) style.write('T');
        if (fragment.underline) style.write('U');
        style.write('E');
        command.write(
          'AT,${footprint.left.round()},${footprint.top.round()},'
          '$fontDots,$fontDots,0,$style,0,0,'
          '${_escapeEzplText(fragment.text)}\r\n',
        );
        footprints.add(footprint);
      }
      descriptors.add(
        LabelSheetEzplNativeDescriptor(
          candidateToken: candidate.token,
          command: command.toString(),
          predictedPaintedFootprint: candidate.printerPaintedFootprint,
          kind: FortuneNativeCandidateKind.cellText,
          utf8: true,
          inverse: firmwareInverse,
          textCharacters: cell.renderedText.runes.length,
          fontHeightDots: math.max(
            8,
            (layout.fontSize * transform.dotsPerLogicalPixel).round(),
          ),
          lineCount: layout.lines.length,
          textLineFootprints: List.unmodifiable(footprints),
        ),
      );
      continue;
    }
    if (candidate.kind == FortuneNativeCandidateKind.barcode) {
      final key = candidate.objectKey;
      if (key == null) continue;
      final image = sheet.images
          .where(
            (image) =>
                image.id == key.id &&
                image.extraFields['fortuneBarcode'] == true,
          )
          .firstOrNull;
      if (image == null || image.extraFields['barcodeShowText'] == true) {
        continue;
      }
      final text = image.extraFields['barcodeText']?.toString().trim() ?? '';
      final format = image.extraFields['barcodeFormatId']?.toString() ?? '';
      final barcodeCommand = _ezplBarcodeCommandForFormat(format);
      if (barcodeCommand == null || text.isEmpty) continue;
      final narrow = math.max(
        1,
        _metadataDouble(image.extraFields['barcodeModuleScale'], 2).round(),
      );
      final wide = math.max(narrow + 1, (narrow * 2.5).round());
      final height = math.max(
        8,
        (fortuneBarcodeBarHeightInLogicalPixels(
                image,
                geometryUsesMillimeters:
                    fortuneSheetGridClientPhysicalSize(sheet) != null,
                fallbackLogicalPixels: image.height,
              ) *
                transform.dotsPerLogicalPixel)
            .round(),
      );
      final target = candidate.printerPaintedFootprint;
      descriptors.add(
        LabelSheetEzplNativeDescriptor(
          candidateToken: candidate.token,
          command:
              '$barcodeCommand${target.left.round()},'
              '${target.top.round()},$narrow,$wide,$height,0,0,'
              '${_escapeEzplText(text)}\r\n',
          predictedPaintedFootprint: target,
          kind: FortuneNativeCandidateKind.barcode,
        ),
      );
      continue;
    }
    final strokeWidthMm = switch (candidate.kind) {
      FortuneNativeCandidateKind.line =>
        sheet.lines
            .where((line) => line.id == candidate.objectKey!.id)
            .map((line) => line.strokeWidthMm)
            .firstOrNull,
      FortuneNativeCandidateKind.rectangle =>
        sheet.shapes
            .where((shape) => shape.id == candidate.objectKey!.id)
            .map((shape) => shape.strokeWidthMm)
            .firstOrNull,
      FortuneNativeCandidateKind.cellBorder =>
        math.min(
              candidate.printerPaintedFootprint.width,
              candidate.printerPaintedFootprint.height,
            ) /
            transform.dotsPerMillimeter,
      FortuneNativeCandidateKind.barcode ||
      FortuneNativeCandidateKind.cellText => null,
    };
    if (strokeWidthMm == null) continue;
    final target = candidate.printerPaintedFootprint;
    final strokeDots = math.max(
      1,
      (strokeWidthMm * transform.dotsPerMillimeter).round(),
    );
    descriptors.add(
      LabelSheetEzplNativeDescriptor(
        candidateToken: candidate.token,
        command:
            'R${target.left.round()},${target.top.round()},'
            '${target.right.round()},${target.bottom.round()},'
            '$strokeDots,$strokeDots\r\n',
        predictedPaintedFootprint: target,
        kind: candidate.kind,
      ),
    );
  }
  return List.unmodifiable(descriptors);
}

Future<Uint8List> buildLabelSheetPlannedEzplBytes({
  required Uint8List filteredPngBytes,
  required LabelSheetPrintPageMetrics metrics,
  required LabelSheetPrintOptions options,
  required FortuneHybridRenderPlan plan,
  required Iterable<LabelSheetEzplNativeDescriptor> descriptors,
  void Function(String diagnostics)? onDiagnostics,
}) async {
  final source = img.decodePng(filteredPngBytes);
  if (source == null) {
    throw StateError('라벨 이미지를 EZPL 출력 이미지로 변환할 수 없습니다.');
  }
  final descriptorByToken = <String, List<LabelSheetEzplNativeDescriptor>>{};
  for (final descriptor in descriptors) {
    if (!plan.approvedCandidateTokens.contains(descriptor.candidateToken)) {
      continue;
    }
    descriptorByToken
        .putIfAbsent(
          descriptor.candidateToken,
          () => <LabelSheetEzplNativeDescriptor>[],
        )
        .add(descriptor);
  }
  final layout = LabelSheetPrintLayout.resolve(
    metrics: metrics,
    options: options,
  );
  final raster = img.Image(
    width: metrics.dotsFromMm(metrics.pageWidthMm(options)),
    height: metrics.dotsFromMm(metrics.pageHeightMm(options)),
  );
  img.fill(raster, color: img.ColorRgb8(255, 255, 255));
  final oriented = options.rotateQuarterTurns
      ? img.copyRotate(source, angle: 90)
      : source;
  final content = img.copyResize(
    oriented,
    width: metrics.dotsFromMm(layout.contentWidthMm),
    height: metrics.dotsFromMm(layout.contentHeightMm),
    interpolation: img.Interpolation.average,
  );
  img.compositeImage(
    raster,
    content,
    dstX: metrics.signedDotsFromMm(layout.contentLeftMm),
    dstY: metrics.signedDotsFromMm(layout.contentTopMm),
  );
  _clipEzplRasterToLabelArea(raster, metrics: metrics, options: options);

  final commands = BytesBuilder(copy: false)
    ..add(ascii.encode('^Q${metrics.pageHeightMm(options).round()},0,0\r\n'))
    ..add(ascii.encode('^W ${metrics.pageWidthMm(options).round()}\r\n'))
    ..add(ascii.encode('^P${options.copies}\r\n'))
    ..add(ascii.encode('^L\r\n'));
  final rasterStats = _addEzplRasterGraphic(commands, raster);
  final emittedTokens = <String>{};
  var emittedAtDescriptors = 0;
  var emittedInverseDescriptors = 0;
  var emittedGeometryDescriptors = 0;
  for (final candidate in plan.candidates) {
    if (!emittedTokens.add(candidate.token)) continue;
    for (final descriptor
        in descriptorByToken[candidate.token] ??
            const <LabelSheetEzplNativeDescriptor>[]) {
      if (descriptor.kind == FortuneNativeCandidateKind.cellText) {
        emittedAtDescriptors += 1;
        if (descriptor.inverse) emittedInverseDescriptors += 1;
      } else {
        emittedGeometryDescriptors += 1;
      }
      commands.add(
        descriptor.utf8
            ? utf8.encode(descriptor.command)
            : ascii.encode(descriptor.command),
      );
    }
  }
  commands.add(
    ascii.encode(
      'AT,${math.max(0, raster.width - 48)},${math.max(0, raster.height - 8)},'
      '7,7,0,0E,0,0,$_labelSheetPrintTestWatermark\r\n',
    ),
  );
  commands.add(ascii.encode('E\r\n'));
  final payload = commands.takeBytes();
  onDiagnostics?.call(
    'source=${source.width}x${source.height} '
    'raster=${raster.width}x${raster.height} '
    'labelMm=${metrics.pageWidthMm(options)}x${metrics.pageHeightMm(options)} '
    'labelDots=${raster.width}x${raster.height} copies=${options.copies} '
    'threshold=$_labelSheetEzplInkLuminanceThreshold '
    'polarity=zeroBlackOneWhite framing=QPatternContiguous '
    'commandOrder=setup>^L>QPattern+native>E formatCount=1 '
    'rowBytes=${rasterStats.bytesPerRow} rows=${rasterStats.rows} '
    'inkDots=${rasterStats.inkDots}/${raster.width * raster.height} '
    'whiteDots=${raster.width * raster.height - rasterStats.inkDots} '
    'inkPercent=${rasterStats.inkPercent.toStringAsFixed(2)} '
    'rowsWithInk=${rasterStats.rowsWithInk} '
    'rowInkMin=${rasterStats.minInkDotsPerRow} '
    'rowInkMax=${rasterStats.maxInkDotsPerRow} '
    'rasterSectionBytes=${rasterStats.encodedBytes} '
    'patternDataBytes=${rasterStats.patternDataBytes} '
    'patternBytes=zero:${rasterStats.zeroBytes},'
    'full:${rasterStats.fullBytes},mixed:${rasterStats.mixedBytes} '
    'patternFnv64=${rasterStats.fnv64Hex} '
    'approvedTokens=${plan.approvedCandidateTokens.length} '
    'native=AT:$emittedAtDescriptors,AZ1:0,'
    'inverse:$emittedInverseDescriptors,geometry:$emittedGeometryDescriptors '
    'printWatermark=$_labelSheetPrintTestWatermark payloadBytes=${payload.length}',
  );
  return payload;
}

Future<Uint8List> buildLabelSheetStoredGraphicEzplBytes({
  required Uint8List pngBytes,
  required LabelSheetPrintPageMetrics metrics,
  required LabelSheetPrintOptions options,
  void Function(String diagnostics)? onDiagnostics,
}) async {
  final source = img.decodePng(pngBytes);
  if (source == null) {
    throw StateError('라벨 이미지를 EZPL 저장 그래픽으로 변환할 수 없습니다.');
  }
  final layout = LabelSheetPrintLayout.resolve(
    metrics: metrics,
    options: options,
  );
  final raster = img.Image(
    width: metrics.dotsFromMm(metrics.pageWidthMm(options)),
    height: metrics.dotsFromMm(metrics.pageHeightMm(options)),
  );
  img.fill(raster, color: img.ColorRgb8(255, 255, 255));
  final oriented = options.rotateQuarterTurns
      ? img.copyRotate(source, angle: 90)
      : source;
  final content = img.copyResize(
    oriented,
    width: metrics.dotsFromMm(layout.contentWidthMm),
    height: metrics.dotsFromMm(layout.contentHeightMm),
    interpolation: img.Interpolation.average,
  );
  img.compositeImage(
    raster,
    content,
    dstX: metrics.signedDotsFromMm(layout.contentLeftMm),
    dstY: metrics.signedDotsFromMm(layout.contentTopMm),
  );
  _clipEzplRasterToLabelArea(raster, metrics: metrics, options: options);

  final bitmap = _encodeMonochromeBmp(raster);
  const graphicName = 'LM1380';
  final commands = BytesBuilder(copy: false)
    ..add(ascii.encode('~MDELG,$graphicName\r\n'))
    ..add(ascii.encode('~EB,$graphicName,${bitmap.length}\r\n'))
    ..add(bitmap)
    ..add(ascii.encode('\r\n'))
    ..add(ascii.encode('^Q${metrics.pageHeightMm(options).round()},0,0\r\n'))
    ..add(ascii.encode('^W ${metrics.pageWidthMm(options).round()}\r\n'))
    ..add(ascii.encode('^P${options.copies}\r\n'))
    ..add(ascii.encode('^L\r\n'))
    ..add(ascii.encode('Y0,0,$graphicName\r\n'))
    ..add(
      ascii.encode(
        'AT,${math.max(0, raster.width - 48)},${math.max(0, raster.height - 8)},'
        '7,7,0,0E,0,0,v1.3.80\r\n',
      ),
    )
    ..add(ascii.encode('E\r\n'));
  final payload = commands.takeBytes();
  onDiagnostics?.call(
    'transport=EZPL_STORED_BMP graphicName=$graphicName '
    'source=${source.width}x${source.height} '
    'raster=${raster.width}x${raster.height} bmpBytes=${bitmap.length} '
    'bmpBpp=1 bmpPalette=zeroBlackOneWhite bmpRows=bottomUp '
    'commandOrder=delete>downloadBmp>setup>recall>E '
    'printWatermark=v1.3.80 payloadBytes=${payload.length}',
  );
  return payload;
}

Future<Uint8List> buildLabelSheetBandCoolingRowsEzplBytes({
  required Uint8List pngBytes,
  required LabelSheetPrintPageMetrics metrics,
  required LabelSheetPrintOptions options,
  void Function(String diagnostics)? onDiagnostics,
}) async {
  final source = img.decodePng(pngBytes);
  if (source == null) {
    throw StateError('라벨 이미지를 EZPL band 냉각행 출력으로 변환할 수 없습니다.');
  }
  final layout = LabelSheetPrintLayout.resolve(
    metrics: metrics,
    options: options,
  );
  final raster = img.Image(
    width: metrics.dotsFromMm(metrics.pageWidthMm(options)),
    height: metrics.dotsFromMm(metrics.pageHeightMm(options)),
  );
  img.fill(raster, color: img.ColorRgb8(255, 255, 255));
  final oriented = options.rotateQuarterTurns
      ? img.copyRotate(source, angle: 90)
      : source;
  final content = img.copyResize(
    oriented,
    width: metrics.dotsFromMm(layout.contentWidthMm),
    height: metrics.dotsFromMm(layout.contentHeightMm),
    interpolation: img.Interpolation.average,
  );
  img.compositeImage(
    raster,
    content,
    dstX: metrics.signedDotsFromMm(layout.contentLeftMm),
    dstY: metrics.signedDotsFromMm(layout.contentTopMm),
  );
  _clipEzplRasterToLabelArea(raster, metrics: metrics, options: options);
  final cooling = _applyInverseBandCoolingRows(raster);

  final commands = BytesBuilder(copy: false)
    ..add(ascii.encode('^Q${metrics.pageHeightMm(options).round()},0,0\r\n'))
    ..add(ascii.encode('^W ${metrics.pageWidthMm(options).round()}\r\n'))
    ..add(ascii.encode('^P${options.copies}\r\n'))
    ..add(ascii.encode('^L\r\n'));
  final rasterStats = _addEzplRasterGraphic(commands, raster, invert: true);
  commands
    ..add(
      ascii.encode(
        'AT,${math.max(0, raster.width - 48)},${math.max(0, raster.height - 8)},'
        '7,7,0,0E,0,0,v1.3.86\r\n',
      ),
    )
    ..add(ascii.encode('E\r\n'));
  final payload = commands.takeBytes();
  onDiagnostics?.call(
    'transport=EZPL_Q_BAND_COOLING_ROWS source=${source.width}x${source.height} '
    'raster=${raster.width}x${raster.height} '
    'bitPolarity=oneBlackZeroWhite nativeCommands=0 '
    'cooling=blankEveryThirdRow candidateBands=${cooling.candidateBands} '
    'cooledBands=${cooling.bands} detailPixels=${cooling.detailPixels} '
    'coolingPixels=${cooling.modifiedPixels} '
    'rowBytes=${rasterStats.bytesPerRow} rows=${rasterStats.rows} '
    'encodedZeroDots=${rasterStats.inkDots} '
    'printWatermark=v1.3.86 payloadBytes=${payload.length}',
  );
  return payload;
}

({int candidateBands, int bands, int detailPixels, int modifiedPixels})
_applyInverseBandCoolingRows(img.Image raster) {
  final darkRows = List<bool>.filled(raster.height, false);
  for (var y = 0; y < raster.height; y += 1) {
    var darkPixels = 0;
    for (var x = 0; x < raster.width; x += 1) {
      if (img.getLuminance(raster.getPixel(x, y)) <=
          _labelSheetEzplInkLuminanceThreshold) {
        darkPixels += 1;
      }
    }
    darkRows[y] = darkPixels >= raster.width * 0.6;
  }

  final white = img.ColorRgb8(255, 255, 255);
  var candidateBands = 0;
  var bands = 0;
  var detailPixels = 0;
  var modifiedPixels = 0;
  var start = 0;
  while (start < raster.height) {
    if (!darkRows[start]) {
      start += 1;
      continue;
    }
    var end = start + 1;
    while (end < raster.height && darkRows[end]) {
      end += 1;
    }
    if (end - start >= 4) {
      candidateBands += 1;
      var enclosedLightPixels = 0;
      for (var y = start; y < end; y += 1) {
        var firstDark = -1;
        var lastDark = -1;
        for (var x = 0; x < raster.width; x += 1) {
          if (img.getLuminance(raster.getPixel(x, y)) <=
              _labelSheetEzplInkLuminanceThreshold) {
            firstDark = firstDark < 0 ? x : firstDark;
            lastDark = x;
          }
        }
        for (var x = firstDark + 1; x < lastDark; x += 1) {
          if (img.getLuminance(raster.getPixel(x, y)) >
              _labelSheetEzplInkLuminanceThreshold) {
            enclosedLightPixels += 1;
          }
        }
      }
      if (enclosedLightPixels >= 8) {
        bands += 1;
        detailPixels += enclosedLightPixels;
        for (var y = start + 2; y < end; y += 3) {
          for (var x = 0; x < raster.width; x += 1) {
            if (img.getLuminance(raster.getPixel(x, y)) >
                _labelSheetEzplInkLuminanceThreshold) {
              continue;
            }
            raster.setPixel(x, y, white);
            modifiedPixels += 1;
          }
        }
      }
    }
    start = end;
  }
  return (
    candidateBands: candidateBands,
    bands: bands,
    detailPixels: detailPixels,
    modifiedPixels: modifiedPixels,
  );
}

// v1.3.85의 50% checkerboard는 역상 외의 검정 띠까지 거칠게 만들어 재사용하지 않는다.
({int bands, int modifiedPixels}) _unusedDarkBandCheckerboard(img.Image raster) {
  final darkRows = List<bool>.filled(raster.height, false);
  for (var y = 0; y < raster.height; y += 1) {
    var darkPixels = 0;
    for (var x = 0; x < raster.width; x += 1) {
      if (img.getLuminance(raster.getPixel(x, y)) <=
          _labelSheetEzplInkLuminanceThreshold) {
        darkPixels += 1;
      }
    }
    darkRows[y] = darkPixels >= raster.width * 0.6;
  }

  final white = img.ColorRgb8(255, 255, 255);
  var bands = 0;
  var modifiedPixels = 0;
  var start = 0;
  while (start < raster.height) {
    if (!darkRows[start]) {
      start += 1;
      continue;
    }
    var end = start + 1;
    while (end < raster.height && darkRows[end]) {
      end += 1;
    }
    if (end - start >= 4) {
      bands += 1;
      for (var y = start; y < end; y += 1) {
        for (var x = 0; x < raster.width; x += 1) {
          if (((x + y) & 1) == 0 ||
              img.getLuminance(raster.getPixel(x, y)) >
                  _labelSheetEzplInkLuminanceThreshold) {
            continue;
          }
          raster.setPixel(x, y, white);
          modifiedPixels += 1;
        }
      }
    }
    start = end;
  }
  return (bands: bands, modifiedPixels: modifiedPixels);
}

// v1.3.83의 진행방향 선행 보정은 실물에서 개선되지 않아 재사용하지 않는다.
({int bands, int clearedPixels}) _unusedFeedLeadWhiteRelief(
  img.Image raster, {
  required int reliefDots,
}) {
  final darkRows = List<bool>.filled(raster.height, false);
  for (var y = 0; y < raster.height; y += 1) {
    var darkPixels = 0;
    for (var x = 0; x < raster.width; x += 1) {
      if (img.getLuminance(raster.getPixel(x, y)) <=
          _labelSheetEzplInkLuminanceThreshold) {
        darkPixels += 1;
      }
    }
    darkRows[y] = darkPixels >= raster.width * 0.6;
  }

  var bands = 0;
  var insideBand = false;
  for (final darkRow in darkRows) {
    if (darkRow && !insideBand) bands += 1;
    insideBand = darkRow;
  }

  final whitePixels = <int>[];
  for (var y = 0; y < raster.height; y += 1) {
    if (!darkRows[y]) continue;
    for (var x = 0; x < raster.width; x += 1) {
      if (img.getLuminance(raster.getPixel(x, y)) >
          _labelSheetEzplInkLuminanceThreshold) {
        whitePixels.add(y * raster.width + x);
      }
    }
  }

  final white = img.ColorRgb8(255, 255, 255);
  var clearedPixels = 0;
  for (final offset in whitePixels) {
    final x = offset % raster.width;
    final y = offset ~/ raster.width;
    for (var delta = 1; delta <= reliefDots; delta += 1) {
      final targetY = y - delta;
      if (targetY < 0 || !darkRows[targetY]) break;
      if (img.getLuminance(raster.getPixel(x, targetY)) <=
          _labelSheetEzplInkLuminanceThreshold) {
        raster.setPixel(x, targetY, white);
        clearedPixels += 1;
      }
    }
  }
  return (bands: bands, clearedPixels: clearedPixels);
}

Uint8List _encodeMonochromeBmp(img.Image raster) {
  const fileHeaderBytes = 14;
  const infoHeaderBytes = 40;
  const paletteBytes = 8;
  const pixelOffset = fileHeaderBytes + infoHeaderBytes + paletteBytes;
  final rowStride = ((raster.width + 31) ~/ 32) * 4;
  final pixelBytes = rowStride * raster.height;
  final bytes = Uint8List(pixelOffset + pixelBytes);
  final data = ByteData.sublistView(bytes);
  bytes[0] = 0x42;
  bytes[1] = 0x4d;
  data.setUint32(2, bytes.length, Endian.little);
  data.setUint32(10, pixelOffset, Endian.little);
  data.setUint32(14, infoHeaderBytes, Endian.little);
  data.setInt32(18, raster.width, Endian.little);
  data.setInt32(22, raster.height, Endian.little);
  data.setUint16(26, 1, Endian.little);
  data.setUint16(28, 1, Endian.little);
  data.setUint32(34, pixelBytes, Endian.little);
  data.setInt32(38, 8000, Endian.little);
  data.setInt32(42, 8000, Endian.little);
  data.setUint32(46, 2, Endian.little);
  data.setUint32(50, 2, Endian.little);
  bytes.fillRange(58, 62, 0xff);
  bytes.fillRange(pixelOffset, bytes.length, 0xff);
  for (var y = 0; y < raster.height; y += 1) {
    final bmpRow = raster.height - 1 - y;
    final rowOffset = pixelOffset + bmpRow * rowStride;
    for (var x = 0; x < raster.width; x += 1) {
      if (img.getLuminance(raster.getPixel(x, y)) <=
          _labelSheetEzplInkLuminanceThreshold) {
        bytes[rowOffset + x ~/ 8] &= ~(1 << (7 - (x % 8)));
      }
    }
  }
  return bytes;
}

void _clipEzplRasterToLabelArea(
  img.Image raster, {
  required LabelSheetPrintPageMetrics metrics,
  required LabelSheetPrintOptions options,
}) {
  final white = img.ColorRgb8(255, 255, 255);
  final clipRight = metrics.signedDotsFromMm(
    metrics.pageWidthMm(options) - options.rightMarginMm,
  );
  if (clipRight < raster.width) {
    img.fillRect(
      raster,
      x1: math.max(0, clipRight),
      y1: 0,
      x2: raster.width - 1,
      y2: raster.height - 1,
      color: white,
    );
  }
  final labelBottom = metrics.dotsFromMm(metrics.labelHeightMm);
  if (labelBottom < raster.height) {
    img.fillRect(
      raster,
      x1: 0,
      y1: labelBottom,
      x2: raster.width - 1,
      y2: raster.height - 1,
      color: white,
    );
  }
}

_LabelSheetEzplRasterStats _addEzplRasterGraphic(
  BytesBuilder commands,
  img.Image raster, {
  bool invert = false,
}) {
  final bytesPerRow = (raster.width + 7) ~/ 8;
  var inkDots = 0;
  var rowsWithInk = 0;
  var minInkDotsPerRow = raster.height == 0 ? 0 : raster.width;
  var maxInkDotsPerRow = 0;
  var zeroBytes = 0;
  var fullBytes = 0;
  var mixedBytes = 0;
  var fnv64 = BigInt.parse('cbf29ce484222325', radix: 16);
  final fnv64Prime = BigInt.parse('100000001b3', radix: 16);
  final fnv64Mask = BigInt.parse('ffffffffffffffff', radix: 16);
  final patternHeader = ascii.encode('Q0,0,$bytesPerRow,${raster.height}\r\n');
  commands.add(patternHeader);
  for (var y = 0; y < raster.height; y += 1) {
    // v1.3.69에서 inverse 명령 없이 0 bit 영역이 검정으로 출력됐다.
    final row = Uint8List(bytesPerRow)..fillRange(0, bytesPerRow, 0xff);
    var rowInkDots = 0;
    for (var x = 0; x < raster.width; x += 1) {
      final isDark =
          img.getLuminance(raster.getPixel(x, y)) <=
          _labelSheetEzplInkLuminanceThreshold;
      if (invert ? !isDark : isDark) {
        row[x ~/ 8] &= ~(1 << (7 - (x % 8)));
        rowInkDots += 1;
      }
    }
    inkDots += rowInkDots;
    for (final byte in row) {
      if (byte == 0) {
        zeroBytes += 1;
      } else if (byte == 0xff) {
        fullBytes += 1;
      } else {
        mixedBytes += 1;
      }
      fnv64 = ((fnv64 ^ BigInt.from(byte)) * fnv64Prime) & fnv64Mask;
    }
    if (rowInkDots > 0) rowsWithInk += 1;
    minInkDotsPerRow = math.min(minInkDotsPerRow, rowInkDots);
    maxInkDotsPerRow = math.max(maxInkDotsPerRow, rowInkDots);
    commands.add(row);
  }
  commands.add(const <int>[0x0d, 0x0a]);
  return _LabelSheetEzplRasterStats(
    bytesPerRow: bytesPerRow,
    rows: raster.height,
    inkDots: inkDots,
    rowsWithInk: rowsWithInk,
    minInkDotsPerRow: minInkDotsPerRow,
    maxInkDotsPerRow: maxInkDotsPerRow,
    encodedBytes: patternHeader.length + raster.height * bytesPerRow + 2,
    totalDots: raster.width * raster.height,
    zeroBytes: zeroBytes,
    fullBytes: fullBytes,
    mixedBytes: mixedBytes,
    fnv64: fnv64,
  );
}

class _LabelSheetEzplRasterStats {
  const _LabelSheetEzplRasterStats({
    required this.bytesPerRow,
    required this.rows,
    required this.inkDots,
    required this.rowsWithInk,
    required this.minInkDotsPerRow,
    required this.maxInkDotsPerRow,
    required this.encodedBytes,
    required this.totalDots,
    required this.zeroBytes,
    required this.fullBytes,
    required this.mixedBytes,
    required this.fnv64,
  });

  final int bytesPerRow;
  final int rows;
  final int inkDots;
  final int rowsWithInk;
  final int minInkDotsPerRow;
  final int maxInkDotsPerRow;
  final int encodedBytes;
  final int totalDots;
  final int zeroBytes;
  final int fullBytes;
  final int mixedBytes;
  final BigInt fnv64;

  double get inkPercent => totalDots == 0 ? 0 : inkDots * 100 / totalDots;
  int get patternDataBytes => bytesPerRow * rows;
  String get fnv64Hex => fnv64.toRadixString(16).padLeft(16, '0');
}

String? _ezplBarcodeCommandForFormat(String format) {
  final normalized = format.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (normalized.contains('code128')) return 'BQ';
  if (normalized.contains('code39')) return 'BA';
  if (normalized.contains('ean13')) return 'BE';
  if (normalized.contains('ean8')) return 'BB';
  return null;
}

double _metadataDouble(Object? value, double fallback) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim()) ?? fallback;
  return fallback;
}

String _escapeEzplText(String value) =>
    value.replaceAll('\r', ' ').replaceAll('\n', ' ');

const String _pdfPrintTestWatermark = 'v1.3.79';

Future<Uint8List> buildLabelSheetPdfGroupBytes(
  List<LabelSheetRenderedPage> pages,
) async {
  final document = pw.Document();
  for (final page in pages) {
    final layout = LabelSheetPrintLayout.resolve(
      metrics: page.metrics,
      options: page.options,
    );
    final image = pw.MemoryImage(page.pngBytes);
    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat(
          _mmToPdfPoints(layout.pageWidthMm),
          _mmToPdfPoints(layout.pageHeightMm),
          marginAll: 0,
        ),
        build: (_) => _buildPdfPageContent(
          image: image,
          metrics: page.metrics,
          options: page.options,
        ),
      ),
    );
  }
  return document.save();
}

Future<Uint8List> buildLabelSheetPdfBytes({
  required Uint8List pngBytes,
  required LabelSheetPrintPageMetrics metrics,
  required LabelSheetPrintOptions options,
}) async {
  final layout = LabelSheetPrintLayout.resolve(
    metrics: metrics,
    options: options,
  );
  final pageWidth = _mmToPdfPoints(layout.pageWidthMm);
  final pageHeight = _mmToPdfPoints(layout.pageHeightMm);
  final document = pw.Document();
  final image = pw.MemoryImage(pngBytes);

  for (var copy = 0; copy < options.copies; copy += 1) {
    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat(pageWidth, pageHeight, marginAll: 0),
        build: (_) => _buildPdfPageContent(
          image: image,
          metrics: metrics,
          options: options,
        ),
      ),
    );
  }

  return document.save();
}

pw.Widget _buildPdfPageContent({
  required pw.MemoryImage image,
  required LabelSheetPrintPageMetrics metrics,
  required LabelSheetPrintOptions options,
}) {
  final layout = LabelSheetPrintLayout.resolve(
    metrics: metrics,
    options: options,
  );
  return pw.Stack(
    children: [
      pw.Positioned(
        left: 0,
        top: 0,
        child: pw.SizedBox(
          width: _mmToPdfPoints(math.max(0, layout.clipRightMm)),
          height: _mmToPdfPoints(metrics.labelHeightMm),
          child: pw.ClipRect(
            child: pw.Stack(
              children: [
                pw.Positioned(
                  left: _mmToPdfPoints(layout.contentLeftMm),
                  top: _mmToPdfPoints(layout.contentTopMm),
                  child: pw.Transform.rotateBox(
                    angle: options.rotateQuarterTurns ? math.pi / 2 : 0,
                    child: pw.Image(
                      image,
                      width: _mmToPdfPoints(metrics.effectiveSourceWidthMm),
                      height: _mmToPdfPoints(metrics.effectiveSourceHeightMm),
                      fit: pw.BoxFit.contain,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      pw.Positioned(
        right: _mmToPdfPoints(1),
        bottom: _mmToPdfPoints(1),
        child: pw.Text(
          _pdfPrintTestWatermark,
          style: const pw.TextStyle(fontSize: 5),
        ),
      ),
    ],
  );
}

double _mmToPdfPoints(num millimeters) => millimeters * PdfPageFormat.mm;
