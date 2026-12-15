import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:label_manager/features/brand/domain/brand.dart';
import 'package:label_manager/features/label_column/domain/barcode_caption_settings.dart';
import 'package:label_manager/features/label_column/domain/column.dart';
import 'package:label_manager/features/label_size/domain/label_size.dart';
import 'package:label_manager/widgets/blocking_modeless_dialog.dart';

class BarcodeCaptionSettingsDialog extends StatefulWidget {
  const BarcodeCaptionSettingsDialog({
    super.key,
    required this.customerId,
    required this.customerName,
    required this.brands,
    required this.initialSettings,
    required this.loadLabelSizes,
    required this.loadColumns,
    required this.save,
    required this.close,
  });

  final int customerId;
  final String customerName;
  final List<Brand> brands;
  final Map<BarcodeCaptionScope, BarcodeCaptionValues> initialSettings;
  final Future<List<LabelSize>> Function(int brandId) loadLabelSizes;
  final Future<List<TColumn>> Function(int labelSizeId) loadColumns;
  final Future<void> Function(BarcodeCaptionScope, BarcodeCaptionValues) save;
  final VoidCallback close;

  @override
  State<BarcodeCaptionSettingsDialog> createState() =>
      _BarcodeCaptionSettingsDialogState();
}

class _BarcodeCaptionSettingsDialogState
    extends State<BarcodeCaptionSettingsDialog> {
  final _oneD = TextEditingController();
  final _twoD = TextEditingController();
  final _drafts = <BarcodeCaptionScope, BarcodeCaptionValues>{};
  final _sizes = <int, Future<List<LabelSize>>>{};
  final _columns = <int, Future<List<TColumn>>>{};
  final _expandedBrands = <int>{};
  late final Map<BarcodeCaptionScope, BarcodeCaptionValues> _saved;
  late BarcodeCaptionScope _selected;
  late String _selectedName;
  bool _rootExpanded = true;
  bool _saving = false;
  String? _saveError;

  BarcodeCaptionScope _scope([int? brandId, int? labelSizeId]) =>
      (customerId: widget.customerId, brandId: brandId, labelSizeId: labelSizeId);

  String get _rootName => '아이디(거래처) · ${widget.customerName}';

  @override
  void initState() {
    super.initState();
    _saved = Map.of(widget.initialSettings);
    _selected = _scope();
    _selectedName = _rootName;
    _setFields(_savedValues(_selected));
  }

  @override
  void dispose() {
    _oneD.dispose();
    _twoD.dispose();
    super.dispose();
  }

  BarcodeCaptionValues _savedValues(BarcodeCaptionScope scope) =>
      _saved[scope] ?? emptyBarcodeCaptionValues;

  void _setFields(BarcodeCaptionValues values) {
    _oneD.text = values.oneD;
    _twoD.text = values.twoD;
  }

  void _select(BarcodeCaptionScope scope, String name) {
    if (_saving || _selected == scope) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _selected = scope;
      _selectedName = name;
      _saveError = null;
      _setFields(_drafts[scope] ?? _savedValues(scope));
    });
  }

  void _updateDraft() {
    final values = (oneD: _oneD.text, twoD: _twoD.text);
    setState(() {
      if (values == _savedValues(_selected)) {
        _drafts.remove(_selected);
      } else {
        _drafts[_selected] = values;
      }
      _saveError = null;
    });
  }

  void _reset() {
    _setFields(emptyBarcodeCaptionValues);
    _updateDraft();
  }

  void _close() {
    if (!_saving) widget.close();
  }

  Future<void> _save() async {
    final scope = _selected;
    final draft = _drafts[scope];
    if (draft == null || _saving) return;
    final values = (
      oneD: draft.oneD.trim().isEmpty ? '' : draft.oneD,
      twoD: draft.twoD.trim().isEmpty ? '' : draft.twoD,
    );
    if (values.oneD.length > maxBarcodeCaptionLength ||
        values.twoD.length > maxBarcodeCaptionLength) {
      setState(() => _saveError = '문구는 $maxBarcodeCaptionLength자까지 입력할 수 있습니다.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.save(scope, values);
      if (!mounted) return;
      setState(() {
        _saved[scope] = values;
        _drafts.remove(scope);
        _setFields(values);
      });
    } catch (error) {
      if (mounted) setState(() => _saveError = '저장하지 못했습니다: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inherited = barcodeCaptionLayers(_saved, _selected, includeSelf: false);
    final labelSizeId = _selected.labelSizeId;
    return PopScope(
      canPop: !_saving,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
        child: Focus(
          autofocus: true,
          child: BlockingModelessDialogFrame(
            title: '하단 텍스트 설정',
            width: 900,
            height: 600,
            onClose: _close,
            closeEnabled: !_saving,
            footer: _buildFooter(),
            child: LayoutBuilder(
              builder: (context, constraints) => Row(
                children: [
                  SizedBox(
                    width: constraints.maxWidth * 0.30,
                    height: double.infinity,
                    child: _buildTree(),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              _selectedName,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            if (_selected.brandId == null)
                              const Text('같은 거래처의 모든 로그인 아이디에 공유되는 기본값입니다.'),
                            const SizedBox(height: 12),
                            _buildField(false, _oneD, inherited),
                            const SizedBox(height: 8),
                            _buildField(true, _twoD, inherited),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: OutlinedButton(
                                onPressed: _saving ||
                                        (_oneD.text.isEmpty && _twoD.text.isEmpty)
                                    ? null
                                    : _reset,
                                child: const Text('현재 단계 초기화'),
                              ),
                            ),
                            if (labelSizeId != null) ...[
                              const SizedBox(height: 16),
                              _buildPreview(labelSizeId, inherited),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFooter() => SafeArea(
    top: false,
    minimum: const EdgeInsets.fromLTRB(12, 4, 12, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_saveError case final error?)
          Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        Row(
          children: [
            const Expanded(
              child: Text('저장은 현재 단계에만 적용됩니다. 취소하면 저장하지 않은 변경이 사라집니다.'),
            ),
            TextButton(
              onPressed: _saving ? null : _close,
              child: const Text('취소'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _saving || !_drafts.containsKey(_selected) ? null : _save,
              child: Text(_saving ? '저장 중…' : '저장'),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _buildTree() => ListView(
    padding: const EdgeInsets.symmetric(vertical: 4),
    children: [
      _treeNode(
        scope: _scope(),
        name: _rootName,
        depth: 0,
        expanded: _rootExpanded,
        toggle: () => setState(() => _rootExpanded = !_rootExpanded),
      ),
      if (_rootExpanded)
        for (final brand in widget.brands) ...[
          _treeNode(
            scope: _scope(brand.brandId),
            name: brand.brandName,
            depth: 1,
            expanded: _expandedBrands.contains(brand.brandId),
            toggle: () => setState(() {
              if (!_expandedBrands.remove(brand.brandId)) {
                _expandedBrands.add(brand.brandId);
              }
            }),
          ),
          if (_expandedBrands.contains(brand.brandId))
            Padding(
              padding: const EdgeInsets.only(left: 14),
              child: _buildSizes(brand.brandId),
            ),
        ],
    ],
  );

  Widget _treeNode({
    required BarcodeCaptionScope scope,
    required String name,
    required int depth,
    bool expanded = false,
    VoidCallback? toggle,
  }) => ListTile(
    dense: true,
    visualDensity: VisualDensity.compact,
    selected: scope == _selected,
    selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
    enabled: !_saving,
    contentPadding: EdgeInsets.only(left: 6 + depth * 12, right: 6),
    minLeadingWidth: 32,
    horizontalTitleGap: 4,
    leading: toggle == null
        ? const SizedBox(width: 32, child: Icon(Icons.description_outlined, size: 18))
        : IconButton(
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            padding: EdgeInsets.zero,
            tooltip: '$name ${expanded ? '접기' : '펼치기'}',
            onPressed: _saving ? null : toggle,
            icon: Icon(expanded ? Icons.expand_more : Icons.chevron_right, size: 20),
          ),
    title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
    trailing: _drafts.containsKey(scope)
        ? const Tooltip(message: '저장하지 않은 변경', child: Icon(Icons.edit, size: 14))
        : null,
    onTap: _saving ? null : () => _select(scope, name),
  );

  Widget _buildSizes(int brandId) => FutureBuilder(
    future: _sizes.putIfAbsent(
      brandId,
      () => Future.sync(() => widget.loadLabelSizes(brandId)),
    ),
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(8),
          child: LinearProgressIndicator(),
        );
      }
      if (snapshot.hasError) {
        return _buildLoadError(
          '라벨 크기 목록',
          snapshot.error,
          () => setState(() => _sizes.remove(brandId)),
        );
      }
      final sizes = snapshot.requireData;
      if (sizes.isEmpty) return const Text('라벨 크기 없음');
      return Column(
        children: [
          for (final size in sizes)
            _treeNode(
              scope: _scope(brandId, size.labelSizeId),
              name: size.labelSizeName,
              depth: 1,
            ),
        ],
      );
    },
  );

  Widget _buildField(
    bool twoD,
    TextEditingController controller,
    BarcodeCaptionLayers inherited,
  ) {
    final choice = resolveBarcodeCaption(inherited, twoD: twoD);
    final inheritedText = choice.text;
    return TextField(
      controller: controller,
      enabled: !_saving,
      maxLength: maxBarcodeCaptionLength,
      onChanged: (_) => _updateDraft(),
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: '${twoD ? '2D' : '1D'} 하단 텍스트',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintText: inheritedText ?? '바코드 값 사용',
        hintStyle: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
        ),
        helperText: '미입력 시: ${choice.source.label}',
        helperMaxLines: 2,
      ),
    );
  }

  Widget _buildPreview(int labelSizeId, BarcodeCaptionLayers inherited) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('라벨 크기 미리보기', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 4),
      FutureBuilder(
        future: _columns.putIfAbsent(
          labelSizeId,
          () => Future.sync(() => widget.loadColumns(labelSizeId)),
        ),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          if (snapshot.hasError) {
            return _buildLoadError(
              '미리보기',
              snapshot.error,
              () => setState(() => _columns.remove(labelSizeId)),
            );
          }
          return _buildPreviewRows(snapshot.requireData, (
            labelSize: _drafts[_selected] ?? _saved[_selected],
            brand: inherited.brand,
            customer: inherited.customer,
          ));
        },
      ),
    ],
  );

  Widget _buildLoadError(String name, Object? error, VoidCallback retry) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$name 불러오기에 실패했습니다: $error',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          TextButton(onPressed: _saving ? null : retry, child: const Text('다시 시도')),
        ],
      );

  Widget _buildPreviewRows(List<TColumn> columns, BarcodeCaptionLayers layers) {
    final rows = <TableRow>[];
    for (final column in columns) {
      final dimension = barcodeCaptionDimension(column);
      if (dimension == null) continue;
      final choice = resolveBarcodeCaption(
        layers,
        twoD: dimension,
        individual: individualBarcodeCaption(column),
      );
      rows.add(
        TableRow(
          children: [
            _tableCell(column.columnName.trim().isEmpty ? column.keyword : column.columnName),
            _tableCell(choice.text ?? '바코드 값'),
            _tableCell(choice.source.label),
          ],
        ),
      );
    }
    if (rows.isEmpty) return const Text('미리볼 바코드가 없습니다.');
    return Table(
      border: TableBorder(
        horizontalInside: BorderSide(color: Theme.of(context).dividerColor),
      ),
      columnWidths: const {
        0: FlexColumnWidth(3),
        1: FlexColumnWidth(5),
        2: FlexColumnWidth(2),
      },
      children: [
        TableRow(
          decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainer),
          children: [
            _tableCell('바코드 이름', header: true),
            _tableCell('적용 문구', header: true),
            _tableCell('출처', header: true),
          ],
        ),
        ...rows,
      ],
    );
  }

  Widget _tableCell(String text, {bool header = false}) => Padding(
    padding: const EdgeInsets.all(6),
    child: Text(text, style: header ? Theme.of(context).textTheme.labelLarge : null),
  );
}
