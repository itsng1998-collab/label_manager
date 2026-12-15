import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fortune_sheet/fortune_sheet.dart';
import 'package:label_manager/features/label_print/application/label_print_settings.dart';
import 'package:label_manager/features/label_size/domain/label_size.dart';
import 'package:label_manager/features/nutrition/data/nutrition_box_dao.dart';
import 'package:label_manager/features/nutrition/domain/nutrition_box.dart';
import 'package:label_manager/features/nutrition/presentation/nutrition_box_dialog.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_ai_import.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_ai_import_temp.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_barcode_renderer.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_file_settings.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_file_writer.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_image_import_settings.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_import_codec.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_import_layout.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_rtf_import.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_save_codec.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_workbook_builder.dart';
import 'package:label_manager/features/label_sheet/presentation/label_sheet_image_import_dialog.dart';
import 'package:label_manager/features/label_sheet/presentation/label_sheet_settings.dart';
import 'package:label_manager/printing/label_sheet_print_job.dart';
import 'package:label_manager/printing/label_print_dispatcher.dart';
import 'package:label_manager/printing/label_printer_preferences.dart';
import 'package:label_manager/printing/printer_profiles.dart';
import 'package:label_manager/printing/raw_printer_win32.dart';
import 'package:label_manager/printing/windows_bitmap_printer.dart';
import 'package:label_manager/printing/printer_driver_settings.dart';
import 'package:label_manager/widgets/printer_driver_settings_dialog.dart';
import 'package:label_manager/utils/log_context.dart';
import 'package:label_manager/utils/regression_debug_log.dart';
import 'package:label_manager/widgets/snackbar.dart';
import 'package:label_manager/widgets/blocking_modeless_dialog.dart';
import 'package:label_manager/widgets/label_sheet_zoom.dart';
import 'package:label_manager/widgets/label_print_dialog_close_icon.dart';
import 'package:label_manager/widgets/label_print_settings_panel.dart';
import 'package:label_manager/widgets/vertical_pane_splitter.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const double _labelSheetZoomToolbarRightInset = 124.0;
const double _labelSheetObjectPanelMinWidth = 160.0;
const double _labelSheetObjectPanelInitialWidth = 160.0;

void _logImportedSheetApplySample(FortuneSheet sheet) {
  final gridSize = fortuneSheetGridClientPhysicalSize(sheet);
  final columnLogicalWidth = _labelSheetAxisLogicalTotalSize(
    sheet.columnWidths,
  );
  final rowLogicalHeight = _labelSheetAxisLogicalTotalSize(sheet.rowHeights);
  final countedColumnLogicalWidth = labelSheetAxisLogicalTotalSizeForCount(
    sheet.columnWidths,
    sheet.columnCount,
    sheet.defaultColWidth,
  );
  final countedRowLogicalHeight = labelSheetAxisLogicalTotalSizeForCount(
    sheet.rowHeights,
    sheet.rowCount,
    sheet.defaultRowHeight,
  );
  final zoomRatio = sheet.zoomRatio <= 0 ? 1.0 : sheet.zoomRatio;
  final valueSamples = <String>[];
  final anchorSamples = <String>[];
  final coveredSamples = <String>[];
  for (final entry
      in sheet.cells.entries.toList()..sort((left, right) {
        final rowCompare = left.key.row.compareTo(right.key.row);
        return rowCompare == 0
            ? left.key.column.compareTo(right.key.column)
            : rowCompare;
      })) {
    final coord = entry.key;
    final cell = entry.value;
    final value = cell.displayValue ?? cell.value;
    if (value.isNotEmpty && valueSamples.length < 40) {
      valueSamples.add(
        '${_labelSheetCoordLabel(coord.row, coord.column)}=${_labelSheetLogText(value)}',
      );
    }
    final merge = cell.merge;
    if (merge == null) {
      continue;
    }
    final sample =
        '${_labelSheetCoordLabel(coord.row, coord.column)}->'
        '${_labelSheetCoordLabel(merge.row, merge.column)} '
        'span=${merge.rowSpan}x${merge.columnSpan} '
        'value=${_labelSheetLogText(value)} '
        'bg=${cell.background} fc=${cell.foreground}';
    if (merge.row == coord.row && merge.column == coord.column) {
      if (anchorSamples.length < 40) {
        anchorSamples.add(sample);
      }
    } else if (coveredSamples.length < 40) {
      coveredSamples.add(sample);
    }
  }
  debugLog(
    'label sheet import apply sample '
    'rows=${sheet.rowCount} columns=${sheet.columnCount} '
    'cells=${sheet.cells.length} borders=${sheet.borderInfo.length} '
    'zoomRatio=${sheet.zoomRatio} '
    'columnLogicalWidth=$columnLogicalWidth '
    'countedColumnLogicalWidth=$countedColumnLogicalWidth '
    'columnVisibleWidth=${columnLogicalWidth * zoomRatio} '
    'rowLogicalHeight=$rowLogicalHeight '
    'countedRowLogicalHeight=$countedRowLogicalHeight '
    'rowVisibleHeight=${rowLogicalHeight * zoomRatio} '
    'gridWidthMm=${gridSize?.widthMm} gridHeightMm=${gridSize?.heightMm} '
    'values=${valueSamples.join(' | ')} '
    'mergeAnchors=${anchorSamples.join(' | ')} '
    'mergeCovered=${coveredSamples.join(' | ')}',
    skipFrames: 1,
  );
  debugLog(
    'label sheet import apply axis '
    'rowHeights=${_labelSheetAxisSample(sheet.rowHeights)} '
    'columnWidths=${_labelSheetAxisSample(sheet.columnWidths)} '
    'rowBoundaries=${_labelSheetAxisBoundarySample(sheet.rowHeights)} '
    'columnBoundaries=${_labelSheetAxisBoundarySample(sheet.columnWidths)} '
    'rowBoundariesCounted=${_labelSheetAxisBoundarySampleForCount(sheet.rowHeights, sheet.rowCount, sheet.defaultRowHeight)} '
    'columnBoundariesCounted=${_labelSheetAxisBoundarySampleForCount(sheet.columnWidths, sheet.columnCount, sheet.defaultColWidth)}',
    skipFrames: 1,
  );
  _logLabelSheetChunks(
    'label sheet import apply row heights',
    _labelSheetAxisSamples(sheet.rowHeights),
  );
  _logLabelSheetChunks(
    'label sheet import apply column widths',
    _labelSheetAxisSamples(sheet.columnWidths),
  );
  _logLabelSheetChunks(
    'label sheet import apply row boundaries counted',
    _labelSheetAxisBoundarySamplesForCount(
      sheet.rowHeights,
      sheet.rowCount,
      sheet.defaultRowHeight,
    ),
  );
  _logLabelSheetChunks(
    'label sheet import apply column boundaries counted',
    _labelSheetAxisBoundarySamplesForCount(
      sheet.columnWidths,
      sheet.columnCount,
      sheet.defaultColWidth,
    ),
  );
  _logLabelSheetChunks(
    'label sheet import apply merge sizes',
    _labelSheetMergeSizeSamples(sheet),
  );
  _logLabelSheetChunks(
    'label sheet import apply text layout',
    _labelSheetTextLayoutSamples(sheet),
  );
  debugLog(
    'label sheet import apply border summary '
    'borderInfo=${sheet.borderInfo.length} '
    'hasRawBorderInfo=${sheet.hasRawBorderInfo} '
    'rawBorderInfoType=${sheet.rawBorderInfo.runtimeType} '
    'computedBorders=${FortuneBorderCompute.compute(sheet).length}',
    skipFrames: 1,
  );
  _logLabelSheetChunks(
    'label sheet import apply border info',
    _labelSheetBorderInfoSamples(sheet),
  );
  _logLabelSheetChunks(
    'label sheet import apply border info rows',
    _labelSheetBorderInfoRowSummarySamples(sheet),
  );
  _logLabelSheetChunks(
    'label sheet import apply computed borders',
    _labelSheetComputedBorderSamples(sheet),
  );
  _logLabelSheetChunks(
    'label sheet import apply computed blank borders',
    _labelSheetComputedBlankBorderSamples(sheet),
  );
  _logLabelSheetChunks(
    'label sheet import apply computed border rows',
    _labelSheetComputedBorderRowSummarySamples(sheet),
  );
  _logLabelSheetChunks(
    'label sheet import apply computed border row cells',
    _labelSheetComputedBorderRowCellSummarySamples(sheet),
  );
  debugLog(
    'label sheet import apply scale '
    'logicalSize=${columnLogicalWidth}x$rowLogicalHeight '
    'countedLogicalSize=${countedColumnLogicalWidth}x$countedRowLogicalHeight '
    'visibleSize=${columnLogicalWidth * zoomRatio}x${rowLogicalHeight * zoomRatio} '
    'countedVisibleSize=${countedColumnLogicalWidth * zoomRatio}x${countedRowLogicalHeight * zoomRatio} '
    'physicalSizeMm=${gridSize?.widthMm}x${gridSize?.heightMm} '
    'logicalPerMm=${_labelSheetLogicalPerMm(columnLogicalWidth, gridSize?.widthMm)}x'
    '${_labelSheetLogicalPerMm(rowLogicalHeight, gridSize?.heightMm)} '
    'countedLogicalPerMm=${_labelSheetLogicalPerMm(countedColumnLogicalWidth, gridSize?.widthMm)}x'
    '${_labelSheetLogicalPerMm(countedRowLogicalHeight, gridSize?.heightMm)}',
    skipFrames: 1,
  );
}

double _labelSheetAxisLogicalTotalSize(Map<int, double> sizes) {
  if (sizes.isEmpty) {
    return 0;
  }
  return sizes.values.fold<double>(0, (sum, size) => sum + size + 1);
}

String _labelSheetAxisSample(Map<int, double> sizes, {int limit = 24}) {
  if (sizes.isEmpty) {
    return '-';
  }
  final entries = sizes.entries.toList()
    ..sort((left, right) => left.key.compareTo(right.key));
  return entries
      .take(limit)
      .map((entry) => '${entry.key}:${entry.value}')
      .join('|');
}

List<String> _labelSheetAxisSamples(Map<int, double> sizes) {
  if (sizes.isEmpty) {
    return const <String>['-'];
  }
  final entries = sizes.entries.toList()
    ..sort((left, right) => left.key.compareTo(right.key));
  return [for (final entry in entries) '${entry.key}:${entry.value}'];
}

String _labelSheetAxisBoundarySample(Map<int, double> sizes, {int limit = 24}) {
  if (sizes.isEmpty) {
    return '-';
  }
  final entries = sizes.entries.toList()
    ..sort((left, right) => left.key.compareTo(right.key));
  var position = 0.0;
  final samples = <String>[];
  for (final entry in entries.take(limit)) {
    position += entry.value + 1;
    samples.add('${entry.key}:$position');
  }
  return samples.join('|');
}

String _labelSheetAxisBoundarySampleForCount(
  Map<int, double> sizes,
  int? count,
  double? defaultSize, {
  int limit = 30,
}) {
  final resolvedCount = count ?? labelSheetAxisCount(sizes);
  if (resolvedCount <= 0) {
    return '-';
  }
  var position = 0.0;
  final fallback = defaultSize ?? 0;
  final samples = <String>[];
  final sampleCount = math.min(resolvedCount, limit);
  for (var index = 0; index < sampleCount; index += 1) {
    final size = sizes[index] ?? fallback;
    position += size + 1;
    samples.add('$index:$position($size)');
  }
  if (resolvedCount > limit) {
    samples.add('...count=$resolvedCount');
  }
  return samples.join('|');
}

List<String> _labelSheetAxisBoundarySamplesForCount(
  Map<int, double> sizes,
  int? count,
  double? defaultSize,
) {
  final resolvedCount = count ?? labelSheetAxisCount(sizes);
  if (resolvedCount <= 0) {
    return const <String>['-'];
  }
  var position = 0.0;
  final fallback = defaultSize ?? 0;
  final samples = <String>[];
  for (var index = 0; index < resolvedCount; index += 1) {
    final size = sizes[index] ?? fallback;
    position += size + 1;
    samples.add('$index:$position($size)');
  }
  return samples;
}

List<String> _labelSheetMergeSizeSamples(
  FortuneSheet sheet, {
  int limit = 200,
}) {
  final samples = <String>[];
  final entries = sheet.cells.entries.toList()
    ..sort((left, right) {
      final rowCompare = left.key.row.compareTo(right.key.row);
      return rowCompare == 0
          ? left.key.column.compareTo(right.key.column)
          : rowCompare;
    });
  for (final entry in entries) {
    final merge = entry.value.merge;
    if (merge == null ||
        merge.row != entry.key.row ||
        merge.column != entry.key.column) {
      continue;
    }
    final width = _labelSheetAxisRangeLogicalSize(
      sheet.columnWidths,
      merge.column,
      merge.columnSpan,
      sheet.defaultColWidth,
    );
    final height = _labelSheetAxisRangeLogicalSize(
      sheet.rowHeights,
      merge.row,
      merge.rowSpan,
      sheet.defaultRowHeight,
    );
    final value = entry.value.displayValue ?? entry.value.value;
    samples.add(
      '${_labelSheetCoordLabel(entry.key.row, entry.key.column)} '
      'span=${merge.rowSpan}x${merge.columnSpan} logical=${width}x$height '
      'value=${_labelSheetLogText(value)}',
    );
    if (samples.length >= limit) {
      break;
    }
  }
  return samples.isEmpty ? const <String>['-'] : samples;
}

List<String> _labelSheetTextLayoutSamples(
  FortuneSheet sheet, {
  int limit = 200,
}) {
  final samples = <String>[];
  final entries = sheet.cells.entries.toList()
    ..sort((left, right) {
      final rowCompare = left.key.row.compareTo(right.key.row);
      return rowCompare == 0
          ? left.key.column.compareTo(right.key.column)
          : rowCompare;
    });
  for (final entry in entries) {
    final cell = entry.value;
    final value = cell.displayValue ?? cell.value;
    if (value.isEmpty) {
      continue;
    }
    final merge = cell.merge;
    final isCovered =
        merge != null &&
        (merge.row != entry.key.row || merge.column != entry.key.column);
    if (isCovered) {
      continue;
    }
    final row = merge?.row ?? entry.key.row;
    final column = merge?.column ?? entry.key.column;
    final rowSpan = merge?.rowSpan ?? 1;
    final columnSpan = merge?.columnSpan ?? 1;
    final width = _labelSheetAxisRangeLogicalSize(
      sheet.columnWidths,
      column,
      columnSpan,
      sheet.defaultColWidth,
    );
    final height = _labelSheetAxisRangeLogicalSize(
      sheet.rowHeights,
      row,
      rowSpan,
      sheet.defaultRowHeight,
    );
    samples.add(
      '${_labelSheetCoordLabel(entry.key.row, entry.key.column)} '
      'len=${value.length} lines=${_labelSheetLineCount(value)} '
      'span=${rowSpan}x$columnSpan logical=${width}x$height '
      'fs=${cell.fontSize} bold=${cell.bold} wrap=${cell.textWrap} '
      'ha=${cell.horizontalAlign} va=${cell.verticalAlign} '
      'value=${_labelSheetLogText(value)}',
    );
    if (samples.length >= limit) {
      break;
    }
  }
  return samples.isEmpty ? const <String>['-'] : samples;
}

List<String> _labelSheetBorderInfoSamples(
  FortuneSheet sheet, {
  int limit = 200,
}) {
  final samples = <String>[];
  for (final info in sheet.borderInfo) {
    for (final range in info.ranges) {
      samples.add(
        '${info.borderType} range=${_labelSheetRangeLogText(range)} '
        'style=${info.style} stroke=${info.strokeWidth} '
        'color=${info.color}',
      );
      if (samples.length >= limit) {
        return samples;
      }
    }
  }
  return samples.isEmpty ? const <String>['-'] : samples;
}

List<String> _labelSheetComputedBorderSamples(
  FortuneSheet sheet, {
  int limit = 1000,
}) {
  final computed = FortuneBorderCompute.compute(sheet).entries.toList()
    ..sort((left, right) {
      final rowCompare = left.key.row.compareTo(right.key.row);
      return rowCompare == 0
          ? left.key.column.compareTo(right.key.column)
          : rowCompare;
    });
  final samples = <String>[];
  for (final entry in computed) {
    samples.add(
      '${_labelSheetCoordLabel(entry.key.row, entry.key.column)} '
      '${_labelSheetCellBordersLogText(entry.value)}',
    );
    if (samples.length >= limit) {
      break;
    }
  }
  return samples.isEmpty ? const <String>['-'] : samples;
}

