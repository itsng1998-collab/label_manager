import 'package:label_manager/database/dao.dart';
import 'package:label_manager/database/db_client.dart';
import 'package:label_manager/database/drivers/db_driver.dart';
import 'package:label_manager/features/admin_copy/data/admin_copy_dao.dart';
import 'package:label_manager/features/label_column/data/label_column_save.dart';

typedef CommonLabelImportSource = ({
  int labelSizeId,
  int brandId,
  String brandName,
  String labelSizeName,
});

abstract final class CommonLabelImportDao {
  static const _formHasSettings = '''
NULLIF(LTRIM(RTRIM(CONVERT(NVARCHAR(MAX), RICH_FORM_SHEET))), N'') IS NOT NULL
OR NULLIF(LTRIM(RTRIM(CONVERT(NVARCHAR(MAX), RICH_FORM_DATA))), N'') IS NOT NULL
OR RICH_SETUP_READONLY<>0 OR RICH_SETUP_USE_SCALE<>0
OR RICH_SETUP_USE_MAKEDATE<>0 OR RICH_SETUP_USE_MAKETIME<>0
OR RICH_SETUP_USE_VALIDDATE<>0 OR RICH_SETUP_USE_VALIDTIME<>0
OR COALESCE(RICH_SETUP_MAKEDATE_TYPE, 0)<>0
OR COALESCE(RICH_SETUP_MAKETIME_TYPE, 0)<>0
OR COALESCE(RICH_SETUP_VALIDDATE_TYPE, 0)<>0
OR COALESCE(RICH_SETUP_VALIDTIME_TYPE, 0)<>0
OR NULLIF(LTRIM(RTRIM(RICH_USER_MAKEDATE)), N'') IS NOT NULL
OR NULLIF(LTRIM(RTRIM(RICH_USER_MAKETIME)), N'') IS NOT NULL
OR NULLIF(LTRIM(RTRIM(RICH_USER_VALIDDATE)), N'') IS NOT NULL
OR NULLIF(LTRIM(RTRIM(RICH_USER_VALIDTIME)), N'') IS NOT NULL
''';

  static const sourcesSql = '''
SELECT F.RICH_LABELSIZE_ID AS LABELSIZE_ID,
       B.RICH_BRAND_ID AS BRAND_ID,
       B.RICH_BRAND_NAME AS BRAND_NAME,
       F.RICH_LABELSIZE_NAME AS LABELSIZE_NAME
FROM BM_RICH_LABELSIZE_FORM F
JOIN BM_RICH_BRAND B ON B.RICH_BRAND_ID=F.RICH_BRAND_ID
WHERE B.RICH_CUSTOMER_ID=@customerId
  AND F.RICH_LABELSIZE_ID<>@targetLabelSizeId
ORDER BY B.RICH_BRAND_ORDER, B.RICH_BRAND_ID,
         F.RICH_LABELSIZE_ORDER, F.RICH_LABELSIZE_ID;
''';

  static Future<List<CommonLabelImportSource>> loadSources(
    int customerId,
    int targetLabelSizeId,
  ) async {
    final result = await DbClient.instance.getDataWithParams(sourcesSql, {
      'customerId': customerId,
      'targetLabelSizeId': targetLabelSizeId,
    });
    return DAO.mapRows(
      result,
      (row) => (
        labelSizeId: row['LABELSIZE_ID'] as int,
        brandId: row['BRAND_ID'] as int,
        brandName: row['BRAND_NAME'] as String,
        labelSizeName: row['LABELSIZE_NAME'] as String,
      ),
    );
  }

