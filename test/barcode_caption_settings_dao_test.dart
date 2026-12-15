import 'package:flutter_test/flutter_test.dart';
import 'package:label_manager/core/user.dart';
import 'package:label_manager/database/windows_odbc/odbc_param_utils.dart';
import 'package:label_manager/features/customer/domain/customer.dart';
import 'package:label_manager/features/label_column/data/barcode_caption_settings_dao.dart';
import 'package:label_manager/features/label_column/domain/barcode_caption_settings.dart';

const BarcodeCaptionScope customerScope = (
  customerId: 7,
  brandId: null,
  labelSizeId: null,
);
const BarcodeCaptionScope brandScope = (
  customerId: 7,
  brandId: 14,
  labelSizeId: null,
);
const BarcodeCaptionScope labelScope = (
  customerId: 7,
  brandId: 14,
  labelSizeId: 21,
);

void setGrade(UserGrade grade) {
  User.setInstance(
    User(
      userId: 'user',
      marketId: 1,
      name: '',
      pwd: '',
      grade: grade,
      marketName: '',
      customerName: '',
    ),
  );
}

void main() {
  setUp(() {
    Customer.setInstance(
      const Customer(customerId: 7, cooperatorId: '', customerName: ''),
    );
    setGrade(UserGrade.MANAGER_USER);
  });
  tearDown(() {
    Customer.setInstance(null);
    User.setInstance(null);
  });

  test('missing install allows output fallback but not settings', () async {
    var queries = 0;
    Future<Object> query(String sql, Map<String, dynamic> params) async {
      queries++;
      expect(sql, contains('OBJECT_ID'));
      return {
        'rows': [
          {'IS_INSTALLED': 0},
        ],
      };
    }

    expect(await BarcodeCaptionSettingsDao.loadWithQuery(7, query: query), {});
    await expectLater(
      BarcodeCaptionSettingsDao.loadWithQuery(
        7,
        requireInstalled: true,
        query: query,
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('BM_RICH_BARCODE_CAPTION.sql'),
        ),
      ),
    );
    expect(queries, 2);
  });

  test('ordinary readers get customer, brand, and label Unicode values', () async {
    setGrade(UserGrade.CLIENT_USER);
    Future<Object> query(String sql, Map<String, dynamic> params) async {
      if (params.isEmpty) {
        return {
          'rows': [
            {'IS_INSTALLED': 1},
          ],
        };
      }
      expect(params, {'customerId': 7});
      expect(sql, contains('B.RICH_CUSTOMER_ID=S.RICH_CUSTOMER_ID'));
      expect(sql, contains('F.RICH_BRAND_ID=S.RICH_BRAND_ID'));
      return {
        'rows': [
          {
            'BRAND_ID': null,
            'LABELSIZE_ID': null,
            'CAPTION_1D': '거래처',
            'CAPTION_2D': '',
          },
          {
            'BRAND_ID': 14,
            'LABELSIZE_ID': null,
            'CAPTION_1D': '',
            'CAPTION_2D': '브랜드',
          },
          {
            'BRAND_ID': 14,
            'LABELSIZE_ID': 21,
            'CAPTION_1D': "라벨's",
            'CAPTION_2D': '',
          },
        ],
      };
    }

    expect(await BarcodeCaptionSettingsDao.loadWithQuery(7, query: query), {
      customerScope: (oneD: '거래처', twoD: ''),
      brandScope: (oneD: '', twoD: '브랜드'),
      labelScope: (oneD: "라벨's", twoD: ''),
    });
  });

  test('writes reject ordinary users and other customers before querying', () async {
    setGrade(UserGrade.CLIENT_USER);
    await expectLater(
      BarcodeCaptionSettingsDao.save(customerScope, (oneD: 'A', twoD: '')),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('권한'))),
    );
    setGrade(UserGrade.SYSTEM_ADMIN_USER);
    await expectLater(
      BarcodeCaptionSettingsDao.save(
        (customerId: 8, brandId: null, labelSizeId: null),
        (oneD: 'A', twoD: ''),
      ),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('고객'))),
    );
  });

  test('partial blank upserts; all blank deletes only the owned scope', () {
    const text = "  한국어's  ";
    final upsert = BarcodeCaptionSettingsDao.buildSaveStatement(
      labelScope,
      (oneD: text, twoD: '\t '),
    );
    expect(upsert.sql, contains('RICH_BRAND_ID=@brandId AND RICH_CUSTOMER_ID=@customerId'));
    expect(upsert.sql, contains('RICH_LABELSIZE_ID=@labelSizeId AND RICH_BRAND_ID=@brandId'));
    expect(upsert.sql, contains('WITH (UPDLOCK, HOLDLOCK)'));
    expect(upsert.sql, contains('IF @@ROWCOUNT=0'));
    expect(upsert.sql, isNot(contains(text)));
    final prepared = prepareStatement(upsert.sql, upsert.params);
    expect(
      prepared.entries.where((param) => param.name == '@oneD').map((p) => p.value),
      [text, text],
    );
    expect(upsert.params['twoD'], '');

    final delete = BarcodeCaptionSettingsDao.buildSaveStatement(
      labelScope,
      (oneD: '  ', twoD: '\n\t'),
    );
    expect(delete.sql, contains('THROW 51142'));
    expect(delete.sql, contains('DELETE FROM its_labelmanager.BM_RICH_BARCODE_CAPTION_LABEL WHERE '
        'RICH_CUSTOMER_ID=@customerId AND RICH_BRAND_ID=@brandId AND RICH_LABELSIZE_ID=@labelSizeId;'));
    expect(delete.params, {'customerId': 7, 'brandId': 14, 'labelSizeId': 21});
    expect(
      () => BarcodeCaptionSettingsDao.buildSaveStatement(
        (customerId: 7, brandId: null, labelSizeId: 21),
        (oneD: '', twoD: ''),
      ),
      throwsArgumentError,
    );
  });
}