List<String> _labelSheetComputedBlankBorderSamples(
  FortuneSheet sheet, {
  int limit = 400,
}) {
  final computed = FortuneBorderCompute.compute(sheet).entries.toList()
    ..sort((left, right) {
      final rowCompare = left.key.row.compareTo(right.key.row);
      return rowCompare == 0
          ? left.key.column.compareTo(right.key.column)
          : rowCompare;
    });
  final samples = <String>[];
  for (final entry in computed) {
    final cell = sheet.cells[entry.key];
    final value = cell?.displayValue ?? cell?.value ?? '';
    final merge = cell?.merge;
    final isMergeCovered =
        merge != null &&
        (merge.row != entry.key.row || merge.column != entry.key.column);
    if (value.isNotEmpty || isMergeCovered) {
      continue;
    }
    samples.add(
      '${_labelSheetCoordLabel(entry.key.row, entry.key.column)} '
      'state=${_labelSheetComputedBorderCellState(sheet, entry.key)} '
      '${_labelSheetCellBordersLogText(entry.value)}',
    );
    if (samples.length >= limit) {
      break;
    }
  }
  return samples.isEmpty ? const <String>['-'] : samples;
}

List<String> _labelSheetBorderInfoRowSummarySamples(FortuneSheet sheet) {
  final countsByRow = <int, Map<String, int>>{};
  for (final info in sheet.borderInfo) {
    for (final range in info.ranges) {
      for (var row = range.rowStart; row <= range.rowEnd; row += 1) {
        final counts = countsByRow.putIfAbsent(row, () => <String, int>{});
        final key =
            '${info.borderType}/style=${info.style}/stroke=${info.strokeWidth}';
        counts[key] =
            (counts[key] ?? 0) + range.columnEnd - range.columnStart + 1;
      }
    }
  }
  return _labelSheetBorderRowSummaryLogSamples(countsByRow);
}

List<String> _labelSheetComputedBorderRowSummarySamples(FortuneSheet sheet) {
  final countsByRow = <int, Map<String, int>>{};
  final computed = FortuneBorderCompute.compute(sheet);
  for (final entry in computed.entries) {
    final counts = countsByRow.putIfAbsent(
      entry.key.row,
      () => <String, int>{},
    );
    _labelSheetCountComputedBorderSide(counts, 'top', entry.value.top);
    _labelSheetCountComputedBorderSide(counts, 'right', entry.value.right);
    _labelSheetCountComputedBorderSide(counts, 'bottom', entry.value.bottom);
    _labelSheetCountComputedBorderSide(counts, 'left', entry.value.left);
    _labelSheetCountComputedBorderSide(counts, 'slash', entry.value.slash);
  }
  return _labelSheetBorderRowSummaryLogSamples(countsByRow);
}

List<String> _labelSheetComputedBorderRowCellSummarySamples(
  FortuneSheet sheet,
) {
  final countsByRow = <int, Map<String, int>>{};
  final computed = FortuneBorderCompute.compute(sheet);
  for (final coord in computed.keys) {
    final counts = countsByRow.putIfAbsent(coord.row, () => <String, int>{});
    final state = _labelSheetComputedBorderCellState(sheet, coord);
    counts[state] = (counts[state] ?? 0) + 1;
  }
  return _labelSheetBorderRowSummaryLogSamples(countsByRow);
}

String _labelSheetComputedBorderCellState(
  FortuneSheet sheet,
  FortuneCellCoord coord,
) {
  final cell = sheet.cells[coord];
  if (cell == null) {
    return 'noCell';
  }
  final value = cell.displayValue ?? cell.value;
  final merge = cell.merge;
  if (merge != null &&
      (merge.row != coord.row || merge.column != coord.column)) {
    return value.isEmpty ? 'mergeCoveredBlank' : 'mergeCoveredValue';
  }
  if (merge != null) {
    return value.isEmpty ? 'mergeAnchorBlank' : 'mergeAnchorValue';
  }
  return value.isEmpty ? 'blank' : 'value';
}

void _labelSheetCountComputedBorderSide(
  Map<String, int> counts,
  String sideName,
  FortuneBorderSide? side,
) {
  if (side == null) {
    return;
  }
  final key = '$sideName/style=${side.style}/stroke=${side.strokeWidth}';
  counts[key] = (counts[key] ?? 0) + 1;
}

List<String> _labelSheetBorderRowSummaryLogSamples(
  Map<int, Map<String, int>> countsByRow,
) {
  if (countsByRow.isEmpty) {
    return const <String>['-'];
  }
  final samples = <String>[];
  for (final row in countsByRow.keys.toList()..sort()) {
    final counts = countsByRow[row]!;
    final summary = counts.entries.toList()
      ..sort((left, right) => left.key.compareTo(right.key));
    samples.add(
      '${_labelSheetCoordLabel(row, 0).replaceFirst('A', 'row')} '
      '${summary.map((entry) => '${entry.key}:${entry.value}').join(',')}',
    );
  }
  return samples;
}

String _labelSheetRangeLogText(FortuneRange range) {
  return '${_labelSheetCoordLabel(range.rowStart, range.columnStart)}:'
      '${_labelSheetCoordLabel(range.rowEnd, range.columnEnd)} '
      'focus=${range.rowFocus},${range.columnFocus}';
}

String _labelSheetCellBordersLogText(FortuneCellBorders borders) {
  final sides = <String>[];
  if (borders.top != null) {
    sides.add('top=${_labelSheetBorderSideLogText(borders.top!)}');
  }
  if (borders.right != null) {
    sides.add('right=${_labelSheetBorderSideLogText(borders.right!)}');
  }
  if (borders.bottom != null) {
    sides.add('bottom=${_labelSheetBorderSideLogText(borders.bottom!)}');
  }
  if (borders.left != null) {
    sides.add('left=${_labelSheetBorderSideLogText(borders.left!)}');
  }
  if (borders.slash != null) {
    sides.add('slash=${_labelSheetBorderSideLogText(borders.slash!)}');
  }
  return sides.isEmpty ? '-' : sides.join(',');
}

String _labelSheetBorderSideLogText(FortuneBorderSide side) {
  return 'style=${side.style}/stroke=${side.strokeWidth}/color=${side.color}';
}

void _logLabelSheetChunks(String prefix, List<String> samples) {
  const maxChunkLength = 1200;
  var chunk = StringBuffer();
  var chunkIndex = 1;
  var sampleIndex = 0;
  void flush() {
    if (chunk.isEmpty) {
      return;
    }
    debugLog(
      '$prefix chunk=$chunkIndex sampleStart=$sampleIndex ${chunk.toString()}',
      skipFrames: 1,
    );
    chunk = StringBuffer();
    chunkIndex += 1;
  }

  for (var index = 0; index < samples.length; index += 1) {
    final sample = samples[index];
    final next = chunk.isEmpty ? sample : ' | $sample';
    if (chunk.isNotEmpty && chunk.length + next.length > maxChunkLength) {
      flush();
      sampleIndex = index;
    }
    if (chunk.isEmpty) {
      chunk.write(sample);
    } else {
      chunk.write(next);
    }
  }
  flush();
}

double _labelSheetAxisRangeLogicalSize(
  Map<int, double> sizes,
  int start,
  int span,
  double? defaultSize,
) {
  var total = 0.0;
  final fallback = defaultSize ?? 0;
  for (var index = start; index < start + span; index += 1) {
    total += (sizes[index] ?? fallback) + 1;
  }
  return total;
}

String _labelSheetLogicalPerMm(double logicalSize, num? mm) {
  if (mm == null || mm <= 0) {
    return '-';
  }
  return (logicalSize / mm.toDouble()).toStringAsFixed(4);
}

String _labelSheetCoordLabel(int row, int column) {
  var value = column + 1;
  final letters = StringBuffer();
  while (value > 0) {
    value -= 1;
    letters.writeCharCode(65 + value % 26);
    value ~/= 26;
  }
  return '${letters.toString().split('').reversed.join()}${row + 1}';
}

String _labelSheetLogText(String value) {
  final singleLine = value.replaceAll('\r', r'\r').replaceAll('\n', r'\n');
  return singleLine.length <= 60
      ? singleLine
      : '${singleLine.substring(0, 60)}...';
}

int _labelSheetLineCount(String value) {
  if (value.isEmpty) {
    return 0;
  }
  return '\n'.allMatches(value).length + 1;
}

class LabelSheetWorkbench extends StatefulWidget {
  const LabelSheetWorkbench({
    this.initialWorkbook,
    this.labelSize,
    this.labelRtf,
    this.imageObjectIds = const <String>[],
    this.barcodeObjectIds = const <String>[],
    this.imageObjectOptions = const <FortuneObjectConnectionOption>[],
    this.imageObjectSources,
    this.outputPreviewOffset,
    this.outputPreviewClipRect,
    this.outputCaptureSourceWorkbook,
    this.outputPrintOptions,
    this.barcodeObjectOptions = const <FortuneObjectConnectionOption>[],
    this.toolbarItems,
    this.hideToolbar = false,
    this.hideRowColumnHeaders = false,
    this.hideRowColumnHeaderLabels = false,
    this.hideSelectionHighlight = false,
    this.singleClickCellEdit = false,
    this.hidePrintAreaBoundary = false,
    this.initialDirty = false,
    this.fitSingleCellToViewport = false,
    this.rulerCornerSizeLabelUsesAsterisk = false,
    this.disableSheetRulerGuideInteraction = false,
    this.hideStatisticBar = false,
    this.copyOnlyContextMenu = false,
    this.disableContextMenu = false,
    this.limitCellActionsToClipboardAndClear = false,
    this.canEditObjects = true,
    this.allowObjectPanel = true,
    this.showObjectPanelOpenButton = true,
    this.zoomToolbarPlacement = LabelSheetZoomToolbarPlacement.sheetToolbarEnd,
    this.zoomToolbarBackgroundColor,
    this.zoomToolbarUseIcons = false,
    this.zoomController,
    this.onInitialLoadComplete,
    this.onGridRectChanged,
    this.onBeforeSheetDialog,
    this.onLoadCommonLabel,
    this.onSheetDialogClosed,
    this.printerListProvider,
    this.barcodeRenderer,
    this.imageImportController,
    this.imageImportUseRootOverlay = false,
    this.editingLifecycleController,
    this.keywordInsertController,
    this.nutritionBoxListLoader,
    this.onPrepareNutritionTableInsert,
    this.outputCaptureController,
    this.outputCaptureOwnerToken,
    this.onWorkbookChanged,
    this.onUserWorkbookChanged,
    this.onUserWorkbookChangedShouldNotify,
    this.onDirtyChanged,
    this.onSave,
    super.key,
  });

  final FortuneWorkbook? initialWorkbook;
  final LabelSize? labelSize;
  final String? labelRtf;
  final List<String> imageObjectIds;
  final List<String> barcodeObjectIds;
  final List<FortuneObjectConnectionOption> imageObjectOptions;
  final Map<String, String>? imageObjectSources;
  final Offset? outputPreviewOffset;
  final ui.Rect? outputPreviewClipRect;
  final FortuneWorkbook? outputCaptureSourceWorkbook;
  final LabelSheetPrintOptions? outputPrintOptions;
  final List<FortuneObjectConnectionOption> barcodeObjectOptions;
  final List<String>? toolbarItems;
  final bool hideToolbar;
  final bool hideRowColumnHeaders;
  final bool hideRowColumnHeaderLabels;
  final bool hideSelectionHighlight;
  final bool singleClickCellEdit;
  final bool hidePrintAreaBoundary;
  final bool initialDirty;
  final bool fitSingleCellToViewport;
  final bool rulerCornerSizeLabelUsesAsterisk;
  final bool disableSheetRulerGuideInteraction;
  final bool hideStatisticBar;
  final bool copyOnlyContextMenu;
  final bool disableContextMenu;
  final bool limitCellActionsToClipboardAndClear;
  final bool canEditObjects;
  final bool allowObjectPanel;
  final bool showObjectPanelOpenButton;
  final LabelSheetZoomToolbarPlacement zoomToolbarPlacement;
  final Color? zoomToolbarBackgroundColor;
  final bool zoomToolbarUseIcons;
  final LabelSheetZoomController? zoomController;
  final VoidCallback? onInitialLoadComplete;
  final ValueChanged<ui.Rect>? onGridRectChanged;
  final FutureOr<void> Function()? onBeforeSheetDialog;
  final FutureOr<void> Function()? onLoadCommonLabel;
  final VoidCallback? onSheetDialogClosed;
  final LabelPrinterListProvider? printerListProvider;
  final FortuneBarcodeRenderer? barcodeRenderer;
  final LabelSheetImageImportController? imageImportController;
  final bool imageImportUseRootOverlay;
  final LabelSheetEditingLifecycleController? editingLifecycleController;
  final LabelSheetKeywordInsertController? keywordInsertController;
  final NutritionBoxListLoader? nutritionBoxListLoader;
  final Future<void> Function(NutritionBox box)? onPrepareNutritionTableInsert;
  final LabelSheetOutputCaptureController? outputCaptureController;
  final Object? outputCaptureOwnerToken;
  final ValueChanged<FortuneWorkbook>? onWorkbookChanged;
  final ValueChanged<FortuneWorkbook>? onUserWorkbookChanged;
  final bool Function(FortuneWorkbook previous, FortuneWorkbook current)?
  onUserWorkbookChangedShouldNotify;
  final ValueChanged<bool>? onDirtyChanged;
  final FutureOr<LabelSheetSaveResult> Function(
    int widthMm,
    int heightMm,
    String encodedWorkbook,
  )?
  onSave;

  @override
  State<LabelSheetWorkbench> createState() => _LabelSheetWorkbenchState();
}

enum LabelSheetSaveResult { applied, notApplied }

class LabelSheetEditingLifecycleController {
  _LabelSheetWorkbenchState? _state;

  bool get isAttached => _state != null;
  bool get hasActiveCellEditing =>
      _state?._controller.hasActiveCellEditing ?? false;
  bool get barcodePropertyRenderPending =>
      _state?._controller.barcodePropertyRenderPending ?? false;

  void commitActiveCellEditing() {
    _state?._controller.commitActiveCellEditing();
  }

  void markDirty() {
    _state?._markDirty();
  }

  bool prepareForOwnerReplacement() {
    final state = _state;
    if (state == null) return true;
    return state._controller.finalizeActiveObjectPropertyDraft();
  }

  void _attach(_LabelSheetWorkbenchState state) {
    if (_state != null && _state != state) {
      throw StateError(
        'LabelSheetEditingLifecycleController is already attached.',
      );
    }
    _state = state;
  }

  void _detach(_LabelSheetWorkbenchState state) {
    if (_state == state) _state = null;
  }
}

class LabelSheetKeywordDragData {
  const LabelSheetKeywordDragData(this.text);

  final String text;
}

class LabelSheetKeywordInsertController {
  _LabelSheetWorkbenchState? _state;

  bool insertAtCurrentContext(String text) =>
      _state?._insertKeywordAtCurrentContext(text) ?? false;

  void _attach(_LabelSheetWorkbenchState state) {
    _state = state;
  }

  void _detach(_LabelSheetWorkbenchState state) {
    if (_state == state) _state = null;
  }
}

class LabelSheetImageImportController {
  _LabelSheetWorkbenchState? _state;

  bool get isAttached => _state != null;

  Future<void> openWithImageFile({
    required Uint8List bytes,
    required String fileName,
    required String filePath,
    required String mimeType,
  }) async {
    await _state?._openLabelImageImportWithInitialImage(
      LabelSheetImageImportSelection(
        bytes: bytes,
        mimeType: mimeType,
        fileName: fileName,
        filePath: filePath,
      ),
    );
  }

  void _attach(_LabelSheetWorkbenchState state) {
    _state = state;
  }

  void _detach(_LabelSheetWorkbenchState state) {
    if (_state == state) {
      _state = null;
    }
  }
}

class LabelSheetOutputCapture {
  const LabelSheetOutputCapture({
    required this.pngBytes,
    required this.sheet,
    required this.range,
    required this.sourceWidthMm,
    required this.sourceHeightMm,
    required this.pixelWidth,
    required this.pixelHeight,
  });

  final Uint8List pngBytes;
  final FortuneSheet sheet;
  final FortuneRange range;
  final double sourceWidthMm;
  final double sourceHeightMm;
  final int pixelWidth;
  final int pixelHeight;
}

class LabelSheetWindowsDriverCapture {
  const LabelSheetWindowsDriverCapture({
    required this.pngBytes,
    required this.sheet,
    required this.range,
    required this.metrics,
    required this.plan,
    required this.textDescriptors,
    required this.borderDescriptors,
    required this.pixelWidth,
    required this.pixelHeight,
  });

  final Uint8List pngBytes;
  final FortuneSheet sheet;
  final FortuneRange range;
  final LabelSheetPrintPageMetrics metrics;
  final FortuneHybridRenderPlan plan;
  final List<LabelSheetWindowsTextDescriptor> textDescriptors;
  final List<LabelSheetWindowsBorderDescriptor> borderDescriptors;
  final int pixelWidth;
  final int pixelHeight;
}

