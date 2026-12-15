import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:label_manager/features/label_column/domain/column_type.dart';
import 'package:label_manager/features/label_column/domain/label_column_display_settings.dart';
import 'package:label_manager/features/label_column/domain/label_column_edit.dart';
import 'package:label_manager/widgets/blocking_modeless_dialog.dart';

class LabelColumnDisplaySettingsDialog extends StatefulWidget {
  const LabelColumnDisplaySettingsDialog({
    super.key,
    required this.initialSettings,
    required this.save,
    required this.close,
  });

  final LabelColumnDisplaySettings initialSettings;
  final Future<void> Function(LabelColumnDisplaySettings) save;
  final VoidCallback close;

  @override
  State<LabelColumnDisplaySettingsDialog> createState() =>
      _LabelColumnDisplaySettingsDialogState();
}

class _LabelColumnDisplaySettingsDialogState
    extends State<LabelColumnDisplaySettingsDialog> {
  final LabelColumnDisplaySettings _changes = {};
  final FocusNode _focusNode = FocusNode();
  int _type = TColumnType.TYPE_BASE;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Let the overlay take focus first, then activate this dialog's shortcuts.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _close() {
    if (!_saving) widget.close();
  }

  Future<void> _save() async {
    if (_saving || _changes.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(Map.unmodifiable(_changes));
      if (mounted) widget.close();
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
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
      child: Focus(
        focusNode: _focusNode,
        child: BlockingModelessDialogFrame(
          title: '항목편집 표시 설정',
          width: 900,
          height: 600,
          onClose: _close,
          closeEnabled: !_saving,
          footer: _buildFooter(),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: constraints.maxWidth * 0.30,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    children: [
                      const Padding(
                        padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
                        child: Text('항목 종류'),
                      ),
                      for (final entry in labelColumnDisplayTypeNames.entries)
                        ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          selected: entry.key == _type,
                          selectedTileColor: Theme.of(
                            context,
                          ).colorScheme.secondaryContainer,
                          enabled: !_saving,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                          ),
                          minLeadingWidth: 32,
                          horizontalTitleGap: 4,
                          leading: const SizedBox(
                            width: 32,
                            child: Icon(Icons.description_outlined, size: 18),
                          ),
                          title: Text(
                            entry.value,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: _saving
                              ? null
                              : () => setState(() => _type = entry.key),
                        ),
                    ],
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: ListView(
                    key: ValueKey(_type),
                    padding: const EdgeInsets.all(16),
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  DropdownMenu<LabelColumnDisplayMode>(
                                    key: ValueKey(key),
                                    width: 160,
                                    initialSelection: mode,
                                    enabled: !_saving,
                                    enableSearch: false,
                                    requestFocusOnTap: false,
                                    inputDecorationTheme:
                                        const InputDecorationTheme(
                                          isDense: true,
                                        ),
                                    dropdownMenuEntries: [
                                      for (final option
                                          in LabelColumnDisplayMode.values)
                                        DropdownMenuEntry(
                                          value: option,
                                          label: option.label,
                                        ),
                                    ],
                                    onSelected: _saving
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
        if (_error case final error?)
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Row(
          children: [
            const Expanded(child: Text('취소하면 저장하지 않은 변경이 사라집니다.')),
            TextButton(
              onPressed: _saving ? null : _close,
              child: const Text('취소'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _saving || _changes.isEmpty ? null : _save,
              child: Text(_saving ? '저장 중…' : '저장'),
            ),
          ],
        ),
      ],
    ),
  );
}
