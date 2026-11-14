import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:label_manager/utils/debug_logger.dart';

import '../db_sql_log_policy.dart';
import '../drivers/db_driver.dart';
import 'odbc_bindings.dart';
import 'odbc_error.dart';
import 'odbc_handles.dart';
import 'odbc_param_utils.dart';

@visibleForTesting
bool odbcErrorInvalidatesConnection(OdbcException error) {
  final state = error.sqlState?.trim().toUpperCase();
  return state?.startsWith('08') == true ||
      error.message.contains('failed: ${OdbcConst.sqlInvalidHandle}');
}

@visibleForTesting
List<String> odbcSqlServerDriverNames() => const <String>[
  '{ODBC Driver 18 for SQL Server}',
  '{ODBC Driver 17 for SQL Server}',
];

@visibleForTesting
bool odbcErrorAllowsDriverFallback(OdbcException error) =>
    error.sqlState?.trim().toUpperCase() == 'IM002';

@visibleForTesting
String? readOdbcCell({
  required bool binary,
  required int Function(
    int targetType,
    Pointer<Void> buffer,
    int bufferLength,
    Pointer<IntPtr> indicator,
  )
  getData,
  required OdbcException Function(String message) buildError,
}) {
  bool success(int rc) =>
      rc == OdbcConst.sqlSuccess || rc == OdbcConst.sqlSuccessWithInfo;
  final indicator = calloc<IntPtr>();
  var capacity = 128;
  var buffer = calloc<Uint8>(capacity);
  final binaryParts = BytesBuilder(copy: true);
  final textUnits = <int>[];
  try {
    while (true) {
      // Zero-length probes fail for numeric-to-text conversions on SQL Server.
      final rc = getData(
        binary ? OdbcConst.sqlCBinary : OdbcConst.sqlCWChar,
        buffer.cast(),
        capacity,
        indicator,
      );
      if (rc == OdbcConst.sqlNoData) break;
      if (!success(rc)) {
        throw buildError('SQLGetData failed: $rc');
      }
      final length = indicator.value;
      if (length == OdbcConst.sqlNullData) return null;
      final available = binary ? capacity : capacity - 2;
      final unknownLength = length == OdbcConst.sqlNoTotal;
      if (length < 0 && !unknownLength ||
          unknownLength && rc != OdbcConst.sqlSuccessWithInfo ||
          rc == OdbcConst.sqlSuccess && length > available) {
        throw buildError('SQLGetData returned an invalid data length: $length');
      }
      final truncated = unknownLength || length > available;
      final count = truncated ? available : length;
      if (binary) {
        binaryParts.add(buffer.asTypedList(count));
      } else {
        if (count.isOdd) {
          throw buildError(
            'SQLGetData returned an invalid UTF-16 byte length.',
          );
        }
        textUnits.addAll(buffer.cast<Uint16>().asTypedList(count ~/ 2));
      }
      if (!truncated) break;
      // Retain the first chunk; SQLGetData advances through the value.
      final nextCapacity = unknownLength
          ? 262144
          : (length - count + (binary ? 0 : 2)).clamp(128, 262144);
      if (nextCapacity != capacity) {
        final nextBuffer = calloc<Uint8>(nextCapacity);
        calloc.free(buffer);
        buffer = nextBuffer;
        capacity = nextCapacity;
      }
    }
    return binary
        ? base64Encode(binaryParts.takeBytes())
        : String.fromCharCodes(textUnits);
  } finally {
    calloc.free(buffer);
    calloc.free(indicator);
  }
}

class OdbcMssqlDriver implements DbDriver {
  OdbcMssqlDriver({void Function(String message)? logger}) : _logger = logger;

  OdbcEnvironment? _environment;
  OdbcConnection? _connection;
  bool _connected = false;
  final void Function(String message)? _logger;

  @override
  bool get isConnected => _connected;

  @override
  Future<bool> connect({
    required String ip,
    required String port,
    required String databaseName,
    required String username,
    required String password,
    int timeoutInSeconds = 15,
  }) async {
    if (!Platform.isWindows) {
      throw StateError('ODBC 드라이버는 Windows 환경에서만 동작합니다.');
    }
    return Future<bool>(() {
      _connected = false;
      _environment ??= OdbcEnvironment.allocate();
      _connection?.dispose();
      _connection = OdbcConnection.allocate(_environment!);
      final connStringCandidates = _buildConnectionStrings(
        ip: ip,
        port: port,
        databaseName: databaseName,
        username: username,
        password: password,
        timeoutInSeconds: timeoutInSeconds,
      );
      OdbcException? lastError;
      for (final connStr in connStringCandidates) {
        try {
          final masked = _maskConnectionString(connStr);
          _log('[OdbcMssqlDriver] connect try: $masked');
          _connection!.connect(connStr);
          _connected = true;
          return true;
        } on OdbcException catch (e) {
          final state = e.sqlState ?? 'unknown';
          _log('[OdbcMssqlDriver] connect failed ($state): ${e.message}');
          lastError = e;
          if (!odbcErrorAllowsDriverFallback(e)) break;
        }
      }
      if (lastError != null) {
        _connection?.dispose();
        _connection = null;
        throw lastError;
      }
      return false;
    });
  }