class LabelSheetEzplCapture {
  const LabelSheetEzplCapture({
    required this.pngBytes,
    required this.sheet,
    required this.metrics,
    required this.preparation,
    required this.pixelWidth,
    required this.pixelHeight,
  });

  final Uint8List pngBytes;
  final FortuneSheet sheet;
  final LabelSheetPrintPageMetrics metrics;
  final LabelSheetEzplPrintPreparation preparation;
  final int pixelWidth;
  final int pixelHeight;
}

class LabelSheetOutputCaptureController {
  _LabelSheetWorkbenchState? _state;
  Object? _ownerToken;
  Object? _replacementOwnerToken;

  bool get isAttached => _state != null;
  Object? get attachedOwnerToken => _ownerToken;

  bool isAttachedTo(Object ownerToken) =>
      _state != null && _ownerToken == ownerToken;

  @visibleForTesting
  FortuneSheet? get debugActiveSheet => _state?._latestWorkbook.activeSheet;

  @visibleForTesting
  LabelSheetPrintOptions? get debugPrintOptions => _state?._currentPrintOptions();

  Future<LabelSheetOutputCapture?> capture({
    required double dpi,
    required int? lineSpacingPercent,
    LabelSheetPrintOptions? options,
  }) =>
      _state?._captureOutput(
        dpi: dpi,
        lineSpacingPercent: lineSpacingPercent,
        options: options,
      ) ??
      Future<LabelSheetOutputCapture?>.value();

  Future<LabelSheetWindowsDriverCapture?> captureWindowsDriver({
    required LabelSheetPrintPageMetrics metrics,
    required LabelSheetPrintOptions options,
    required int? lineSpacingPercent,
  }) =>
      _state?._captureWindowsDriver(
        metrics: metrics,
        options: options,
        lineSpacingPercent: lineSpacingPercent,
      ) ??
      Future<LabelSheetWindowsDriverCapture?>.value();

  Future<LabelSheetEzplCapture?> captureEzpl({
    required LabelSheetPrintPageMetrics metrics,
    required LabelSheetPrintOptions options,
    required int? lineSpacingPercent,
  }) =>
      _state?._captureEzpl(
        metrics: metrics,
        options: options,
        lineSpacingPercent: lineSpacingPercent,
      ) ??
      Future<LabelSheetEzplCapture?>.value();

  void replaceAttachedOwner({
    required Object expectedOwnerToken,
    required Object newOwnerToken,
  }) {
    if (_state == null || _ownerToken != expectedOwnerToken) {
      throw StateError('The expected output capture owner is not attached.');
    }
    _replacementOwnerToken = newOwnerToken;
  }

  void _attach(_LabelSheetWorkbenchState state, Object ownerToken) {
    _validateAttach(state, ownerToken);
    _state = state;
    _ownerToken = ownerToken;
    _replacementOwnerToken = null;
  }

  void _validateAttach(_LabelSheetWorkbenchState state, Object ownerToken) {
    if (_state != null &&
        _state != state &&
        _ownerToken != ownerToken &&
        _replacementOwnerToken != ownerToken) {
      throw StateError(
        'LabelSheetOutputCaptureController is already attached.',
      );
    }
  }

  void _detach(_LabelSheetWorkbenchState state) {
    if (_state == state) {
      _state = null;
      _ownerToken = null;
      _replacementOwnerToken = null;
    }
  }
}

Future<bool> waitForLabelSheetOutputCaptureOwner({
  required LabelSheetOutputCaptureController controller,
  required Object expectedOwnerToken,
  required Future<void> Function() waitForFrame,
  required VoidCallback refreshPreview,
  int maxFramePumps = 4,
}) async {
  if (controller.isAttachedTo(expectedOwnerToken)) return true;
  for (var index = 0; index < maxFramePumps; index += 1) {
    refreshPreview();
    await waitForFrame();
    if (controller.isAttachedTo(expectedOwnerToken)) return true;
  }
  return false;
}

