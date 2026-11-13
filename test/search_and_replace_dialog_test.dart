import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_manager/features/search_and_replace/domain/item_detail.dart';
import 'package:label_manager/features/search_and_replace/domain/search_and_replace.dart';
import 'package:label_manager/features/search_and_replace/presentation/search_and_replace_dialog.dart';
import 'package:label_manager/features/brand/domain/brand.dart';
import 'package:label_manager/features/label_size/domain/label_size.dart';
import 'package:label_manager/widgets/modeless_dropdown_form_field.dart';

void main() {
  const brand = Brand(brandId: 10, customerId: 1, brandName: '브랜드 1');
  const labelSize = LabelSize(
    labelSizeId: 100,
    brandId: 10,
    labelSizeName: '라벨 1',
  );
  const result = ItemDetail(
    itemId: 1000,
    labelSizeId: 100,
    itemName: '품목 1',
    labelSizeName: '라벨 1',
    element: '주원료 1',
    elementSheet: '',
    brandId: 10,
    brandName: '브랜드 1',
  );

  Future<SearchAndReplaceController> pumpContent(
    WidgetTester tester, {
    required bool editable,
    String initialSearchText = '',
    ItemDetailSearcher? search,
    SearchReplaceSaver? save,
    Future<void> Function()? onSaved,
    VoidCallback? onClose,
    Future<void> Function(SearchReplaceEditTarget)? onMoveToEdit,
    Future<void> Function(SearchReplacePrintTarget)? onMoveToPrint,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = SearchAndReplaceController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SearchAndReplaceDialogContent(
            controller: controller,
            customerId: 1,
            editable: editable,
            initialSearchText: initialSearchText,
            loadBrands: (_) async => const [brand],
            loadLabelSizes: (_) async => const [labelSize],
            search:
                search ??
                ({
                  required customerId,
                  required type,
                  required query,
                  brandId,
                  labelSizeId,
                }) async => const [result],
            save: save ?? (_) async {},
            onMoveToEdit: onMoveToEdit ?? (_) async {},
            onMoveToPrint: onMoveToPrint ?? (_) async {},
            onSaved: onSaved ?? () async {},
            onCommitOutcomeUnknown: onClose ?? () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('initial query searches once after brand loading', (tester) async {
    var calls = 0;
    String? searched;
    await pumpContent(
      tester,
      editable: true,
      initialSearchText: '초기 품명',
      search:
          ({
            required customerId,
            required type,
            required query,
            brandId,
            labelSizeId,
          }) async {
            calls += 1;
            searched = query;
            return const [result];
          },
    );

    expect(calls, 1);
    expect(searched, '초기 품명');
    expect(find.text('품목 1'), findsOneWidget);
  });

  testWidgets('edit move keeps target and blocks duplicate pending moves', (
    tester,
  ) async {
    final pending = Completer<void>();
    final targets = <SearchReplaceEditTarget>[];
    await pumpContent(
      tester,
      editable: true,
      initialSearchText: '버터',
      onMoveToEdit: (target) {
        targets.add(target);
        return pending.future;
      },
    );
    await tester.tap(find.text('품목 1'));
    await tester.pumpAndSettle();
    final move = find.byKey(const ValueKey('searchReplaceMoveEditButton'));
    await tester.tap(move);
    await tester.pump();
    await tester.tap(move);
    await tester.pump();
    expect(targets, hasLength(1));
    expect(targets.single.brandId, 10);
    expect(targets.single.labelSizeId, 100);
    expect(targets.single.itemId, 1000);
    pending.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed edit move shows error and allows retry', (tester) async {
    var calls = 0;
    await pumpContent(
      tester,
      editable: true,
      initialSearchText: '버터',
      onMoveToEdit: (_) async {
        calls += 1;
        if (calls == 1) throw StateError('대상 로딩 실패');
      },
    );
    await tester.tap(find.text('품목 1'));
    await tester.pumpAndSettle();
    final move = find.byKey(const ValueKey('searchReplaceMoveEditButton'));
    await tester.tap(move);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('대상 로딩 실패'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    await tester.tap(move);
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('brand and label filters retain results until another search', (tester) async {
    var searches = 0;
    int? searchedBrand;
    int? searchedLabelSize;
    await pumpContent(
      tester,
      editable: true,
      initialSearchText: '품목',
      search: ({
        required customerId,
        required type,
        required query,
        brandId,
        labelSizeId,
      }) async {
        searches++;
        searchedBrand = brandId;
        searchedLabelSize = labelSizeId;
        return searches == 1 ? const [result] : const [];
      },
    );

    var brandSelector = tester.widget<ModelessDropdownFormField<int>>(
      find.byKey(const ValueKey('searchReplaceBrand')),
    );
    var labelCheckbox = tester.widget<Checkbox>(
      find.byKey(const ValueKey('searchReplaceUseLabelSize')),
    );
    expect(brandSelector.onChanged, isNull);
    expect(labelCheckbox.onChanged, isNull);

    await tester.tap(find.byKey(const ValueKey('searchReplaceUseBrand')));
    await tester.pump();
    brandSelector = tester.widget<ModelessDropdownFormField<int>>(
      find.byKey(const ValueKey('searchReplaceBrand')),
    );
    labelCheckbox = tester.widget<Checkbox>(
      find.byKey(const ValueKey('searchReplaceUseLabelSize')),
    );
    expect(brandSelector.onChanged, isNotNull);
    expect(labelCheckbox.onChanged, isNotNull);

    await tester.tap(find.byKey(const ValueKey('searchReplaceBrand')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('브랜드 1').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('searchReplaceUseLabelSize')));
    await tester.pump();
    final labelSelector = tester.widget<ModelessDropdownFormField<int>>(
      find.byKey(const ValueKey('searchReplaceLabelSize')),
    );
    expect(labelSelector.onChanged, isNotNull);
    await tester.tap(find.byKey(const ValueKey('searchReplaceLabelSize')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('라벨 1').last);
    await tester.pumpAndSettle();
    expect(searches, 1);
    expect(find.text('품목 1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('searchReplaceSearchButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(searches, 2);
    expect(searchedBrand, 10);
    expect(searchedLabelSize, 100);
    expect(find.text('품목 1'), findsNothing);
    expect(find.text('검색결과가 존재하지 않습니다!'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('filter labels leave space before dropdowns', (tester) async {
    await pumpContent(tester, editable: true);

    final brandLabel = tester.getRect(
      find.byKey(const ValueKey('searchReplaceBrandLabel')),
    );
    final brandSelector = tester.getRect(
      find.byKey(const ValueKey('searchReplaceBrand')),
    );
    final labelSizeLabel = tester.getRect(
      find.byKey(const ValueKey('searchReplaceLabelSizeLabel')),
    );
    final labelSizeSelector = tester.getRect(
      find.byKey(const ValueKey('searchReplaceLabelSize')),
    );

    expect(brandSelector.left - brandLabel.right, 8);
    expect(labelSizeSelector.left - labelSizeLabel.right, 8);
  });

  testWidgets('read only user keeps search and move commands only', (
    tester,
  ) async {
    await pumpContent(
      tester,
      editable: false,
      initialSearchText: '품목',
    );

    expect(find.byKey(const ValueKey('searchReplaceBatchButton')), findsNothing);
    expect(find.byKey(const ValueKey('searchReplaceSaveButton')), findsNothing);
    expect(
      find.byKey(const ValueKey('searchReplaceMoveEditButton')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('searchReplaceMovePrintButton')),
      findsOneWidget,
    );
  });

  testWidgets('committed save closes after owner reload failure', (
    tester,
  ) async {
    var saves = 0;
    var closes = 0;
    await pumpContent(
      tester,
      editable: true,
      initialSearchText: '품목',
      save: (_) async => saves += 1,
      onSaved: () async => throw Exception('reload failed'),
      onClose: () => closes += 1,
    );

    await tester.tap(find.text('주원료 1'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('주원료 1'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('searchReplaceElementEditor')),
      '변경 원료',
    );
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('searchReplaceSaveButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();

    expect(saves, 1);
    expect(find.text('저장은 완료됐지만 화면 갱신에 실패했습니다.'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(closes, 1);
  });
}