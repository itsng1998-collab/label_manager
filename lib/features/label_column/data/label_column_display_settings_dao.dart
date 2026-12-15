import 'package:flutter/foundation.dart';
import 'package:label_manager/core/user.dart';
import 'package:label_manager/database/dao.dart';
import 'package:label_manager/database/db_client.dart';
import 'package:label_manager/database/drivers/db_driver.dart';
import 'package:label_manager/features/label_column/domain/label_column_display_settings.dart';

abstract final class LabelColumnDisplaySettingsDao {
  static const _table = 'its_labelmanager.BM_LABEL_COLUMN_DISPLAY';
  static const _installedSql =
      '''
SELECT CASE WHEN OBJECT_ID(N'$_table', N'U') IS NULL THEN 0
            ELSE 1 END AS IS_INSTALLED;
''';
  static const _installMessage =
      '항목편집 표시 설정을 사용하려면 doc/BM_LABEL_COLUMN_DISPLAY.sql을 설치하세요.';

  static Future<LabelColumnDisplaySettings> load({
    bool requireInstalled = false,
  }) => loadWithQuery(
    DbClient.instance.getData,
    requireInstalled: requireInstalled,
  );

  @visibleForTesting
  static Future<LabelColumnDisplaySettings> loadWithQuery(
    Future<Object> Function(String) query, {
    bool requireInstalled = false,
  }) async {
    final installed =
        DAO.getRowMapFromResult(await query(_installedSql))!['IS_INSTALLED']
            as int;
    if (installed == 0) {
      if (requireInstalled) throw StateError(_installMessage);
      return const {};
    }
    final rows = await query(
      'SELECT COLUMN_TYPE, FIELD_KEY, DISPLAY_MODE FROM $_table;',
    );
    final settings = <LabelColumnDisplayKey, LabelColumnDisplayMode>{};
    for (final row in DAO.mapRows(rows, (row) => row)) {
      final type = row['COLUMN_TYPE'] as int;
      final field = LabelColumnDisplayField.values
          .asNameMap()[row['FIELD_KEY']];
      if (field == null ||
          !labelColumnDisplayTypeNames.containsKey(type) ||
          !labelColumnDisplayFields(type).contains(field)) {
        continue;
      }
      settings[(type: type, field: field)] = LabelColumnDisplayMode.values
          .firstWhere((mode) => mode.code == row['DISPLAY_MODE']);
    }
    return Map.unmodifiable(settings);
  }

  static Future<void> save(LabelColumnDisplaySettings changes) async {
    final statements = buildSaveStatements(User.instance?.grade, changes);
    if (statements.isNotEmpty) await DbClient.instance.transaction(statements);
  }

  @visibleForTesting
  static List<DbTransactionStatement> buildSaveStatements(
    UserGrade? grade,
    LabelColumnDisplaySettings changes,
  ) {
    if (!canManageLabelColumnDisplay(grade)) {
      throw StateError('항목편집 표시 설정을 변경할 권한이 없습니다.');
    }
    for (final key in changes.keys) {
      if (!labelColumnDisplayTypeNames.containsKey(key.type) ||
          !labelColumnDisplayFields(key.type).contains(key.field)) {
        throw ArgumentError.value(key, 'changes', '지원하지 않는 항목 종류 또는 설정 칸입니다.');
      }
    }
    const where = 'COLUMN_TYPE=@type AND FIELD_KEY=@field';
    return [
      for (final type in labelColumnDisplayTypeNames.keys)
        for (final field in labelColumnDisplayFields(type))
          if (changes[(type: type, field: field)] case final mode?)
            DbTransactionStatement(
              sql: mode == LabelColumnDisplayMode.visible
                  ? 'DELETE FROM $_table WHERE $where;'
                  : '''
UPDATE $_table WITH (UPDLOCK, HOLDLOCK)
SET DISPLAY_MODE=@mode
WHERE $where;
IF @@ROWCOUNT=0
    INSERT INTO $_table (COLUMN_TYPE, FIELD_KEY, DISPLAY_MODE)
    VALUES (@type, @field, @mode);
''',
              params: {
                'type': type,
                'field': field.name,
                if (mode != LabelColumnDisplayMode.visible) 'mode': mode.code,
              },
            ),
    ];
  }
}
