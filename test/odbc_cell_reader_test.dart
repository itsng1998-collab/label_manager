import 'dart:ffi';

import 'package:flutter_test/flutter_test.dart';
import 'package:label_manager/database/windows_odbc/odbc_bindings.dart';
import 'package:label_manager/database/windows_odbc/odbc_driver.dart';
import 'package:label_manager/database/windows_odbc/odbc_error.dart';

void main() {
  test('58,000-row empty-cell batch performs only length reads', () {
    const cellCount = 58000 * 24;
    var reads = 0;
    var bufferReads = 0;
    var nonemptyValues = 0;
    final watch = Stopwatch()..start();
    for (var index = 0; index < cellCount; index++) {
      final value = readOdbcCell(
        binary: false,
        getData: (_, buffer, _, indicator) {
          reads++;
          if (buffer != nullptr) bufferReads++;
          indicator.value = 0;
          return OdbcConst.sqlSuccess;
        },
        buildError: OdbcException.new,
      );
      if (value != '') nonemptyValues++;
    }
    watch.stop();
    expect(reads, cellCount);
    expect(bufferReads, 0);
    expect(nonemptyValues, 0);
    // ignore: avoid_print
    print('emptyCellBatch cells=$cellCount reads=$reads bufferReads=$bufferReads '
        'elapsedMs=${watch.elapsedMilliseconds} nativeDriver=false');
  });

  test('empty text and binary cells need no fallback buffer or second read', () {
    for (final binary in [false, true]) {
      var reads = 0;
      final value = readOdbcCell(
        binary: binary,
        getData: (targetType, buffer, bufferLength, indicator) {
          reads++;
          expect(buffer, nullptr);
          expect(bufferLength, 0);
          indicator.value = 0;
          return OdbcConst.sqlSuccess;
        },
        buildError: OdbcException.new,
      );
      expect(value, '');
      expect(reads, 1);
    }
  });

  test('null cells stay null and failed length reads propagate', () {
    expect(readOdbcCell(
      binary: false,
      getData: (_, _, _, indicator) {
        indicator.value = OdbcConst.sqlNullData;
        return OdbcConst.sqlSuccess;
      },
      buildError: OdbcException.new,
    ), isNull);
    final error = OdbcException('read failed');
    expect(() => readOdbcCell(
      binary: false,
      getData: (_, _, _, _) => -1,
      buildError: (_) => error,
    ), throwsA(same(error)));
  });

  test('nonempty Korean text and binary keep their values', () {
    const text = '현대 F&G';
    final textValue = readOdbcCell(
      binary: false,
      getData: (_, buffer, length, indicator) {
        indicator.value = text.codeUnits.length * 2;
        if (length == 0) return OdbcConst.sqlSuccessWithInfo;
        expect(length, indicator.value + 2);
        buffer.cast<Uint16>().asTypedList(text.codeUnits.length)
            .setAll(0, text.codeUnits);
        return OdbcConst.sqlSuccess;
      },
      buildError: OdbcException.new,
    );
    expect(textValue, text);
    expect(readOdbcCell(
      binary: true,
      getData: (_, buffer, length, indicator) {
        indicator.value = 3;
        if (length == 0) return OdbcConst.sqlSuccessWithInfo;
        expect(length, 3);
        buffer.cast<Uint8>().asTypedList(3).setAll(0, [0, 1, 255]);
        return OdbcConst.sqlSuccess;
      },
      buildError: OdbcException.new,
    ), 'AAH/');
  });
}