class _LabelSheetWorkbenchState extends State<LabelSheetWorkbench>
    with WidgetsBindingObserver {
  late final FortuneWorkbook _fallbackWorkbook = labelSheetWorkbook(
    _baseWorkbook,
    labelSize: widget.labelSize,
    labelRtf: widget.labelRtf,
  );
  late final Future<FortuneWorkbook> _initialWorkbook =
      labelSheetWorkbookWithRtf(
        _baseWorkbook,
        labelSize: widget.labelSize,
        labelRtf: widget.labelRtf,
      ).then(_workbookWithExternalZoom);
  late final FortuneSheetController _controller = FortuneSheetController();
  final FocusScopeNode _objectPanelFocusScopeNode = FocusScopeNode(
    debugLabel: 'Label sheet object panel focus scope',
  );
  late final TextEditingController _zoomController = TextEditingController(
    text: '$labelSheetDefaultZoomPercent',
  );
  late final TextEditingController _printLeftMarginController =
      TextEditingController(text: '0.0');
  late final TextEditingController _printRightMarginController =
      TextEditingController(text: '0.0');
  late final TextEditingController _printTopMarginController =
      TextEditingController(text: '0.0');
  late final TextEditingController _printLeftPushController =
      TextEditingController(text: '0.0');
  late final TextEditingController _printTopPushController =
      TextEditingController(text: '0.0');
  late final TextEditingController _printExtraAreaController =
      TextEditingController(text: '0.0');
    late final TextEditingController _printWidthAppendController =
      TextEditingController(text: '0.0');
  late final TextEditingController _printCopiesController =
      TextEditingController(text: '1');
  late final FocusNode _zoomFocusNode = FocusNode();
  final FocusNode _objectOverlayOpenButtonFocusNode = FocusNode(
    debugLabel: 'Label sheet object panel open button',
  );
  final LayerLink _zoomToolbarLayerLink = LayerLink();
  final GlobalKey _sheetAppKey = GlobalKey(debugLabel: 'label_sheet_sheet_app');
  OverlayEntry? _zoomToolbarOverlayEntry;
  VoidCallback? _closeNutritionBoxSelector;
  bool _nutritionTableInsertBusy = false;
  int? _zoomEditOriginalPercent;
  bool _zoomCommitPendingBlur = false;
  late FortuneSheetLocale _locale = _localeForPlatform();
  late FortuneWorkbook _latestWorkbook = _fallbackWorkbook;
  FortuneWorkbook? _workbookBeforeLastChange;
  int _zoomPercent = labelSheetDefaultZoomPercent;
  bool _isDirty = false;
  bool _labelSheetSaveInProgress = false;
  bool _controllerRebuildScheduled = false;
  bool _rtfSnackBarVisible = false;
  int _rtfSnackBarGeneration = 0;
  bool _rtfImportMarkedDirty = false;
  bool _initialLoadCompleteNotified = false;
  bool _initialWorkbookOpsSettled = false;
  bool _initialZoomSynced = false;
  bool _printSettingsDialogOpen = false;
  static const String _objectPanelWidthPreferenceKey =
      'label_sheet_object_panel_width';
  bool _userWantsObjectDockOpen = true;
  bool _objectOverlayOpen = false;
  bool _objectDockEligible = true;
  double _objectPanelWidth = _labelSheetObjectPanelInitialWidth;
  String? _objectPropertyFocusField;
  String? _objectPropertyFocusSheetId;
  FortuneSheetObjectKey? _objectPropertyFocusObjectKey;
  int _objectPropertyFocusGeneration = 0;
  int _objectLayerFocusGeneration = 0;
  FortuneObjectPanelPresentation? _lastObjectPanelPresentation;
  int _objectPanelFocusHandoffGeneration = 0;
  FocusNode? _objectOverlayTriggerFocus;
  FocusNode? _objectOverlayPreviousFocus;
  FortuneObjectPanelCloseFocusTarget _objectOverlayCloseFocusTarget =
      FortuneObjectPanelCloseFocusTarget.previousFocus;
  bool _objectPanelExplicitClosePending = false;
  double? _objectPanelDragStartWidth;
  bool _objectPanelWidthChangedByUser = false;
  Future<void> _objectPanelWidthWriteQueue = Future<void>.value();
  BuildContext? _printSettingsDialogContext;
  VoidCallback? _rebuildPrintSettingsDialog;
  String _printAutoSpacing = 'none';
  String _printOrientation = 'horizontal';
  String _printSelectedPrinterName = '';
  bool _printPdfSingleFile = true;
  bool _printDriverSettingsBusy = false;
  final _pendingPrintDriverModes = <String, AppDriverMode>{};

  FortuneWorkbook get _baseWorkbook {
    final workbook =
        widget.initialWorkbook ??
        FortuneWorkbook(
          sheets: [FortuneSheet(id: 'label_sheet_01', name: 'Labels')],
        );
    return _workbookWithExternalZoom(workbook);
  }

  FortuneWorkbook _workbookWithExternalZoom(FortuneWorkbook workbook) {
    final externalController = widget.zoomController;
    if (externalController == null || workbook.sheets.isEmpty) {
      return workbook;
    }
    final activeIndex = workbook.activeSheetIndex.clamp(
      0,
      workbook.sheets.length - 1,
    );
    final zoomRatio =
        externalController.value.clamp(
          externalController.minPercent,
          externalController.maxPercent,
        ) /
        100;
    if (workbook.sheets[activeIndex].zoomRatio == zoomRatio) {
      return workbook;
    }
    final sheets = [...workbook.sheets];
    sheets[activeIndex] = sheets[activeIndex].copyWith(zoomRatio: zoomRatio);
    return workbook.copyWith(sheets: sheets, activeSheetIndex: activeIndex);
  }

  FortuneSettings _sheetSettings(
    FortuneWorkbook workbook,
  ) => labelSheetSettings(
    workbook.settings,
    onImportLabelImage: _handleImportLabelImage,
    onSave: _handleSave,
    onImportLabelFile: _handleImportLabelFile,
    onLoadCommonLabel: _handleLoadCommonLabel,
    onInsertNutritionTable: _handleInsertNutritionTable,
    onExportLabelFile: _handleExportLabelFile,
    contextMenuDisabledItemsBuilder: _labelFileContextMenuDisabledItems,
    onPrint: _handlePrint,
    onDialogVisibilityChanged: _handleFortuneDialogVisibilityChanged,
    saveEnabled:
        (_isDirty || _controller.projectedCanonicalChange) &&
        !_controller.barcodePropertyRenderPending,
    importImageTooltip: _labelSheetImportImageTooltip(),
    hideToolbar: widget.hideToolbar,
    saveTooltip: _labelSheetSaveTooltip(),
    printTooltip: _labelSheetPrintTooltip(),
    toolbarItems: widget.toolbarItems,
    hideRowColumnHeaders: widget.hideRowColumnHeaders,
    hideRowColumnHeaderLabels: widget.hideRowColumnHeaderLabels,
    hideSelectionHighlight: widget.hideSelectionHighlight,
    singleClickCellEdit: widget.singleClickCellEdit,
    hidePrintAreaBoundary: widget.hidePrintAreaBoundary,
    fitSingleCellToViewport: widget.fitSingleCellToViewport,
    rulerCornerSizeLabelUsesAsterisk: widget.rulerCornerSizeLabelUsesAsterisk,
    disableSheetRulerGuideInteraction: widget.disableSheetRulerGuideInteraction,
    hideStatisticBar: widget.hideStatisticBar,
    copyOnlyContextMenu: widget.copyOnlyContextMenu,
    disableContextMenu: widget.disableContextMenu,
    limitCellActionsToClipboardAndClear:
        widget.limitCellActionsToClipboardAndClear,
    canEditObjects: widget.canEditObjects,
  );

  FortuneSheetGridClientPhysicalSize? get _gridClientSize {
    final common = widget.labelSize?.labelSizeCommon;
    if (common == null) {
      return const FortuneSheetGridClientPhysicalSize(
        widthMm: labelSheetDefaultPhysicalWidthMm,
        heightMm: labelSheetDefaultPhysicalHeightMm,
      );
    }
    return FortuneSheetGridClientPhysicalSize(
      widthMm: labelSheetPositivePhysicalSizeOrDefault(
        common.width,
        labelSheetDefaultPhysicalWidthMm,
      ),
      heightMm: labelSheetPositivePhysicalSizeOrDefault(
        common.height,
        labelSheetDefaultPhysicalHeightMm,
      ),
    );
  }

  void _openObjectPanel({
    FocusNode? triggerFocus,
    FocusNode? previousFocus,
    FortuneObjectPanelCloseFocusTarget closeFocusTarget =
        FortuneObjectPanelCloseFocusTarget.previousFocus,
  }) {
    if (!mounted) return;
    if (_objectDockEligible && _userWantsObjectDockOpen ||
        !_objectDockEligible && _objectOverlayOpen) {
      return;
    }
    _controller.dismissObjectPanelPresentationTransients();
    setState(() {
      if (_objectDockEligible) {
        _userWantsObjectDockOpen = true;
        _objectOverlayOpen = false;
        _objectOverlayTriggerFocus = null;
        _objectOverlayPreviousFocus = null;
        _objectOverlayCloseFocusTarget =
            FortuneObjectPanelCloseFocusTarget.previousFocus;
      } else {
        _objectOverlayTriggerFocus = triggerFocus;
        _objectOverlayPreviousFocus =
            previousFocus ?? FocusManager.instance.primaryFocus;
        _objectOverlayCloseFocusTarget = closeFocusTarget;
        _objectOverlayOpen = true;
        _objectLayerFocusGeneration += 1;
      }
    });
  }

  void _openObjectOverlayFromButton() {
    final previousFocus = FocusManager.instance.primaryFocus;
    _openObjectPanel(
      triggerFocus: _objectOverlayOpenButtonFocusNode,
      previousFocus: previousFocus == _objectOverlayOpenButtonFocusNode
          ? null
          : previousFocus,
    );
  }

  void _handleObjectPanelOpenRequest(FortuneObjectPanelOpenRequest request) {
    if (!mounted) return;
    if (!widget.allowObjectPanel) return;
    final editRequest =
        request.propertyField != null && request.objectKey != null;
    if (!editRequest) {
      _openObjectPanel(closeFocusTarget: request.closeFocusTarget);
      return;
    }
    setState(() {
      _objectPropertyFocusField = request.propertyField;
      _objectPropertyFocusSheetId = request.sheetId;
      _objectPropertyFocusObjectKey = request.objectKey;
      _objectPropertyFocusGeneration += 1;
      if (_objectDockEligible) {
        _userWantsObjectDockOpen = true;
        _objectOverlayOpen = false;
        _objectOverlayTriggerFocus = null;
        _objectOverlayPreviousFocus = null;
        _objectOverlayCloseFocusTarget =
            FortuneObjectPanelCloseFocusTarget.previousFocus;
      } else {
        if (!_objectOverlayOpen) {
          _objectOverlayTriggerFocus = null;
          _objectOverlayPreviousFocus = FocusManager.instance.primaryFocus;
          _objectOverlayCloseFocusTarget = request.closeFocusTarget;
        }
        _objectOverlayOpen = true;
      }
    });
  }

  void _syncObjectPanelFocusHandoff(
    FortuneObjectPanelPresentation presentation,
  ) {
    final previous = _lastObjectPanelPresentation;
    _lastObjectPanelPresentation = presentation;
    if (presentation != FortuneObjectPanelPresentation.hidden ||
        previous == null ||
        previous == FortuneObjectPanelPresentation.hidden) {
      return;
    }
    if (_objectPanelExplicitClosePending) {
      _objectPanelExplicitClosePending = false;
      final generation = ++_objectPanelFocusHandoffGeneration;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || generation != _objectPanelFocusHandoffGeneration) {
          return;
        }
        final triggerFocus = _objectOverlayTriggerFocus;
        final previousFocus = _objectOverlayPreviousFocus;
        final closeFocusTarget = _objectOverlayCloseFocusTarget;
        _objectOverlayTriggerFocus = null;
        _objectOverlayPreviousFocus = null;
        _objectOverlayCloseFocusTarget =
            FortuneObjectPanelCloseFocusTarget.previousFocus;
        _restoreObjectOverlayFocus(
          triggerFocus,
          closeFocusTarget: closeFocusTarget,
          fallbackFocus: previousFocus,
        );
      });
      return;
    }
    final generation = ++_objectPanelFocusHandoffGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _objectPanelFocusHandoffGeneration) return;
      _objectOverlayTriggerFocus = null;
      _objectOverlayPreviousFocus = null;
      _objectOverlayCloseFocusTarget =
          FortuneObjectPanelCloseFocusTarget.previousFocus;
      if (_objectPanelFocusScopeNode.hasFocus) {
        _controller.focusCanvas();
      }
    });
  }

  bool _canRestoreFocusToNode(FocusNode? focusNode) {
    return focusNode != null &&
        focusNode.canRequestFocus &&
        focusNode.context != null;
  }

  void _restoreObjectOverlayFocus(
    FocusNode? triggerFocus,
    {
    required FortuneObjectPanelCloseFocusTarget closeFocusTarget,
    FocusNode? fallbackFocus,
  }) {
    if (_canRestoreFocusToNode(triggerFocus)) {
      _restoreFocusNodeWithRetry(
        triggerFocus!,
        fallbackFocus: fallbackFocus,
      );
      return;
    }
    if (closeFocusTarget == FortuneObjectPanelCloseFocusTarget.canvas) {
      _restoreCanvasFocusWithRetry();
      return;
    }
    final primaryFocus = _canRestoreFocusToNode(fallbackFocus)
        ? fallbackFocus
        : null;
    if (primaryFocus == null) {
      _controller.focusCanvas();
      return;
    }
    _restoreFocusNodeWithRetry(primaryFocus);
  }

  void _restoreFocusNodeWithRetry(
    FocusNode focusNode, {
    FocusNode? fallbackFocus,
  }) {
    focusNode.requestFocus();
    final generation = _objectPanelFocusHandoffGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _objectPanelFocusHandoffGeneration) {
        return;
      }
      if (focusNode.hasFocus) {
        return;
      }
      final retryFocus = _canRestoreFocusToNode(focusNode)
          ? focusNode
          : _canRestoreFocusToNode(fallbackFocus)
          ? fallbackFocus
          : null;
      if (retryFocus != null) {
        retryFocus.requestFocus();
      } else {
        _controller.focusCanvas();
      }
    });
  }

  void _restoreCanvasFocusWithRetry() {
    _controller.focusCanvas();
    final generation = _objectPanelFocusHandoffGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _objectPanelFocusHandoffGeneration) {
        return;
      }
      _controller.focusCanvas();
    });
  }

  void _closeObjectPanel() {
    if (!mounted) return;
    if (_objectDockEligible && !_userWantsObjectDockOpen ||
        !_objectDockEligible && !_objectOverlayOpen) {
      return;
    }
    setState(() {
      _objectPropertyFocusField = null;
      _objectPropertyFocusSheetId = null;
      _objectPropertyFocusObjectKey = null;
      _objectPropertyFocusGeneration += 1;
      if (_objectDockEligible) {
        _userWantsObjectDockOpen = false;
        _objectOverlayOpen = false;
        _objectOverlayTriggerFocus = null;
        _objectOverlayPreviousFocus = null;
        _objectOverlayCloseFocusTarget =
            FortuneObjectPanelCloseFocusTarget.previousFocus;
      } else {
        _objectPanelExplicitClosePending = true;
        _objectOverlayOpen = false;
      }
    });
  }

  Future<void> _loadObjectPanelWidth() async {
    final prefs = await SharedPreferences.getInstance();
    final width = prefs.getDouble(_objectPanelWidthPreferenceKey);
    if (!mounted || width == null || _objectPanelWidthChangedByUser) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _objectPanelWidthChangedByUser) {
        return;
      }
      setState(() {
        _objectPanelWidth = math.max(_labelSheetObjectPanelMinWidth, width);
      });
    });
  }

  void _queueObjectPanelWidthSave(double width) {
    _objectPanelWidthWriteQueue = _objectPanelWidthWriteQueue.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setDouble(_objectPanelWidthPreferenceKey, width);
      } on Object {
        // Preference persistence is best effort; later writes must continue.
      }
    });
  }

  void _notifyGridRectChanged(
    Size size,
    FortuneWorkbook workbook,
    FortuneSettings settings,
  ) {
    final callback = widget.onGridRectChanged;
    if (callback == null) {
      return;
    }
    final gridRect = _gridRect(size, workbook, settings);
    if (gridRect == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) {
        return;
      }
      callback(gridRect.shift(box.localToGlobal(Offset.zero)));
    });
  }

  ui.Rect? _gridRect(
    Size size,
    FortuneWorkbook workbook,
    FortuneSettings settings,
  ) {
    final sheet = workbook.activeSheet;
    if (fortuneSheetGridClientPhysicalSize(sheet) == null) {
      return null;
    }
    final sheetTop =
        settings.effectiveToolbarHeight + settings.effectiveFormulaBarHeight;
    final footerHeight =
        settings.effectiveSheetBarHeight + settings.statisticBarHeight;
    final dataLeft = settings.rowHeaderWidth * 2;
    final dataTop = settings.columnHeaderHeight * 2;
    final metrics = sheet.metrics(settings);
    var dataWidth = math.max(0.0, size.width - dataLeft);
    var dataHeight = math.max(
      0.0,
      size.height - sheetTop - footerHeight - dataTop,
    );
    var vertical = metrics.rowTotalHeight > dataHeight;
    var horizontal = metrics.columnTotalWidth > dataWidth;
    if (vertical) {
      dataWidth = math.max(0.0, dataWidth - fortuneSheetScrollbarThickness);
    }
    if (horizontal) {
      dataHeight = math.max(0.0, dataHeight - fortuneSheetScrollbarThickness);
    }
    if (!vertical && metrics.rowTotalHeight > dataHeight) {
      dataWidth = math.max(0.0, dataWidth - fortuneSheetScrollbarThickness);
    }
    if (!horizontal && metrics.columnTotalWidth > dataWidth) {
      dataHeight = math.max(0.0, dataHeight - fortuneSheetScrollbarThickness);
    }
    final width = math.min(math.max(0.0, metrics.columnTotalWidth), dataWidth);
    final height = math.min(math.max(0.0, metrics.rowTotalHeight), dataHeight);
    if (width <= 0 || height <= 0) {
      return null;
    }
    return ui.Rect.fromLTWH(dataLeft, sheetTop + dataTop, width, height);
  }

  @override
  void initState() {
    super.initState();
    _isDirty = widget.initialDirty;
    _userWantsObjectDockOpen = widget.allowObjectPanel;
    _objectOverlayOpen = false;
    _controller.addListener(_handleControllerCommandStateChanged);
    _initializeZoomFromExternalController();
    widget.zoomController?.bindZoomSetter(_setLabelSheetZoomPercent);
    widget.imageImportController?._attach(this);
    widget.editingLifecycleController?._attach(this);
    widget.keywordInsertController?._attach(this);
    widget.outputCaptureController?._attach(
      this,
      widget.outputCaptureOwnerToken ?? this,
    );
    _zoomFocusNode
      ..addListener(_handleZoomFocusChanged)
      ..onKeyEvent = _handleZoomInputKeyEvent;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadObjectPanelWidth());
  }

  @override
  void deactivate() {
    widget.editingLifecycleController?._detach(this);
    widget.keywordInsertController?._detach(this);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    widget.editingLifecycleController?._attach(this);
    widget.keywordInsertController?._attach(this);
  }

  @override
  void dispose() {
    _closeNutritionBoxSelector?.call();
    _objectPropertyFocusGeneration += 1;
    _objectPanelFocusHandoffGeneration += 1;
    _objectOverlayTriggerFocus = null;
    _objectOverlayPreviousFocus = null;
    _controller.removeListener(_handleControllerCommandStateChanged);
    final controller = _controller;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!controller.objectSelection.attached) {
        controller.dispose();
      }
    });
    widget.zoomController?.unbindZoomSetter(_setLabelSheetZoomPercent);
    widget.imageImportController?._detach(this);
    widget.editingLifecycleController?._detach(this);
    widget.keywordInsertController?._detach(this);
    widget.outputCaptureController?._detach(this);
    _removeZoomToolbarFloatingOverlay();
    if (_rtfSnackBarVisible) {
      _rtfSnackBarVisible = false;
      final generation = ++_rtfSnackBarGeneration;
      fortuneSheetDebugLog(
        'rtf snackbar dispose hide generation=$generation '
        'labelSizeId=${widget.labelSize?.labelSizeId} '
        'rtfLen=${widget.labelRtf?.length ?? 0} '
        'rtfHash=${widget.labelRtf?.hashCode ?? 0}',
      );
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    }
    _zoomController.dispose();
    _printLeftMarginController.dispose();
    _printRightMarginController.dispose();
    _printTopMarginController.dispose();
    _printLeftPushController.dispose();
    _printTopPushController.dispose();
    _printExtraAreaController.dispose();
    _printWidthAppendController.dispose();
    _printCopiesController.dispose();
    _objectPanelFocusScopeNode.dispose();
    _objectOverlayOpenButtonFocusNode.dispose();
    _zoomFocusNode.removeListener(_handleZoomFocusChanged);
    _zoomFocusNode.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _handleControllerCommandStateChanged() {
    if (!mounted || _controllerRebuildScheduled) return;
    _controllerRebuildScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controllerRebuildScheduled = false;
      if (mounted) setState(() {});
    });
  }

  bool _insertKeywordAtCurrentContext(String text) {
    final inserted = _controller.insertTextAtCurrentContext(text);
    if (inserted) _markKeywordInsertDirty();
    return inserted;
  }

  Future<void> _insertKeywordAtDrop(
    LabelSheetKeywordDragData data,
    Offset globalPosition,
  ) async {
    final inserted = await _controller.insertTextAtGlobalPosition(
      data.text,
      globalPosition,
    );
    if (inserted) _markKeywordInsertDirty();
    RegressionDebugLog.event(
      'commonLabelKeyword',
      'dropInsert',
      fields: {
        'text': data.text,
        'globalX': globalPosition.dx,
        'globalY': globalPosition.dy,
        'inserted': inserted,
        'dragColumns': 'keyword-name-v1',
      },
    );
  }

  void _markKeywordInsertDirty() {
    _markDirty();
  }

  void _markDirty() {
    if (_isDirty) return;
    setState(() => _isDirty = true);
    widget.onDirtyChanged?.call(true);
  }

  @override
  void didUpdateWidget(covariant LabelSheetWorkbench oldWidget) {
    super.didUpdateWidget(oldWidget);
    final outputCaptureOwnerChanged =
        oldWidget.outputCaptureController != widget.outputCaptureController ||
        oldWidget.outputCaptureOwnerToken != widget.outputCaptureOwnerToken;
    if (outputCaptureOwnerChanged) {
      widget.outputCaptureController?._validateAttach(
        this,
        widget.outputCaptureOwnerToken ?? this,
      );
    }
    if (oldWidget.imageImportController != widget.imageImportController) {
      oldWidget.imageImportController?._detach(this);
      widget.imageImportController?._attach(this);
    }
    if (oldWidget.editingLifecycleController !=
        widget.editingLifecycleController) {
      oldWidget.editingLifecycleController?._detach(this);
      widget.editingLifecycleController?._attach(this);
    }
    if (oldWidget.keywordInsertController != widget.keywordInsertController) {
      oldWidget.keywordInsertController?._detach(this);
      widget.keywordInsertController?._attach(this);
    }
    if (outputCaptureOwnerChanged) {
      oldWidget.outputCaptureController?._detach(this);
      widget.outputCaptureController?._attach(
        this,
        widget.outputCaptureOwnerToken ?? this,
      );
    }
    if (oldWidget.zoomController != widget.zoomController) {
      oldWidget.zoomController?.unbindZoomSetter(_setLabelSheetZoomPercent);
      _initializeZoomFromExternalController();
      widget.zoomController?.bindZoomSetter(_setLabelSheetZoomPercent);
      _controller.setZoomRatio(_zoomPercent / 100);
    }
    if (oldWidget.zoomToolbarPlacement != widget.zoomToolbarPlacement &&
        widget.zoomToolbarPlacement !=
            LabelSheetZoomToolbarPlacement.previewTabAreaEnd) {
      _removeZoomToolbarFloatingOverlay();
    }
    if (oldWidget.allowObjectPanel != widget.allowObjectPanel &&
        !widget.allowObjectPanel) {
      setState(() {
        _userWantsObjectDockOpen = false;
        _objectOverlayOpen = false;
        _objectOverlayTriggerFocus = null;
        _objectOverlayPreviousFocus = null;
        _objectPropertyFocusField = null;
        _objectPropertyFocusSheetId = null;
        _objectPropertyFocusObjectKey = null;
        _objectPropertyFocusGeneration += 1;
      });
    }
  }

  void _setLabelSheetZoomPercent(int percent) {
    _controller.commitActiveCellEditing();
    final externalController = widget.zoomController;
    final clamped = percent.clamp(
      externalController?.minPercent ?? labelSheetMinZoomPercent,
      externalController?.maxPercent ?? labelSheetMaxZoomPercent,
    );
    if (externalController != null && externalController.value != clamped) {
      externalController.value = clamped;
    }
    if (_zoomController.text != '$clamped') {
      _zoomController.text = '$clamped';
      _zoomController.selection = TextSelection.collapsed(
        offset: _zoomController.text.length,
      );
    }
    if (_zoomPercent == clamped) {
      _syncExternalZoomController();
      return;
    }
    setState(() {
      _zoomPercent = clamped;
    });
    _controller.setZoomRatio(clamped / 100);
    _syncExternalZoomController();
  }

  void _syncLabelSheetZoomPercent(FortuneWorkbook workbook) {
    final externalController = widget.zoomController;
    if (externalController != null) {
      final percent = externalController.value.clamp(
        externalController.minPercent,
        externalController.maxPercent,
      );
      _zoomPercent = percent;
      if (_zoomController.text != '$percent') {
        _zoomController.text = '$percent';
        _zoomController.selection = TextSelection.collapsed(
          offset: _zoomController.text.length,
        );
      }
      return;
    }
    if (_zoomFocusNode.hasFocus) {
      return;
    }
    final percent = _labelSheetZoomPercentForWorkbook(workbook);
    if (_zoomPercent == percent && _zoomController.text == '$percent') {
      return;
    }
    _zoomPercent = percent;
    if (_zoomController.text != '$percent') {
      _zoomController.text = '$percent';
      _zoomController.selection = TextSelection.collapsed(
        offset: _zoomController.text.length,
      );
    }
    _syncExternalZoomController();
  }

  void _initializeZoomFromExternalController() {
    final externalController = widget.zoomController;
    if (externalController == null) return;
    final percent = externalController.value.clamp(
      externalController.minPercent,
      externalController.maxPercent,
    );
    _zoomPercent = percent;
    _zoomController.text = '$percent';
    _zoomController.selection = TextSelection.collapsed(
      offset: _zoomController.text.length,
    );
  }

  void _syncExternalZoomController() {
    final controller = widget.zoomController;
    if (controller == null || controller.value == _zoomPercent) return;
    controller.value = _zoomPercent;
  }

  int _labelSheetZoomPercentForWorkbook(FortuneWorkbook workbook) {
    final zoomRatio = workbook.activeSheet.zoomRatio <= 0
        ? 1.0
        : workbook.activeSheet.zoomRatio;
    return (zoomRatio * 100).round().clamp(
      labelSheetMinZoomPercent,
      labelSheetMaxZoomPercent,
    );
  }

  void _stepLabelSheetZoom(int deltaPercent) {
    final current = int.tryParse(_zoomController.text) ?? _zoomPercent;
    _setLabelSheetZoomPercent(current + deltaPercent);
  }

  void _commitLabelSheetZoomInput() {
    final value = int.tryParse(_zoomController.text);
    _zoomCommitPendingBlur = true;
    _setLabelSheetZoomPercent(value ?? labelSheetDefaultZoomPercent);
    _zoomFocusNode.unfocus();
  }

  void _handleZoomFocusChanged() {
    if (_zoomFocusNode.hasFocus) {
      _zoomEditOriginalPercent = _zoomPercent;
      _zoomCommitPendingBlur = false;
      return;
    }
    if (_zoomCommitPendingBlur) {
      _zoomCommitPendingBlur = false;
      _zoomEditOriginalPercent = null;
      return;
    }
    _restoreLabelSheetZoomInput();
  }

  KeyEventResult _handleZoomInputKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    _restoreLabelSheetZoomInput();
    node.unfocus();
    return KeyEventResult.handled;
  }

  void _restoreLabelSheetZoomInput() {
    final restored = _zoomEditOriginalPercent ?? _zoomPercent;
    _zoomEditOriginalPercent = null;
    _zoomCommitPendingBlur = false;
    if (_zoomController.text == '$restored') {
      return;
    }
    _zoomController.text = '$restored';
    _zoomController.selection = TextSelection.collapsed(
      offset: _zoomController.text.length,
    );
  }

  void _syncRtfSnackBar(bool visible) {
    if (_rtfSnackBarVisible == visible) {
      return;
    }
    _rtfSnackBarVisible = visible;
    final generation = ++_rtfSnackBarGeneration;
    fortuneSheetDebugLog(
      'rtf snackbar sync visible=$visible generation=$generation '
      'mounted=$mounted labelSizeId=${widget.labelSize?.labelSizeId} '
      'rtfLen=${widget.labelRtf?.length ?? 0} '
      'rtfHash=${widget.labelRtf?.hashCode ?? 0}',
    );
    // messenger 를 addPostFrameCallback 실행 전에 캡처한다.
    // 콜백 실행 시점에 위젯이 파기(dispose)되어 mounted=false 이더라도
    // hide(visible=false) 는 반드시 수행해야 스낵바가 무한 표시되지 않는다.
    final capturedMessenger = ScaffoldMessenger.maybeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (generation != _rtfSnackBarGeneration) {
        fortuneSheetDebugLog(
          'rtf snackbar postFrame stale visible=$visible '
          'generation=$generation current=$_rtfSnackBarGeneration '
          'mounted=$mounted labelSizeId=${widget.labelSize?.labelSizeId}',
        );
        return;
      }
      if (visible) {
        // SHOW: 위젯이 살아 있어야 context 로 showSnackBar 를 호출할 수 있다.
        if (!mounted) {
          fortuneSheetDebugLog(
            'rtf snackbar show skipped unmounted generation=$generation '
            'labelSizeId=${widget.labelSize?.labelSizeId}',
          );
          return;
        }
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger == null) {
          fortuneSheetDebugLog(
            'rtf snackbar show skipped noMessenger generation=$generation '
            'labelSizeId=${widget.labelSize?.labelSizeId}',
          );
          return;
        }
        fortuneSheetDebugLog(
          'rtf snackbar show generation=$generation '
          'labelSizeId=${widget.labelSize?.labelSizeId}',
        );
        messenger.clearSnackBars();
        showSnackBar(
          context,
          'RTF를 변환 중입니다...',
          type: SnackBarType.inProgress,
          duration: const Duration(days: 1),
        );
      } else {
        // HIDE: 위젯이 파기된 후에도 반드시 스낵바를 닫아야 한다.
        // mounted 체크 없이 캡처된 messenger 로 직접 닫는다.
        fortuneSheetDebugLog(
          'rtf snackbar hide generation=$generation '
          'hasMessenger=${capturedMessenger != null} '
          'mounted=$mounted labelSizeId=${widget.labelSize?.labelSizeId}',
        );
        capturedMessenger?.hideCurrentSnackBar();
      }
    });
  }

  void _markRtfImportDirtyIfNeeded(FortuneWorkbook workbook) {
    if (_rtfImportMarkedDirty || _isDirty) {
      return;
    }
    if (!labelSheetLooksLikeRichEditRtf(widget.labelRtf)) {
      return;
    }
    if (!_workbookHasRtfImportSource(workbook)) {
      return;
    }
    _rtfImportMarkedDirty = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isDirty) {
        return;
      }
      setState(() {
        _isDirty = true;
      });
      widget.onDirtyChanged?.call(true);
    });
  }

  bool _workbookHasRtfImportSource(FortuneWorkbook workbook) {
    if (workbook.sheets.isEmpty) {
      return false;
    }
    final activeIndex = workbook.activeSheetIndex.clamp(
      0,
      workbook.sheets.length - 1,
    );
    return workbook.sheets[activeIndex].extraFields['labelRtfImportSource'] ==
        true;
  }

  bool _opsClearSheet(List<FortuneOp> ops) {
    return ops.any((op) => op['op'] == 'clearSheet');
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    setState(() {
      _locale = FortuneSheetLocale.forLocale(
        locales?.isNotEmpty == true
            ? locales!.first
            : WidgetsBinding.instance.platformDispatcher.locale,
      );
    });
  }

  FortuneSheetLocale _localeForPlatform() {
    return FortuneSheetLocale.forLocale(
      WidgetsBinding.instance.platformDispatcher.locale,
    );
  }

  String _labelSheetImportImageTooltip() {
    final languageCode = WidgetsBinding
        .instance
        .platformDispatcher
        .locale
        .languageCode
        .toLowerCase();
    return languageCode == 'ko' ? '라벨 이미지 가져오기' : 'Import label image';
  }

  String _labelSheetPrintTooltip() {
    final languageCode = WidgetsBinding
        .instance
        .platformDispatcher
        .locale
        .languageCode
        .toLowerCase();
    return languageCode == 'ko' ? '인쇄' : 'Print';
  }

  String _labelSheetSaveTooltip() {
    final languageCode = WidgetsBinding
        .instance
        .platformDispatcher
        .locale
        .languageCode
        .toLowerCase();
    return languageCode == 'ko' ? '저장' : 'Save';
  }

  Future<void> _handleImportLabelImage() async {
    await _openLabelImageImportWithInitialImage(null);
  }

  Future<void> _openLabelImageImportWithInitialImage(
    LabelSheetImageImportSelection? initialImage,
  ) async {
    final sheet = _controller.getSheet();
    if (sheet == null) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('활성 라벨 시트를 찾을 수 없습니다.')));
      }
      return;
    }
    final action = await _showLabelImageImportDialog(
      sheet: sheet,
      initialImage: initialImage,
    );
    if (!mounted || action == null) {
      return;
    }
    await _handleLabelImageImportAction(action);
  }

  Future<void> _handleLabelImageImportAction(
    LabelSheetImageImportAction action,
  ) async {
    final draft = action.draft;
    if (draft == null) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('라벨 이미지를 분석할 수 없습니다.')));
      }
      return;
    }
    try {
      final xlsxFile = await labelSheetWriteImageImportXlsxFile(
        draft,
        action.fileName,
      );
      final xlsxName = p.basename(xlsxFile.path);
      final importedWorkbook = await _readImportedLabelWorkbook(
        XFile(
          xlsxFile.path,
          name: xlsxName,
          mimeType:
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ),
      );
      await _applyImportedLabelWorkbook(
        importedWorkbook,
        fileName: xlsxName,
        filePath: xlsxFile.path,
        updateImportDirectory: false,
        successMessage: 'AI 분석 결과를 엑셀로 가져왔습니다: $xlsxName',
      );
    } catch (e, stackTrace) {
      debugLog(
        'label image import xlsx auto import failed: '
        'name=${action.fileName} error=$e\n$stackTrace',
        skipFrames: 1,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('AI 분석 결과를 엑셀로 가져올 수 없습니다.')),
      );
    }
  }

  void _handlePrint() {
    if (!_controller.finalizeActiveObjectPropertyDraft()) return;
    unawaited(_openPrintSettingsDialog());
  }

  Future<void> _openPrintSettingsDialog() async {
    fortuneSheetDebugLog('label sheet print toolbar click');
    if (_printSettingsDialogOpen) {
      return;
    }
    await _notifyBeforeSheetDialog();
    if (!mounted) {
      return;
    }
    final preferredPrintSettings =
        await LabelPrinterPreferences.loadPreferredPrintSettings(
          listPrinters: widget.printerListProvider,
        );
    if (!mounted) {
      return;
    }
    _applyPrintSettingsPreference(preferredPrintSettings);
    setState(() {
      _printSettingsDialogOpen = true;
    });
    fortuneSheetDebugLog('label sheet print dialog route show');
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            _printSettingsDialogContext = dialogContext;
            _rebuildPrintSettingsDialog = () => setDialogState(() {});
            return _buildPrintSettingsDialog();
          },
        );
      },
    );
    _printSettingsDialogContext = null;
    _rebuildPrintSettingsDialog = null;
    _pendingPrintDriverModes.clear();
    if (mounted && _printSettingsDialogOpen) {
      setState(() {
        _printSettingsDialogOpen = false;
      });
      widget.onSheetDialogClosed?.call();
    }
  }

  void _applyPrintSettingsPreference(
    LabelSheetPreferredPrintSettings? settings,
  ) {
    _printLeftMarginController.text = settings?.leftMargin ?? '0.0';
    _printRightMarginController.text = settings?.rightMargin ?? '0.0';
    _printTopMarginController.text = settings?.topMargin ?? '0.0';
    _printLeftPushController.text = settings?.leftPush ?? '0.0';
    _printTopPushController.text = settings?.topPush ?? '0.0';
    _printExtraAreaController.text = settings?.extraArea ?? '0.0';
    _printWidthAppendController.text = settings?.widthAppend ?? '0.0';
    _printCopiesController.text = '1';
    _printAutoSpacing = settings?.autoSpacing ?? 'none';
    _printOrientation = settings?.orientation ?? 'horizontal';
    _printSelectedPrinterName = settings?.printerName ?? '';
    _printPdfSingleFile = settings?.pdfSingleFile ?? true;
  }

  LabelSheetPreferredPrintSettings? _currentPrintSettingsPreference() {
    final printerName = _printSelectedPrinterName.trim();
    if (parseLabelPrintSettingsSnapshot(
      printerName: printerName,
      leftMargin: _printLeftMarginController.text,
      rightMargin: _printRightMarginController.text,
      topMargin: _printTopMarginController.text,
      leftPush: _printLeftPushController.text,
      topPush: _printTopPushController.text,
      lineSpacing: _printAutoSpacing == 'none' ? '0' : _printAutoSpacing,
      extraArea: _printExtraAreaController.text,
      widthAppend: _printWidthAppendController.text,
      orientation: _printOrientation,
      pdfSingleFile: _printPdfSingleFile,
    ) == null) {
      return null;
    }
    return LabelSheetPreferredPrintSettings(
      printerName: printerName,
      leftMargin: _printLeftMarginController.text,
      rightMargin: _printRightMarginController.text,
      topMargin: _printTopMarginController.text,
      leftPush: _printLeftPushController.text,
      topPush: _printTopPushController.text,
      autoSpacing: _printAutoSpacing,
      extraArea: _printExtraAreaController.text,
      widthAppend: _printWidthAppendController.text,
      orientation: _printOrientation,
      pdfSingleFile: _printPdfSingleFile,
    );
  }

  Future<void> _handleApplyPrintSettings() async {
    if (_printDriverSettingsBusy) return;
    final settings = _currentPrintSettingsPreference();
    if (settings == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('프린터 및 출력 설정의 입력값을 확인해 주세요.')),
      );
      return;
    }
    if (!await _savePendingPrintDriverMode()) return;
    await LabelPrinterPreferences.savePreferredPrintSettings(settings);
  }

  Future<bool> _savePendingPrintDriverMode() async {
    final name = _printSelectedPrinterName;
    final mode = _pendingPrintDriverModes[name];
    if (mode == null) return true;
    try {
      await PrinterDriverSettingsStore.save(name, mode);
      _pendingPrintDriverModes.remove(name);
      return true;
    } catch (error) {
      debugLog('appPrinterSettings save failed: $error');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      return false;
    }
  }

  Future<void> _handleIssuePrintSettings() async {
    if (_printDriverSettingsBusy) return;
    final printer = await _selectedPrintSettingsPrinter();
    if (!mounted) {
      return;
    }
    if (printer == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('발행할 프린터를 선택하세요.')));
      return;
    }
    final sheet = _controller.getSheet();
    final sheetSettings = _controller.settingsSnapshot;
    final physicalSize = sheet == null
        ? null
        : fortuneSheetGridClientPhysicalSize(sheet);
    if (sheet == null || sheetSettings == null || physicalSize == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('라벨 출력 영역을 찾을 수 없습니다.')));
      return;
    }

    late final LabelSheetPrintOptions options;
    try {
      options = _currentPrintOptions();
    } on FormatException catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
      return;
    }
    if (!await _savePendingPrintDriverMode()) return;
    final dpi = await _printDpiForPrinter(printer);
    final metrics = LabelSheetPrintPageMetrics(
      labelWidthMm: physicalSize.widthMm,
      labelHeightMm: physicalSize.heightMm,
      dpi: dpi,
    );
    late final FortuneSheet outputSheet;
    try {
      outputSheet = labelSheetWithOutputFormatting(
        sheet: sheet,
        settings: sheetSettings,
        metrics: metrics,
        options: options,
        lineSpacingPercent: options.autoSpacingPercent,
      );
    } on FormatException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message)),
        );
      }
      return;
    }
    final profile = detectPrinterProfile(printer);
    final rawPortName = Platform.isWindows
        ? await RawPrinterWin32.queryPrinterPortName(printer)
        : null;
    final filePort = RawPrinterWin32.isFilePortName(rawPortName);
    final backend = resolveLabelPrintBackend(
      profile: profile,
      portName: rawPortName,
    );
    final renderDpi = labelPrintRenderDpi(
      backend: backend,
      printerDpi: dpi,
    );
    debugLog(
      'labelSheetPrint start printer=${printer.name} profile=$profile '
      'port=$rawPortName backend=${backend.name} printerDpi=$dpi '
      'renderDpi=$renderDpi labelMm=${metrics.labelWidthMm}x${metrics.labelHeightMm} '
      'orientation=${options.orientation.name}',
    );
    if (filePort && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('파일 포트 프린터는 일반 인쇄로 전환합니다.')));
    }
    if (!mounted) return;
    final windowsCapture = backend == LabelPrintBackend.windowsDriver
        ? await _captureWindowsDriver(
            metrics: metrics,
            options: options,
            lineSpacingPercent: options.autoSpacingPercent,
          )
        : null;
    final ezplCapture = backend == LabelPrintBackend.ezplRaw
        ? await _captureEzpl(
            metrics: metrics,
            options: options,
            lineSpacingPercent: options.autoSpacingPercent,
          )
        : null;
    final capture = backend == LabelPrintBackend.pdf ||
        backend == LabelPrintBackend.ezplBandCoolingRows
        ? await _controller.captureRangeAsPng(
            labelSheetPrintRange(outputSheet, physicalSize),
            pixelRatio: renderDpi / fortuneSheetLogicalPixelsPerInch,
            includeGridLines: false,
            includeCellBorders: true,
            includeRulerGuides: false,
            includeLabelAreaBoundary: false,
            sheetOverride: outputSheet,
            logicalClipSize: physicalSize.logicalSize,
            padToLogicalClipSize: options.leftMarginMm > 0 ||
                options.rightMarginMm > 0 || options.topMarginMm > 0,
            normalizeZoom: true,
          )
        : null;
    if (!mounted) {
      return;
    }
    if (capture == null && windowsCapture == null && ezplCapture == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('라벨 이미지를 생성할 수 없습니다.')));
      return;
    }

    debugLog(
      'labelSheetPrint capture backend=${backend.name} '
      'previewZoom=${sheet.zoomRatio} captureZoom=${capture?.sheet.zoomRatio} '
      'captureVersion=print-zoom-normalized-v1 '
      'pixel=${windowsCapture != null ? '${windowsCapture.pixelWidth}x${windowsCapture.pixelHeight}' : ezplCapture != null ? '${ezplCapture.pixelWidth}x${ezplCapture.pixelHeight}' : '${capture!.pixelSize.width}x${capture.pixelSize.height}'} '
      'pngBytes=${windowsCapture?.pngBytes.length ?? ezplCapture?.pngBytes.length ?? capture!.pngBytes.length}',
    );

    if (ezplCapture != null) {
      final preparation = ezplCapture.preparation;
      final textDescriptors = preparation.descriptors
          .where(
            (descriptor) =>
                descriptor.kind == FortuneNativeCandidateKind.cellText,
          )
          .toList(growable: false);
      final approvedTextTokens = textDescriptors
          .map((descriptor) => descriptor.candidateToken)
          .toSet();
      final inverseTextDescriptors = textDescriptors
          .where((descriptor) => descriptor.inverse)
          .length;
      final textCandidates = preparation.plan.candidates
          .where(
            (candidate) =>
                candidate.kind == FortuneNativeCandidateKind.cellText,
          )
          .length;
      debugLog(
        'labelSheetPrint ezpl fonts=AT:UTF8 '
        'renderedTextCells=${preparation.renderedTextCells} '
        'dynamicTextMaterialized=${preparation.dynamicTextMaterialized} '
        'textCandidateTokens=$textCandidates '
        'approvedTextTokens=${approvedTextTokens.length} '
        'textDescriptors=${textDescriptors.length} '
        'atTextDescriptors=${textDescriptors.length} '
        'inverseTextDescriptors=$inverseTextDescriptors '
        'fallbackTextTokens=${textCandidates - approvedTextTokens.length} '
        'characters=${textDescriptors.fold<int>(0, (sum, item) => sum + item.textCharacters)} '
        'lines=${textDescriptors.fold<int>(0, (sum, item) => sum + item.lineCount)} '
        'fontDots=${textDescriptors.map((item) => item.fontHeightDots).whereType<int>().toList()} '
        'candidateExclusions=${preparation.textCandidateExclusionCounts} '
        'preflightRejections=${preparation.textRejectionCounts}',
      );
      for (final descriptor in textDescriptors) {
        debugLog(
          'labelSheetPrint ezplText token=${descriptor.candidateToken} '
          'font=AT encoding=UTF8 inverse=${descriptor.inverse} '
          'chars=${descriptor.textCharacters} '
          'lines=${descriptor.lineCount} fontHeightDots=${descriptor.fontHeightDots} '
          'lineBounds=${descriptor.textLineFootprints}',
        );
      }
      final rawBytes = await buildLabelSheetPlannedEzplBytes(
        filteredPngBytes: ezplCapture.pngBytes,
        metrics: ezplCapture.metrics,
        options: options,
        plan: preparation.plan,
        descriptors: preparation.descriptors,
        onDiagnostics: (diagnostics) =>
            debugLog('labelSheetPrint ezplQuality $diagnostics'),
      );
      debugLog(
        'labelSheetPrint ezplPayload bytes=${rawBytes.length} '
        'fallbackPngBytes=${ezplCapture.pngBytes.length} '
        'nativeDescriptors=${preparation.descriptors.length}',
      );
      final result = await RawPrinterWin32.sendRaw(printer, rawBytes);
      debugLog('labelSheetPrint rawDispatch ${result.diagnostics}');
      return;
    }

    if (backend == LabelPrintBackend.ezplBandCoolingRows) {
      final rawBytes = await buildLabelSheetBandCoolingRowsEzplBytes(
        pngBytes: capture!.pngBytes,
        metrics: metrics,
        options: options,
        onDiagnostics: (diagnostics) =>
            debugLog('labelSheetPrint bandCoolingRowsQuality $diagnostics'),
      );
      debugLog(
        'labelSheetPrint bandCoolingRowsPayload bytes=${rawBytes.length} '
        'pngBytes=${capture.pngBytes.length}',
      );
      final result = await RawPrinterWin32.sendRaw(printer, rawBytes);
      debugLog(
        'labelSheetPrint bandCoolingRowsDispatch ${result.diagnostics}',
      );
      return;
    }

    final driverPage = backend == LabelPrintBackend.windowsDriver
        ? prepareLabelSheetWindowsDriverPage(
        pngBytes: windowsCapture!.pngBytes,
        metrics: windowsCapture.metrics,
            options: options,
          )
        : null;
    if (driverPage != null) {
      debugLog(
        'labelSheetPrint gdiPage=${driverPage.width}x${driverPage.height} '
        'bgraBytes=${driverPage.bgraBytes.length} '
        'ink=${driverPage.inkPixels}/${driverPage.totalPixels} '
        'inkPercent=${driverPage.inkPercent.toStringAsFixed(2)} '
        'gray=${driverPage.antialiasPixels}/${driverPage.totalPixels} '
        'grayPercent=${driverPage.antialiasPercent.toStringAsFixed(2)} '
        'nonWhite=${driverPage.nonWhitePixels}/${driverPage.totalPixels} '
        'white=${driverPage.totalPixels - driverPage.nonWhitePixels} '
        'rasterInput=${driverPage.inputWidth}x${driverPage.inputHeight} '
        'rasterMapping=${driverPage.rasterMapping} '
        'toneMode=driverMonochrome '
        'coverageInk=${driverPage.coverageInkEquivalent.toStringAsFixed(2)} '
        'isolatedInk=${driverPage.isolatedInkPixels} '
        'luminanceBins=${driverPage.luminanceHistogram}',
      );
      final result = await WindowsBitmapPrinter.print(
        printer: printer,
        portName: rawPortName,
        documentName: 'ITSnG_Label_${DateTime.now().millisecondsSinceEpoch}',
        bgraBytes: driverPage.bgraBytes,
        sourceWidth: driverPage.width,
        sourceHeight: driverPage.height,
        pageWidthMm: metrics.pageWidthMm(options),
        pageHeightMm: metrics.pageHeightMm(options),
        copies: options.copies,
        widthAppendMm: options.widthAppendMm,
        legacyPrinterType: profile.legacyType,
        textDescriptors: windowsCapture!.textDescriptors,
      );
      debugLog('labelSheetPrint gdiDispatch ${result.diagnostics}');
      return;
    }
    final pdfBytes = await buildLabelSheetPdfBytes(
      pngBytes: capture!.pngBytes,
      metrics: metrics,
      options: options,
    );
    debugLog('labelSheetPrint pdf bytes=${pdfBytes.length}');
    if (!mounted) {
      return;
    }
    final accepted = await Printing.directPrintPdf(
      printer: printer,
      name: 'ITSnG_Label_${DateTime.now().millisecondsSinceEpoch}',
      format: PdfPageFormat(
        metrics.pageWidthMm(options) * PdfPageFormat.mm,
        metrics.pageHeightMm(options) * PdfPageFormat.mm,
        marginAll: 0,
      ),
      dynamicLayout: false,
      onLayout: (_) async => pdfBytes,
    );
    debugLog('labelSheetPrint dispatch accepted=$accepted backend=${backend.name}');
    if (!accepted) {
      throw StateError('프린터가 인쇄 요청을 접수하지 않았습니다.');
    }
  }

  FortuneSheet? _outputCaptureSourceSheet() {
    final current = _controller.getSheet();
    final source = widget.outputCaptureSourceWorkbook?.activeSheet;
    if (source == null) return current;
    if (fortuneSheetGridClientPhysicalSize(source) != null) return source;
    final size = current == null
        ? null
        : fortuneSheetGridClientPhysicalSize(current);
    if (size == null) return source;
    return source.copyWith(extraFields: {
      ...source.extraFields,
      fortuneSheetGridClientWidthMmKey: size.widthMm,
      fortuneSheetGridClientHeightMmKey: size.heightMm,
    });
  }

  Future<LabelSheetOutputCapture?> _captureOutput({
    required double dpi,
    required int? lineSpacingPercent,
    LabelSheetPrintOptions? options,
  }) async {
    if (!_controller.finalizeActiveObjectPropertyDraft()) return null;
    final source = widget.outputCaptureSourceWorkbook;
    final sheet = _outputCaptureSourceSheet();
    final settings = source?.settings ?? _controller.settingsSnapshot;
    final physicalSize = sheet == null
        ? null
        : fortuneSheetGridClientPhysicalSize(sheet);
    if (sheet == null || settings == null || physicalSize == null) return null;
    final printOptions = options ?? widget.outputPrintOptions;
    final outputSheet = printOptions == null
        ? labelSheetWithOutputLineSpacing(
            sheet: sheet,
            settings: settings,
            percent: lineSpacingPercent,
          )
        : labelSheetWithOutputFormatting(
            sheet: sheet,
            settings: settings,
            metrics: LabelSheetPrintPageMetrics(
              labelWidthMm: physicalSize.widthMm.round(),
              labelHeightMm: physicalSize.heightMm.round(),
              dpi: dpi,
            ),
            options: printOptions,
            lineSpacingPercent: lineSpacingPercent,
          );
    final range = labelSheetPrintRange(outputSheet, physicalSize);
    RegressionDebugLog.event('labelSheetOutputCapture', 'started', fields: {
      'sheetId': sheet.id,
      'previewZoom': sheet.zoomRatio,
      'widthMm': physicalSize.widthMm,
      'heightMm': physicalSize.heightMm,
      'dpi': dpi,
      'lineSpacingPercent': lineSpacingPercent,
      'capture': 'print-zoom-normalized-v1',
    });
    final capture = await _controller.captureRangeAsPng(
      range,
      pixelRatio: dpi / fortuneSheetLogicalPixelsPerInch,
      includeGridLines: false,
      includeCellBorders: true,
      includeRulerGuides: false,
      includeLabelAreaBoundary: false,
      sheetOverride: outputSheet,
      logicalClipSize: physicalSize.logicalSize,
      padToLogicalClipSize: printOptions != null &&
          (printOptions.leftMarginMm > 0 ||
              printOptions.rightMarginMm > 0 || printOptions.topMarginMm > 0),
      normalizeZoom: true,
    );
    if (capture == null) {
      RegressionDebugLog.event('labelSheetOutputCapture', 'failed', fields: {
        'sheetId': sheet.id,
        'capture': 'print-zoom-normalized-v1',
      });
      return null;
    }
    RegressionDebugLog.event('labelSheetOutputCapture', 'completed', fields: {
      'sheetId': sheet.id,
      'previewZoom': sheet.zoomRatio,
      'captureZoom': capture.sheet.zoomRatio,
      'logicalWidth': capture.logicalSize.width,
      'logicalHeight': capture.logicalSize.height,
      'pixelWidth': capture.pixelSize.width,
      'pixelHeight': capture.pixelSize.height,
      'capture': 'print-zoom-normalized-v1',
    });
    return LabelSheetOutputCapture(
      pngBytes: capture.pngBytes,
      sheet: capture.sheet,
      range: capture.range,
      sourceWidthMm: fortuneLogicalPixelsToMillimeters(
        capture.logicalSize.width,
      ),
      sourceHeightMm: fortuneLogicalPixelsToMillimeters(
        capture.logicalSize.height,
      ),
      pixelWidth: capture.pixelSize.width.round(),
      pixelHeight: capture.pixelSize.height.round(),
    );
  }

  Future<LabelSheetWindowsDriverCapture?> _captureWindowsDriver({
    required LabelSheetPrintPageMetrics metrics,
    required LabelSheetPrintOptions options,
    required int? lineSpacingPercent,
  }) async {
    if (!_controller.finalizeActiveObjectPropertyDraft()) return null;
    final source = widget.outputCaptureSourceWorkbook;
    final sheet = _outputCaptureSourceSheet();
    final settings = source?.settings ?? _controller.settingsSnapshot;
    final physicalSize = sheet == null
        ? null
        : fortuneSheetGridClientPhysicalSize(sheet);
    if (sheet == null || settings == null || physicalSize == null) return null;
    RegressionDebugLog.event('labelSheetHybridCapture', 'started', fields: {
      'backend': 'windowsDriver',
      'lineSpacingPercent': lineSpacingPercent,
      'sheetId': sheet.id,
      'rows': sheet.rowCount ?? settings.row,
      'columns': sheet.columnCount ?? settings.column,
      'previewZoom': sheet.zoomRatio,
      'physicalMm': '${physicalSize.widthMm}x${physicalSize.heightMm}',
      'boundsVersion': 'print-range-bounds-v1',
    });
    final preparation = prepareLabelSheetWindowsHybridPrint(
      sheet: sheet,
      settings: settings,
      physicalSize: physicalSize,
      metrics: metrics,
      options: options,
      lineSpacingPercent: lineSpacingPercent,
    );
    RegressionDebugLog.event('labelSheetHybridCapture', 'prepared', fields: {
      'backend': 'windowsDriver',
      'rowEnd': preparation.geometry.range.rowEnd,
      'columnEnd': preparation.geometry.range.columnEnd,
      'printZoom': preparation.plan.sheet.zoomRatio,
      'logicalBounds': preparation.geometry.transform.sourceLogicalBounds,
      'boundsVersion': 'print-range-bounds-v1',
    });
    final capture = await _controller.captureHybridPlanAsPng(
      preparation.plan,
      pixelRatio:
          preparation.geometry.metrics.dpi /
          fortuneSheetLogicalPixelsPerInch,
      includeCellBorders: true,
    );
    if (capture == null) return null;
    return LabelSheetWindowsDriverCapture(
      pngBytes: capture.pngBytes,
      sheet: capture.sheet,
      range: capture.range,
      metrics: preparation.geometry.metrics,
      plan: preparation.plan,
      textDescriptors: preparation.descriptors,
      borderDescriptors: preparation.borderDescriptors,
      pixelWidth: capture.pixelSize.width.round(),
      pixelHeight: capture.pixelSize.height.round(),
    );
  }

  Future<LabelSheetEzplCapture?> _captureEzpl({
    required LabelSheetPrintPageMetrics metrics,
    required LabelSheetPrintOptions options,
    required int? lineSpacingPercent,
  }) async {
    if (!_controller.finalizeActiveObjectPropertyDraft()) return null;
    final source = widget.outputCaptureSourceWorkbook;
    final sheet = _outputCaptureSourceSheet();
    final settings = source?.settings ?? _controller.settingsSnapshot;
    final physicalSize = sheet == null
        ? null
        : fortuneSheetGridClientPhysicalSize(sheet);
    if (sheet == null || settings == null || physicalSize == null) return null;
    RegressionDebugLog.event('labelSheetHybridCapture', 'started', fields: {
      'backend': 'ezplRaw',
      'lineSpacingPercent': lineSpacingPercent,
      'sheetId': sheet.id,
      'rows': sheet.rowCount ?? settings.row,
      'columns': sheet.columnCount ?? settings.column,
      'previewZoom': sheet.zoomRatio,
      'physicalMm': '${physicalSize.widthMm}x${physicalSize.heightMm}',
      'boundsVersion': 'print-range-bounds-v1',
    });
    final preparation = prepareLabelSheetEzplPrint(
      sheet: sheet,
      settings: settings,
      physicalSize: physicalSize,
      metrics: metrics,
      options: options,
      lineSpacingPercent: lineSpacingPercent,
    );
    RegressionDebugLog.event('labelSheetHybridCapture', 'prepared', fields: {
      'backend': 'ezplRaw',
      'rowEnd': preparation.geometry.range.rowEnd,
      'columnEnd': preparation.geometry.range.columnEnd,
      'printZoom': preparation.plan.sheet.zoomRatio,
      'logicalBounds': preparation.geometry.transform.sourceLogicalBounds,
      'boundsVersion': 'print-range-bounds-v1',
    });
    final capture = await _controller.captureHybridPlanAsPng(
      preparation.plan,
      pixelRatio:
          preparation.geometry.metrics.dpi * 2 /
          fortuneSheetLogicalPixelsPerInch,
      includeCellBorders: true,
    );
    if (capture == null) return null;
    return LabelSheetEzplCapture(
      pngBytes: capture.pngBytes,
      sheet: capture.sheet,
      metrics: preparation.geometry.metrics,
      preparation: preparation,
      pixelWidth: capture.pixelSize.width.round(),
      pixelHeight: capture.pixelSize.height.round(),
    );
  }

  Future<Printer?> _selectedPrintSettingsPrinter() async {
    final selectedName = _printSelectedPrinterName.trim();
    if (selectedName.isEmpty) {
      return null;
    }
    final printers =
        await (widget.printerListProvider ?? Printing.listPrinters)();
    final normalizedSelected = selectedName.toLowerCase();
    for (final printer in printers) {
      if (printer.name.trim().toLowerCase() == normalizedSelected) {
        return printer;
      }
    }
    return null;
  }

  Future<double> _printDpiForPrinter(Printer printer) async {
    final profile = detectPrinterProfile(printer);
    if (Platform.isWindows) {
      final dpi = await RawPrinterWin32.queryPrinterDpi(printer);
      return resolveLabelPrinterDpi(profile: profile, deviceDpi: dpi);
    }
    return resolveLabelPrinterDpi(profile: profile);
  }

  LabelSheetPrintOptions _currentPrintOptions() {
    if (_currentPrintSettingsPreference() == null) {
      throw const FormatException('프린터 및 출력 설정의 입력값을 확인해 주세요.');
    }
    return labelSheetPrintOptionsFromInput(
      copies: _printCopiesController.text,
      leftMarginMm: _printLeftMarginController.text,
      rightMarginMm: _printRightMarginController.text,
      topMarginMm: _printTopMarginController.text,
      leftPushMm: _printLeftPushController.text,
      topPushMm: _printTopPushController.text,
      extraAreaMm: _printExtraAreaController.text,
      widthAppendMm: _printWidthAppendController.text,
      autoSpacing: _printAutoSpacing,
      orientation: _printOrientation,
    );
  }

  void _closePrintSettingsDialog() {
    if (_printDriverSettingsBusy) return;
    if (!_printSettingsDialogOpen) {
      return;
    }
    fortuneSheetDebugLog('label sheet print dialog close');
    _pendingPrintDriverModes.clear();
    setState(() {
      _printSettingsDialogOpen = false;
    });
    final dialogContext = _printSettingsDialogContext;
    if (dialogContext != null) {
      Navigator.of(dialogContext, rootNavigator: true).pop();
    }
    widget.onSheetDialogClosed?.call();
  }

  Future<void> _notifyBeforeSheetDialog() async {
    _controller.clearHoverState();
    final callback = widget.onBeforeSheetDialog;
    if (callback != null) {
      await Future<void>.sync(callback);
    }
  }

  void _handleFortuneDialogVisibilityChanged(bool open) {
    if (open) {
      unawaited(_notifyBeforeSheetDialog());
      return;
    }
    widget.onSheetDialogClosed?.call();
  }

  Future<void> _handleDriverSettings() async {
    if (_printDriverSettingsBusy) return;
    setState(() => _printDriverSettingsBusy = true);
    _rebuildPrintSettingsDialog?.call();
    try {
      final name = _printSelectedPrinterName;
      final mode = await showPrinterDriverSettingsDialog(
        context: context, printerName: name, orientation: _printOrientation,
        pendingMode: _pendingPrintDriverModes[name],
      );
      if (mode != null) _pendingPrintDriverModes[name] = mode;
    } catch (error) {
      debugLog('printerPreferences UI failed: $error');
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('드라이버 설정을 열거나 저장하지 못했습니다.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _printDriverSettingsBusy = false);
        _rebuildPrintSettingsDialog?.call();
      }
    }
  }

  Future<void> _handleSelectPrinter() async {
    final printerName = Platform.isWindows
        ? await RawPrinterWin32.showPrinterSetupDialog(
            initialPrinterName: _printSelectedPrinterName,
          )
        : (await Printing.pickPrinter(context: context, title: '프린터 선택'))?.name;
    if (!mounted || printerName == null || printerName.isEmpty) {
      return;
    }
    setState(() {
      _printSelectedPrinterName = printerName;
    });
    _rebuildPrintSettingsDialog?.call();
  }

  Future<void> _handleSave() async {
    if (_labelSheetSaveInProgress) return;
    fortuneSheetDebugLog('label sheet save toolbar click');
    if (!_controller.finalizeActiveObjectPropertyDraft()) return;
    final callback = widget.onSave;
    if (callback == null) {
      return;
    }
    final payload = labelSheetBuildSavePayload(
      _currentWorkbookForLabelFile(),
      fallbackPhysicalSize: _gridClientSize,
    );
    _labelSheetSaveInProgress = true;
    try {
      final result = await Future<LabelSheetSaveResult>.sync(
        () => callback(
          payload.widthMm,
          payload.heightMm,
          payload.encodedWorkbook,
        ),
      );
      if (result != LabelSheetSaveResult.applied) {
        return;
      }
    } catch (e) {
      fortuneSheetDebugLog('label sheet save failed: $e');
      return;
    } finally {
      _labelSheetSaveInProgress = false;
    }
    if (mounted) {
      setState(() {
        _isDirty = false;
      });
      widget.onDirtyChanged?.call(false);
    }
  }

  FortuneWorkbook _currentWorkbookForLabelFile() {
    final sheets = _controller.getAllSheets();
    return sheets == null
        ? _latestWorkbook
        : _latestWorkbook.copyWith(sheets: sheets);
  }

  Set<String> _labelFileContextMenuDisabledItems() {
    final hasSaveContent =
        labelSheetWorkbookHasSaveContent(_currentWorkbookForLabelFile());
    return {
      if (!hasSaveContent) fortuneContextExportLabelFileCommand,
      if (_commonLabelImportBlockReason(hasSaveContent) != null)
        fortuneContextLoadCommonLabelCommand,
    };
  }

  String? _commonLabelImportBlockReason(bool hasSheetContent) {
    if (_labelSheetSaveInProgress ||
        _controller.projectedCanonicalChange ||
        _controller.barcodePropertyRenderPending ||
        _nutritionTableInsertBusy) {
      return '진행 중인 작업을 완료한 뒤 공용 라벨을 불러오세요.';
    }
    if (!widget.canEditObjects) return '편집 권한이 없습니다.';
    if (widget.onLoadCommonLabel == null ||
        hasSheetContent ||
        (widget.labelSize?.labelSizeCommon?.rtf.trim().isNotEmpty ?? false)) {
      return '양식과 키워드가 없는 라벨에만 공용 라벨을 불러올 수 있습니다.';
    }
    return null;
  }

  Future<void> _handleLoadCommonLabel() async {
    final reason = _commonLabelImportBlockReason(
      labelSheetWorkbookHasSaveContent(_currentWorkbookForLabelFile()),
    );
    if (reason != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(reason)),
      );
      return;
    }
    await widget.onLoadCommonLabel!();
  }

  Future<void> _handleExportLabelFile() async {
    fortuneSheetDebugLog('label sheet export label file context click');
    if (!_controller.finalizeActiveObjectPropertyDraft()) return;
    if (!labelSheetWorkbookHasSaveContent(_currentWorkbookForLabelFile())) {
      return;
    }
    const labelFileGroup = XTypeGroup(
      label: 'Label Manager Sheet',
      extensions: <String>['lms'],
      mimeTypes: <String>['application/octet-stream'],
    );
    final initialDirectory = await loadLabelSheetFileDirectory();
    final suggestedName = _suggestedLabelFileName();
    final location = await getSaveLocation(
      acceptedTypeGroups: const <XTypeGroup>[labelFileGroup],
      suggestedName: suggestedName,
        initialDirectory: initialDirectory,
    );
    if (location == null) {
      return;
    }
    final path = await labelSheetWriteWorkbookFile(
      path: location.path,
      workbook: _currentWorkbookForLabelFile(),
    );
    await saveLabelSheetFileDirectoryForPath(path);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('라벨 파일을 내보냈습니다: ${p.basename(path)}')),
    );
  }

  Future<void> _handleInsertNutritionTable() async {
    if (_nutritionTableInsertBusy) return;
    final sheet = _controller.getSheet();
    final selected = _controller.getFlattenRange();
    if (sheet == null || selected == null || selected.isEmpty ||
        _controller.settingsSnapshot?.allowEdit != true) {
      return;
    }
    if (!_controller.finalizeActiveObjectPropertyDraft()) return;
    _controller.commitActiveCellEditing();
    final origin = selected.first;
    _nutritionTableInsertBusy = true;
    final dialogController = NutritionBoxDialogController();
    final started = DateTime.now();
    RegressionDebugLog.event('nutritionTableInsert', 'selectionOpened', fields: {
      'sheetId': sheet.id, 'row': origin.row, 'column': origin.column,
      'rowsBefore': sheet.rowCount, 'columnsBefore': sheet.columnCount,
      'insertion': 'sheet-range-v1',
    });
    try {
      await _notifyBeforeSheetDialog();
      if (!mounted) return;
      final box = await showBlockingModelessOverlayDialog<NutritionBox>(
        context: context,
        builder: (_, close) {
          _closeNutritionBoxSelector = () => close(null);
          return BlockingModelessDialogFrame(
            title: '영양성분표 삽입', width: 1100, height: 760,
            onClose: () => close(null),
            child: NutritionBoxDialogContent(
              controller: dialogController,
              onCommitOutcomeUnknown: () => close(null),
              onSelected: close,
              loadBoxes: widget.nutritionBoxListLoader ?? NutritionBoxDAO.selectAll,
            ),
          );
        },
      );
      _closeNutritionBoxSelector = null;
      if (!mounted) return;
      if (box == null) {
        RegressionDebugLog.event('nutritionTableInsert', 'selectionCancelled');
        return;
      }
      RegressionDebugLog.event('nutritionTableInsert', 'templateSelected', fields: {
        'boxId': box.id, 'name': box.name, 'widthMm': box.width,
        'sourceLength': box.rtf.length,
      });
      final source = await nutritionBoxWorkbookFromData(box.rtf, widthMm: box.width);
      if (!mounted) return;
      final prepare = widget.onPrepareNutritionTableInsert;
      if (prepare != null) {
        final progress = OverlayEntry(
          builder: (_) => const BlockingModelessDialog(
            child: AlertDialog(
              content: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(width: 20),
                  Text('영양성분 항목을 등록 중입니다...'),
                ],
              ),
            ),
          ),
        );
        Overlay.of(context).insert(progress);
        try {
          await prepare(box);
        } finally {
          progress.remove();
          progress.dispose();
        }
        if (!mounted) return;
      }
      if (!_controller.insertSheetContent(source.activeSheet, origin: origin, id: sheet.id)) {
        throw StateError('선택한 셀에 영양성분표를 삽입할 수 없습니다.');
      }
      final inserted = _controller.getSheet(id: sheet.id);
      RegressionDebugLog.event('nutritionTableInsert', 'completed', fields: {
        'boxId': box.id, 'sheetId': sheet.id,
        'row': origin.row, 'column': origin.column,
        'rowsAfter': inserted?.rowCount, 'columnsAfter': inserted?.columnCount,
        'sourceCells': source.activeSheet.cells.length,
        'elapsedMs': DateTime.now().difference(started).inMilliseconds,
      });
    } catch (error) {
      RegressionDebugLog.event('nutritionTableInsert', 'failed', fields: {
        'sheetId': sheet.id, 'row': origin.row, 'column': origin.column,
        'error': error, 'elapsedMs': DateTime.now().difference(started).inMilliseconds,
      });
      if (mounted) {
        await showBlockingModelessOverlayDialog<void>(
          context: context,
          builder: (_, close) => AlertDialog(
            title: const Text('영양성분표 삽입 실패'),
            content: Text('$error'),
            actions: [TextButton(onPressed: () => close(null), child: const Text('확인'))],
          ),
        );
      }
    } finally {
      _closeNutritionBoxSelector = null;
      dialogController.dispose();
      _nutritionTableInsertBusy = false;
      if (mounted) {
        widget.onSheetDialogClosed?.call();
        _controller.focusCanvas();
      }
    }
  }

  Future<void> _handleImportLabelFile() async {
    fortuneSheetDebugLog('label sheet import label file context click');
    if (!_controller.finalizeActiveObjectPropertyDraft()) return;
    debugLog('label sheet import picker open', skipFrames: 1);
    const labelFileGroup = XTypeGroup(
      label: 'Label Manager Sheet / Excel Workbook',
      extensions: <String>['lms', 'xlsx'],
      mimeTypes: <String>['application/octet-stream'],
    );
    final initialDirectory = await loadLabelSheetFileDirectory();
    final file = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[labelFileGroup],
        initialDirectory: initialDirectory,
    );
    if (file == null) {
      debugLog('label sheet import picker canceled', skipFrames: 1);
      return;
    }
    debugLog(
      'label sheet import file selected '
      'name=${file.name} path=${file.path} '
      'pathExt=${p.extension(file.path)} nameExt=${p.extension(file.name)}',
      skipFrames: 1,
    );
    await _importLabelFileFromXFile(file);
  }

  Future<void> _importLabelFileFromXFile(
    XFile file, {
    bool updateImportDirectory = true,
    String? successMessage,
  }) async {
    FortuneWorkbook importedWorkbook;
    try {
      importedWorkbook = await _readImportedLabelWorkbook(file);
    } catch (e, stackTrace) {
      debugLog(
        'label sheet import label file failed: '
        'name=${file.name} path=${file.path} error=$e\n$stackTrace',
        skipFrames: 1,
      );
      fortuneSheetDebugLog(
        'label sheet import label file failed: '
        'name=${file.name} path=${file.path} error=$e\n$stackTrace',
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('라벨 파일을 읽을 수 없습니다.')));
      return;
    }
    await _applyImportedLabelWorkbook(
      importedWorkbook,
      fileName: file.name,
      filePath: file.path,
      updateImportDirectory: updateImportDirectory,
      successMessage: successMessage,
    );
  }

  Future<void> _applyImportedLabelWorkbook(
    FortuneWorkbook importedWorkbook, {
    required String fileName,
    required String filePath,
    bool updateImportDirectory = true,
    String? successMessage,
  }) async {
    if (!_controller.finalizeActiveObjectPropertyDraft()) return;
    if (importedWorkbook.sheets.isEmpty) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('라벨 파일에 시트가 없습니다.')));
      return;
    }
    if (updateImportDirectory && filePath.isNotEmpty) {
      await saveLabelSheetFileDirectoryForPath(filePath);
    }
    final currentSheet = _currentWorkbookForLabelFile().activeSheet;
    final rawImportedGridSize = fortuneSheetGridClientPhysicalSize(
      importedWorkbook.activeSheet,
    );
    final currentGridSize = fortuneSheetGridClientPhysicalSize(currentSheet);
    final importedSheet = labelSheetPrepareImportedSheetForFile(
      importedWorkbook.activeSheet,
      currentSheet: currentSheet,
      filePath: filePath,
      fileName: fileName,
    );
    final importedGridSize = fortuneSheetGridClientPhysicalSize(importedSheet);
    debugLog(
      'label sheet import apply sheet '
      'rows=${importedSheet.rowCount} columns=${importedSheet.columnCount} '
      'cells=${importedSheet.cells.length} '
      'sourceGridWidthMm=${rawImportedGridSize?.widthMm} '
      'sourceGridHeightMm=${rawImportedGridSize?.heightMm} '
      'currentGridWidthMm=${currentGridSize?.widthMm} '
      'currentGridHeightMm=${currentGridSize?.heightMm} '
      'gridWidthMm=${importedGridSize?.widthMm} '
      'gridHeightMm=${importedGridSize?.heightMm}',
      skipFrames: 1,
    );
    _logImportedSheetApplySample(importedSheet);
    _controller.clearSheet(
      id: currentSheet.id,
      rowCount: importedSheet.rowCount,
      columnCount: importedSheet.columnCount,
    );
    _controller.updateSheet(<FortuneSheet>[importedSheet]);
    _setLabelSheetZoomPercent(100);
    _controller.unfocusSheet();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.unfocusSheet();
    });
    if (!mounted) {
      return;
    }
    setState(() {
      _isDirty = true;
    });
    widget.onDirtyChanged?.call(true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(successMessage ?? '라벨 파일을 가져왔습니다: $fileName')),
    );
  }

  Future<FortuneWorkbook> _readImportedLabelWorkbook(XFile file) async {
    debugLog(
      'label sheet import read start '
      'name=${file.name} path=${file.path}',
      skipFrames: 1,
    );
    final bytes = await file.readAsBytes();
    return labelSheetDecodeImportedWorkbook(
      bytes: bytes,
      filePath: file.path,
      fileName: file.name,
    );
  }

  String _suggestedLabelFileName() {
    final name = widget.labelSize?.labelSizeName.trim();
    return labelSheetEnsureFileExtension(
      name?.isNotEmpty == true ? name! : 'label',
    );
  }

  Widget _buildZoomToolbarOverlay() {
    if (widget.zoomToolbarPlacement == LabelSheetZoomToolbarPlacement.hidden) {
      return const SizedBox.shrink();
    }
    final inPreviewTabArea =
        widget.zoomToolbarPlacement ==
        LabelSheetZoomToolbarPlacement.previewTabAreaEnd;
    if (inPreviewTabArea) {
      return const SizedBox.shrink();
    }
    return Positioned(
      top: 6,
      right: 12,
      height: 29,
      child: _buildZoomToolbarControls(inPreviewTabArea: false),
    );
  }

  Widget _buildZoomToolbarControls({required bool inPreviewTabArea}) {
    return ColoredBox(
      color:
          widget.zoomToolbarBackgroundColor ??
          (inPreviewTabArea
              ? const Color(0xFFF7F8FA)
              : const Color(0xfffafafc)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _LabelSheetZoomButton(
            child: widget.zoomToolbarUseIcons
                ? const Icon(Icons.remove, size: 16)
                : const Text(
                    '-',
                    style: TextStyle(
                      fontSize: 20,
                      height: 1,
                      color: Color(0xff5f6368),
                    ),
                  ),
            onPressed: () => _stepLabelSheetZoom(-10),
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 42,
            height: 25,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xffffffff),
                border: Border.all(color: const Color(0xffd4d4d4)),
                borderRadius: BorderRadius.circular(2),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(5, 6, 5, 4),
                child: EditableText(
                  key: const ValueKey('label-sheet-zoom-input'),
                  controller: _zoomController,
                  focusNode: _zoomFocusNode,
                  textAlign: TextAlign.right,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1,
                    color: Color(0xff222222),
                  ),
                  cursorColor: const Color(0xff0188fb),
                  cursorOffset: Offset.zero,
                  backgroundCursorColor: const Color(0x330188fb),
                  maxLines: 1,
                  onSubmitted: (_) => _commitLabelSheetZoomInput(),
                  onEditingComplete: _commitLabelSheetZoomInput,
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          widget.zoomToolbarUseIcons
              ? const Icon(Icons.percent, size: 13, color: Color(0xff222222))
              : const Text(
                  '%',
                  style: TextStyle(fontSize: 13, color: Color(0xff222222)),
                ),
          const SizedBox(width: 4),
          _LabelSheetZoomButton(
            child: widget.zoomToolbarUseIcons
                ? const Icon(Icons.add, size: 16)
                : const Text(
                    '+',
                    style: TextStyle(
                      fontSize: 20,
                      height: 1,
                      color: Color(0xff5f6368),
                    ),
                  ),
            onPressed: () => _stepLabelSheetZoom(10),
          ),
        ],
      ),
    );
  }

  void _syncZoomToolbarFloatingOverlay() {
    final placement = widget.zoomToolbarPlacement;
    if (placement != LabelSheetZoomToolbarPlacement.previewTabAreaEnd) {
      _removeZoomToolbarFloatingOverlay();
      return;
    }
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) {
      return;
    }
    final entry = _zoomToolbarOverlayEntry;
    if (entry != null) {
      entry.markNeedsBuild();
      return;
    }
    _zoomToolbarOverlayEntry = OverlayEntry(
      builder: (context) {
        return Positioned(
          left: 0,
          top: 0,
          child: CompositedTransformFollower(
            link: _zoomToolbarLayerLink,
            targetAnchor: Alignment.topRight,
            followerAnchor: Alignment.topRight,
            offset: const Offset(-12, -34),
            showWhenUnlinked: false,
            child: SizedBox(
              key: const ValueKey('label-sheet-zoom-toolbar'),
              height: 29,
              child: _buildZoomToolbarControls(inPreviewTabArea: true),
            ),
          ),
        );
      },
    );
    overlay.insert(_zoomToolbarOverlayEntry!);
  }

  void _removeZoomToolbarFloatingOverlay() {
    _zoomToolbarOverlayEntry?.remove();
    _zoomToolbarOverlayEntry = null;
  }

  Future<LabelSheetImageImportAction?> _showLabelImageImportDialog({
    required FortuneSheet sheet,
    LabelSheetImageImportSelection? initialImage,
  }) async {
    final settings = await loadLabelSheetImageImportSettings(
      defaultModel: labelSheetDefaultGeminiModel,
    );
    final persistedImage =
        initialImage ??
        await loadLabelSheetImageImportSelection(settings.filePath);
    await _notifyBeforeSheetDialog();
    if (!mounted) {
      return null;
    }
    final physicalSize =
        fortuneSheetGridClientPhysicalSize(sheet) ??
        const FortuneSheetGridClientPhysicalSize(widthMm: 100, heightMm: 100);
    try {
      return await showLabelSheetImageImportDialog(
        context: context,
        sheet: sheet,
        physicalSize: physicalSize,
        initialImage: persistedImage,
        initialApiKey: settings.apiKey,
        initialModel: settings.model,
        initialPrompt: settings.prompt,
        useRootOverlay: widget.imageImportUseRootOverlay,
      );
    } finally {
      widget.onSheetDialogClosed?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return FutureBuilder<FortuneWorkbook>(
          future: _initialWorkbook,
          initialData: _fallbackWorkbook,
          builder: (context, snapshot) {
            // Zoom updates the live controller, not its initial workbook.
            final workbook = snapshot.data ?? _fallbackWorkbook;
            final sheetSettings = _sheetSettings(workbook);
            if (!_isDirty) {
              _latestWorkbook = workbook.copyWith(settings: sheetSettings);
            }
            if (!_initialZoomSynced) {
              _syncLabelSheetZoomPercent(workbook);
              if (snapshot.connectionState == ConnectionState.done) {
                _initialZoomSynced = true;
              }
            }
            final convertingRtf =
                labelSheetLooksLikeRichEditRtf(widget.labelRtf) &&
                snapshot.connectionState != ConnectionState.done;
            _syncRtfSnackBar(convertingRtf);
            if (!convertingRtf &&
                snapshot.connectionState == ConnectionState.done) {
              _markRtfImportDirtyIfNeeded(workbook);
              if (!_initialWorkbookOpsSettled) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    _initialWorkbookOpsSettled = true;
                  }
                });
              }
              _notifyInitialLoadComplete(
                rtfImported: _workbookHasRtfImportSource(workbook),
              );
            }
            _objectDockEligible = constraints.maxWidth >= 760;
            final maximumDockPanelWidth = math.min(
              420.0,
              constraints.maxWidth - 480 - 8,
            );
            final objectPanelPresentation = !widget.allowObjectPanel
              ? FortuneObjectPanelPresentation.hidden
              : _objectDockEligible
              ? _userWantsObjectDockOpen
                      ? FortuneObjectPanelPresentation.dock
                      : FortuneObjectPanelPresentation.hidden
                : _objectOverlayOpen
                ? FortuneObjectPanelPresentation.overlay
                : FortuneObjectPanelPresentation.hidden;
            _syncObjectPanelFocusHandoff(objectPanelPresentation);
            final sheet = FortuneSheetApp(
              key: _sheetAppKey,
              workbook: workbook,
              settings: sheetSettings,
              controller: _controller,
              onChange: (workbook) {
                _workbookBeforeLastChange = _latestWorkbook;
                _latestWorkbook = workbook;
                _syncLabelSheetZoomPercent(workbook);
                widget.onWorkbookChanged?.call(workbook);
              },
              onOp: (ops) {
                if (ops.isEmpty || !mounted) {
                  return;
                }
                if (!_initialWorkbookOpsSettled) {
                  return;
                }
                final previousWorkbook = _workbookBeforeLastChange;
                final shouldNotify =
                    previousWorkbook == null ||
                    widget.onUserWorkbookChangedShouldNotify?.call(
                          previousWorkbook,
                          _latestWorkbook,
                        ) !=
                        false;
                if (shouldNotify) {
                  widget.onUserWorkbookChanged?.call(_latestWorkbook);
                }
                _workbookBeforeLastChange = null;
                if (_opsClearSheet(ops)) {
                  if (_isDirty) {
                    setState(() {
                      _isDirty = false;
                    });
                    widget.onDirtyChanged?.call(false);
                  }
                  return;
                }
                if (!shouldNotify) {
                  return;
                }
                if (_isDirty) {
                  return;
                }
                setState(() {
                  _isDirty = true;
                });
                widget.onDirtyChanged?.call(true);
              },
              onOpenObjectPanelRequest: _handleObjectPanelOpenRequest,
              onCloseObjectPanelRequest: _closeObjectPanel,
              objectPanelPresentation: objectPanelPresentation,
                toolbarRightInset:
                  widget.zoomToolbarPlacement ==
                    LabelSheetZoomToolbarPlacement.sheetToolbarEnd
                  ? _labelSheetZoomToolbarRightInset
                  : 0,
              locale: _locale,
              barcodeRenderer:
                  widget.barcodeRenderer ?? labelSheetBarcodeRenderer,
              barcodeFormats: labelSheetBarcodeFormats,
              imageObjectIds: widget.imageObjectIds,
              barcodeObjectIds: widget.barcodeObjectIds,
              imageObjectOptions: widget.imageObjectOptions,
              imageObjectSources: widget.imageObjectSources,
              outputPreviewOffset: widget.outputPreviewOffset,
              outputPreviewClipRect: widget.outputPreviewClipRect,
              barcodeObjectOptions: widget.barcodeObjectOptions,
              imageObjectConnectionMode: FortuneObjectConnectionMode.structured,
              barcodeObjectConnectionMode:
                  FortuneObjectConnectionMode.structured,
              gridClientSize: _gridClientSize,
              showFormulaBar: false,
              showSheetTabs: false,
            );
            final dockPanelWidth = _objectPanelWidth
                .clamp(
                  _labelSheetObjectPanelMinWidth,
                  math.max(
                    _labelSheetObjectPanelMinWidth,
                    maximumDockPanelWidth,
                  ),
                )
                .toDouble();
            final dockObjectPanel =
                _objectDockEligible && _userWantsObjectDockOpen;
            final overlayObjectPanel =
                !_objectDockEligible && _objectOverlayOpen;
            final objectPanel = FocusScope(
              node: _objectPanelFocusScopeNode,
              child: FortuneObjectLayerPanel(
                controller: _controller,
                imageObjectOptions: widget.imageObjectOptions,
                barcodeObjectOptions: widget.barcodeObjectOptions,
                imageObjectIds: widget.imageObjectIds,
                barcodeObjectIds: widget.barcodeObjectIds,
                barcodeFormats: labelSheetBarcodeFormats,
                headerHeight: sheetSettings.toolbarHeight,
                actionToolbarHeight: sheetSettings.columnHeaderHeight * 2,
                onClose: _closeObjectPanel,
                presentation: objectPanelPresentation,
                layerFocusGeneration: _objectLayerFocusGeneration,
                propertyFocusField: _objectPropertyFocusField,
                propertyFocusSheetId: _objectPropertyFocusSheetId,
                propertyFocusObjectKey: _objectPropertyFocusObjectKey,
                propertyFocusGeneration: _objectPropertyFocusGeneration,
              ),
            );
            const overlayHorizontalInset = 8.0;
            final overlayPanelWidth = math.min(
              300.0,
              math.max(0.0, constraints.maxWidth - overlayHorizontalInset * 2),
            );
            final sheetViewportSize = Size(
              math.max(
                0,
                constraints.maxWidth -
                    (dockObjectPanel ? dockPanelWidth + 8 : 0),
              ),
              constraints.maxHeight,
            );
            _notifyGridRectChanged(sheetViewportSize, workbook, sheetSettings);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _syncZoomToolbarFloatingOverlay();
              }
            });
            final sheetSurface = CompositedTransformTarget(
              link: _zoomToolbarLayerLink,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DragTarget<LabelSheetKeywordDragData>(
                    onAcceptWithDetails: (details) {
                      unawaited(
                        _insertKeywordAtDrop(details.data, details.offset),
                      );
                    },
                    builder: (context, candidateData, rejectedData) => sheet,
                  ),
                  _buildZoomToolbarOverlay(),
                  if (convertingRtf)
                    Positioned.fill(
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        child: AbsorbPointer(
                          child: Container(color: Colors.transparent),
                        ),
                      ),
                    ),
                ],
              ),
            );
            if (dockObjectPanel) {
              return Row(
                children: [
                  Expanded(child: sheetSurface),
                  VerticalPaneSplitter(
                    width: 8,
                    onDragStart: () {
                      _controller.dismissObjectPanelPresentationTransients();
                      _objectPanelWidthChangedByUser = true;
                      _objectPanelWidth = dockPanelWidth;
                      _objectPanelDragStartWidth = dockPanelWidth;
                    },
                    onDrag: (delta) {
                      setState(() {
                        _objectPanelWidth = (_objectPanelWidth - delta).clamp(
                          _labelSheetObjectPanelMinWidth,
                          math.max(
                            _labelSheetObjectPanelMinWidth,
                            maximumDockPanelWidth,
                          ),
                        );
                      });
                    },
                    onDragEnd: () {
                      final startWidth = _objectPanelDragStartWidth;
                      _objectPanelDragStartWidth = null;
                      if (startWidth != null &&
                          startWidth != _objectPanelWidth) {
                        _queueObjectPanelWidthSave(_objectPanelWidth);
                      }
                    },
                    onDragCancel: () {
                      final startWidth = _objectPanelDragStartWidth;
                      _objectPanelDragStartWidth = null;
                      if (startWidth != null) {
                        setState(() {
                          _objectPanelWidth = startWidth;
                        });
                      }
                    },
                    onDoubleTap: () {
                      _objectPanelWidthChangedByUser = true;
                      setState(() {
                        _objectPanelWidth = _labelSheetObjectPanelInitialWidth
                            .clamp(
                          _labelSheetObjectPanelMinWidth,
                          math.max(
                            _labelSheetObjectPanelMinWidth,
                            maximumDockPanelWidth,
                          ),
                        );
                      });
                      _queueObjectPanelWidthSave(_objectPanelWidth);
                    },
                  ),
                  SizedBox(width: dockPanelWidth, child: objectPanel),
                ],
              );
            }
            return Stack(
              fit: StackFit.expand,
              children: [
                sheetSurface,
                if (widget.showObjectPanelOpenButton &&
                    !_objectDockEligible &&
                    !overlayObjectPanel)
                  Positioned(
                    top: 48,
                    right: 8,
                    child: Material(
                      elevation: 2,
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      child: IconButton(
                        focusNode: _objectOverlayOpenButtonFocusNode,
                        tooltip: '개체 패널 열기',
                        onPressed: _openObjectOverlayFromButton,
                        icon: const Icon(Icons.layers_outlined, size: 18),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 32,
                          height: 32,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                if (overlayObjectPanel)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _closeObjectPanel,
                    child: const ColoredBox(color: Color(0x33000000)),
                  ),
                Positioned(
                  top: 0,
                  right: overlayHorizontalInset,
                  bottom: 0,
                  width: overlayPanelWidth,
                  child: Offstage(
                    offstage: !overlayObjectPanel,
                    child: objectPanel,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildPrintSettingsDialog() {
    return BlockingModelessDialog(
      child: BlockingModelessDialogFrame(
        title: '프린터 설정',
        width: 526,
        height: 390,
        closeIcon: const LabelPrintDialogCloseIcon(),
        onClose: _closePrintSettingsDialog,
        child: _ClosedLoopDialogFocus(
          child: LabelPrintSettingsPanel(
            leftMarginController: _printLeftMarginController,
            rightMarginController: _printRightMarginController,
            topMarginController: _printTopMarginController,
            leftPushController: _printLeftPushController,
            topPushController: _printTopPushController,
            extraAreaController: _printExtraAreaController,
            widthAppendController: _printWidthAppendController,
            copiesController: _printCopiesController,
            autoSpacingItems: LabelPrintSettingsPanel.buildAutoSpacingItems(
              minimum: 80,
              step: 5,
              includePercent: true,
            ),
            autoSpacing: _printAutoSpacing,
            orientation: _printOrientation,
            selectedPrinterName: _printSelectedPrinterName,
            onAutoSpacingChanged: (value) {
              if (value == null) {
                return;
              }
              setState(() {
                _printAutoSpacing = value;
              });
              _rebuildPrintSettingsDialog?.call();
            },
            onOrientationChanged: (value) {
              if (value == null) {
                return;
              }
              setState(() {
                _printOrientation = value;
              });
              _rebuildPrintSettingsDialog?.call();
            },
            onSelectPrinter: _handleSelectPrinter,
            onDriverSettings: Platform.isWindows ? _handleDriverSettings : null,
            driverSettingsBusy: _printDriverSettingsBusy,
            onIssue: () => unawaited(_handleIssuePrintSettings()),
            onApply: () => unawaited(_handleApplyPrintSettings()),
            onClose: _closePrintSettingsDialog,
          ),
        ),
      ),
    );
  }

  void _notifyInitialLoadComplete({required bool rtfImported}) {
    if (_initialLoadCompleteNotified) {
      return;
    }
    _initialLoadCompleteNotified = true;
    fortuneSheetDebugLog(
      'label sheet initial load complete '
      'labelSizeId=${widget.labelSize?.labelSizeId} '
      'hasRtf=${labelSheetLooksLikeRichEditRtf(widget.labelRtf)} '
      'rtfImported=$rtfImported',
    );
    final callback = widget.onInitialLoadComplete;
    if (callback == null) {
      return;
    }
    // messenger 를 캡처해 위젯 파기 후에도 스낵바를 닫을 수 있도록 한다.
    final capturedMessenger = ScaffoldMessenger.maybeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 스낵바 닫기는 mounted 무관하게 항상 수행한다.
      capturedMessenger?.hideCurrentSnackBar();
      if (!mounted) return;
      callback();
    });
  }
}

class _ClosedLoopDialogFocus extends StatelessWidget {
  const _ClosedLoopDialogFocus({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      autofocus: true,
      child: Builder(
        builder: (dialogFocusContext) {
          return Shortcuts(
            shortcuts: const <ShortcutActivator, Intent>{
              SingleActivator(LogicalKeyboardKey.tab): NextFocusIntent(),
              SingleActivator(LogicalKeyboardKey.tab, shift: true):
                  PreviousFocusIntent(),
            },
            child: Actions(
              actions: <Type, Action<Intent>>{
                NextFocusIntent: CallbackAction<NextFocusIntent>(
                  onInvoke: (intent) {
                    _moveFocusWithinDialog(dialogFocusContext, forward: true);
                    return null;
                  },
                ),
                PreviousFocusIntent: CallbackAction<PreviousFocusIntent>(
                  onInvoke: (intent) {
                    _moveFocusWithinDialog(dialogFocusContext, forward: false);
                    return null;
                  },
                ),
              },
              child: FocusTraversalGroup(child: child),
            ),
          );
        },
      ),
    );
  }

  static void _moveFocusWithinDialog(
    BuildContext context, {
    required bool forward,
  }) {
    final scope = FocusScope.of(context);
    final nodes = scope.traversalDescendants
        .where((node) => node.canRequestFocus && !node.skipTraversal)
        .toList(growable: false);
    if (nodes.isEmpty) {
      return;
    }
    final current = FocusManager.instance.primaryFocus;
    var index = current == null ? -1 : nodes.indexOf(current);
    if (index < 0 && current != null) {
      index = nodes.indexWhere((node) => current.ancestors.contains(node));
    }
    final targetIndex = forward
        ? (index + 1) % nodes.length
        : (index <= 0 ? nodes.length - 1 : index - 1);
    nodes[targetIndex].requestFocus();
  }
}

class _LabelSheetZoomButton extends StatefulWidget {
  const _LabelSheetZoomButton({
    this.label,
    this.child,
    required this.onPressed,
  }) : assert(label != null || child != null);

  final String? label;
  final Widget? child;
  final VoidCallback onPressed;

  @override
  State<_LabelSheetZoomButton> createState() => _LabelSheetZoomButtonState();
}

class _LabelSheetZoomButtonState extends State<_LabelSheetZoomButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final background = _pressed
        ? const Color(0xffdfe5f2)
        : _hovered
        ? const Color(0xffedf2fb)
        : Colors.transparent;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onPressed,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(3),
          ),
          child: SizedBox(
            width: 23,
            height: 25,
            child: Center(
              child:
                  widget.child ??
                  Text(
                    widget.label!,
                    style: const TextStyle(
                      fontSize: 20,
                      height: 1,
                      color: Color(0xff5f6368),
                    ),
                  ),
            ),
          ),
        ),
      ),
    );
  }
}