  @override
  Future<Object> getData(String sql) => _execute(sql);

  @override
  Future<Object> writeData(String sql) => _execute(sql);

  @override
  Future<Object> getDataWithParams(String sql, Map<String, dynamic> params) =>
      _execute(sql, params: params);

  @override
  Future<Object> writeDataWithParams(String sql, Map<String, dynamic> params) =>
      _execute(sql, params: params);

  @override
  Future<bool> disconnect() async {
    return Future<bool>(() {
      try {
        if (_connection != null && _connection!.isValid) {
          try {
            _connection!.disconnect();
          } catch (_) {}
          _connection!.dispose();
        }
        _environment?.dispose();
        _environment = null;
        _connected = false;
        return true;
      } finally {
        _connection = null;
      }
    });
  }

  Future<Object> _execute(String sql, {Map<String, dynamic>? params}) async {
    if (!_connected || _connection == null || !_connection!.isValid) {
      throw StateError('ODBC 세션이 초기화되지 않았습니다. connect()를 먼저 호출하세요.');
    }
    return Future<Object>(() {
      final stmt = OdbcStatement.allocate(_connection!);
      final bindings = OdbcBindings.instance;
      Pointer<Utf16>? sqlPtr;
      final paramBindings = <_BoundParameter>[];
      final executeWatch = Stopwatch()..start();
      try {
        if (params == null || params.isEmpty) {
          if (!isDbConnectionProbeSql(sql)) {
            _log('[OdbcMssqlDriver] sql: $sql');
          }
          sqlPtr = sql.toNativeUtf16();
          final rc = bindings.sqlExecDirectW(
            stmt.handle,
            sqlPtr,
            OdbcConst.sqlNts,
          );
          if (!_isSuccess(rc)) {
            throw buildOdbcError(
              OdbcConst.sqlHandleStmt,
              stmt.handle,
              fallback: 'SQLExecDirectW failed: $rc',
            );
          }
        } else {
          final prepared = prepareStatement(sql, params);
          _log(
            '[OdbcMssqlDriver] sql: ${_formatSqlWithParams(prepared.sql, prepared.entries)}',
          );
          sqlPtr = prepared.sql.toNativeUtf16();
          final prepareRc = bindings.sqlPrepareW(
            stmt.handle,
            sqlPtr,
            OdbcConst.sqlNts,
          );
          if (!_isSuccess(prepareRc)) {
            throw buildOdbcError(
              OdbcConst.sqlHandleStmt,
              stmt.handle,
              fallback: 'SQLPrepareW failed: $prepareRc',
            );
          }
          for (var i = 0; i < prepared.entries.length; i++) {
            final entry = prepared.entries[i];
            final bound = _BoundParameter.fromValue(entry.value);
            paramBindings.add(bound);
            _bindParameter(stmt, position: i + 1, parameter: bound);
          }
          final execRc = bindings.sqlExecute(stmt.handle);
          if (!_isSuccess(execRc)) {
            throw buildOdbcError(
              OdbcConst.sqlHandleStmt,
              stmt.handle,
              fallback: 'SQLExecute failed: $execRc',
            );
          }
        }
        executeWatch.stop();
        final fetchWatch = Stopwatch()..start();
        final result = _collectResults(stmt);
        if (result['rows'] case final List rows
            when !isDbConnectionProbeSql(sql)) {
          _log(
            '[OdbcMssqlDriver] resultTiming executeMs=${executeWatch.elapsedMilliseconds} '
            'fetchMs=${fetchWatch.elapsedMilliseconds} rowCount=${rows.length}',
          );
        }
        return result;
      } on OdbcException catch (error) {
        if (odbcErrorInvalidatesConnection(error)) {
          _connected = false;
          throw DbConnectionLost(error.toString());
        }
        rethrow;
      } finally {
        for (final p in paramBindings) {
          p.dispose();
        }
        if (sqlPtr != null) calloc.free(sqlPtr);
        stmt.dispose();
      }
    });
  }