  static DbTransactionStatement buildCopyStatement({
    required int customerId,
    required int sourceLabelSizeId,
    required int targetLabelSizeId,
    required LabelColumnSchemaCapabilities capabilities,
  }) {
    if (customerId <= 0 ||
        sourceLabelSizeId <= 0 ||
        targetLabelSizeId <= 0 ||
        sourceLabelSizeId == targetLabelSizeId) {
      throw ArgumentError('복사할 원본과 대상 라벨을 확인하세요.');
    }
    if (!capabilities.hasCoreSchema) {
      throw StateError('공용 라벨 복사에 필요한 데이터베이스 구성이 없습니다.');
    }
    String fields(String value) => value
        .split(',')
        .map((field) => field.trim())
        .where(
          (field) =>
              capabilities.hasMainMissingKeywordCheck ||
              !field.endsWith('RICH_USE_MISSING_KEYWORD_CHECK'),
        )
        .join(', ');
    final columns = fields(AdminCopyDAO.copyColumnNames);
    final values = fields(AdminCopyDAO.copySourceColumnValues);
    final auxiliarySql = [
      _copyAuxiliary(
        'BM_RICH_CHECK_COLUMNS',
        'RICH_CHECK_YN',
        includeOrder: false,
      ),
      _copyAuxiliary('BM_RICH_COL_MIN', 'RICH_MIN_CHECK', includeOrder: true),
    ].join('\n');
    return DbTransactionStatement(
      params: {
        'customerId': customerId,
        'sourceLabelSizeId': sourceLabelSizeId,
        'targetLabelSizeId': targetLabelSizeId,
      },
      returnsRows: true,
      sql:
          '''
SET NOCOUNT ON;
DECLARE @LockedId INT;
SELECT @LockedId=F.RICH_LABELSIZE_ID
FROM BM_RICH_LABELSIZE_FORM F WITH (UPDLOCK, HOLDLOCK)
WHERE F.RICH_LABELSIZE_ID IN (@sourceLabelSizeId, @targetLabelSizeId);
IF (SELECT COUNT(*) FROM BM_RICH_LABELSIZE_FORM F
    JOIN BM_RICH_BRAND B WITH (HOLDLOCK) ON B.RICH_BRAND_ID=F.RICH_BRAND_ID
    WHERE F.RICH_LABELSIZE_ID IN (@sourceLabelSizeId, @targetLabelSizeId)
      AND B.RICH_CUSTOMER_ID=@customerId)<>2
  THROW 51130, 'Common label copy ownership validation failed.', 1;
IF EXISTS (SELECT 1 FROM BM_RICH_COLUMN WITH (UPDLOCK, HOLDLOCK)
           WHERE RICH_LABELSIZE_ID=@targetLabelSizeId)
  OR EXISTS (SELECT 1 FROM BM_RICH_ITEM WITH (UPDLOCK, HOLDLOCK)
             WHERE RICH_LABELSIZE_ID=@targetLabelSizeId)
  ${capabilities.hasUpdateContent ? '''OR EXISTS (SELECT 1 FROM BM_UPDATE_ITEM WITH (UPDLOCK, HOLDLOCK)
             WHERE RICH_LABELSIZE_ID=@targetLabelSizeId)''' : ''}
  OR EXISTS (SELECT 1 FROM BM_RICH_LABELSIZE_FORM
      WHERE RICH_LABELSIZE_ID=@targetLabelSizeId AND ($_formHasSettings))
  OR EXISTS (SELECT 1 FROM BM_RICH_CHECK_COLUMNS WITH (UPDLOCK, HOLDLOCK)
      WHERE RICH_LABELSIZE_ID=@targetLabelSizeId AND RICH_CHECK_YN<>0)
  OR EXISTS (SELECT 1 FROM BM_RICH_COL_MIN WITH (UPDLOCK, HOLDLOCK)
      WHERE RICH_LABELSIZE_ID=@targetLabelSizeId AND RICH_MIN_CHECK<>0)
  THROW 51131, 'Target common label is not empty.', 1;

DECLARE @SourceColumns TABLE (SOURCE_ID INT PRIMARY KEY);
INSERT @SourceColumns
SELECT RICH_COLUMN_ID FROM BM_RICH_COLUMN WITH (HOLDLOCK)
WHERE RICH_LABELSIZE_ID=@sourceLabelSizeId;
IF NOT EXISTS (SELECT 1 FROM @SourceColumns)
  AND NOT EXISTS (SELECT 1 FROM BM_RICH_LABELSIZE_FORM
    WHERE RICH_LABELSIZE_ID=@sourceLabelSizeId AND ($_formHasSettings))
  AND NOT EXISTS (SELECT 1 FROM BM_RICH_CHECK_COLUMNS WITH (HOLDLOCK)
    WHERE RICH_LABELSIZE_ID=@sourceLabelSizeId AND RICH_CHECK_YN<>0)
  AND NOT EXISTS (SELECT 1 FROM BM_RICH_COL_MIN WITH (HOLDLOCK)
    WHERE RICH_LABELSIZE_ID=@sourceLabelSizeId AND RICH_MIN_CHECK<>0)
  THROW 51132, 'Source common label has no form or keywords.', 1;
DECLARE @ColumnMap TABLE (SOURCE_ID INT PRIMARY KEY, TARGET_ID INT NOT NULL UNIQUE);
DECLARE @Captured TABLE (TARGET_ID INT NOT NULL);
DECLARE @SourceId INT=(SELECT MIN(SOURCE_ID) FROM @SourceColumns);
WHILE @SourceId IS NOT NULL
BEGIN
  DELETE FROM @Captured;
  INSERT BM_RICH_COLUMN ($columns)
  OUTPUT INSERTED.RICH_COLUMN_ID INTO @Captured
  SELECT @targetLabelSizeId, $values FROM BM_RICH_COLUMN C
  WHERE C.RICH_COLUMN_ID=@SourceId;
  IF (SELECT COUNT(*) FROM @Captured)<>1
    THROW 51133, 'Common label keyword copy failed.', 1;
  INSERT @ColumnMap SELECT @SourceId, TARGET_ID FROM @Captured;
  SET @SourceId=(SELECT MIN(SOURCE_ID) FROM @SourceColumns WHERE SOURCE_ID>@SourceId);
END;
$auxiliarySql

UPDATE G SET COLUMN_GS1_CODE=S.COLUMN_GS1_CODE,
  COLUMN_GS1_FORMAT_OPTION=S.COLUMN_GS1_FORMAT_OPTION,
  COLUMN_SHOW_GS1CODE=S.COLUMN_SHOW_GS1CODE
FROM BM_GS1_COLUMN_INFO G JOIN @ColumnMap M ON M.TARGET_ID=G.COLUMN_ID
JOIN BM_GS1_COLUMN_INFO S WITH (HOLDLOCK) ON S.COLUMN_ID=M.SOURCE_ID;
INSERT BM_GS1_COLUMN_INFO (
  COLUMN_ID, COLUMN_GS1_CODE, COLUMN_GS1_FORMAT_OPTION, COLUMN_SHOW_GS1CODE
)
SELECT M.TARGET_ID, S.COLUMN_GS1_CODE, S.COLUMN_GS1_FORMAT_OPTION,
  S.COLUMN_SHOW_GS1CODE FROM BM_GS1_COLUMN_INFO S WITH (HOLDLOCK)
JOIN @ColumnMap M ON M.SOURCE_ID=S.COLUMN_ID
WHERE NOT EXISTS (SELECT 1 FROM BM_GS1_COLUMN_INFO T WHERE T.COLUMN_ID=M.TARGET_ID);
IF EXISTS (SELECT 1 FROM BM_GS1_CONTAIN_COLUMN S WITH (HOLDLOCK)
    JOIN @ColumnMap M ON M.SOURCE_ID=S.MAIN_COLUMN_ID
    LEFT JOIN @ColumnMap A ON A.SOURCE_ID=S.CONTAIN_COLUMN_ID
    WHERE A.TARGET_ID IS NULL)
  THROW 51134, 'Source GS1 AI mapping is outside the copied label.', 1;
INSERT BM_GS1_CONTAIN_COLUMN (MAIN_COLUMN_ID, CONTAIN_COLUMN_ID)
SELECT M.TARGET_ID, A.TARGET_ID FROM BM_GS1_CONTAIN_COLUMN S WITH (HOLDLOCK)
JOIN @ColumnMap M ON M.SOURCE_ID=S.MAIN_COLUMN_ID
JOIN @ColumnMap A ON A.SOURCE_ID=S.CONTAIN_COLUMN_ID
WHERE NOT EXISTS (SELECT 1 FROM BM_GS1_CONTAIN_COLUMN T
    WHERE T.MAIN_COLUMN_ID=M.TARGET_ID AND T.CONTAIN_COLUMN_ID=A.TARGET_ID);
IF (SELECT COUNT(*) FROM BM_RICH_COLUMN WHERE RICH_LABELSIZE_ID=@targetLabelSizeId)
    <>(SELECT COUNT(*) FROM @SourceColumns)
  OR (SELECT COUNT(*) FROM BM_GS1_CONTAIN_COLUMN T
      JOIN @ColumnMap M ON M.TARGET_ID=T.MAIN_COLUMN_ID)
    <>(SELECT COUNT(*) FROM BM_GS1_CONTAIN_COLUMN S
      JOIN @ColumnMap M ON M.SOURCE_ID=S.MAIN_COLUMN_ID)
  THROW 51135, 'Common label copy mapping verification failed.', 1;
UPDATE T SET ${AdminCopyDAO.copyLabelSizeValues},
  T.RICH_FORM_DATA=S.RICH_FORM_DATA
FROM BM_RICH_LABELSIZE_FORM T
JOIN BM_RICH_LABELSIZE_FORM S ON S.RICH_LABELSIZE_ID=@sourceLabelSizeId
WHERE T.RICH_LABELSIZE_ID=@targetLabelSizeId;
SELECT @targetLabelSizeId AS TARGET_LABELSIZE_ID;
''',
    );
  }

