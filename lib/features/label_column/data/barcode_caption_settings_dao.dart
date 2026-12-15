import 'package:flutter/foundation.dart';
import 'package:label_manager/core/user.dart';
import 'package:label_manager/database/dao.dart';
import 'package:label_manager/database/db_client.dart';
import 'package:label_manager/database/drivers/db_driver.dart';
import 'package:label_manager/features/customer/domain/customer.dart';
import 'package:label_manager/features/label_column/domain/barcode_caption_settings.dart';

abstract final class BarcodeCaptionSettingsDao {
  static const _schema = 'its_labelmanager';
  static const _customer = '$_schema.BM_CUSTOMER';
  static const _brand = '$_schema.BM_RICH_BRAND';
  static const _label = '$_schema.BM_RICH_LABELSIZE_FORM';
  static const _customerCaptions = '$_schema.BM_RICH_BARCODE_CAPTION_CUSTOMER';
  static const _brandCaptions = '$_schema.BM_RICH_BARCODE_CAPTION_BRAND';
  static const _labelCaptions = '$_schema.BM_RICH_BARCODE_CAPTION_LABEL';
  static const _installMessage =
      '바코드 문구 설정을 사용하려면 doc/BM_RICH_BARCODE_CAPTION.sql을 먼저 설치하세요.';
  static const _installedSql = '''
SELECT CASE WHEN OBJECT_ID(N'$_customerCaptions', N'U') IS NOT NULL
             AND OBJECT_ID(N'$_brandCaptions', N'U') IS NOT NULL
             AND OBJECT_ID(N'$_labelCaptions', N'U') IS NOT NULL
            THEN 1 ELSE 0 END AS IS_INSTALLED;
''';
  static const _loadSql = '''
SELECT CAST(NULL AS INT) AS BRAND_ID, CAST(NULL AS INT) AS LABELSIZE_ID,
       CAPTION_1D, CAPTION_2D
FROM $_customerCaptions
WHERE RICH_CUSTOMER_ID=@customerId
UNION ALL
SELECT S.RICH_BRAND_ID, NULL, S.CAPTION_1D, S.CAPTION_2D
FROM $_brandCaptions S
JOIN $_brand B ON B.RICH_BRAND_ID=S.RICH_BRAND_ID
             AND B.RICH_CUSTOMER_ID=S.RICH_CUSTOMER_ID
WHERE S.RICH_CUSTOMER_ID=@customerId
UNION ALL
SELECT S.RICH_BRAND_ID, S.RICH_LABELSIZE_ID, S.CAPTION_1D, S.CAPTION_2D
FROM $_labelCaptions S
JOIN $_brand B ON B.RICH_BRAND_ID=S.RICH_BRAND_ID
             AND B.RICH_CUSTOMER_ID=S.RICH_CUSTOMER_ID
JOIN $_label F ON F.RICH_LABELSIZE_ID=S.RICH_LABELSIZE_ID
             AND F.RICH_BRAND_ID=S.RICH_BRAND_ID
WHERE S.RICH_CUSTOMER_ID=@customerId;
''';

  static Future<Map<BarcodeCaptionScope, BarcodeCaptionValues>> load(
    int customerId, {
    bool requireInstalled = false,
  }) => loadWithQuery(
    customerId,
    requireInstalled: requireInstalled,
    query: DbClient.instance.getDataWithParams,
  );

  @visibleForTesting
  static Future<Map<BarcodeCaptionScope, BarcodeCaptionValues>> loadWithQuery(
    int customerId, {
    bool requireInstalled = false,
    required Future<Object> Function(String, Map<String, dynamic>) query,
  }) async {
    if (!_isInstalled(await query(_installedSql, const {}))) {
      if (requireInstalled) throw StateError(_installMessage);
      return const {};
    }
    final result = await query(_loadSql, {'customerId': customerId});
    return {
      for (final row in DAO.mapRows(result, (row) => row))
        (
          customerId: customerId,
          brandId: row['BRAND_ID'] as int?,
          labelSizeId: row['LABELSIZE_ID'] as int?,
        ): (oneD: row['CAPTION_1D'] as String, twoD: row['CAPTION_2D'] as String),
    };
  }