  void _bindParameter(
    OdbcStatement stmt, {
    required int position,
    required _BoundParameter parameter,
  }) {
    final bindings = OdbcBindings.instance;
    // _log(
    //   '[OdbcMssqlDriver] bind param pos=$position type=${parameter.parameterType} '
    //   'valueType=${parameter.valueType} size=${parameter.columnSize} '
    //   'buffer=${parameter.bufferLength} lenPtr=${parameter.lengthPtr.value}',
    // );
    final rc = bindings.sqlBindParameter(
      stmt.handle,
      position,
      OdbcConst.sqlParamInput,
      parameter.valueType,
      parameter.parameterType,
      parameter.columnSize,
      0,
      parameter.pointer.cast(),
      parameter.bufferLength,
      parameter.lengthPtr,
    );
    if (!_isSuccess(rc)) {
      throw buildOdbcError(
        OdbcConst.sqlHandleStmt,
        stmt.handle,
        fallback: 'SQLBindParameter failed: $rc (position=$position)',
      );
    }
  }

  bool _isSuccess(int rc) =>
      rc == OdbcConst.sqlSuccess || rc == OdbcConst.sqlSuccessWithInfo;

  Map<String, dynamic> _collectResults(OdbcStatement stmt) {
    final bindings = OdbcBindings.instance;
    final rows = <Map<String, dynamic>>[];
    final columns = <String>[];
    final types = <int>[];
    var capturedSchema = false;
    var affected = 0;

    while (true) {
      final colCountPtr = calloc<Int16>();
      try {
        final rcNum = bindings.sqlNumResultCols(stmt.handle, colCountPtr);
        if (!_isSuccess(rcNum)) {
          throw buildOdbcError(
            OdbcConst.sqlHandleStmt,
            stmt.handle,
            fallback: 'SQLNumResultCols failed: $rcNum',
          );
        }
        final colCount = colCountPtr.value;
        if (colCount > 0 && !capturedSchema) {
          for (var col = 1; col <= colCount; col++) {
            columns.add(_describeColumn(stmt, col, types));
          }
          capturedSchema = true;
        }

        if (colCount > 0 && capturedSchema) {
          while (true) {
            final fetchRc = bindings.sqlFetch(stmt.handle);
            if (fetchRc == OdbcConst.sqlNoData) break;
            if (!_isSuccess(fetchRc)) {
              throw buildOdbcError(
                OdbcConst.sqlHandleStmt,
                stmt.handle,
                fallback: 'SQLFetch failed: $fetchRc',
              );
            }
            if (columns.isEmpty) continue;
            final row = <String, dynamic>{};
            for (var col = 1; col <= columns.length; col++) {
              final name = columns[col - 1];
              final type = types[col - 1];
              row[name] = _readCell(stmt, col, type);
            }
            rows.add(row);
          }
        } else if (colCount > 0) {
          while (true) {
            final fetchRc = bindings.sqlFetch(stmt.handle);
            if (fetchRc == OdbcConst.sqlNoData) break;
            if (!_isSuccess(fetchRc)) break;
          }
        }
      } finally {
        calloc.free(colCountPtr);
      }

      final countPtr = calloc<IntPtr>();
      try {
        final rcRowCount = bindings.sqlRowCount(stmt.handle, countPtr);
        if (_isSuccess(rcRowCount) && countPtr.value >= 0) {
          affected += countPtr.value;
        }
      } finally {
        calloc.free(countPtr);
      }

      final moreRc = bindings.sqlMoreResults(stmt.handle);
      if (moreRc == OdbcConst.sqlNoData) break;
      if (!_isSuccess(moreRc)) {
        throw buildOdbcError(
          OdbcConst.sqlHandleStmt,
          stmt.handle,
          fallback: 'SQLMoreResults failed: $moreRc',
        );
      }
    }

    return <String, dynamic>{
      'columns': columns,
      'rows': rows,
      'affected': affected,
    };
  }