  static String _copyAuxiliary(
    String table,
    String flag, {
    required bool includeOrder,
  }) =>
      '''
IF EXISTS (SELECT 1 FROM $table S WITH (HOLDLOCK)
    LEFT JOIN @ColumnMap M ON M.SOURCE_ID=S.RICH_COLUMN_ID
    WHERE S.RICH_LABELSIZE_ID=@sourceLabelSizeId
      AND S.RICH_COLUMN_ID>0 AND M.TARGET_ID IS NULL)
  THROW 51136, 'Source common label auxiliary mapping is invalid.', 1;
;WITH SourceRows AS (
  SELECT COALESCE(M.TARGET_ID, S.RICH_COLUMN_ID) AS COLUMN_ID, S.*
  FROM $table S WITH (HOLDLOCK)
  LEFT JOIN @ColumnMap M ON M.SOURCE_ID=S.RICH_COLUMN_ID
  WHERE S.RICH_LABELSIZE_ID=@sourceLabelSizeId
)
UPDATE T SET RICH_KEYWORD=S.RICH_KEYWORD, RICH_COLUMN_NAME=S.RICH_COLUMN_NAME,
  $flag=S.$flag${includeOrder ? ', RICH_COLUMN_ORDER=S.RICH_COLUMN_ORDER' : ''}
FROM $table T JOIN SourceRows S ON T.RICH_LABELSIZE_ID=@targetLabelSizeId
  AND (T.RICH_COLUMN_ID=S.COLUMN_ID OR (S.COLUMN_ID<=0 AND T.RICH_KEYWORD=S.RICH_KEYWORD));
INSERT $table (RICH_LABELSIZE_ID, RICH_COLUMN_ID, RICH_KEYWORD, RICH_COLUMN_NAME,
  $flag${includeOrder ? ', RICH_COLUMN_ORDER' : ''})
SELECT @targetLabelSizeId, COALESCE(M.TARGET_ID, S.RICH_COLUMN_ID),
  S.RICH_KEYWORD, S.RICH_COLUMN_NAME, S.$flag${includeOrder ? ', S.RICH_COLUMN_ORDER' : ''}
FROM $table S WITH (HOLDLOCK)
LEFT JOIN @ColumnMap M ON M.SOURCE_ID=S.RICH_COLUMN_ID
WHERE S.RICH_LABELSIZE_ID=@sourceLabelSizeId AND NOT EXISTS (
  SELECT 1 FROM $table T WHERE T.RICH_LABELSIZE_ID=@targetLabelSizeId
  AND (T.RICH_COLUMN_ID=COALESCE(M.TARGET_ID, S.RICH_COLUMN_ID)
    OR (S.RICH_COLUMN_ID<=0 AND T.RICH_KEYWORD=S.RICH_KEYWORD))
);
''';

  static Future<void> copy({
    required int customerId,
    required int sourceLabelSizeId,
    required int targetLabelSizeId,
  }) async {
    final capabilities = LabelColumnSchemaCapabilities.fromResult(
      await DbClient.instance.getData(LabelColumnSaveDao.capabilitySql),
    );
    await DbClient.instance.transaction([
      buildCopyStatement(
        customerId: customerId,
        sourceLabelSizeId: sourceLabelSizeId,
        targetLabelSizeId: targetLabelSizeId,
        capabilities: capabilities,
      ),
    ]);
  }
}
