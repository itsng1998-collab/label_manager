import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fortune_sheet/fortune_sheet.dart' hide Image;
import 'package:label_manager/features/label_print/domain/item_code_data_resolver.dart';
import 'package:label_manager/features/label_sheet/application/label_sheet_barcode_renderer.dart';
import 'package:label_manager/features/gs1/application/gs1_ai_definitions.dart';
import 'package:label_manager/features/label_column/data/label_column_candidates.dart';
import 'package:label_manager/features/label_column/domain/label_column_candidates.dart';
import 'package:label_manager/features/label_column/domain/label_column_edit.dart';
import 'package:label_manager/features/label_column/domain/label_column_display_settings.dart';
import 'package:label_manager/core/barcode.dart';
import 'package:label_manager/features/label_column/domain/column.dart';
import 'package:label_manager/features/label_column/domain/column_text_template.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';
import 'package:label_manager/features/label_column/domain/natrium_qr.dart';
import 'package:label_manager/features/label_column/domain/barcode_caption_settings.dart';
import 'package:label_manager/widgets/blocking_modeless_dialog.dart';
import 'package:label_manager/utils/regression_debug_log.dart';
import 'package:label_manager/widgets/swipe_action_table.dart';

typedef _DisplayField = LabelColumnDisplayField;

bool labelColumnTimeBarcodeEnabled(BarcodeType barcodeType) =>
    barcodeType != BarcodeType.CodeEAN13 &&
    barcodeType != BarcodeType.UpcA &&
    barcodeType != BarcodeType.CodeEAN8;

int labelColumnNormalizedTimeBarcodeType(
  BarcodeType barcodeType,
  int timeBarcodeType,
) {
  if (!labelColumnTimeBarcodeEnabled(barcodeType)) return 0;
  return labelColumnTimeBarcodeOptions.containsKey(timeBarcodeType)
      ? timeBarcodeType
      : 0;
}

const double _labelColumnDialogMaxWidth = 1264;
const double _labelColumnDialogMinContentWidth = 1144;
const double _customerCandidateRegionWidth = 426;
const double _customerTypeColumnWidth = 176;
const labelColumnTextReferenceColor = Color(0xFFF3D9F5);
const _labelColumnEditingColor = Color(0xFFE3F2FD);

typedef _TextKeyword = ({String keyword, String name, String typeName});
typedef LabelColumnBarcodePreviewItem = ({
  String name,
  Map<int, String> values,
});
typedef _BarcodePreviewResolver = ItemCodeDataResult Function(
  String template, LabelColumnBarcodePreviewItem item,
);
typedef _BarcodePreviewImage = ({
  FortuneBarcodeRenderResult? image,
  bool failed,
});

@visibleForTesting
double labelColumnEditDialogWidth(double screenWidth) =>
  (screenWidth - 56).clamp(320.0, _labelColumnDialogMaxWidth);

typedef FixedColumnTypesLoader = Future<List<FixedColumnType>> Function();
typedef FixedColumnCandidatesLoader =
    Future<List<FixedColumnCandidate>> Function(int typeId);
typedef CustomerColumnCandidatesLoader =
    Future<List<CustomerColumnCandidate>> Function(int customerId);

enum LabelColumnCandidateSource { fixed, customer }

class LabelColumnEditDialog extends StatefulWidget {
  const LabelColumnEditDialog({
    super.key,
    required this.labelSizeId,
    required this.customerId,
    required this.initialColumns,
    required this.canSave,
    required this.onSave,
    required this.onClose,
    this.loadFixedTypes = FixedColumnDAO.selectTypes,
    this.loadFixedCandidates = FixedColumnDAO.selectCandidates,
    this.loadCustomerCandidates = CustomerColumnDAO.selectByCustomerId,
    this.barcodePreviewItems = const [],
    this.barcodePreviewRenderer = labelSheetBarcodeRenderer,
    this.captionLayers = emptyBarcodeCaptionLayers,
    this.displaySettings = const {},
  });

  final int labelSizeId;
  final int customerId;
  final List<TColumn> initialColumns;
  final Future<bool> Function() canSave;
  final Future<void> Function(LabelColumnDialogSaveCommand command) onSave;
  final VoidCallback onClose;
  final FixedColumnTypesLoader loadFixedTypes;
  final FixedColumnCandidatesLoader loadFixedCandidates;
  final CustomerColumnCandidatesLoader loadCustomerCandidates;
  final List<LabelColumnBarcodePreviewItem> barcodePreviewItems;
  final FortuneBarcodeRenderer barcodePreviewRenderer;
  final BarcodeCaptionLayers captionLayers;
  final LabelColumnDisplaySettings displaySettings;

  @override
  State<LabelColumnEditDialog> createState() => _LabelColumnEditDialogState();
}

class _LabelColumnEditDialogState extends State<LabelColumnEditDialog> {
  late LabelColumnEditSession _session;
  LabelColumnCandidateSource _candidateSource = LabelColumnCandidateSource.fixed;
  List<FixedColumnType> _fixedTypes = const [];
  List<FixedColumnCandidate> _fixedCandidates = const [];
  CustomerColumnEditSession? _appliedCustomerSession;
  CustomerColumnEditSession? _customerSession;
  int? _fixedTypeId;
  String? _selectedCandidateKey;
  bool _busy = false;
  bool _loadingFixedCandidates = true;
  bool _loadingCustomerCandidates = true;
  int _draftSequence = 0;
  int _propertyRevision = 0;
  String? _editingCustomerKey;
  int? _customerScrollToIndex;
  bool _candidateTableDragging = false;
  bool _candidateTableFocused = false;
  bool _removeDropEating = false;
  bool _closeRequestPending = false;

  bool get _exclusiveMode => _session.mode != LabelColumnEditMode.normal;
  bool get _normalEnabled => !_busy && !_exclusiveMode;
  bool get _propertyPending =>
      _session.propertyDirty ||
      (_session.propertyBaseline != null &&
          _session.pendingInitialApplyColumnKeys.contains(
            _session.propertyBaseline!.key,
          ));
  bool get _workspaceEnabled => _normalEnabled && !_propertyPending;
  bool get _customerEditEnabled =>
      _workspaceEnabled &&
      !_loadingCustomerCandidates &&
      _appliedCustomerSession != null;
  bool get _loadingSelectedCandidates =>
      _candidateSource == LabelColumnCandidateSource.fixed
      ? _loadingFixedCandidates
      : _loadingCustomerCandidates;
  bool get _dialogDirty =>
      _session.workingDirty || (_appliedCustomerSession?.isDirty ?? false);
  List<TColumnType> get _columnTypes {
    final configured = TColumnType.datas;
    if (configured != null && configured.isNotEmpty) return configured;
    final byCode = <int, TColumnType>{
      for (final row in widget.initialColumns) row.columnType.code: row.columnType,
    };
    byCode.putIfAbsent(
      TColumnType.TYPE_BASE,
      () => const TColumnType(code: TColumnType.TYPE_BASE, name: '기본', order: 0),
    );
    return byCode.values.toList()..sort((a, b) => a.order.compareTo(b.order));
  }

  @override
  void initState() {
    super.initState();
    _session = LabelColumnEditSession.fromColumns(
      labelSizeId: widget.labelSizeId,
      columns: List<TColumn>.unmodifiable(widget.initialColumns),
    );
    if (_session.selectedColumn != null) {
      _session = _session.beginPropertyEdit();
    }
    _loadInitialCandidates();
  }

  Future<void> _loadInitialCandidates() async {
    final errors = await Future.wait([
      _loadInitialFixedCandidates(),
      _loadInitialCustomerCandidates(),
    ]);
    for (final error in errors.nonNulls) {
      if (!mounted) return;
      await _showMessage(error.key, error.value);
    }
  }

  Future<MapEntry<String, String>?> _loadInitialFixedCandidates() async {
    try {
      final types = await widget.loadFixedTypes();
      if (!mounted) return null;
      final typeId = types.isEmpty ? null : types.first.id;
      final fixed = typeId == null
          ? const <FixedColumnCandidate>[]
          : await widget.loadFixedCandidates(typeId);
      if (!mounted) return null;
      setState(() {
        _fixedTypes = types;
        _fixedTypeId = typeId;
        _fixedCandidates = fixed;
        _loadingFixedCandidates = false;
      });
      return null;
    } catch (error) {
      if (!mounted) return null;
      setState(() => _loadingFixedCandidates = false);
      return MapEntry('고정 항목 조회 실패', error.toString());
    }
  }

  Future<MapEntry<String, String>?> _loadInitialCustomerCandidates() async {
    try {
      final customer = await widget.loadCustomerCandidates(widget.customerId);
      if (!mounted) return null;
      setState(() {
        _appliedCustomerSession = CustomerColumnEditSession.fromCandidates(
          customerId: widget.customerId,
          candidates: customer,
        );
        _loadingCustomerCandidates = false;
      });
      return null;
    } catch (error) {
      if (!mounted) return null;
      setState(() => _loadingCustomerCandidates = false);
      return MapEntry('사용자 항목 조회 실패', error.toString());
    }
  }

