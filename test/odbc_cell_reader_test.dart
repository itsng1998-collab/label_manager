import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:label_manager/database/db_server_connect_info.dart';
import 'package:label_manager/database/windows_odbc/odbc_bindings.dart';
import 'package:label_manager/database/windows_odbc/odbc_driver.dart';
import 'package:label_manager/database/windows_odbc/odbc_error.dart';

void main() {
  test(
    '58,000-row empty-cell batch performs one small-buffer read per cell',
    () {
      const cellCount = 58000 * 24;
      var reads = 0;
      var largeBufferReads = 0;
      var nonemptyValues = 0;
      final watch = Stopwatch()..start();
      for (var index = 0; index < cellCount; index++) {
        final value = readOdbcCell(
          binary: false,
          getData: (_, buffer, length, indicator) {
            reads++;
            if (length > 128) largeBufferReads++;
            indicator.value = 0;
            return OdbcConst.sqlSuccess;
          },
          buildError: OdbcException.new,
        );
        if (value != '') nonemptyValues++;
      }
      watch.stop();
      expect(reads, cellCount);
      expect(largeBufferReads, 0);
      expect(nonemptyValues, 0);
      // ignore: avoid_print
      print(
        'emptyCellBatch cells=$cellCount reads=$reads largeBufferReads=$largeBufferReads '
        'elapsedMs=${watch.elapsedMilliseconds} nativeDriver=false',
      );
    },
  );

  test(
    'empty text and binary cells need no fallback buffer or second read',
    () {
      for (final binary in [false, true]) {
        var reads = 0;
        final value = readOdbcCell(
          binary: binary,
          getData: (targetType, buffer, bufferLength, indicator) {
            reads++;
            // The Windows Driver Manager rejects a NULL TargetValuePtr (HY009).
            expect(buffer, isNot(nullptr));
            expect(bufferLength, 128);
            indicator.value = 0;
            return OdbcConst.sqlSuccess;
          },
          buildError: OdbcException.new,
        );
        expect(value, '');
        expect(reads, 1);
      }
    },
  );

  test('null cells stay null and failed cell reads propagate', () {
    expect(
      readOdbcCell(
        binary: false,
        getData: (_, _, _, indicator) {
          indicator.value = OdbcConst.sqlNullData;
          return OdbcConst.sqlSuccess;
        },
        buildError: OdbcException.new,
      ),
      isNull,
    );
    final error = OdbcException('read failed');
    expect(
      () => readOdbcCell(
        binary: false,
        getData: (_, _, _, _) => -1,
        buildError: (_) => error,
      ),
      throwsA(same(error)),
    );
  });

  test('nonempty Korean text and binary keep their values', () {
    const text = '현대 F&G';
    final textValue = readOdbcCell(
      binary: false,
      getData: (_, buffer, length, indicator) {
        indicator.value = text.codeUnits.length * 2;
        expect(length, 128);
        buffer
            .cast<Uint16>()
            .asTypedList(text.codeUnits.length)
            .setAll(0, text.codeUnits);
        return OdbcConst.sqlSuccess;
      },
      buildError: OdbcException.new,
    );
    expect(textValue, text);
    expect(
      readOdbcCell(
        binary: true,
        getData: (_, buffer, length, indicator) {
          indicator.value = 3;
          expect(length, 128);
          buffer.cast<Uint8>().asTypedList(3).setAll(0, [0, 1, 255]);
          return OdbcConst.sqlSuccess;
        },
        buildError: OdbcException.new,
      ),
      'AAH/',
    );
  });

  test('long UTF-16 and binary reads retain the consumed first chunk', () {
    final text =
        '${List.filled(62, 'A').join()}😀${List.filled(200, '나').join()}';
    final bytes = List.generate(512, (index) => index % 256);
    for (final binary in [false, true]) {
      var offset = 0;
      var reads = 0;
      final units = binary ? bytes : text.codeUnits;
      final result = readOdbcCell(
        binary: binary,
        getData: (_, buffer, capacity, indicator) {
          reads++;
          final available = binary ? capacity : (capacity - 2) ~/ 2;
          final remaining = units.length - offset;
          final count = remaining.clamp(0, available);
          indicator.value = remaining * (binary ? 1 : 2);
          if (binary) {
            buffer
                .cast<Uint8>()
                .asTypedList(count)
                .setAll(0, units.skip(offset).take(count));
          } else {
            buffer
                .cast<Uint16>()
                .asTypedList(count)
                .setAll(0, units.skip(offset).take(count));
          }
          offset += count;
          return remaining > available
              ? OdbcConst.sqlSuccessWithInfo
              : OdbcConst.sqlSuccess;
        },
        buildError: OdbcException.new,
      );
      expect(result, binary ? base64Encode(bytes) : text);
      expect(reads, 2);
    }
  });

  test(
    'unknown-length chunk reads complete without truncation and propagate later errors',
    () {
      final text = List.filled(150000, '가').join();
      var offset = 0;
      final value = readOdbcCell(
        binary: false,
        getData: (_, buffer, capacity, indicator) {
          final available = (capacity - 2) ~/ 2;
          final remaining = text.length - offset;
          final count = remaining.clamp(0, available);
          final truncated = remaining > available;
          indicator.value = truncated ? OdbcConst.sqlNoTotal : remaining * 2;
          buffer
              .cast<Uint16>()
              .asTypedList(count)
              .setAll(0, text.codeUnits.skip(offset).take(count));
          offset += count;
          return truncated
              ? OdbcConst.sqlSuccessWithInfo
              : OdbcConst.sqlSuccess;
        },
        buildError: OdbcException.new,
      );
      expect(value, text);
      var calls = 0;
      final error = OdbcException('second chunk failed');
      expect(
        () => readOdbcCell(
          binary: true,
          getData: (_, _, _, indicator) {
            calls++;
            indicator.value = OdbcConst.sqlNoTotal;
            return calls == 1 ? OdbcConst.sqlSuccessWithInfo : -1;
          },
          buildError: (_) => error,
        ),
        throwsA(same(error)),
      );
    },
  );

  test(
    'native SQL Server cell reads preserve values and keep the session usable',
    () async {
      sqfliteFfiInit();
      final localDb = await databaseFactoryFfiNoIsolate.openDatabase(
        '${Directory.current.path}\\assets\\data\\labelmanager_server_connect_info.db',
        options: OpenDatabaseOptions(readOnly: true),
      );
      late final ServerConnectInfo info;
      try {
        final rows = await localDb.rawQuery('''
SELECT S.*
FROM BM_LAST_CONNECT_DB_SERVER L
INNER JOIN BM_DB_SERVER_CONNECT_INFO S
  ON L.RICH_SERVER_IP=S.RICH_SERVER_IP
  AND L.RICH_DATABASE_NAME=S.RICH_DATABASE_NAME
''');
        expect(rows.length, 1);
        info = ServerConnectInfo.fromMap(rows.single);
      } finally {
        await localDb.close();
      }
      final driver = OdbcMssqlDriver(logger: (_) {});
      try {
        expect(
          await driver.connect(
            ip: info.serverIp,
            port: '${info.serverPort}',
            databaseName: info.databaseName,
            username: info.userId,
            password: info.password,
          ),
          isTrue,
        );
        // Constants only: no business tables or server data are changed/read.
        final result = await driver.getData('''
SELECT CAST(N'' AS NVARCHAR(1)) AS EmptyText,
       CAST(NULL AS NVARCHAR(1)) AS NullText,
       CAST(N'현대 F&G' AS NVARCHAR(30)) AS KoreanText,
       REPLICATE(CAST(N'가' AS NVARCHAR(MAX)), 12000) AS LongText,
       CAST(0x0001FF AS VARBINARY(MAX)) AS BinaryValue,
       CAST(REPLICATE(CAST('A' AS VARCHAR(MAX)), 12000) AS VARBINARY(MAX)) AS LongBinary,
       CAST(0x AS VARBINARY(MAX)) AS EmptyBinary,
       CAST(NULL AS VARBINARY(MAX)) AS NullBinary,
       CAST(12345 AS INT) AS IntegerValue,
       CAST(12.50 AS DECIMAL(10,2)) AS DecimalValue,
       CAST(1 AS BIT) AS BitValue
''');
        if (result is! Map<String, dynamic>) {
          fail('Expected an ODBC result map.');
        }
        final rows = result['rows'];
        if (rows is! List<Map<String, dynamic>>) {
          fail('Expected ODBC result rows.');
        }
        expect(rows, hasLength(1));
        expect(rows.single, {
          'EmptyText': '',
          'NullText': null,
          'KoreanText': '현대 F&G',
          'LongText': List.filled(12000, '가').join(),
          'BinaryValue': 'AAH/',
          'LongBinary': base64Encode(List.filled(12000, 65)),
          'EmptyBinary': '',
          'NullBinary': null,
          'IntegerValue': 12345,
          'DecimalValue': 12.5,
          'BitValue': true,
        });
        expect(driver.isConnected, isTrue);
        final next = await driver.getData('SELECT 1 AS SessionCheck');
        if (next is! Map<String, dynamic>) {
          fail('Expected a second ODBC result map.');
        }
        expect(next['rows'], [
          {'SessionCheck': 1},
        ]);
      } finally {
        await driver.disconnect();
      }
    },
    skip:
        !Platform.isWindows || !const bool.fromEnvironment('ODBC_CELL_NATIVE'),
  );
}