  String _describeColumn(OdbcStatement stmt, int index, List<int> types) {
    final bindings = OdbcBindings.instance;
    var bufferLength = 6000;
    Pointer<Uint16>? rawBuffer;
    late Pointer<Utf16> nameBuffer;
    final nameLength = calloc<Int16>();
    final dataType = calloc<Int16>();
    final columnSize = calloc<IntPtr>();
    final decimalDigits = calloc<Int16>();
    final nullable = calloc<Int16>();
    try {
      while (true) {
        final buffer = calloc<Uint16>(bufferLength);
        rawBuffer = buffer;
        nameBuffer = buffer.cast<Utf16>();
        final rc = bindings.sqlDescribeColW(
          stmt.handle,
          index,
          nameBuffer,
          bufferLength,
          nameLength,
          dataType,
          columnSize,
          decimalDigits,
          nullable,
        );
        if (rc == OdbcConst.sqlSuccess) break;
        if (rc == OdbcConst.sqlSuccessWithInfo &&
            nameLength.value >= bufferLength - 1) {
          calloc.free(buffer);
          rawBuffer = null;
          bufferLength = nameLength.value + 1;
          continue;
        }
        throw buildOdbcError(
          OdbcConst.sqlHandleStmt,
          stmt.handle,
          fallback: 'SQLDescribeColW failed: $rc',
        );
      }
      var name = nameBuffer.toDartStringWithLength(nameLength.value);
      if (name.isEmpty) {
        name = _columnLabel(stmt, index);
      }
      if (name.isEmpty) {
        name = 'col$index';
      }
      types.add(dataType.value);
      return name;
    } finally {
      final remaining = rawBuffer;
      if (remaining != null) {
        calloc.free(remaining);
      }
      calloc.free(nameLength);
      calloc.free(dataType);
      calloc.free(columnSize);
      calloc.free(decimalDigits);
      calloc.free(nullable);
    }
  }

  dynamic _readCell(OdbcStatement stmt, int columnIndex, int sqlType) {
    final bindings = OdbcBindings.instance;
    final value = readOdbcCell(
      binary: _isBinaryType(sqlType),
      getData: (targetType, buffer, bufferLength, indicator) =>
          bindings.sqlGetData(
          stmt.handle,
          columnIndex,
          targetType,
          buffer,
          bufferLength,
          indicator,
        ),
      buildError: (message) => buildOdbcError(
        OdbcConst.sqlHandleStmt, stmt.handle, fallback: message,
      ),
    );
    return value == null || _isBinaryType(sqlType)
        ? value
        : _convertValue(sqlType, value);
  }

  dynamic _convertValue(int sqlType, String value) {
    if (value.isEmpty) return '';
    if (_isNumericType(sqlType)) {
      return num.tryParse(value) ?? value;
    }
    if (_isBitType(sqlType)) {
      return value == '1';
    }
    return value;
  }

  bool _isBinaryType(int sqlType) {
    switch (sqlType) {
      case OdbcConst.sqlTypeBinary:
      case OdbcConst.sqlTypeVarbinary:
      case OdbcConst.sqlTypeLongvarbinary:
        return true;
    }
    return false;
  }

  bool _isNumericType(int sqlType) {
    switch (sqlType) {
      case OdbcConst.sqlTypeTinyint:
      case OdbcConst.sqlTypeSmallint:
      case OdbcConst.sqlTypeInteger:
      case OdbcConst.sqlTypeBigint:
      case OdbcConst.sqlTypeDecimal:
      case OdbcConst.sqlTypeNumeric:
      case OdbcConst.sqlTypeFloat:
      case OdbcConst.sqlTypeReal:
      case OdbcConst.sqlTypeDouble:
        return true;
    }
    return false;
  }

  bool _isBitType(int sqlType) => sqlType == OdbcConst.sqlTypeBit;

  String _columnLabel(OdbcStatement stmt, int index) {
    final bindings = OdbcBindings.instance;
    const bufferLength = 256;
    final raw = calloc<Uint16>(bufferLength);
    final label = raw.cast<Utf16>();
    final lengthPtr = calloc<Int16>();
    final numericPtr = calloc<IntPtr>();
    try {
      final rc = bindings.sqlColAttributeW(
        stmt.handle,
        index,
        OdbcConst.sqlDescLabel,
        label.cast(),
        bufferLength,
        lengthPtr,
        numericPtr,
      );
      if (rc == OdbcConst.sqlSuccess || rc == OdbcConst.sqlSuccessWithInfo) {
        final length = lengthPtr.value;
        if (length > 0) {
          return label.toDartStringWithLength(length);
        }
        return label.toDartString();
      }
    } catch (_) {
      // ignore attribute errors and fall back to describe result
    } finally {
      calloc.free(raw);
      calloc.free(lengthPtr);
      calloc.free(numericPtr);
    }
    return '';
  }

  String _formatSqlWithParams(String sql, List<OdbcParamEntry> entries) {
    if (entries.isEmpty) return sql;
    final parts = sql.split('?');
    final buffer = StringBuffer();
    final max = entries.length;
    for (var i = 0; i < max; i++) {
      buffer.write(parts[i]);
      buffer.write(_toSqlLiteral(entries[i].value));
    }
    if (parts.length > max) {
      buffer.write(parts.sublist(max).join('?'));
    }
    return buffer.toString();
  }