  Future<void> _changeFixedType(int? typeId) async {
    if (typeId == null || _busy) return;
    setState(() {
      _fixedTypeId = typeId;
      _selectedCandidateKey = null;
      _loadingFixedCandidates = true;
    });
    try {
      final rows = await widget.loadFixedCandidates(typeId);
      if (!mounted || _fixedTypeId != typeId) return;
      setState(() {
        _fixedCandidates = rows;
        _loadingFixedCandidates = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingFixedCandidates = false);
      await _showMessage('고정 항목 조회 실패', error.toString());
    }
  }

  void _selectColumn(String key) {
    if (!_workspaceEnabled || key == _session.selectedColumnKey) return;
    setState(() {
      _session = _session.select(key).beginPropertyEdit();
      _propertyRevision += 1;
    });
  }

  void _updateProperty(TColumn column) {
    if (!_normalEnabled || _session.propertyDraft == null) return;
    setState(() {
      _session = _session.updatePropertyDraft(
        _session.propertyDraft!.copyWith(column: column),
      );
    });
  }

  Future<void> _applyProperty() async {
    if (!_normalEnabled) return;
    try {
      setState(() {
        final propertyDraft = _session.propertyDraft;
        if (propertyDraft != null) {
          _session = _session.updatePropertyDraft(
            propertyDraft.copyWith(
              column: _normalizeGs1ContainColumns(propertyDraft.column),
            ),
          );
        }
        _session = _session.applyProperty();
        if (_session.selectedColumn != null) {
          _session = _session.beginPropertyEdit();
        }
        _propertyRevision += 1;
      });
    } catch (error) {
      await _showMessage('입력 확인', error.toString());
    }
  }

  String _gs1ContainKeywords(TColumn column) {
    if (column.columnType.code != TColumnType.TYPE_GS1_BARCODE) {
      return column.containColumns;
    }
    final keywordById = <int, String>{
      for (final draft in _session.workingColumns)
        if (draft.column.columnType.code == TColumnType.TYPE_GS1_AI &&
            draft.column.columnId > 0)
          draft.column.columnId: draft.column.keyword,
    };
    return column.containColumns
        .split('|')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .map((value) {
          final keyword = keywordById[int.tryParse(value)];
          return keyword == null ? value : '#$keyword';
        })
        .join('|');
  }

  TColumn _normalizeGs1ContainColumns(TColumn column) {
    if (column.columnType.code != TColumnType.TYPE_GS1_BARCODE) return column;
    if (!gs1BarcodeFormats.containsKey(column.barcodeType)) {
      throw const LabelColumnValidationException(
        'GS1 바코드에서 지원하는 바코드 종류를 선택하세요.',
      );
    }
    final gs1Columns = _session.workingColumns
        .where(
          (draft) =>
              draft.column.columnType.code == TColumnType.TYPE_GS1_AI,
        )
        .toList();
    final values = <String>[];
    for (final value in _gs1ContainTokens(column.containColumns)) {
      final numericId = int.tryParse(value);
      if (numericId != null) {
        values.add('$numericId');
        continue;
      }
      final keyword = (value.startsWith('#') ? value.substring(1) : value)
          .trim()
          .toUpperCase();
      final match = gs1Columns
          .where(
            (draft) => draft.column.keyword.trim().toUpperCase() == keyword,
          )
          .firstOrNull;
      if (match == null) {
        throw LabelColumnValidationException(
          'GS1 AI 키워드를 찾을 수 없습니다: $value',
        );
      }
      values.add(
        match.column.columnId > 0 ? '${match.column.columnId}' : '#$keyword',
      );
    }
    final normalized = values.toSet().join('|');
    return column.copyWith(
      useGS1Code: true,
      containColumns: normalized.isEmpty ? '' : '$normalized|',
    );
  }

  void _cancelProperty() {
    if (!_normalEnabled) return;
    setState(() {
      _session = _session.cancelProperty();
      if (_session.selectedColumn != null) {
        _session = _session.beginPropertyEdit();
      }
      _propertyRevision += 1;
    });
  }

  bool _candidateDisabled(String keyword) {
    final normalized = keyword.trim().toUpperCase();
    return LabelColumnLimits.reservedKeywords.contains(normalized) ||
        _session.workingColumns.any(
          (row) => row.column.keyword.trim().toUpperCase() == normalized,
        );
  }

  Future<void> _addSelectedCandidate() async {
    if (!_workspaceEnabled) return;
    final candidate = _selectedCandidate;
    if (candidate == null || _candidateDisabled(candidate.keyword)) return;
    try {
      final draft = LabelColumnDraft.fromCandidate(
        draftKey: 'dialog-draft:${++_draftSequence}',
        labelSizeId: widget.labelSizeId,
        order: _session.workingColumns.length + 1,
        columnType: candidate.columnType,
        keyword: candidate.keyword,
        columnName: candidate.columnName,
      );
      setState(() => _session = _session.add(draft));
    } catch (error) {
      await _showMessage('항목 추가 실패', error.toString());
    }
  }

  _CandidateValue? get _selectedCandidate {
    final key = _selectedCandidateKey;
    if (key == null) return null;
    if (_candidateSource == LabelColumnCandidateSource.fixed) {
      for (final row in _fixedCandidates) {
        if ('fixed:${row.id}' == key) {
          return _CandidateValue(
            key,
            row.columnType,
            row.keyword,
            row.columnName,
          );
        }
      }
    } else {
      for (final row in
          _appliedCustomerSession?.working ??
              const <CustomerColumnDraft>[]) {
        if (row.key == key) {
          return _CandidateValue(
            key,
            row.columnType,
            row.keyword,
            row.columnName,
          );
        }
      }
    }
    return null;
  }

  void _removeSelectedColumn() {
    final key = _session.selectedColumnKey;
    if (key == null) return;
    _removeColumn(key);
  }

  void _removeColumn(String key) {
    if (!_workspaceEnabled) return;
    setState(() {
      _session = _session.remove(key);
      if (_session.selectedColumn != null) {
        _session = _session.beginPropertyEdit();
      }
    });
  }

  Future<void> _acceptUsedColumnDrop(String key) async {
    if (!_workspaceEnabled || _removeDropEating) return;
    setState(() => _removeDropEating = true);
    await Future<void>.delayed(const Duration(milliseconds: 160));
    if (!mounted) return;
    _removeColumn(key);
    if (mounted) setState(() => _removeDropEating = false);
  }

  void _enterReorder() {
    if (!_workspaceEnabled) return;
    setState(() => _session = _session.enterReorder());
  }

  void _moveSelected(int delta) {
    if (_busy || _session.mode != LabelColumnEditMode.reorder) return;
    final key = _session.selectedColumnKey;
    final index = _session.workingColumns.indexWhere((row) => row.key == key);
    if (index < 0) return;
    setState(() => _session = _session.reorder(key!, index + delta));
  }

  void _cancelReorder() {
    if (_busy) return;
    setState(() {
      _session = _session.cancelReorder();
      if (_session.selectedColumn != null) {
        _session = _session.beginPropertyEdit();
      }
    });
  }

  void _applyReorder() {
    if (_busy) return;
    setState(() {
      _session = _session.applyReorder();
      if (_session.selectedColumn != null) {
        _session = _session.beginPropertyEdit();
      }
    });
  }

  void _enterUserEdit() {
    final appliedSession = _appliedCustomerSession;
    if (!_workspaceEnabled ||
        _loadingCustomerCandidates ||
        appliedSession == null) {
      return;
    }
    setState(() {
      _session = _session.enterUserItemEdit();
      _customerSession = appliedSession.beginEdit();
    });
  }

  void _cancelUserEdit() {
    if (_busy) return;
    setState(() {
      _customerSession = null;
      _editingCustomerKey = null;
      _customerScrollToIndex = null;
      _session = _session.exitUserItemEdit();
      if (_session.selectedColumn != null) {
        _session = _session.beginPropertyEdit();
      }
    });
  }

  void _addCustomerRow() {
    if (_busy || _customerSession == null) return;
    final row = CustomerColumnDraft.empty(
      key: 'customer-draft:${++_draftSequence}',
      customerId: widget.customerId,
      columnType: _columnTypes.first,
    );
    setState(() {
      _customerSession = _customerSession!.add(row);
      _editingCustomerKey = row.key;
      _customerScrollToIndex = _customerSession!.working.length - 1;
    });
  }

  void _updateCustomerRow(CustomerColumnDraft row) {
    if (_busy || _customerSession == null) return;
    setState(() => _customerSession = _customerSession!.update(row));
  }

  void _removeCustomerRow(String key) {
    if (_busy || _customerSession == null) return;
    setState(() {
      _customerSession = _customerSession!.remove(key);
      if (_editingCustomerKey == key) _editingCustomerKey = null;
    });
  }

  void _selectCustomerRow(String key) {
    if (_busy || _customerSession == null) return;
    setState(() {
      _customerSession = _customerSession!.select(key);
      if (_editingCustomerKey != key) _editingCustomerKey = null;
    });
  }

  void _editCustomerRow(String key) {
    if (_busy || _customerSession == null) return;
    setState(() {
      _customerSession = _customerSession!.select(key);
      _editingCustomerKey = key;
    });
  }

  Future<void> _applyCustomerRows() async {
    if (_busy || _customerSession == null) return;
    try {
      _customerSession!.toSaveCommand();
    } catch (error) {
      await _showMessage('입력 확인', error.toString());
      return;
    }
    setState(() {
      _appliedCustomerSession = _customerSession;
      _customerSession = null;
      _editingCustomerKey = null;
      _customerScrollToIndex = null;
      _session = _session.exitUserItemEdit();
      if (_session.selectedColumn != null) {
        _session = _session.beginPropertyEdit();
      }
    });
  }

  Future<void> _save() async {
    if (!_workspaceEnabled || !_dialogDirty) return;
    LabelColumnSaveCommand? labelCommand;
    CustomerColumnSaveCommand? customerCommand;
    try {
      if (_session.workingDirty) labelCommand = _session.toSaveCommand();
      if (_appliedCustomerSession?.isDirty ?? false) {
        customerCommand = _appliedCustomerSession!.toSaveCommand();
      }
    } catch (error) {
      await _showMessage('입력 확인', error.toString());
      return;
    }
    setState(() => _busy = true);
    try {
      final allowed = await widget.canSave();
      if (!mounted) return;
      if (!allowed) {
        setState(() => _busy = false);
        await _showMessage('저장할 수 없음', '상위 화면의 미저장 작업을 먼저 완료하세요.');
        return;
      }
      final confirmed = await _confirm(
        '라벨 항목 저장',
        '사용 항목과 사용자 항목 설정의 변경 내용을 저장하시겠습니까? 기존 라벨 내용과 출력 참조에 영향을 줄 수 있습니다.',
      );
      if (confirmed != true || !mounted) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      await widget.onSave(
        LabelColumnDialogSaveCommand(
          labelSizeId: widget.labelSizeId,
          customerId: widget.customerId,
          labelColumns: labelCommand,
          customerColumns: customerCommand,
        ),
      );
      if (mounted) widget.onClose();
    } on LabelColumnSaveCommittedException catch (error) {
      if (!mounted) return;
      await _showMessage(
        error.outcomeUnknown ? '저장 결과 확인 필요' : '저장 완료',
        error.message,
      );
      if (mounted) widget.onClose();
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      await _showMessage('라벨 항목 저장 실패', error.toString());
    }
  }

  Future<void> _requestClose() async {
    if (!_workspaceEnabled || _closeRequestPending) {
      RegressionDebugLog.event('labelColumnDiscard', 'requestIgnored', fields: {
        'pending': _closeRequestPending,
        'workspaceEnabled': _workspaceEnabled,
      });
      return;
    }
    _closeRequestPending = true;
    RegressionDebugLog.event('labelColumnDiscard', 'requestStarted', fields: {
      'labelSizeId': widget.labelSizeId,
      'dirty': _dialogDirty,
      'keyboard': 'escape-discard-v1',
    });
    try {
      if (_dialogDirty) {
        final discard = await _confirm(
          '변경 내용 취소',
          '저장하지 않은 변경 내용을 버리시겠습니까?',
          confirmText: '버리기',
          confirmOnEscape: true,
        );
        if (!mounted) return;
        RegressionDebugLog.event('labelColumnDiscard', 'confirmationCompleted', fields: {
          'discard': discard,
        });
        if (discard != true) return;
      }
      RegressionDebugLog.event('labelColumnDiscard', 'closed', fields: {
        'labelSizeId': widget.labelSizeId,
        'discarded': _dialogDirty,
      });
      widget.onClose();
    } finally {
      _closeRequestPending = false;
    }
  }

  Future<bool?> _confirm(
    String title,
    String message, {
    String confirmText = '확인',
    bool confirmOnEscape = false,
  }) {
    return showBlockingModelessOverlayDialog<bool>(
      context: context,
      onEscape: confirmOnEscape ? () => true : null,
      builder: (dialogContext, close) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => close(false), child: const Text('취소')),
          FilledButton(onPressed: () => close(true), child: Text(confirmText)),
        ],
      ),
    );
  }

  Future<void> _showMessage(String title, String message) {
    return showBlockingModelessOverlayDialog<void>(
      context: context,
      builder: (dialogContext, close) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          FilledButton(onPressed: () => close(null), child: const Text('확인')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final width = labelColumnEditDialogWidth(screen.width);
    final height = (screen.height - 64).clamp(320.0, 720.0);
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.apply(fontSizeDelta: -1),
        primaryTextTheme: theme.primaryTextTheme.apply(fontSizeDelta: -1),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false): _CloseIntent(),
        },
        child: Actions(
          actions: {
            _CloseIntent: CallbackAction<_CloseIntent>(
              onInvoke: (_) => _requestClose(),
            ),
          },
          child: BlockingModelessDialogFrame(
            key: const Key('label-column-edit-dialog'),
            title: '라벨 항목 편집',
            width: width,
            height: height,
            closeEnabled: _workspaceEnabled,
            onClose: _requestClose,
            footer: _buildMainFooter(),
            child: LayoutBuilder(
              builder: (context, constraints) => Scrollbar(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: constraints.maxWidth <
                        _labelColumnDialogMinContentWidth
                      ? _labelColumnDialogMinContentWidth
                        : constraints.maxWidth,
                    height: constraints.maxHeight,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(width: 282, child: _buildPropertyPanel()),
                          const VerticalDivider(width: 14),
                          Expanded(
                            flex: 5,
                            child: _propertyLockedRegion(
                              const Key('label-column-used-region'),
                              _buildUsedColumns(),
                            ),
                          ),
                          SizedBox(
                            width: 48,
                            child: _propertyLockedRegion(
                              const Key('label-column-command-region'),
                              _buildCommandRail(),
                            ),
                          ),
                          SizedBox(
                            width: _customerCandidateRegionWidth,
                            child: _propertyLockedRegion(
                              const Key('label-column-candidate-region'),
                              _buildCandidates(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMainFooter() {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0x22000000)))),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (_busy) ...[
            const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 12),
          ],
          OutlinedButton(
            key: const Key('label-column-main-cancel'),
            onPressed: _workspaceEnabled ? _requestClose : null,
            child: const Text('취소'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: const Key('label-column-main-save'),
            onPressed: _workspaceEnabled && _dialogDirty ? _save : null,
            child: const Text('저장'),
          ),
        ],
      ),
    );
  }

  Widget _propertyLockedRegion(Key key, Widget child) => IgnorePointer(
    key: key,
    ignoring: _propertyPending,
    child: Opacity(opacity: _propertyPending ? 0.55 : 1, child: child),
  );

  Widget _buildUsedColumns() {
    final userEdit = _session.mode == LabelColumnEditMode.userItemEdit;
    final selectedIndex = _session.workingColumns.indexWhere(
      (row) => row.key == _session.selectedColumnKey,
    );
    final editingColumn = _session.propertyDraft?.column ?? _session.selectedColumn?.column;
    final referenced = labelColumnTextReferences(
      editingColumn == null ? '' : basicColumnTextTemplate(editingColumn),
      _session.workingColumns.map((row) => row.column.keyword),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('사용 항목', style: TextStyle(fontWeight: FontWeight.w700))),
            IconButton(
              key: const Key('label-column-reorder'),
              tooltip: '순서 변경',
              iconSize: 22,
              constraints: const BoxConstraints.tightFor(
                width: 38,
                height: 38,
              ),
              onPressed: _workspaceEnabled ? _enterReorder : null,
              icon: const Icon(Icons.swap_vert),
            ),
          ],
        ),
        Expanded(
          child: DragTarget<_ColumnDragPayload>(
            onWillAcceptWithDetails: (_) => _workspaceEnabled,
            onAcceptWithDetails: (_) => _addSelectedCandidate(),
            builder: (context, candidateData, rejectedData) => DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: candidateData.isEmpty ? Colors.transparent : Theme.of(context).colorScheme.primary),
              ),
              child: IgnorePointer(
                ignoring: userEdit,
                child: Opacity(
                  opacity: userEdit ? 0.55 : 1,
                  child: SwipeActionTable<LabelColumnDraft>(
                key: const Key('label-column-used-table'),
                rows: _session.workingColumns,
                rowNumberWidth: 34,
                autoFitColumns: false,
                fillLastColumn: true,
                selectedIndex: selectedIndex < 0 ? null : selectedIndex,
                rowColorBuilder: (row, index, selected) => selected
                    ? _labelColumnEditingColor
                    : referenced.contains(labelColumnTextToken(row.column.keyword))
                    ? labelColumnTextReferenceColor
                    : index.isEven ? Colors.white : const Color(0xFFF2F4F7),
                rowReorderEnabled: !_busy && _session.mode == LabelColumnEditMode.reorder,
                rowDragDataBuilder: (row, index) => _workspaceEnabled
                    ? _UsedColumnDragPayload(row.key)
                    : null,
                onRowSelected: userEdit
                    ? null
                    : (row, index) {
                        if (_session.mode == LabelColumnEditMode.reorder && !_busy) {
                          setState(() => _session = _session.reorder(row.key, index));
                        } else {
                          _selectColumn(row.key);
                        }
                      },
                onRowReorder: (fromIndex, toIndex) {
                  if (_session.mode != LabelColumnEditMode.reorder || _busy) return;
                  final key = _session.workingColumns[fromIndex].key;
                  setState(() => _session = _session.reorder(key, toIndex));
                },
                columns: [
                  SwipeActionTableColumn(header: '상태', initialWidth: 44, minWidth: 40, text: (row) => row.isNew ? '신규' : ''),
                  SwipeActionTableColumn(header: '키워드', initialWidth: 78, minWidth: 64, text: (row) => row.column.keyword),
                  SwipeActionTableColumn(header: '항목명', initialWidth: 75, minWidth: 63, text: (row) => row.column.columnName),
                  SwipeActionTableColumn(header: '종류', initialWidth: 71, minWidth: 59, fillRemaining: true, text: (row) => row.column.columnType.name),
                  SwipeActionTableColumn(header: '제목', initialWidth: 58, minWidth: 48, text: (row) => row.column.title),
                  SwipeActionTableColumn(
                    header: '표시',
                    initialWidth: 44,
                    minWidth: 44,
                    text: (row) => row.column.visible ? '예' : '아니오',
                    cellBuilder: (context, row, width) => SizedBox(
                      width: width,
                      child: Center(
                        child: IgnorePointer(
                          child: Checkbox(
                            value: row.column.visible,
                            onChanged: (_) {},
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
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
        ),
        if (_session.mode == LabelColumnEditMode.reorder)
          _ModeFooter(
            label: '순서 변경',
            cancelKey: const Key('label-column-reorder-cancel'),
            saveKey: const Key('label-column-reorder-apply'),
            onCancel: _busy ? null : _cancelReorder,
            onSave: _busy ? null : _applyReorder,
          ),
      ],
    );
  }

  Widget _buildCommandRail() {
    final userEdit = _session.mode == LabelColumnEditMode.userItemEdit;
    final selectedCustomerKey = _customerSession?.selectedKey;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        DragTarget<Object>(
          onWillAcceptWithDetails: (details) => userEdit
              ? details.data is _CustomerColumnDragPayload && !_busy
              : details.data is _UsedColumnDragPayload && _workspaceEnabled,
          onAcceptWithDetails: (details) {
            final data = details.data;
            if (userEdit && data is _CustomerColumnDragPayload) {
              _removeCustomerRow(data.key);
            } else if (data is _UsedColumnDragPayload) {
              _acceptUsedColumnDrop(data.key);
            }
          },
          builder: (context, candidateData, rejectedData) => AnimatedScale(
            key: const Key('label-column-remove-drop-animation'),
            scale: _removeDropEating ? 0.72 : 1,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeInBack,
            child: IconButton(
              key: const Key('label-column-remove'),
              tooltip: userEdit ? '사용자 항목 삭제' : '사용 항목 삭제',
              iconSize: 22,
              constraints: const BoxConstraints.tightFor(
                width: 38,
                height: 38,
              ),
              style: IconButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
                backgroundColor: Theme.of(context).colorScheme.errorContainer,
                disabledBackgroundColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              onPressed: userEdit
                ? selectedCustomerKey == null || _busy
                    ? null
                    : () => _removeCustomerRow(selectedCustomerKey)
                : _workspaceEnabled &&
                      !_candidateTableDragging &&
                      !_candidateTableFocused &&
                      _session.selectedColumnKey != null
                ? _removeSelectedColumn
                : null,
              icon: const Icon(Icons.delete_outline),
            ),
          ),
        ),
        const SizedBox(height: 10),
        IconButton(
          key: const Key('label-column-add'),
          tooltip: '선택 후보 추가',
          iconSize: 22,
          constraints: const BoxConstraints.tightFor(width: 38, height: 38),
          style: IconButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            disabledBackgroundColor: Theme.of(
              context,
            ).colorScheme.surfaceContainerHighest,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
            ),
          ),
            onPressed: _workspaceEnabled &&
              !_candidateTableDragging &&
              _selectedCandidate != null &&
              !_candidateDisabled(_selectedCandidate!.keyword)
              ? _addSelectedCandidate
              : null,
          icon: const Icon(Icons.arrow_back),
        ),
        if (_session.mode == LabelColumnEditMode.reorder) ...[
          const SizedBox(height: 24),
          IconButton(
            key: const Key('label-column-move-up'),
            tooltip: '위로 이동',
            onPressed: _busy ? null : () => _moveSelected(-1),
            icon: const Icon(Icons.keyboard_arrow_up),
          ),
          IconButton(
            key: const Key('label-column-move-down'),
            tooltip: '아래로 이동',
            onPressed: _busy ? null : () => _moveSelected(1),
            icon: const Icon(Icons.keyboard_arrow_down),
          ),
        ],
      ],
    );
  }

  Widget _buildCandidates() {
    final userEdit = _session.mode == LabelColumnEditMode.userItemEdit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<LabelColumnCandidateSource>(
          key: const Key('label-column-candidate-source'),
          segments: const [
            ButtonSegment(value: LabelColumnCandidateSource.fixed, label: Text('고정 항목')),
            ButtonSegment(value: LabelColumnCandidateSource.customer, label: Text('사용자 항목')),
          ],
          selected: {_candidateSource},
          onSelectionChanged: _workspaceEnabled
              ? (value) => setState(() {
                    _candidateSource = value.single;
                    _selectedCandidateKey = null;
                  })
              : null,
        ),
        const SizedBox(height: 8),
        if (_candidateSource == LabelColumnCandidateSource.fixed)
          _DialogDropdown<int>(
            key: const Key('label-column-fixed-type'),
            label: '분류',
            value: _fixedTypeId,
            entries: [
              for (final type in _fixedTypes)
                DropdownMenuEntry(value: type.id, label: type.name),
            ],
            onChanged: _workspaceEnabled ? _changeFixedType : null,
          )
        else
          Row(
            children: [
              const Expanded(child: Text('고객별 사용자 항목')),
              IconButton(
                key: const Key('label-column-user-edit'),
                tooltip: '사용자 항목 설정',
                iconSize: 22,
                constraints: const BoxConstraints.tightFor(
                  width: 38,
                  height: 38,
                ),
                onPressed: _customerEditEnabled ? _enterUserEdit : null,
                icon: const Icon(Icons.edit),
              ),
              if (userEdit)
                IconButton(
                  key: const Key('label-column-user-add'),
                  tooltip: '사용자 항목 추가',
                  iconSize: 22,
                  constraints: const BoxConstraints.tightFor(
                    width: 38,
                    height: 38,
                  ),
                  onPressed: _busy ? null : _addCustomerRow,
                  icon: const Icon(Icons.add),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Expanded(
          child: _loadingSelectedCandidates
              ? const Center(child: CircularProgressIndicator())
              : userEdit
                  ? _buildCustomerEditor()
                  : _buildCandidateList(),
        ),
        if (userEdit)
          _ModeFooter(
            label: '사용자 항목 설정',
            cancelKey: const Key('label-column-user-cancel'),
            saveKey: const Key('label-column-user-apply'),
            onCancel: _busy ? null : _cancelUserEdit,
            onSave: _busy || !(_customerSession?.isDirty ?? false)
              ? null
              : _applyCustomerRows,
            saveLabel: '적용',
          ),
      ],
    );
  }

  Widget _buildCandidateList() {
    final values = _candidateSource == LabelColumnCandidateSource.fixed
        ? [
            for (final row in _fixedCandidates)
              _CandidateValue(
                'fixed:${row.id}',
                row.columnType,
                row.keyword,
                row.columnName,
              ),
          ]
        : [
            for (final row in
                _appliedCustomerSession?.working ??
                    const <CustomerColumnDraft>[])
              _CandidateValue(
                row.key,
                row.columnType,
                row.keyword,
                row.columnName,
              ),
          ];
    if (values.isEmpty) return const Center(child: Text('후보가 없습니다.'));
    final selectedIndex = values.indexWhere(
      (row) => row.key == _selectedCandidateKey,
    );
    return SwipeActionTable<_CandidateValue>(
      key: const Key('label-column-candidate-list'),
      rows: values,
      rowNumberWidth: 34,
      selectedIndex: selectedIndex < 0 ? null : selectedIndex,
      headerHeight: 34,
      rowHeight: 27,
      autoFitColumns: false,
      fillLastColumn: true,
      rowColorBuilder: (row, index, selected) =>
          _candidateDisabled(row.keyword)
          ? Theme.of(context).disabledColor.withValues(alpha: 0.08)
          : selected
          ? const Color(0xFFE3F2FD)
          : index.isEven
          ? Colors.white
          : const Color(0xFFF2F4F7),
      onRowSelected: (row, index) {
        if (!_workspaceEnabled || _candidateDisabled(row.keyword)) return;
        setState(() => _selectedCandidateKey = row.key);
      },
      rowDragDataBuilder: (row, index) =>
          _workspaceEnabled && !_candidateDisabled(row.keyword)
          ? _ColumnDragPayload(row.key)
          : null,
      onRowDragStarted: (row, index) =>
          setState(() {
            _selectedCandidateKey = row.key;
            _candidateTableDragging = true;
          }),
      onRowDragEnded: (_, _) => setState(() => _candidateTableDragging = false),
      onFocusChanged: (focused) {
        if (_candidateTableFocused == focused) return;
        setState(() => _candidateTableFocused = focused);
      },
      columns: [
        SwipeActionTableColumn(
          header: '키워드',
          initialWidth: 105,
          text: (row) => row.keyword,
        ),
        SwipeActionTableColumn(
          header: '항목명',
          initialWidth: 111,
          text: (row) => row.columnName,
        ),
        SwipeActionTableColumn(
          header: '종류',
          initialWidth: 80,
          text: (row) => row.columnType.name,
        ),
      ],
    );
  }

  Widget _buildCustomerEditor() {
    final rows = _customerSession?.working ?? const <CustomerColumnDraft>[];
    final selectedIndex = rows.indexWhere(
      (row) => row.key == _customerSession?.selectedKey,
    );
    return SwipeActionTable<CustomerColumnDraft>(
      key: const Key('label-column-user-editor'),
      rows: rows,
      rowNumberWidth: 34,
      headerHeight: 34,
      rowHeight: 28,
      autoFitColumns: false,
      fillLastColumn: true,
      scrollToIndex: _customerScrollToIndex,
      selectedIndex: selectedIndex < 0 ? null : selectedIndex,
      onRowSelected: (row, _) => _selectCustomerRow(row.key),
      isRowContentInteractive: (row, _) => row.key == _editingCustomerKey,
      isCellContentInteractive: (_, _, columnIndex) => columnIndex == 2,
      rowDragDataBuilder: (row, _) => _busy || row.key == _editingCustomerKey
          ? null
          : _CustomerColumnDragPayload(row.key),
      onRowDragStarted: (row, _) => _selectCustomerRow(row.key),
      columns: [
        SwipeActionTableColumn(
          header: '키워드',
          initialWidth: 105,
          minWidth: 80,
          text: (row) => row.keyword,
          cellBuilder: (context, row, width) => _buildCustomerTextCell(
            row: row,
            width: width,
            value: row.keyword,
            key: ValueKey('customer-keyword:${row.key}'),
            dragKey: ValueKey('customer-keyword-drag:${row.key}'),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
              LengthLimitingTextInputFormatter(100),
            ],
            onChanged: (value) =>
                _updateCustomerRow(row.copyWith(keyword: value)),
          ),
          onDoubleTap: (row, _) => _editCustomerRow(row.key),
        ),
        SwipeActionTableColumn(
          header: '항목명',
          initialWidth: 111,
          minWidth: 80,
          text: (row) => row.columnName,
          cellBuilder: (context, row, width) => _buildCustomerTextCell(
            row: row,
            width: width,
            value: row.columnName,
            key: ValueKey('customer-name:${row.key}'),
            dragKey: ValueKey('customer-name-drag:${row.key}'),
            onChanged: (value) =>
                _updateCustomerRow(row.copyWith(columnName: value)),
          ),
          onDoubleTap: (row, _) => _editCustomerRow(row.key),
        ),
        SwipeActionTableColumn(
          header: '종류',
          initialWidth: _customerTypeColumnWidth,
          minWidth: _customerTypeColumnWidth,
          text: (row) => row.columnType.name,
          cellBuilder: (context, row, width) {
            final dropdown = _DialogDropdown<TColumnType>(
              key: ValueKey('customer-type:${row.key}'),
              value: row.columnType,
              compact: true,
              entries: [
                for (final type in _columnTypes)
                  DropdownMenuEntry(value: type, label: type.name),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      if (value != null) {
                        _updateCustomerRow(row.copyWith(columnType: value));
                      }
                    },
            );
            return SizedBox(
              width: width,
              child: dropdown,
            );
          },
        ),
      ],
    );
  }

  Widget _buildCustomerTextCell({
    required CustomerColumnDraft row,
    required double width,
    required String value,
    required Key key,
    required Key dragKey,
    required ValueChanged<String> onChanged,
    List<TextInputFormatter>? inputFormatters,
  }) {
    if (row.key == _editingCustomerKey) {
      return SizedBox(
        width: width,
        height: double.infinity,
        child: Focus(
          child: Builder(
            builder: (context) => DecoratedBox(
              decoration: _customerEditorDecoration(
                focused: Focus.of(context).hasFocus,
              ),
              child: TextFormField(
                key: key,
                initialValue: value,
                enabled: !_busy,
                style: const TextStyle(fontSize: 14, color: Color(0xFF202124)),
                textAlignVertical: TextAlignVertical.center,
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(horizontal: 2),
                ),
                inputFormatters: inputFormatters,
                onChanged: onChanged,
              ),
            ),
          ),
        ),
      );
    }
    return KeyedSubtree(
      key: dragKey,
      child: _customerText(value, width),
    );
  }

  BoxDecoration _customerEditorDecoration({required bool focused}) =>
      BoxDecoration(
        color: focused ? const Color(0xFFE3F2FD) : null,
        border: focused
            ? Border.all(color: const Color(0xFF0188FB), width: 2)
            : null,
      );

  Widget _customerText(String value, double width) => SizedBox(
    width: width,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ),
  );

  Widget _buildPropertyPanel() {
    final draft = _session.propertyDraft;
    final enabled = _normalEnabled && draft != null;
    final propertyInputValid =
        draft == null ||
        labelColumnDateRangeValidationMessage(draft.column) == null;
    return Material(
      color: Colors.white.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.all(10),
            child: Text('속성', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          Expanded(
            child: draft == null
                ? const Center(child: Text('사용 항목을 선택하세요.'))
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                    child: _PropertyFields(
                      key: ValueKey('property:${draft.key}:$_propertyRevision'),
                      column: draft.column,
                      previewColumns: [
                        for (final row in _session.workingColumns) row.column,
                      ],
                      barcodePreviewItems: widget.barcodePreviewItems,
                      barcodePreviewRenderer: widget.barcodePreviewRenderer,
                      captionLayers: widget.captionLayers,
                      displaySettings: widget.displaySettings,
                      normalizeGs1Column: _normalizeGs1ContainColumns,
                      textKeywords: [
                        (keyword: 'ITEMNAME', name: '품명', typeName: '고정'),
                        for (final row in _session.workingColumns)
                          (
                            keyword: row.column.keyword,
                            name: row.column.columnName,
                            typeName: row.column.columnType.name,
                          ),
                      ],
                      gs1ContainKeywords: _gs1ContainKeywords(draft.column),
                      columnTypes: _columnTypes,
                      enabled: enabled,
                      onChanged: _updateProperty,
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const Key('label-column-property-cancel'),
                  onPressed: enabled ? _cancelProperty : null,
                  child: const Text('취소'),
                ),
                const SizedBox(width: 6),
                FilledButton(
                  key: const Key('label-column-property-apply'),
                  onPressed: enabled && propertyInputValid && (_session.propertyDirty ||
                          (draft.column.columnType.code == TColumnType.TYPE_GS1_BARCODE &&
                              !draft.column.useGS1Code) ||
                          _session.pendingInitialApplyColumnKeys.contains(draft.key))
                      ? _applyProperty
                      : null,
                  child: const Text('적용'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BasicTextTemplateField extends StatefulWidget {
  const _BasicTextTemplateField({
    required this.value,
    required this.keywords,
    required this.enabled,
    required this.onChanged,
    this.resolveBarcode,
    this.previewItems = const [],
    this.previewRenderer = labelSheetBarcodeRenderer,
    this.label = '사용자 정의 text',
    this.maxLength = 200,
    this.hint,
    this.fieldKey = const Key('label-column-user-define-text'),
    this.editKey = const Key('label-column-text-keywords'),
    this.previewGuide = '사용자 정의 text의 키워드 조합을 스캔값과 하단 글자에 사용합니다.',
  });

  final String value;
  final List<_TextKeyword> keywords;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final _BarcodePreviewResolver? resolveBarcode;
  final List<LabelColumnBarcodePreviewItem> previewItems;
  final FortuneBarcodeRenderer previewRenderer;
  final String label;
  final int? maxLength;
  final String? hint;
  final Key fieldKey;
  final Key editKey;
  final String previewGuide;

  @override
  State<_BasicTextTemplateField> createState() => _BasicTextTemplateFieldState();
}

class _BasicTextTemplateFieldState extends State<_BasicTextTemplateField> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(covariant _BasicTextTemplateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.text != widget.value) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _edit() async {
    final value = await showBlockingModelessOverlayDialog<String>(
      context: context,
      onEscape: () => null,
      builder: (context, close) => _BasicTextTemplateEditor(
        initialValue: _controller.text,
        keywords: widget.keywords,
        close: close,
        resolveBarcode: widget.resolveBarcode,
        previewItems: widget.previewItems,
        previewRenderer: widget.previewRenderer,
        label: widget.label,
        maxLength: widget.maxLength,
        previewGuide: widget.previewGuide,
      ),
    );
    if (!mounted || value == null) return;
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: TextFormField(
      key: widget.fieldKey,
      controller: _controller,
      enabled: widget.enabled,
      maxLength: widget.maxLength,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        floatingLabelBehavior: widget.hint == null
            ? FloatingLabelBehavior.auto
            : FloatingLabelBehavior.always,
        border: const OutlineInputBorder(),
        isDense: true,
        contentPadding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
        counterText: '',
        suffixIcon: IconButton(
          key: widget.editKey,
          tooltip: '키워드 삽입 및 ${widget.label} 편집',
          onPressed: widget.enabled ? _edit : null,
          icon: const Icon(Icons.playlist_add, size: 20),
        ),
      ),
      onChanged: widget.onChanged,
    ),
  );
}

class _BasicTextTemplateEditor extends StatefulWidget {
  const _BasicTextTemplateEditor({
    required this.initialValue,
    required this.keywords,
    required this.close,
    required this.previewGuide,
    this.resolveBarcode,
    this.previewItems = const [],
    this.previewRenderer = labelSheetBarcodeRenderer,
    this.label = '사용자 정의 text',
    this.maxLength = 200,
    this.keywordGuide = '연한 보라색: 참조 키워드 · 품목 원래 값을 치환하며 수식은 계산하지 않습니다.',
  });

  final String initialValue;
  final List<_TextKeyword> keywords;
  final ValueChanged<String?> close;
  final _BarcodePreviewResolver? resolveBarcode;
  final List<LabelColumnBarcodePreviewItem> previewItems;
  final FortuneBarcodeRenderer previewRenderer;
  final String label;
  final int? maxLength;
  final String keywordGuide;
  final String previewGuide;

  @override
  State<_BasicTextTemplateEditor> createState() => _BasicTextTemplateEditorState();
}

class _BasicTextTemplateEditorState extends State<_BasicTextTemplateEditor> {
  late final _controller = TextEditingController(text: widget.initialValue);
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _insert(String keyword) {
    final text = _controller.text;
    final selection = _controller.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final token = labelColumnTextToken(keyword);
    final next = text.replaceRange(start, end, token);
    final limit = widget.maxLength;
    if (limit != null && next.length > limit) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${widget.label}는 $limit자까지 입력할 수 있습니다.')),
      );
      return;
    }
    setState(() {
      _controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: start + token.length),
      );
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final references = labelColumnTextReferences(
      _controller.text,
      widget.keywords.map((entry) => entry.keyword),
    );
    return AlertDialog(
      title: Text(widget.label),
      content: SizedBox(
        width: widget.resolveBarcode == null ? 760 : 1060,
        height: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('입력 항목을 더블클릭하거나 오른쪽 입력란으로 드래그하세요.'),
            Text(widget.keywordGuide),
            const SizedBox(height: 12),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SwipeActionTable<_TextKeyword>(
                      key: const Key('label-column-text-keyword-table'),
                      rows: widget.keywords,
                      autoFitColumns: false,
                      fillLastColumn: true,
                      rowColorBuilder: (row, index, selected) =>
                          references.contains(labelColumnTextToken(row.keyword))
                          ? labelColumnTextReferenceColor
                          : selected ? _labelColumnEditingColor : Colors.white,
                      rowDragDataBuilder: (row, index) => row.keyword,
                      columns: [
                        SwipeActionTableColumn(
                          header: '키워드',
                          initialWidth: 100,
                          text: (row) => row.keyword,
                          onDoubleTap: (row, index) => _insert(row.keyword),
                        ),
                        SwipeActionTableColumn(
                          header: '항목명',
                          initialWidth: 100,
                          text: (row) => row.name,
                          onDoubleTap: (row, index) => _insert(row.keyword),
                        ),
                        SwipeActionTableColumn(
                          header: '종류',
                          initialWidth: 80,
                          text: (row) => row.typeName,
                          onDoubleTap: (row, index) => _insert(row.keyword),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: DragTarget<String>(
                      key: const Key('label-column-text-drop-target'),
                      onWillAcceptWithDetails: (details) => widget.keywords.any(
                        (entry) => entry.keyword == details.data,
                      ),
                      onAcceptWithDetails: (details) => _insert(details.data),
                      builder: (context, candidates, rejected) => ColoredBox(
                        color: candidates.isEmpty
                            ? Colors.transparent
                            : labelColumnTextReferenceColor,
                        child: TextField(
                          key: const Key('label-column-text-template-input'),
                          controller: _controller,
                          focusNode: _focus,
                          maxLength: widget.maxLength,
                          maxLines: null,
                          expands: true,
                          textAlignVertical: TextAlignVertical.top,
                          decoration: InputDecoration(
                            labelText: widget.label,
                            alignLabelWithHint: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ),
                  ),
                  if (widget.resolveBarcode != null) ...[
                    const SizedBox(width: 16),
                    Expanded(
                      child: _BarcodeTextPreview(
                        template: _controller.text,
                        items: widget.previewItems,
                        resolve: widget.resolveBarcode!,
                        renderer: widget.previewRenderer,
                        guide: widget.previewGuide,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => widget.close(null), child: const Text('취소')),
        FilledButton(
          key: const Key('label-column-text-template-apply'),
          onPressed: () => widget.close(_controller.text),
          child: const Text('적용'),
        ),
      ],
    );
  }
}

class _BarcodeTextPreview extends StatefulWidget {
  const _BarcodeTextPreview({
    required this.template,
    required this.items,
    required this.resolve,
    required this.renderer,
    required this.guide,
  });

  final String template;
  final List<LabelColumnBarcodePreviewItem> items;
  final _BarcodePreviewResolver resolve;
  final FortuneBarcodeRenderer renderer;
  final String guide;

  @override
  State<_BarcodeTextPreview> createState() => _BarcodeTextPreviewState();
}

class _BarcodeTextPreviewState extends State<_BarcodeTextPreview> {
  int? _selectedIndex;
  ItemCodeDataResult? _result;
  Future<_BarcodePreviewImage>? _image;
  String? _validationError;
  double? _itemMenuHeight;

  @override
  void didUpdateWidget(covariant _BarcodeTextPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.template != widget.template) _refresh();
  }

  void _refresh() {
    final index = _selectedIndex;
    if (index == null) return;
    _validationError = null;
    late final ItemCodeDataResult result;
    try {
      result = widget.resolve(widget.template, widget.items[index]);
    } on LabelColumnValidationException catch (error) {
      _validationError = error.toString();
      _result = null;
      _image = null;
      return;
    }
    _result = result;
    _image = result.error == null ? _render(result) : null;
  }

  Future<_BarcodePreviewImage> _render(ItemCodeDataResult result) async {
    try {
      final image = await widget.renderer(FortuneBarcodeRequest(
        text: result.data,
        formatId: result.barcodeFormatId,
        width: 300, height: 150, rotation: 0, barHeight: 100,
        showHumanReadableText: result.showText,
        captionAlignment: result.column.qrTextAlignment.textAlign,
        isGs1: result.column.typeCode == TColumnType.TYPE_GS1_BARCODE,
        humanReadableText: result.barcodeDisplayTextOverride,
      ));
      if (image == null) {
        RegressionDebugLog.event('barcodeCustomText', 'previewRenderFailed');
      }
      return (image: image, failed: image == null);
    } on Object catch (error) {
      RegressionDebugLog.event('barcodeCustomText', 'previewRenderFailed',
        fields: {'error': error.runtimeType});
      return (image: null, failed: true);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _buildPreview(),
  );

  void _updateItemMenuHeight(BuildContext pickerContext) {
    // Measure after layout so the menu can use the dialog's actual bottom edge.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!pickerContext.mounted) return;
      final picker = pickerContext.findRenderObject();
      if (picker is! RenderBox || !picker.hasSize) return;
      RenderBox? surface;
      pickerContext.visitAncestorElements((element) {
        final widget = element.widget;
        if (widget is! Material || widget.type != MaterialType.card) return true;
        final renderObject = element.findRenderObject();
        if (renderObject is RenderBox) surface = renderObject;
        return false;
      });
      final dialog = surface;
      if (dialog == null || !dialog.hasSize) return;
      final pickerBottom = picker.localToGlobal(
        picker.size.bottomLeft(Offset.zero),
        ancestor: dialog,
      ).dy;
      final height = (dialog.size.height - pickerBottom)
          .clamp(0.0, dialog.size.height)
          .toDouble();
      if (height != _itemMenuHeight) setState(() => _itemMenuHeight = height);
    });
  }

  Widget _buildPreview() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('이미지 미리보기', style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Builder(
        builder: (context) {
          _updateItemMenuHeight(context);
          return _DialogDropdown<int>(
            key: const Key('label-column-barcode-preview-item'),
            value: _selectedIndex,
            label: '미리보기 품목',
            menuHeight: _itemMenuHeight,
            entries: [
              for (var index = 0; index < widget.items.length; index++)
                DropdownMenuEntry(value: index, label: widget.items[index].name),
            ],
            onChanged: widget.items.isEmpty ? null : (index) => setState(() {
              _selectedIndex = index;
              _refresh();
            }),
          );
        },
      ),
      const SizedBox(height: 8),
      Expanded(
        child: _validationError != null
            ? Center(child: Text(_validationError!))
            : _result == null
            ? Center(child: Text(widget.items.isEmpty
                ? '미리보기할 품목이 없습니다.'
                : '품목을 선택하면 실제 값으로 표시합니다.'))
            : _result!.error != null
                ? Center(child: Text(_result!.error!))
                : FutureBuilder<_BarcodePreviewImage>(
                    key: ObjectKey(_image),
                    future: _image,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final image = snapshot.data?.image;
                      if (snapshot.hasError || snapshot.data?.failed == true || image == null) {
                        return const Center(child: Text('바코드 이미지를 생성하지 못했습니다.'));
                      }
                      return Image.memory(image.bytes, fit: BoxFit.contain,
                        key: const Key('label-column-barcode-preview-image'));
                    },
                  ),
      ),
      if (_result != null) ...[
        Text('스캔값: ${_result!.data}',
          key: const Key('label-column-barcode-preview-data')),
        Text('하단 text: ${_result!.barcodeDisplayTextOverride ?? _result!.data}',
          key: const Key('label-column-barcode-preview-caption')),
        if (_result!.warning != null) Text(_result!.warning!),
      ],
      Text(widget.guide),
    ],
  );
}

Iterable<String> _gs1ContainTokens(String value) => value
    .split(RegExp(r'\||(?=#)'))
    .map((token) => token.trim())
    .where((token) => token.isNotEmpty);

class _Gs1ContainField extends StatefulWidget {
  const _Gs1ContainField({
    required this.value,
    required this.columns,
    required this.enabled,
    required this.onChanged,
    required this.resolveBarcode,
    required this.previewItems,
    required this.previewRenderer,
  });

  final String value;
  final List<TColumn> columns;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final _BarcodePreviewResolver resolveBarcode;
  final List<LabelColumnBarcodePreviewItem> previewItems;
  final FortuneBarcodeRenderer previewRenderer;

  @override
  State<_Gs1ContainField> createState() => _Gs1ContainFieldState();
}

class _Gs1ContainFieldState extends State<_Gs1ContainField> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(covariant _Gs1ContainField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.text != widget.value) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _select() async {
    final result = await showBlockingModelessOverlayDialog<String>(
      context: context,
      onEscape: () => null,
      builder: (context, close) => _BasicTextTemplateEditor(
        initialValue: _controller.text,
        keywords: [
          for (final column in widget.columns)
            (keyword: column.keyword, name: column.columnName, typeName: column.columnType.name),
        ],
        close: close,
        label: '포함 GS1 AI 키워드',
        maxLength: null,
        keywordGuide: '연한 보라색: 포함된 GS1 AI 키워드 · 입력한 순서대로 조합됩니다.',
        previewGuide: '포함 GS1 AI 키워드는 실제 AI 값으로 스캔값을 조합합니다.',
        resolveBarcode: widget.resolveBarcode,
        previewItems: widget.previewItems,
        previewRenderer: widget.previewRenderer,
      ),
    );
    if (!mounted || result == null) return;
    widget.onChanged(result);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: SizedBox(
      height: 40,
      child: TextFormField(
        key: const Key('label-column-gs1-contain-keywords'),
        controller: _controller,
        enabled: widget.enabled,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          labelText: '포함 GS1 AI 키워드',
          border: const OutlineInputBorder(),
          isDense: true,
          contentPadding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
          suffixIcon: IconButton(
            key: const Key('label-column-gs1-select'),
            tooltip: '키워드 삽입 및 포함 GS1 AI 키워드 편집',
            onPressed: widget.enabled ? _select : null,
            icon: const Icon(Icons.playlist_add, size: 20),
          ),
        ),
        onChanged: widget.onChanged,
      ),
    ),
  );
}

class _NatriumQrEditor extends StatefulWidget {
  const _NatriumQrEditor({
    required this.initialValue,
    required this.keywords,
    required this.renderer,
    required this.close,
  });

  final String initialValue;
  final List<_TextKeyword> keywords;
  final FortuneBarcodeRenderer renderer;
  final ValueChanged<String?> close;

  @override
  State<_NatriumQrEditor> createState() => _NatriumQrEditorState();
}

class _NatriumQrEditorState extends State<_NatriumQrEditor> {
  late final _options = {
    for (final option in widget.keywords)
      if (natriumQrKeyword(option.keyword).isNotEmpty)
        natriumQrKeyword(option.keyword): option,
  };
  late final _links = parseNatriumQrLinks(widget.initialValue)
    ..removeWhere((_, link) => _optionFor(link) == null);
  final _testValues = <NatriumQrField, String>{};
  Future<FortuneBarcodeRenderResult?>? _preview;
  String? _previewUrl;
  String? _error;

  _TextKeyword? _optionFor(NatriumQrLink? link) {
    if (link == null) return null;
    final keyword = natriumQrKeyword(link.keyword);
    return _options[natriumQrItemNameKeyword(keyword) ? 'ITEMNAME' : keyword];
  }

  bool get _complete => _links.length == NatriumQrField.values.length;

  @override
  void initState() {
    super.initState();
    _refreshPreview();
  }

  void _refreshPreview() {
    if (!_complete) return;
    final url = natriumQrUrl((field) => _testValues[field] ?? '');
    _previewUrl = url;
    _preview = Future.sync(() => widget.renderer(FortuneBarcodeRequest(
      text: url, formatId: 'qrCode', width: 160, height: 160,
      rotation: 0, barHeight: 160, showHumanReadableText: false,
    )));
  }

  Future<void> _select(NatriumQrField field) async {
    var selected = _optionFor(_links[field]);
    final result = await showBlockingModelessOverlayDialog<_TextKeyword>(
      context: context,
      onEscape: () => null,
      builder: (context, close) => StatefulBuilder(
        builder: (context, setPickerState) {
          final choice = selected;
          final separators = RegExp(r'[-/]');
          final unsupported = choice != null &&
              (choice.name.contains(separators) ||
                  choice.keyword.contains(separators));
          return AlertDialog(
            title: const Text('나트륨 항목 선택'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('나트륨 정보: ${field.label}'),
                  const SizedBox(height: 8),
                  _DialogDropdown<_TextKeyword>(
                    key: const Key('label-column-natrium-keyword'),
                    value: choice,
                    menuHeight: 280,
                    label: '선택 항목',
                    entries: [
                      for (final option in _options.values)
                        DropdownMenuEntry(
                          value: option,
                          label: '${option.name} (${option.keyword})',
                        ),
                    ],
                    onChanged: (value) => setPickerState(() => selected = value),
                  ),
                  if (unsupported)
                    const Text('이름이나 키워드에 - 또는 /가 있는 항목은 연결할 수 없습니다.'),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => close(null), child: const Text('닫기')),
              FilledButton(
                onPressed: choice == null || unsupported ? null : () => close(choice),
                child: const Text('확인'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _links[field] = (name: result.name, keyword: result.keyword);
      _error = null;
      _refreshPreview();
    });
  }

  Widget _row(NatriumQrField field) {
    final option = _optionFor(_links[field]);
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: InkWell(
            key: ValueKey('label-column-natrium-row-${field.name}'),
            onDoubleTap: () => _select(field),
            child: Row(
              children: [
                Expanded(child: TextButton(
                  onPressed: () => _select(field),
                  child: Text(field.label),
                )),
                Expanded(child: Text(option?.name ?? '[비어있음]',
                  overflow: TextOverflow.ellipsis)),
                Expanded(child: Text(option?.keyword ?? '[비어있음]',
                  overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
        ),
        Expanded(child: TextFormField(
          key: ValueKey('label-column-natrium-test-${field.name}'),
          enabled: option != null,
          decoration: const InputDecoration(isDense: true, hintText: '테스트 입력'),
          onChanged: (value) => _testValues[field] = value,
          onFieldSubmitted: (_) => setState(_refreshPreview),
        )),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('나트륨 표시 사항 설정'),
    scrollable: true,
    content: SizedBox(
      width: 720,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('수정할 행을 더블클릭하거나 나트륨 정보 이름을 눌러 항목을 연결하세요.'),
          const SizedBox(height: 8),
          const Row(children: [
            Expanded(child: Text('나트륨 정보', textAlign: TextAlign.center)),
            Expanded(child: Text('항목이름')),
            Expanded(child: Text('키워드')),
            Expanded(child: Text('테스트 입력')),
          ]),
          for (final field in NatriumQrField.values) _row(field),
          const Divider(),
          Row(children: [
            const Expanded(child: Text('QR코드 이미지 미리보기')),
            OutlinedButton(
              onPressed: _complete ? () => setState(_refreshPreview) : null,
              child: const Text('테스트 값으로 미리보기'),
            ),
          ]),
          if (_preview == null)
            const Text('6개 항목을 모두 연결하면 미리보기가 표시됩니다.')
          else
            FutureBuilder<FortuneBarcodeRenderResult?>(
              future: _preview,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final image = snapshot.data;
                if (image == null || snapshot.hasError) {
                  return const Text('나트륨 QR 미리보기를 생성하지 못했습니다.');
                }
                return Column(children: [
                  ColoredBox(
                    color: Colors.white,
                    child: Image.memory(image.bytes,
                      key: const Key('label-column-natrium-preview-image'),
                      width: 160, height: 160),
                  ),
                  SelectableText(_previewUrl!),
                ]);
              },
            ),
          if (_error != null)
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => widget.close(null), child: const Text('취소')),
      FilledButton(
        key: const Key('label-column-natrium-apply'),
        onPressed: () {
          if (!_complete) {
            setState(() => _error = natriumQrMissingLinksMessage);
            return;
          }
          final serialized = serializeNatriumQrLinks(_links);
          if (serialized.length > natriumQrMaxSerializedLength) {
            setState(() => _error = natriumQrLengthMessage);
            return;
          }
          widget.close(serialized);
        },
        child: const Text('적용'),
      ),
    ],
  );
}

class _PropertyFields extends StatelessWidget {
  const _PropertyFields({
    super.key,
    required this.column,
    required this.textKeywords,
    required this.gs1ContainKeywords,
    required this.columnTypes,
    required this.enabled,
    required this.onChanged,
    required this.previewColumns,
    required this.barcodePreviewItems,
    required this.barcodePreviewRenderer,
    required this.captionLayers,
    required this.displaySettings,
    required this.normalizeGs1Column,
  });

  final TColumn column;
  final List<_TextKeyword> textKeywords;
  final String gs1ContainKeywords;
  final List<TColumnType> columnTypes;
  final bool enabled;
  final ValueChanged<TColumn> onChanged;
  final List<TColumn> previewColumns;
  final List<LabelColumnBarcodePreviewItem> barcodePreviewItems;
  final FortuneBarcodeRenderer barcodePreviewRenderer;
  final BarcodeCaptionLayers captionLayers;
  final LabelColumnDisplaySettings displaySettings;
  final TColumn Function(TColumn) normalizeGs1Column;

  LabelColumnDisplayMode _mode(_DisplayField field) =>
      displaySettings[(type: column.columnType.code, field: field)] ??
      LabelColumnDisplayMode.visible;

  bool _shown(_DisplayField field) => _mode(field) != LabelColumnDisplayMode.hidden;

  bool _editable(_DisplayField field) =>
      enabled && _mode(field) == LabelColumnDisplayMode.visible;

  ItemCodeDataResult _resolveBarcodePreview(
    String template, LabelColumnBarcodePreviewItem item, {
    bool caption = false,
  }) {
    final specs = [
      for (final source in previewColumns) ItemCodeColumnSpec.fromColumn(source),
    ];
    final previewColumn = switch (column.columnType.code) {
      TColumnType.TYPE_BARCODE || TColumnType.TYPE_QR_CODE when caption =>
        column.copyWith(userDefineQRText: template),
      TColumnType.TYPE_QR_CODE => column.copyWith(userDefineQRData: template),
      TColumnType.TYPE_GS1_BARCODE =>
        normalizeGs1Column(column.copyWith(containColumns: template)),
      _ => column.copyWith(userDefineBarcodeText: template),
    };
    final spec = ItemCodeColumnSpec.fromColumn(previewColumn);
    String value(int id) => item.values[id] ?? '';
    final referenceAt = DateTime.now();
    return ItemCodeDataResolver(
      itemName: item.name,
      gs1Definitions: Gs1AiDefinitions.values,
      columns: specs,
      columnValue: value,
      tokenColumnValue: (source) => itemCodeTokenColumnValue(
        column: source, columns: specs, columnValue: value,
        referenceAt: referenceAt,
      ),
      captionLayers: captionLayers,
    ).resolve(spec);
  }

  Widget _barcodeCaptionField({required bool isQr}) {
    final key = isQr ? 'label-column-qr-caption' : 'label-column-barcode-caption';
    final inherited = resolveBarcodeCaption(captionLayers, twoD: isQr);
    return _BasicTextTemplateField(
      value: column.userDefineQRText,
      keywords: textKeywords,
      enabled: _editable(_DisplayField.caption) && (isQr || column.showBarcodeNum),
      onChanged: (value) => onChanged(column.copyWith(userDefineQRText: value)),
      label: '하단 text',
      hint: inherited.text == null || column.userDefineQRText.trim().isNotEmpty
          ? null
          : '(비어 있음 · ${inherited.source.label} 설정 "${inherited.text}" 사용)',
      maxLength: isQr ? null : 200,
      fieldKey: Key(key),
      editKey: Key('$key-keywords'),
      previewGuide: '하단 text의 키워드는 품목 값으로 바뀌며 스캔값은 변경하지 않습니다.',
      resolveBarcode: (value, item) =>
          _resolveBarcodePreview(value, item, caption: true),
      previewItems: barcodePreviewItems,
      previewRenderer: barcodePreviewRenderer,
    );
  }

  Future<void> _editNatrium(BuildContext context) async {
    final value = await showBlockingModelessOverlayDialog<String>(
      context: context,
      onEscape: () => null,
      builder: (context, close) => _NatriumQrEditor(
        initialValue: column.natriumJoinString,
        keywords: textKeywords,
        renderer: barcodePreviewRenderer,
        close: close,
      ),
    );
    if (context.mounted && value != null) {
      onChanged(column.copyWith(natriumJoinString: value));
    }
  }

  Widget _field(Widget child, {double height = 40}) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: SizedBox(height: height, child: child),
  );

  Widget _text(
    String label,
    String value,
    ValueChanged<String> changed, {
    Key? key,
    bool? fieldEnabled,
  }) {
    return _field(
      TextFormField(
        key: key,
        initialValue: value,
        enabled: fieldEnabled ?? enabled,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
          contentPadding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
        ),
        onChanged: changed,
      ),
    );
  }

  Widget _integer(
    String label,
    int value,
    ValueChanged<int> changed, {
    Key? key,
    bool? fieldEnabled,
  }) {
    return _text(
      label,
      '$value',
      (text) => changed(int.tryParse(text) ?? 0),
      key: key,
      fieldEnabled: fieldEnabled,
    );
  }

  Widget _check(
    String label,
    bool value,
    ValueChanged<bool> changed, {
    Key? key,
    bool? fieldEnabled,
  }) {
    final active = fieldEnabled ?? enabled;
    return _field(
      CheckboxListTile(
        key: key,
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: value,
        onChanged: active ? (next) => changed(next ?? false) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _text('키워드', column.keyword, (value) => onChanged(column.copyWith(keyword: value.trim().toUpperCase())), key: const Key('label-column-keyword')),
        _text('항목명', column.columnName, (value) => onChanged(column.copyWith(columnName: value)), key: const Key('label-column-name')),
        _field(
          _DialogDropdown<TColumnType>(
            key: const Key('label-column-type'),
            label: '항목 종류',
            value: columnTypes.where((type) => type.code == column.columnType.code).firstOrNull,
            entries: [
              for (final type in columnTypes)
                DropdownMenuEntry(value: type, label: type.name),
            ],
            onChanged: enabled ? (value) { if (value != null) onChanged(_changeType(column, value)); } : null,
          ),
          height: 36,
        ),
        if (_shown(_DisplayField.title))
          _text('제목', column.title, (value) => onChanged(column.copyWith(title: value)), fieldEnabled: _editable(_DisplayField.title)),
        if (_shown(_DisplayField.visible))
          _check('표시', column.visible, (value) => onChanged(column.copyWith(visible: value)), fieldEnabled: _editable(_DisplayField.visible)),
        if (_shown(_DisplayField.missingKeywordCheck))
          _check('누락 키워드 검사', column.useMissingKeywordCheck, (value) => onChanged(column.copyWith(useMissingKeywordCheck: value)), fieldEnabled: _editable(_DisplayField.missingKeywordCheck)),
        const Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: Divider(height: 1),
        ),
        ..._typeFields(context),
      ],
    );
  }

  List<Widget> _typeFields(BuildContext context) {
    switch (column.columnType.code) {
      case TColumnType.TYPE_BARCODE:
        return [
          if (_shown(_DisplayField.barcodeType)) _barcodeDropdown(),
          if (_shown(_DisplayField.checkDigit))
            _check('체크디지트 사용', column.useBarcodeCheckDigit, (value) => onChanged(column.copyWith(useBarcodeCheckDigit: value)), fieldEnabled: _editable(_DisplayField.checkDigit)),
          if (_shown(_DisplayField.barcodeNumber))
            _check('번호 표시', column.showBarcodeNum, (value) => onChanged(column.copyWith(showBarcodeNum: value)), fieldEnabled: _editable(_DisplayField.barcodeNumber)),
          if (_shown(_DisplayField.timeBarcode)) _timeBarcodeDropdown(),
          if (_shown(_DisplayField.autoIncrement)) ..._autoFields(),
          if (_shown(_DisplayField.customText)) _BasicTextTemplateField(
            value: column.userDefineBarcodeText,
            keywords: textKeywords,
            enabled: _editable(_DisplayField.customText),
            onChanged: (value) => onChanged(column.copyWith(userDefineBarcodeText: value)),
            resolveBarcode: _resolveBarcodePreview,
            previewItems: barcodePreviewItems,
            previewRenderer: barcodePreviewRenderer,
          ),
          if (_shown(_DisplayField.caption)) _barcodeCaptionField(isQr: false),
        ];
      case TColumnType.TYPE_IMAGE:
        return [];
      case TColumnType.TYPE_QR_CODE:
        return [
          if (_shown(_DisplayField.barcodeType)) _barcodeDropdown(),
          if (_shown(_DisplayField.qrCreation)) _field(
            _DialogDropdown<QRCodeCreateType>(
              label: '생성 방식',
              value: column.qrCodeCreateType,
              entries: [
                for (final entry in labelColumnQrCreateTypeLabels.entries)
                  DropdownMenuEntry(value: entry.key, label: entry.value),
              ],
              onChanged: _editable(_DisplayField.qrCreation)
                  ? (value) {
                      if (value == null) return;
                      RegressionDebugLog.event(
                        'labelColumnBarcodeOptions',
                        'creationTypeChanged',
                        fields: {
                          'columnId': column.columnId,
                          'keyword': column.keyword,
                          'previous': column.qrCodeCreateType.code,
                          'next': value.code,
                          'label': labelColumnQrCreateTypeLabels[value],
                          'optionsVersion': 'barcode-options-v1',
                        },
                      );
                      onChanged(column.copyWith(qrCodeCreateType: value));
                    }
                  : null,
            ),
            height: 36,
          ),
          if (column.qrCodeCreateType == QRCodeCreateType.QRCODE_TYPE_USER_DEFINE) ...[
            if (_shown(_DisplayField.qrData)) _BasicTextTemplateField(
              value: column.userDefineQRData,
              keywords: textKeywords,
              enabled: _editable(_DisplayField.qrData),
              onChanged: (value) => onChanged(column.copyWith(userDefineQRData: value)),
              label: '사용자 정의 data',
              maxLength: null,
              fieldKey: const Key('label-column-qr-user-define-data'),
              editKey: const Key('label-column-qr-data-keywords'),
              previewGuide: '사용자 정의 data는 키워드의 실제 값으로 스캔값을 변경합니다.',
              resolveBarcode: _resolveBarcodePreview,
              previewItems: barcodePreviewItems,
              previewRenderer: barcodePreviewRenderer,
            ),
            if (_shown(_DisplayField.caption)) _barcodeCaptionField(isQr: true),
          ],
          if (column.qrCodeCreateType == QRCodeCreateType.QRCODE_TYPE_NATRIUM &&
              _shown(_DisplayField.sodium))
            _field(
              InputDecorator(
                decoration: InputDecoration(
                  labelText: '나트륨 조합',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                  suffixIcon: IconButton(
                    key: const Key('label-column-natrium-edit'),
                    tooltip: '나트륨 정보 설정',
                    onPressed: _editable(_DisplayField.sodium) ? () => _editNatrium(context) : null,
                    icon: const Icon(Icons.playlist_add, size: 20),
                  ),
                ),
                child: Text(
                  '${parseNatriumQrLinks(column.natriumJoinString).length}'
                  ' / ${NatriumQrField.values.length} 연결',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ),
          if (column.qrCodeCreateType.supportsQrCaption) ...[
            if (_shown(_DisplayField.qrCaptionVisible))
              _check('하단 text 표시', column.showQRCodeText, (value) => onChanged(column.copyWith(showQRCodeText: value)), fieldEnabled: _editable(_DisplayField.qrCaptionVisible)),
            if (_shown(_DisplayField.qrAlignment)) _field(
              _DialogDropdown<QRTextAlignment>(
                label: '정렬',
                value: column.qrTextAlignment,
                entries: [
                  for (final value in QRTextAlignment.values)
                    DropdownMenuEntry(value: value, label: value.label),
                ],
                onChanged: _editable(_DisplayField.qrAlignment) ? (value) { if (value != null) onChanged(column.copyWith(qrTextAlignment: value)); } : null,
              ),
              height: 36,
            ),
            if (_shown(_DisplayField.qrFont)) _field(
              _QrTextFontField(
                value: column.qrTextFontName,
                onChanged: _editable(_DisplayField.qrFont)
                    ? (value) => onChanged(column.copyWith(qrTextFontName: value))
                    : null,
              ),
              height: 36,
            ),
            if (_shown(_DisplayField.qrFontSize))
              _integer('텍스트 크기', column.qrTextFontSize, (value) => onChanged(column.copyWith(qrTextFontSize: value)), fieldEnabled: _editable(_DisplayField.qrFontSize)),
          ],
          if (column.qrCodeCreateType.supportsQrAutoIncrement &&
              _shown(_DisplayField.autoIncrement)) ..._autoFields(),
        ];
      case TColumnType.TYPE_GS1_AI:
        return [
          if (_shown(_DisplayField.gs1Ai)) _gs1AiDropdown(),
          if (_shown(_DisplayField.gs1Format)) _gs1FormatOptionDropdown(),
          if (_shown(_DisplayField.gs1ShowCode))
            _check('GS1 code 표시', column.showGS1Code, (value) => onChanged(column.copyWith(showGS1Code: value)), fieldEnabled: _editable(_DisplayField.gs1ShowCode)),
        ];
      case TColumnType.TYPE_GS1_BARCODE:
        return [
          if (_shown(_DisplayField.barcodeType)) _barcodeDropdown(),
          if (_shown(_DisplayField.gs1Contents)) _Gs1ContainField(
            value: gs1ContainKeywords,
            columns: [
              for (final source in previewColumns)
                if (source.columnType.code == TColumnType.TYPE_GS1_AI) source,
            ],
            enabled: _editable(_DisplayField.gs1Contents),
            onChanged: (value) => onChanged(column.copyWith(containColumns: value)),
            resolveBarcode: _resolveBarcodePreview,
            previewItems: barcodePreviewItems,
            previewRenderer: barcodePreviewRenderer,
          ),
        ];
      case TColumnType.TYPE_VALIDDATE:
      case TColumnType.TYPE_MAKEDATE:
        return [
          if (_shown(_DisplayField.autoIncrement)) ..._autoFields(),
          if (_shown(_DisplayField.dateRange)) _check('날짜 범위 사용', column.useDateRange, (value) {
            final initialRange = parseLabelColumnDateRange(column.dateRange);
            onChanged(column.copyWith(
              useDateRange: value,
              dateRange: value && initialRange == null ? '0|0' : column.dateRange,
            ));
          }, fieldEnabled: _editable(_DisplayField.dateRange)),
          if (column.useDateRange && _shown(_DisplayField.dateRange))
            _DateRangeFields(
              column: column,
              enabled: _editable(_DisplayField.dateRange),
              onChanged: onChanged,
            ),
        ];
      case TColumnType.TYPE_VALIDTIME:
      case TColumnType.TYPE_MAKETIME:
        return [
          if (_shown(_DisplayField.autoIncrement)) ..._autoFields(),
        ];
      default:
        return [
          if (_shown(_DisplayField.autoIncrement)) ..._autoFields(),
          if (_shown(_DisplayField.searchPrint))
            _check('검색 출력', column.searchPrint, (value) => onChanged(column.copyWith(searchPrint: value)), fieldEnabled: _editable(_DisplayField.searchPrint)),
          if (_shown(_DisplayField.customText) && column.columnType.code == TColumnType.TYPE_BASE)
            _BasicTextTemplateField(
              value: basicColumnTextTemplate(column),
              keywords: textKeywords,
              enabled: _editable(_DisplayField.customText),
              onChanged: (value) => onChanged(column.copyWith(
                userDefineBarcodeText: value,
                qrCodeCreateType: QRCodeCreateType.QRCODE_TYPE_PLAIN_TEXT,
              )),
            )
          else if (_shown(_DisplayField.customText))
            _text(
              '사용자 정의 text',
              column.userDefineBarcodeText,
              (value) => onChanged(column.copyWith(userDefineBarcodeText: value)),
              key: const Key('label-column-user-define-text'),
              fieldEnabled:
                  _editable(_DisplayField.customText) && column.columnType.code != TColumnType.TYPE_FIX,
            ),
        ];
    }
  }

  List<Widget> _autoFields() {
    final editable = _editable(_DisplayField.autoIncrement);
    final active = editable && column.autoInc;
    return [
      _check('자동 증가', column.autoInc, (value) => onChanged(column.copyWith(autoInc: value)), key: const Key('label-column-auto-inc'), fieldEnabled: editable),
      _integer('증가 단위', column.autoIncSize, (value) => onChanged(column.copyWith(autoIncSize: value)), key: const Key('label-column-auto-inc-size'), fieldEnabled: active),
      _check('자동 저장 여부', column.autoIncSave, (value) => onChanged(column.copyWith(autoIncSave: value)), key: const Key('label-column-auto-inc-save'), fieldEnabled: active),
      _integer('증가 자릿수', column.autoIncRange, (value) => onChanged(column.copyWith(autoIncRange: value)), key: const Key('label-column-auto-inc-range'), fieldEnabled: active),
      _check('빈자리 0 제거', column.autoIncZeroDel, (value) => onChanged(column.copyWith(autoIncZeroDel: value)), key: const Key('label-column-auto-inc-zero-del'), fieldEnabled: active),
      _check('증가값 즉시 저장', column.autoIncUpdate, (value) => onChanged(column.copyWith(autoIncUpdate: value)), key: const Key('label-column-auto-inc-update'), fieldEnabled: active),
    ];
  }

  Widget _gs1AiDropdown() {
    final selectedCode = _selectedGs1DefinitionCode();
    final definitions = Gs1AiDefinitions.values.values.toList()
      ..sort((left, right) => left.code.compareTo(right.code));
    final codes = definitions.map((definition) => definition.code).toList();
    if (selectedCode.isNotEmpty && !codes.contains(selectedCode)) {
      codes.add(selectedCode);
    }
    return _field(
      _DialogDropdown<String>(
        key: const Key('label-column-gs1-ai-code'),
        label: 'AI code',
        value: selectedCode.isEmpty ? null : selectedCode,
        entries: [
          for (final code in codes)
            DropdownMenuEntry(
              value: code,
              label: _gs1DefinitionLabel(code),
            ),
        ],
        onChanged: _editable(_DisplayField.gs1Ai)
            ? (code) {
                if (code == null) return;
                final definition = Gs1AiDefinitions.values[code];
                final formatOption = definition?.dataFormatType == 2 ? 0 : -1;
                onChanged(
                  column.copyWith(
                    gs1ai: formatOption < 0 ? code : '$code$formatOption',
                    formatOption: formatOption,
                  ),
                );
              }
            : null,
      ),
      height: 36,
    );
  }

  Widget _gs1FormatOptionDropdown() {
    final definition = Gs1AiDefinitions.values[_selectedGs1DefinitionCode()];
    final supportsDecimalOption = definition?.dataFormatType == 2;
    final selectedOption = supportsDecimalOption
        ? column.formatOption.clamp(0, 9)
        : -1;
    return _field(
      _DialogDropdown<int>(
        key: const Key('label-column-gs1-format-option'),
        label: 'Format option',
        value: selectedOption,
        entries: supportsDecimalOption
            ? [
                for (var option = 0; option < 10; option += 1)
                  DropdownMenuEntry(
                    value: option,
                    label: '소수점 $option 자리',
                  ),
              ]
            : const [DropdownMenuEntry(value: -1, label: '해당 없음')],
        onChanged: _editable(_DisplayField.gs1Format) && supportsDecimalOption
            ? (option) {
                if (option == null) return;
                final code = _selectedGs1DefinitionCode();
                onChanged(
                  column.copyWith(
                    gs1ai: '$code$option',
                    formatOption: option,
                  ),
                );
              }
            : null,
      ),
      height: 36,
    );
  }

  String _selectedGs1DefinitionCode() {
    if (column.formatOption >= 0 && column.gs1ai.isNotEmpty) {
      return column.gs1ai.substring(0, column.gs1ai.length - 1);
    }
    return column.gs1ai;
  }

  String _gs1DefinitionLabel(String code) {
    final definition = Gs1AiDefinitions.values[code];
    final description = definition?.name.trim().isNotEmpty == true
        ? definition!.name.trim()
        : definition?.content.trim() ?? '';
    return description.isEmpty ? code : '$code - $description';
  }

  Widget _barcodeDropdown() {
    final types = switch (column.columnType.code) {
      TColumnType.TYPE_BARCODE => const [
        BarcodeType.CodeEAN13,
        BarcodeType.Code128,
        BarcodeType.Itf,
        BarcodeType.Code39,
        BarcodeType.UpcA,
        BarcodeType.Code93,
        BarcodeType.CodeEAN8,
      ],
      TColumnType.TYPE_QR_CODE => const [
        BarcodeType.DataMatrix,
        BarcodeType.QrCode,
        BarcodeType.MicroQrCode,
      ],
      TColumnType.TYPE_GS1_BARCODE => gs1BarcodeFormats.keys.toList(),
      _ => BarcodeType.values,
    };
    return _field(
      _DialogDropdown<BarcodeType>(
        key: const Key('label-column-barcode-type'),
        label: '바코드 종류',
        value: column.barcodeType,
        entries: [
          for (final type in types)
            DropdownMenuEntry(value: type, label: type.dbName),
        ],
        onChanged: _editable(_DisplayField.barcodeType)
            ? (value) {
                if (value == null) return;
                final timeBarcodeType = labelColumnNormalizedTimeBarcodeType(
                  value,
                  column.timeBarcodeType,
                );
                RegressionDebugLog.event(
                  'labelColumnTimeBarcode',
                  'barcodeTypeChanged',
                  fields: {
                    'columnId': column.columnId,
                    'keyword': column.keyword,
                    'columnTypeCode': column.columnType.code,
                    'optionsVersion': 'barcode-options-v1',
                    'previousBarcodeType': column.barcodeType.dbName,
                    'barcodeType': value.dbName,
                    'previousTimeBarcodeType': column.timeBarcodeType,
                    'timeBarcodeType': timeBarcodeType,
                    'enabled': labelColumnTimeBarcodeEnabled(value),
                  },
                );
                onChanged(
                  column.copyWith(
                    barcodeType: value,
                    timeBarcodeType: timeBarcodeType,
                  ),
                );
              }
            : null,
      ),
      height: 36,
    );
  }

  Widget _timeBarcodeDropdown() {
    final active = labelColumnTimeBarcodeEnabled(column.barcodeType);
    final selected = labelColumnNormalizedTimeBarcodeType(
      column.barcodeType,
      column.timeBarcodeType,
    );
    return _field(
      _DialogDropdown<int>(
        key: const Key('label-column-time-barcode'),
        label: '타임바코드',
        value: selected,
        entries: [
          for (final option in labelColumnTimeBarcodeOptions.entries)
            DropdownMenuEntry(value: option.key, label: option.value),
        ],
        onChanged: _editable(_DisplayField.timeBarcode) && active
            ? (value) {
                if (value == null) return;
                RegressionDebugLog.event(
                  'labelColumnTimeBarcode',
                  'typeChanged',
                  fields: {
                    'columnId': column.columnId,
                    'keyword': column.keyword,
                    'barcodeType': column.barcodeType.dbName,
                    'previous': column.timeBarcodeType,
                    'next': value,
                    'enabled': active,
                  },
                );
                onChanged(column.copyWith(timeBarcodeType: value));
              }
            : null,
      ),
      height: 36,
    );
  }

  static TColumn _changeType(TColumn column, TColumnType type) {
    if (type.code == TColumnType.TYPE_GS1_BARCODE) {
      return column.copyWith(columnType: type, useGS1Code: true);
    }
    final crossesQrBoundary = (column.columnType.code == TColumnType.TYPE_BASE) !=
        (type.code == TColumnType.TYPE_BASE) &&
        (column.columnType.code == TColumnType.TYPE_QR_CODE || type.code == TColumnType.TYPE_QR_CODE);
    if (!crossesQrBoundary) return column.copyWith(columnType: type);
    return column.copyWith(
      columnType: type,
      qrCodeCreateType: QRCodeCreateType.QRCODE_TYPE_PLAIN_TEXT,
      useUserDefineQRData: false,
      userDefineQRData: '',
      userDefineQRText: '',
      natriumJoinString: '',
    );
  }
}

class _DateRangeFields extends StatefulWidget {
  const _DateRangeFields({
    required this.column,
    required this.enabled,
    required this.onChanged,
  });

  final TColumn column;
  final bool enabled;
  final ValueChanged<TColumn> onChanged;

  @override
  State<_DateRangeFields> createState() => _DateRangeFieldsState();
}

class _DateRangeFieldsState extends State<_DateRangeFields> {
  late final TextEditingController _beforeController;
  late final TextEditingController _afterController;

  @override
  void initState() {
    super.initState();
    final parts = _parts(widget.column.dateRange);
    _beforeController = TextEditingController(text: parts.$1);
    _afterController = TextEditingController(text: parts.$2);
  }

  @override
  void didUpdateWidget(covariant _DateRangeFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.column.dateRange == widget.column.dateRange) return;
    final current = '${_beforeController.text}|${_afterController.text}';
    if (current == widget.column.dateRange) return;
    final parts = _parts(widget.column.dateRange);
    _setText(_beforeController, parts.$1);
    _setText(_afterController, parts.$2);
  }

  @override
  void dispose() {
    _beforeController.dispose();
    _afterController.dispose();
    super.dispose();
  }

  (String, String) _parts(String value) {
    final parts = parseLabelColumnDateRange(value);
    return parts == null
        ? (value, '')
        : (parts.before.toString(), parts.after.toString());
  }

  void _setText(TextEditingController controller, String value) {
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _emit() {
    widget.onChanged(widget.column.copyWith(
      dateRange: '${_beforeController.text}|${_afterController.text}',
    ));
  }

  void _step(TextEditingController controller, int delta) {
    final current = int.tryParse(controller.text) ?? 0;
    _setText(controller, (current + delta).clamp(0, 99999).toString());
    _emit();
  }

  Widget _dayInput({
    required Key key,
    required String label,
    required TextEditingController controller,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: TextFormField(
              key: key,
              controller: controller,
              enabled: widget.enabled,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(5),
              ],
              decoration: InputDecoration(
                labelText: label,
                suffixText: '일',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) => _emit(),
            ),
          ),
          IconButton(
            tooltip: '$label 1일 감소',
            onPressed: widget.enabled ? () => _step(controller, -1) : null,
            icon: const Icon(Icons.remove),
          ),
          IconButton(
            tooltip: '$label 1일 증가',
            onPressed: widget.enabled ? () => _step(controller, 1) : null,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMakeDate = widget.column.columnType.code == TColumnType.TYPE_MAKEDATE;
    final error = labelColumnDateRangeValidationMessage(widget.column);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _dayInput(
            key: const Key('label-column-date-range-before'),
            label: isMakeDate ? '과거 일수' : '이전 오프셋 일수',
            controller: _beforeController,
          ),
          _dayInput(
            key: const Key('label-column-date-range-after'),
            label: isMakeDate ? '미래 일수' : '이후 오프셋 일수',
            controller: _afterController,
          ),
          Text(
            isMakeDate
                ? '오늘 기준 과거 N일 ~ 미래 M일까지 입력 허용'
                : '오프셋 -N ~ +M일까지 입력 허용',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                error,
                key: const Key('label-column-date-range-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}

class _QrTextFontField extends StatefulWidget {
  const _QrTextFontField({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String>? onChanged;

  @override
  State<_QrTextFontField> createState() => _QrTextFontFieldState();
}

class _QrTextFontFieldState extends State<_QrTextFontField> {
  late final _fonts = FortuneSystemFonts.loadFontFamilies();

  @override
  Widget build(BuildContext context) => FutureBuilder<List<String>>(
    future: _fonts,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        RegressionDebugLog.event('labelColumnQrFont', 'loadFailed',
          fields: {'error': snapshot.error.runtimeType});
      }
      final current = widget.value.trim();
      final fonts = {
        if (current.isNotEmpty) current,
        ...?snapshot.data,
        if (snapshot.data?.isNotEmpty != true) ...fortuneFontArray,
      };
      return _DialogDropdown<String>(
        key: const Key('label-column-qr-font'),
        label: '텍스트 글꼴',
        value: current,
        menuHeight: 240,
        searchable: true,
        entries: [
          const DropdownMenuEntry(value: '', label: '기본 글꼴'),
          for (final font in fonts) DropdownMenuEntry(value: font, label: font),
        ],
        onChanged: widget.onChanged == null ? null : (font) {
          if (font != null) widget.onChanged!(font);
        },
      );
    },
  );
}

class _DialogDropdown<T> extends StatelessWidget {
  const _DialogDropdown({
    super.key,
    this.label,
    required this.value,
    required this.entries,
    required this.onChanged,
    this.compact = false,
    this.menuHeight,
    this.searchable = false,
  });

  final String? label;
  final T? value;
  final List<DropdownMenuEntry<T>> entries;
  final ValueChanged<T?>? onChanged;
  final bool compact;
  final double? menuHeight;
  final bool searchable;

  @override
  Widget build(BuildContext context) {
    final centerTrailingIcon = !compact;
    final fillColor = onChanged == null
        ? const Color(0xFFE9ECEF)
        : Colors.white;
    return LayoutBuilder(
      builder: (context, constraints) => DropdownMenu<T>(
        width: constraints.maxWidth,
        menuHeight: menuHeight,
        initialSelection: value,
        textStyle: Theme.of(context).textTheme.bodyMedium,
        label: centerTrailingIcon || label == null ? null : Text(label!),
        decorationBuilder: centerTrailingIcon
            ? (context, controller) => InputDecoration(
                label: label == null ? null : Text(label!),
                suffixIcon: const SizedBox(
                  key: Key('dialog-dropdown-centered-trailing-icon'),
                  width: 32,
                  height: 36,
                  child: Center(
                    child: Icon(Icons.arrow_drop_down, size: 20),
                  ),
                ),
              )
            : null,
        dropdownMenuEntries: [
          for (final entry in entries)
            DropdownMenuEntry<T>(
              value: entry.value,
              label: entry.label,
              labelWidget:
                  entry.labelWidget ??
                  Text(
                    entry.label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
              leadingIcon: entry.leadingIcon,
              trailingIcon: entry.trailingIcon,
              enabled: entry.enabled,
              style: MenuItemButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 28),
                maximumSize: const Size(double.infinity, 28),
                visualDensity: VisualDensity.standard,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
        ],
        enabled: onChanged != null,
        enableFilter: searchable,
        enableSearch: searchable,
        requestFocusOnTap: searchable,
        trailingIcon: _dropdownIcon(compact),
        selectedTrailingIcon: _dropdownIcon(compact),
        inputDecorationTheme: InputDecorationTheme(
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: fillColor,
          isDense: true,
          isCollapsed: compact,
          contentPadding: compact
              ? EdgeInsets.symmetric(horizontal: 6)
              : EdgeInsets.fromLTRB(10, 10, 10, 2),
          constraints: BoxConstraints.tightFor(height: compact ? 28 : 36),
          suffixIconConstraints: BoxConstraints.tightFor(
            width: 32,
            height: compact ? 28 : 36,
          ),
        ),
        onSelected: onChanged,
      ),
    );
  }

  Widget _dropdownIcon(bool compact) => Transform.translate(
    offset: compact ? const Offset(0, -0.5) : Offset.zero,
    child: const Icon(Icons.arrow_drop_down, size: 20),
  );
}

class _ModeFooter extends StatelessWidget {
  const _ModeFooter({
    required this.label,
    required this.cancelKey,
    required this.saveKey,
    required this.onCancel,
    required this.onSave,
    this.saveLabel = '저장',
  });

  final String label;
  final Key cancelKey;
  final Key saveKey;
  final VoidCallback? onCancel;
  final VoidCallback? onSave;
  final String saveLabel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
          TextButton(key: cancelKey, onPressed: onCancel, child: const Text('취소')),
          const SizedBox(width: 6),
          FilledButton(key: saveKey, onPressed: onSave, child: Text(saveLabel)),
        ],
      ),
    );
  }
}

class _CandidateValue {
  const _CandidateValue(
    this.key,
    this.columnType,
    this.keyword,
    this.columnName,
  );

  final String key;
  final TColumnType columnType;
  final String keyword;
  final String columnName;
}

class _ColumnDragPayload {
  const _ColumnDragPayload(this.candidateKey);

  final String candidateKey;
}

class _UsedColumnDragPayload {
  const _UsedColumnDragPayload(this.key);

  final String key;
}

class _CustomerColumnDragPayload {
  const _CustomerColumnDragPayload(this.key);

  final String key;
}

class _CloseIntent extends Intent {
  const _CloseIntent();
}
