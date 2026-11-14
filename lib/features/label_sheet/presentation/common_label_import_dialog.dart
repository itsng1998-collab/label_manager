import 'package:flutter/material.dart';
import 'package:label_manager/database/drivers/db_driver.dart';
import 'package:label_manager/features/label_sheet/data/common_label_import_dao.dart';
import 'package:label_manager/utils/log_context.dart';
import 'package:label_manager/widgets/blocking_modeless_dialog.dart';
import 'package:label_manager/widgets/modeless_dropdown_form_field.dart';

class CommonLabelImportDialog extends StatefulWidget {
  const CommonLabelImportDialog({
    super.key,
    required this.customerId,
    required this.targetLabelSizeId,
    required this.targetBrandId,
    required this.targetName,
    required this.canCopy,
    required this.onCopy,
    required this.onCommitted,
    required this.onClose,
    required this.onBusyChanged,
    this.loadSources = CommonLabelImportDao.loadSources,
  });

  final int customerId;
  final int targetLabelSizeId;
  final int targetBrandId;
  final String targetName;
  final bool Function() canCopy;
  final Future<void> Function(CommonLabelImportSource source) onCopy;
  final VoidCallback onCommitted;
  final VoidCallback onClose;
  final ValueChanged<bool> onBusyChanged;
  final Future<List<CommonLabelImportSource>> Function(int, int) loadSources;

  @override
  State<CommonLabelImportDialog> createState() =>
      _CommonLabelImportDialogState();
}

class _CommonLabelImportDialogState extends State<CommonLabelImportDialog> {
  List<CommonLabelImportSource> _sources = [];
  int? _brandId;
  int? _sourceId;
  bool _loading = true;
  bool _busy = false;
  bool _outcomeUnknown = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final sources = await widget.loadSources(
        widget.customerId,
        widget.targetLabelSizeId,
      );
      if (!mounted) return;
      setState(() {
        _sources = sources
            .where((source) => source.labelSizeId != widget.targetLabelSizeId)
            .toList();
        _brandId =
            _sources.any((source) => source.brandId == widget.targetBrandId)
            ? widget.targetBrandId
            : _sources.firstOrNull?.brandId;
        _loading = false;
      });
    } catch (error) {
      debugLog('common label import sources failed: $error');
      if (mounted) {
        setState(() {
          _error = '복사 원본을 불러오지 못했습니다: $error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _copy() async {
    if (_busy || _outcomeUnknown || _sourceId == null) return;
    if (!widget.canCopy()) {
      setState(() => _error = '현재 작업과 편집 권한을 확인한 뒤 다시 시도하세요.');
      return;
    }
    final source = _sources.firstWhere(
      (source) => source.labelSizeId == _sourceId,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    widget.onBusyChanged(true);
    try {
      await widget.onCopy(source);
      if (mounted) widget.onCommitted();
    } on DbCommitOutcomeUnknown catch (error) {
      debugLog('common label import commit outcome unknown: $error');
      if (mounted) {
        setState(() {
          _outcomeUnknown = true;
          _error =
              '복사 완료 여부를 확인할 수 없습니다. 창을 닫고 대상 라벨을 다시 조회하세요. '
              '확인 전에는 복사를 다시 실행하지 마세요.\n$error';
        });
      }
    } catch (error) {
      debugLog('common label import failed: $error');
      if (mounted) {
        setState(() {
          final detail = error.toString();
          _error = detail.contains('Target common label is not empty.')
              ? '대상에 양식, 설정, 키워드 또는 품목이 있습니다. 비어 있는 라벨에만 복사할 수 있습니다.'
              : detail.contains('Source common label has no form or keywords.')
              ? '원본에 복사할 양식 또는 키워드가 없습니다.'
              : '공용 라벨을 복사하지 못했습니다: $error';
        });
      }
    } finally {
      widget.onBusyChanged(false);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brands = <int, String>{
      for (final source in _sources) source.brandId: source.brandName,
    };
    return BlockingModelessDialogFrame(
      title: '공용 라벨 불러오기',
      width: 620,
      height: 390,
      onClose: widget.onClose,
      closeEnabled: !_busy,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('대상: ${widget.targetName}'),
            const SizedBox(height: 12),
            const Text('원본의 크기·양식·설정·키워드를 복사합니다. 품목은 복사하지 않습니다.'),
            const SizedBox(height: 16),
            if (_loading)
              const LinearProgressIndicator()
            else ...[
              ModelessDropdownFormField<int>(
                key: const ValueKey('common-import-brand'),
                initialValue: _brandId,
                decoration: const InputDecoration(labelText: '원본 브랜드'),
                isExpanded: true,
                items: [
                  for (final brand in brands.entries)
                    DropdownMenuItem(
                      value: brand.key,
                      child: Text(brand.value),
                    ),
                ],
                onChanged: _busy || _outcomeUnknown
                    ? null
                    : (value) => setState(() {
                        _brandId = value;
                        _sourceId = null;
                      }),
              ),
              const SizedBox(height: 12),
              ModelessDropdownFormField<int>(
                key: const ValueKey('common-import-size'),
                initialValue: _sourceId,
                decoration: const InputDecoration(labelText: '원본 라벨크기'),
                isExpanded: true,
                items: [
                  for (final source in _sources.where(
                    (source) => source.brandId == _brandId,
                  ))
                    DropdownMenuItem(
                      value: source.labelSizeId,
                      child: Text(source.labelSizeName),
                    ),
                ],
                onChanged: _busy || _outcomeUnknown
                    ? null
                    : (value) => setState(() => _sourceId = value),
              ),
              if (_sources.isEmpty && _error == null)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('현재 거래처에 다른 라벨크기가 없습니다.'),
                ),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: SingleChildScrollView(
                child: _error == null
                    ? const SizedBox.shrink()
                    : SelectableText(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _busy ? null : widget.onClose,
                  child: const Text('닫기'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed:
                      _loading || _busy || _outcomeUnknown || _sourceId == null
                      ? null
                      : _copy,
                  child: const Text('복사'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
