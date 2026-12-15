import 'package:flutter/material.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';
import 'package:label_manager/features/label_column/domain/label_column_display_settings.dart';
import 'package:label_manager/features/label_column/domain/label_column_edit.dart';

class LabelColumnDisplaySettingsDialog extends StatefulWidget {
  const LabelColumnDisplaySettingsDialog({
    super.key,
    required this.initialSettings,
    required this.save,
  });

  final LabelColumnDisplaySettings initialSettings;
  final Future<void> Function(LabelColumnDisplaySettings) save;

  @override
  State<LabelColumnDisplaySettingsDialog> createState() =>
      _LabelColumnDisplaySettingsDialogState();
}

class _LabelColumnDisplaySettingsDialogState
    extends State<LabelColumnDisplaySettingsDialog> {
  final LabelColumnDisplaySettings _changes = {};
  int _type = TColumnType.TYPE_BASE;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(Map.unmodifiable(_changes));
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '항목편집 표시 설정을 저장하지 못했습니다.\n$error';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final defaults = LabelColumnDraft.fromCandidate(
      draftKey: '',
      labelSizeId: 0,
      order: 0,
      columnType: TColumnType(
        code: _type,
        name: labelColumnDisplayTypeNames[_type]!,
        order: _type,
      ),
      keyword: '',
      columnName: '',
    ).column;
    const visible = LabelColumnDisplayMode.visible;
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: const Text('항목편집 표시 설정'),
        content: SizedBox(
          width: 790,
          height: 480,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 145,
                      child: ListView(
                        children: [
                          const Text('항목 종류'),
                          for (final entry
                              in labelColumnDisplayTypeNames.entries)
                            ListTile(
                              dense: true,
                              selected: entry.key == _type,
                              title: Text(entry.value),
                              onTap: _saving
                                  ? null
                                  : () => setState(() => _type = entry.key),
                            ),
                        ],
                      ),
                    ),
                    const VerticalDivider(),
                    Expanded(
                      child: ListView(
                        key: ValueKey(_type),
                        children: [
                          Text(
                            '${labelColumnDisplayTypeNames[_type]} 설정 칸 (전체 거래처 공통)',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          for (final field in labelColumnDisplayFields(_type))
                            Builder(
                              builder: (context) {
                                final key = (type: _type, field: field);
                                final initial =
                                    widget.initialSettings[key] ?? visible;
                                final mode = _changes[key] ?? initial;
                                return InputDecorator(
                                  decoration: InputDecoration(
                                    labelText: field.label,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      DropdownButton<LabelColumnDisplayMode>(
                                        key: ValueKey(key),
                                        value: mode,
                                        isDense: true,
                                        items: [
                                          for (final option
                                              in LabelColumnDisplayMode.values)
                                            DropdownMenuItem(
                                              value: option,
                                              child: Text(option.label),
                                            ),
                                        ],
                                        onChanged: _saving
                                            ? null
                                            : (value) {
                                                if (value == null) return;
                                                setState(() {
                                                  if (value == initial) {
                                                    _changes.remove(key);
                                                  } else {
                                                    _changes[key] = value;
                                                  }
                                                });
                                              },
                                      ),
                                      if (mode != visible)
                                        Text(
                                          '새 항목 기본값: ${field.defaultHint(defaults)}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.onSurfaceVariant,
                                              ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (_error case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_saving) const LinearProgressIndicator(),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: _saving || _changes.isEmpty ? null : _save,
            child: const Text('저장'),
          ),
        ],
      ),
    );
  }
}