  static bool _isInstalled(Object result) =>
      DAO.getRowMapFromResult(result)!['IS_INSTALLED'] == 1;

  static Future<void> save(
    BarcodeCaptionScope scope,
    BarcodeCaptionValues values,
  ) async {
    final statement = buildSaveStatement(scope, values);
    if (!_isInstalled(await DbClient.instance.getData(_installedSql))) {
      throw StateError(_installMessage);
    }
    _requireWritableCustomer(scope.customerId);
    await DbClient.instance.transaction([statement]);
  }

  static void _requireWritableCustomer(int customerId) {
    final grade = User.instance?.grade.code;
    if (grade == null || grade < 0 || grade > 2) {
      throw StateError('바코드 문구 설정을 변경할 권한이 없습니다.');
    }
    if (Customer.instance?.customerId != customerId) {
      throw StateError('현재 접속한 고객의 바코드 문구만 변경할 수 있습니다.');
    }
  }

  @visibleForTesting
  static DbTransactionStatement buildSaveStatement(
    BarcodeCaptionScope scope,
    BarcodeCaptionValues values,
  ) {
    final (:customerId, :brandId, :labelSizeId) = scope;
    _requireWritableCustomer(customerId);
    if (customerId <= 0 ||
        (brandId != null && brandId <= 0) ||
        (labelSizeId != null && (labelSizeId <= 0 || brandId == null))) {
      throw ArgumentError.value(scope, 'scope', 'Invalid barcode caption scope');
    }

    final oneD = values.oneD.trim().isEmpty ? '' : values.oneD;
    final twoD = values.twoD.trim().isEmpty ? '' : values.twoD;
    if (oneD.length > maxBarcodeCaptionLength || twoD.length > maxBarcodeCaptionLength) {
      throw StateError('문구는 $maxBarcodeCaptionLength자까지 입력할 수 있습니다.');
    }
    final clear = oneD.isEmpty && twoD.isEmpty;
    final table = labelSizeId != null
        ? _labelCaptions
        : brandId != null
        ? _brandCaptions
        : _customerCaptions;
    final keys = {
      'RICH_CUSTOMER_ID': '@customerId',
      if (brandId != null) 'RICH_BRAND_ID': '@brandId',
      if (labelSizeId != null) 'RICH_LABELSIZE_ID': '@labelSizeId',
    };
    final where = keys.entries.map((key) => '${key.key}=${key.value}').join(' AND ');

    final ownership = '''
IF NOT EXISTS (
  SELECT 1 FROM $_customer WITH (HOLDLOCK)
  WHERE RICH_CUSTOMER_ID=@customerId
)
  THROW 51140, 'Barcode caption customer does not exist.', 1;
''';
    const brandOwnership = '''
IF NOT EXISTS (
  SELECT 1 FROM $_brand WITH (HOLDLOCK)
  WHERE RICH_BRAND_ID=@brandId AND RICH_CUSTOMER_ID=@customerId
)
  THROW 51141, 'Barcode caption brand does not belong to this customer.', 1;
''';
    const labelOwnership = '''
IF NOT EXISTS (
  SELECT 1 FROM $_label WITH (HOLDLOCK)
  WHERE RICH_LABELSIZE_ID=@labelSizeId AND RICH_BRAND_ID=@brandId
)
  THROW 51142, 'Barcode caption label does not belong to this brand.', 1;
''';
    final write = clear
        ? 'DELETE FROM $table WHERE $where;'
        : '''
UPDATE $table WITH (UPDLOCK, HOLDLOCK)
SET CAPTION_1D=@oneD, CAPTION_2D=@twoD
WHERE $where;
IF @@ROWCOUNT=0
  INSERT INTO $table (${keys.keys.join(', ')}, CAPTION_1D, CAPTION_2D)
  VALUES (${keys.values.join(', ')}, @oneD, @twoD);
''';

    return DbTransactionStatement(
      sql: [
        ownership,
        if (brandId != null) brandOwnership,
        if (labelSizeId != null) labelOwnership,
        write,
      ].join(),
      params: {
        'customerId': customerId,
        'brandId': ?brandId,
        'labelSizeId': ?labelSizeId,
        if (!clear) ...{'oneD': oneD, 'twoD': twoD},
      },
    );
  }
}