  String _toSqlLiteral(dynamic value) {
    if (value == null) return 'NULL';
    if (value is num) return value.toString();
    if (value is bool) return value ? '1' : '0';
    if (value is DateTime) {
      final escaped = value.toIso8601String().replaceAll("'", "''");
      return "'$escaped'";
    }
    if (value is Uint8List) {
      if (value.isEmpty) return '0x';
      final maxPreview = value.length > 32 ? 32 : value.length;
      final sb = StringBuffer('0x');
      for (var i = 0; i < maxPreview; i++) {
        sb.write(value[i].toRadixString(16).padLeft(2, '0'));
      }
      if (value.length > maxPreview) {
        sb.write('...');
      }
      return sb.toString();
    }
    if (value is Iterable) {
      final joined = value.map(_toSqlLiteral).join(', ');
      return '($joined)';
    }
    final text = value.toString().replaceAll("'", "''");
    return "'$text'";
  }

  void _log(String message) {
    if (_logger != null) {
      _logger(message);
    }
    if (Platform.isWindows) {
      try {
        DebugLogger.outputDebugString(message);
      } catch (_) {}
    }
    try {
      debugPrintSynchronously(message);
    } catch (_) {
      try {
        debugPrint(message);
      } catch (_) {}
    }
  }

  String _maskConnectionString(String connStr) {
    final parts = connStr.split(';');
    final masked = parts
        .map((segment) {
          final idx = segment.indexOf('=');
          if (idx <= 0) return segment;
          final key = segment.substring(0, idx).trim().toLowerCase();
          if (key == 'pwd' || key == 'password') {
            return '${segment.substring(0, idx + 1)}******';
          }
          return segment;
        })
        .where((segment) => segment.isNotEmpty)
        .join(';');
    return '$masked;';
  }

  List<String> _buildConnectionStrings({
    required String ip,
    required String port,
    required String databaseName,
    required String username,
    required String password,
    required int timeoutInSeconds,
  }) {
    final base =
        'Server=$ip,$port;Database=$databaseName;UID=$username;PWD=$password;Encrypt=No;Login Timeout=$timeoutInSeconds;';
    final drivers = odbcSqlServerDriverNames();
    return drivers.map((driver) => 'Driver=$driver;$base').toList();
  }
}

class _BoundParameter {
  static const int _defaultColumnSize = 4000;

  _BoundParameter._({
    required this.pointer,
    required this.lengthPtr,
    required this.bufferLength,
    required this.columnSize,
    required this.valueType,
    required this.parameterType,
  });

  final Pointer<Utf16> pointer;
  final Pointer<IntPtr> lengthPtr;
  final int bufferLength;
  final int columnSize;
  final int valueType;
  final int parameterType;

  factory _BoundParameter.fromText(String text) {
    final ptr = text.toNativeUtf16();
    final lenPtr = calloc<IntPtr>();
    final lengthChars = text.length;
    final bytes = (lengthChars + 1) * 2;
    lenPtr.value = lengthChars * 2;
    final columnSize = lengthChars > 0 ? lengthChars : 1;
    return _BoundParameter._(
      pointer: ptr,
      lengthPtr: lenPtr,
      bufferLength: bytes,
      columnSize: columnSize,
      valueType: OdbcConst.sqlCWChar,
      parameterType: odbcTextParameterTypeForLength(lengthChars),
    );
  }

  factory _BoundParameter.fromValue(dynamic value) {
    if (value == null) {
      final ptr = ''.toNativeUtf16();
      final lenPtr = calloc<IntPtr>()..value = OdbcConst.sqlNullData;
      return _BoundParameter._(
        pointer: ptr,
        lengthPtr: lenPtr,
        bufferLength: 0,
        columnSize: _defaultColumnSize,
        valueType: OdbcConst.sqlCWChar,
        parameterType: OdbcConst.sqlTypeWvarchar,
      );
    }
    if (value is bool) {
      final text = value ? '1' : '0';
      return _BoundParameter.fromText(text);
    }
    if (value is DateTime) {
      final text = value.toIso8601String();
      return _BoundParameter.fromText(text);
    }
    return _BoundParameter.fromText(value.toString());
  }

  void dispose() {
    calloc.free(pointer);
    calloc.free(lengthPtr);
  }
}

@visibleForTesting
int odbcTextParameterTypeForLength(int lengthChars) {
  if (lengthChars > _BoundParameter._defaultColumnSize) {
    return OdbcConst.sqlTypeWlongvarchar;
  }
  return OdbcConst.sqlTypeWvarchar;
}
