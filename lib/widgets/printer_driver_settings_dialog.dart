import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:label_manager/printing/printer_driver_settings.dart';
import 'package:label_manager/printing/windows_bitmap_printer.dart';

Future<AppDriverMode?> showPrinterDriverSettingsDialog({
  required BuildContext context,
  required String printerName,
  required String orientation,
  AppDriverMode? pendingMode,
}) => showDialog<AppDriverMode>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _PrinterDriverSettingsDialog(
    printerName: printerName,
    orientation: orientation,
    pendingMode: pendingMode,
  ),
);

class _PrinterDriverSettingsDialog extends StatefulWidget {
  const _PrinterDriverSettingsDialog({
    required this.printerName,
    required this.orientation,
    this.pendingMode,
  });
  final String printerName;
  final String orientation;
  final AppDriverMode? pendingMode;

  @override
  State<_PrinterDriverSettingsDialog> createState() =>
      _PrinterDriverSettingsDialogState();
}

class _PrinterDriverSettingsDialogState
    extends State<_PrinterDriverSettingsDialog> {
  PrinterDriverSettings? _settings;
  final _values = <String, String>{};
  final _controllers = <String, TextEditingController>{};
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _accept(PrinterDriverSettings settings) {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _controllers.clear();
    _values
      ..clear()
      ..addAll(settings.values);
    for (final field in settings.fields.where((field) => !field.isChoice)) {
      _controllers[field.name] = TextEditingController(text: field.value);
    }
    _settings = settings;
  }

  Future<void> _load({bool defaults = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final mode = defaults
          ? null
          : widget.pendingMode ??
                await PrinterDriverSettingsStore.load(widget.printerName);
      final settings = await PrinterDriverSettingsService.read(
        widget.printerName,
        mode: mode,
      );
      if (!mounted) return;
      if (settings == null) {
        await WindowsBitmapPrinter.showPrinterPreferences(widget.printerName);
        if (mounted) Navigator.of(context).pop();
        return;
      }
      setState(() => _accept(settings));
    } catch (error, stack) {
      debugPrint('appPrinterSettings load failed: $error\n$stack');
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, String> _input() {
    final settings = _settings!;
    final values = Map<String, String>.from(_values);
    for (final field in settings.fields) {
      if (!field.isChoice) values[field.name] = _controllers[field.name]!.text;
    }
    for (final field in settings.fields) {
      if (!settings.enabled(field, values)) {
        values[field.name] = field.value;
      } else {
        final error = field.validate(values[field.name]!);
        if (error != null) throw FormatException(error);
      }
    }
    return values;
  }

  Future<void> _apply({bool native = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var settings = await PrinterDriverSettingsService.update(
        widget.printerName,
        _settings!,
        _input(),
      );
      if (native) {
        final edited = await PrinterDriverSettingsService.editNative(
          widget.printerName,
          settings,
        );
        if (edited != null) settings = edited;
        if (mounted) setState(() => _accept(settings));
      } else if (mounted) {
        Navigator.of(context).pop(settings.mode);
      }
    } catch (error, stack) {
      debugPrint('appPrinterSettings apply failed: $error\n$stack');
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(DriverSettingField field) {
    final enabled = !_busy && _settings!.enabled(field, _values);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(width: 210, child: Text(field.label)),
          Expanded(
            child: field.isChoice
                ? DropdownButtonFormField<String>(
                    key: ValueKey(
                      'driver-${field.name}-${_values[field.name]}-$enabled',
                    ),
                    initialValue: _values[field.name],
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final option in field.options)
                        DropdownMenuItem(
                          value: option.value,
                          child: Text(option.label),
                        ),
                    ],
                    onChanged: !enabled
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _values[field.name] = value);
                            }
                          },
                  )
                : TextField(
                    key: ValueKey('driver-${field.name}'),
                    controller: _controllers[field.name],
                    enabled: enabled,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixText: field.isMeasurement ? 'mm' : null,
                      helperText:
                          '${field.minimum ?? '-'} ~ ${field.maximum ?? '-'}',
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        key: const ValueKey('app-printer-driver-settings'),
        title: Text('드라이버 설정 — ${widget.printerName}'),
        content: SizedBox(
          width: 650,
          height: math.min(
            540,
            math.max(200, MediaQuery.sizeOf(context).height - 240),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '앱 전용 설정입니다. Windows 기본값은 바꾸지 않으며,\n'
                '상위 프린터 설정에서 적용해야 저장됩니다. 미리보기에는 드라이버 효과를 표시하지 않습니다.',
              ),
              const SizedBox(height: 8),
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: SelectableText(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (_settings != null)
                Expanded(
                  child: DefaultTabController(
                    length: 4,
                    child: Column(
                      children: [
                        const TabBar(
                          tabs: [
                            Tab(text: '페이지 설정'),
                            Tab(text: '그래픽'),
                            Tab(text: '용지'),
                            Tab(text: '옵션'),
                          ],
                        ),
                        Expanded(
                          child: TabBarView(
                            children: [
                              for (final group in ['페이지 설정', '그래픽', '용지', '옵션'])
                                ListView(
                                  padding: const EdgeInsets.only(top: 12),
                                  children: [
                                    if (group == '페이지 설정') ...[
                                      Text(
                                        '출력 방향: ${widget.orientation == 'vertical' ? '세로' : '가로'} '
                                        '(상위 출력 방향과 연동·중복 회전하지 않음)',
                                      ),
                                      const SizedBox(height: 8),
                                      OutlinedButton(
                                        key: const ValueKey(
                                          'driver-native-liner',
                                        ),
                                        onPressed: _busy
                                            ? null
                                            : () => _apply(native: true),
                                        child: const Text(
                                          '노출된 라이너 너비 / 드라이버 상세 설정',
                                        ),
                                      ),
                                      const Text(
                                        '드라이버 창에서 페이지 설정 → 편집으로 라이너 너비를 조정하세요.\n'
                                        '이 창의 용지 크기·페이지 방향·매수보다 라벨매니저 출력 설정이 우선합니다.',
                                      ),
                                    ],
                                    for (final field in _settings!.fields.where(
                                      (field) => field.group == group,
                                    ))
                                      _field(field),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => _load(defaults: true),
            child: const Text('드라이버 기본값 불러오기'),
          ),
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('driver-settings-apply'),
            onPressed: _busy || _settings == null ? null : () => _apply(),
            child: const Text('적용'),
          ),
        ],
      ),
    );
  }
}
