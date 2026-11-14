import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

const _framework =
    'http://schemas.microsoft.com/windows/2003/08/printing/printschemaframework';
const _keywords =
    'http://schemas.microsoft.com/windows/2003/08/printing/printschemakeywords';

Iterable<XmlElement> _children(XmlElement node, String name) =>
    node.childElements.where((element) => element.name.local == name);

String? _property(XmlElement node, String name) {
  for (final element in _children(node, 'Property')) {
    if (element.getAttribute('name')?.split(':').last == name) {
      return _children(element, 'Value').single.innerText.trim();
    }
  }
  return null;
}

String _local(String name) => name.split(':').last;

class DriverSettingOption {
  const DriverSettingOption(this.value, this.label);
  final String value;
  final String label;
}

class DriverSettingField {
  DriverSettingField({
    required this.name,
    required this.label,
    required this.group,
    required this.control,
    required this.value,
    required this.options,
    this.minimum,
    this.maximum,
    this.enableWhen,
  });

  final String name;
  final String label;
  final String group;
  final String control;
  final String value;
  final List<DriverSettingOption> options;
  final double? minimum;
  final double? maximum;
  final String? enableWhen;
  bool get isChoice => options.isNotEmpty;
  bool get isMeasurement => control == 'MeasurementBox';

  String? validate(String input) {
    if (isChoice) {
      return options.any((option) => option.value == input)
          ? null
          : '$label: 선택값을 확인해 주세요.';
    }
    final number = double.tryParse(input.trim());
    if (number == null ||
        !number.isFinite ||
        (!isMeasurement && number != number.roundToDouble()) ||
        (minimum != null && number < minimum!) ||
        (maximum != null && number > maximum!)) {
      return '$label: 유효한 범위의 ${isMeasurement ? '숫자(mm)' : '정수'}를 입력해 주세요.'
          ' (${minimum ?? '-'} ~ ${maximum ?? '-'})';
    }
    return null;
  }
}

class AppDriverMode {
  const AppDriverMode({
    required this.name,
    required this.version,
    required this.bytes,
  });
  final String name;
  final String version;
  final Uint8List bytes;

  Map<String, Object> toChannelMap() => {
    'appDriverName': name,
    'appDriverVersion': version,
    'appDriverMode': bytes,
  };

  factory AppDriverMode.fromChannel(Map<String, Object?> map) {
    final name = map['appDriverName'];
    final version = map['appDriverVersion'];
    final bytes = map['appDriverMode'];
    if (name is! String ||
        version is! String ||
        bytes is! Uint8List ||
        bytes.isEmpty) {
      throw const FormatException('드라이버 설정 데이터가 올바르지 않습니다.');
    }
    return AppDriverMode(name: name, version: version, bytes: bytes);
  }
}

class PrinterDriverSettings {
  PrinterDriverSettings._(
    this.mode,
    this.capabilities,
    this.ticket,
    this.fields,
  );
  final AppDriverMode mode;
  final XmlDocument capabilities;
  final XmlDocument ticket;
  final List<DriverSettingField> fields;

  factory PrinterDriverSettings.fromChannel(Map<String, Object?> result) {
    final caps = result['capabilities'];
    final rawTicket = result['ticket'];
    if (caps is! String || rawTicket is! String) {
      throw const FormatException('드라이버 기능 정보를 읽을 수 없습니다.');
    }
    final capabilities = XmlDocument.parse(caps);
    final ticket = XmlDocument.parse(rawTicket);
    final current = <String, String>{};
    for (final node in ticket.rootElement.childElements) {
      final name = node.getAttribute('name');
      if (name == null) continue;
      if (node.name.local == 'Feature') {
        final options = _children(node, 'Option');
        if (options.isNotEmpty) {
          current[_local(name)] = options.first.getAttribute('name') ?? '';
        }
      } else if (node.name.local == 'ParameterInit') {
        current[_local(name)] = _children(
          node,
          'Value',
        ).single.innerText.trim();
      }
    }
    final fields = <DriverSettingField>[];
    for (final node in capabilities.rootElement.childElements) {
      final name = node.getAttribute('name');
      if (name == null) continue;
      final local = _local(name);
      // Page orientation stays owned by the application's output transform.
      final included = const {
        'JobMirrorEffect',
        'JobNegativeEffect',
        'JobDithering',
        'JobPrintMethod',
        'JobMediaType',
        'JobExtraFeed',
        'JobLabelGap',
        'JobBlackMarkWidth',
        'JobBlackMarkOffset',
        'JobPostPrint',
        'JobOccurrence',
        'JobInterval',
        'JobUseCurrentPrinterSettings',
        'JobStartPosition',
        'JobStopPosition',
        'JobStopPositionMethod',
        'JobUsePrinterSpeedSettings',
        'JobPrintSpeed',
        'JobUsePrinterDarknessSettings',
        'JobDarknessLevel',
      }.contains(local);
      if (!included) continue;
      final control = _property(node, 'ControlType') ?? '';
      final options = <DriverSettingOption>[];
      for (final option in _children(node, 'Option')) {
        final value = option.getAttribute('name');
        if (value == null) throw FormatException('드라이버 선택값 누락: $name');
        options.add(
          DriverSettingOption(
            value,
            _optionLabel(local, value, _property(option, 'DisplayName')),
          ),
        );
      }
      var value = current[local];
      if (value == null) throw FormatException('드라이버 현재값 누락: $name');
      if (control == 'MeasurementBox') {
        final match = RegExp(
          r'^(-?\d+(?:[.,]\d+)?)\s*mm$',
        ).firstMatch(value.trim());
        if (match == null) throw FormatException('지원하지 않는 드라이버 길이 단위: $value');
        value = match.group(1)!.replaceAll(',', '.');
      }
      double? bound(String key) {
        final raw = _property(
          node,
          control == 'MeasurementBox' ? 'String_$key' : key,
        );
        final number = double.tryParse(raw ?? '');
        // String_Multiple=1000 represents a 0.01 mm measurement step.
        return number == null
            ? null
            : number / (control == 'MeasurementBox' ? 100000 : 1);
      }

      fields.add(
        DriverSettingField(
          name: name,
          label: local == 'JobPostPrint'
              ? '인쇄 후 작업'
              : _property(node, 'DisplayName') ?? local,
          group: const {'JobMirrorEffect', 'JobNegativeEffect'}.contains(local)
              ? '페이지 설정'
              : local == 'JobDithering'
              ? '그래픽'
              : const {
                  'JobUsePrinterSpeedSettings',
                  'JobPrintSpeed',
                  'JobUsePrinterDarknessSettings',
                  'JobDarknessLevel',
                }.contains(local)
              ? '옵션'
              : '용지',
          control: control,
          value: value,
          options: options,
          minimum: bound('MinValue'),
          maximum: bound('MaxValue'),
          enableWhen: _property(node, 'EnableWhen'),
        ),
      );
    }
    if (fields.isEmpty) throw const FormatException('지원하는 드라이버 설정 항목이 없습니다.');
    final settings = PrinterDriverSettings._(
      AppDriverMode.fromChannel(result),
      capabilities,
      ticket,
      fields,
    );
    for (final field in fields) {
      settings.enabled(field, settings.values);
      if (field.isChoice &&
          !field.options.any((option) => option.value == field.value)) {
        throw FormatException('드라이버 현재 선택값을 찾을 수 없습니다: ${field.label}');
      }
    }
    return settings;
  }

  Map<String, String> get values => {
    for (final field in fields) field.name: field.value,
  };

  bool enabled(DriverSettingField field, Map<String, String> values) {
    final expression = field.enableWhen;
    if (expression == null || expression.isEmpty) return true;
    return expression.split('&&').every((part) {
      final match = RegExp(r'^\s*(\w+)\s*==\s*"([^"]+)"\s*$').firstMatch(part);
      if (match == null) {
        throw FormatException('지원하지 않는 드라이버 활성화 조건: $expression');
      }
      final key = match.group(1)!;
      final raw = values.entries.where(
        (entry) => _local(entry.key) == 'Job$key',
      );
      if (raw.isEmpty) throw FormatException('드라이버 활성화 조건 참조 누락: $key');
      final value = _local(raw.single.value);
      final expected = match.group(2)!;
      if (expected == 'false') return value == 'OptNo';
      if (expected == 'true') return value == 'OptYes';
      const aliases = {
        'Continuous': 'opt0',
        'LabelWithGaps': 'opt1',
        'LabelWithMarks': 'opt2',
        'Cut': 'opt1',
        'AfterInterval': 'opt0',
      };
      final target = aliases[expected];
      if (target == null) throw FormatException('지원하지 않는 드라이버 조건값: $expected');
      return value == target;
    });
  }

  XmlElement _ticketRoot() =>
      XmlElement(const XmlName.parts('PrintTicket', prefix: 'psf'), [
        XmlAttribute(const XmlName.namespace(name: 'psf'), _framework),
        XmlAttribute(const XmlName.namespace(name: 'psk'), _keywords),
        XmlAttribute(const XmlName.parts('version'), '1'),
        for (final attribute in capabilities.rootElement.attributes)
          if (attribute.name.prefix == 'xmlns' &&
              attribute.name.local != 'psf' &&
              attribute.name.local != 'psk')
            attribute.copy(),
      ]);

  String deltaTicket(Map<String, String> values) {
    final root = _ticketRoot();
    for (final field in fields) {
      final value = values[field.name];
      if (value == null) throw FormatException('드라이버 입력값 누락: ${field.label}');
      if (value == field.value) continue;
      final error = field.validate(value);
      if (error != null) throw FormatException(error);
      if (field.isChoice) {
        root.children.add(
          XmlElement(
            const XmlName.parts('Feature', prefix: 'psf'),
            [XmlAttribute(const XmlName.parts('name'), field.name)],
            [
              XmlElement(const XmlName.parts('Option', prefix: 'psf'), [
                XmlAttribute(const XmlName.parts('name'), value),
              ]),
            ],
          ),
        );
      } else {
        root.children.add(
          XmlElement(
            const XmlName.parts('ParameterInit', prefix: 'psf'),
            [XmlAttribute(const XmlName.parts('name'), field.name)],
            [
              XmlElement(const XmlName.parts('Value', prefix: 'psf'), [], [
                XmlText(
                  field.isMeasurement ? '${value.trim()} mm' : value.trim(),
                ),
              ]),
            ],
          ),
        );
      }
    }
    final speedFields = fields.where(
      (field) => _local(field.name) == 'JobPrintSpeed',
    );
    final darknessFields = fields.where(
      (field) => _local(field.name) == 'JobDarknessLevel',
    );
    if (speedFields.isNotEmpty || darknessFields.isNotEmpty) {
      final common = ticket.rootElement.childElements.where(
        (element) =>
            _local(element.getAttribute('name') ?? '') ==
            'JobCommonValueDefinitions',
      );
      if (common.length != 1) {
        throw const FormatException('Seagull 공통 출력 설정이 누락되었습니다.');
      }
      final definitions = common.single.copy();
      void setCommon(String name, String value) {
        final properties = definitions.descendantElements.where(
          (element) =>
              element.name.local == 'ScoredProperty' &&
              _local(element.getAttribute('name') ?? '') == name,
        );
        if (properties.length != 1) {
          throw FormatException('Seagull 공통 설정 누락: $name');
        }
        final node = _children(properties.single, 'Value').single;
        node.children
          ..clear()
          ..add(XmlText(value));
      }

      if (speedFields.isNotEmpty) {
        final raw = _local(
          values[speedFields.single.name]!,
        ).replaceFirst('opt', '');
        setCommon('Ptxcn_PrintSpeed', '${int.parse(raw) / 1000} mms');
      }
      if (darknessFields.isNotEmpty) {
        final field = darknessFields.single;
        final low = field.minimum!;
        final range = field.maximum! - low;
        final darkness = double.parse(values[field.name]!);
        // The driver truncates common percentages before converting to 0..19.
        final percent = ((darkness - low) * 100 / range).ceil();
        setCommon('Ptxcn_PrintDarkness', '$percent pct');
      }
      root.children.add(definitions);
    }
    return XmlDocument([root]).toXmlString();
  }
}

String _optionLabel(String field, String value, String? driverLabel) {
  final local = _local(value);
  if (local == 'OptYes') return '사용';
  if (local == 'OptNo') return '사용 안 함';
  if (field == 'JobPrintSpeed') {
    final speed = int.tryParse(local.replaceFirst('opt', ''));
    if (speed != null) return '${(speed / 1000).toStringAsFixed(2)} mm/초';
  }
  // Some Korean driver versions return corrupted option captions in their XML.
  const labels = <String, Map<String, String>>{
    'JobDithering': {
      'opt0': '없음',
      'opt1': '정렬',
      'opt2': '하프톤',
      'opt3': '드라이버 방식 3',
      'opt4': '오류 확산',
    },
    'JobPrintMethod': {
      'opt-1': '현재 프린터 설정 사용',
      'opt0': '열전사',
      'opt1': '직접 열감응',
    },
    'JobMediaType': {'opt0': '연속', 'opt1': '간격이 있는 레이블', 'opt2': '표식이 있는 레이블'},
    'JobPostPrint': {'opt0': '없음', 'opt1': '절단', 'opt2': '찢어 내기'},
    'JobOccurrence': {
      'opt0': '간격마다',
      'opt1': '각 레이블 후',
      'opt2': '작업 후',
      'opt3': '동일 사본 후',
    },
    'JobStopPositionMethod': {'opt0': '상대', 'opt1': '절대'},
  };
  return labels[field]?[local] ??
      (driverLabel?.isNotEmpty == true ? driverLabel! : local);
}

class PrinterDriverSettingsStore {
  static const _prefix = 'app_printer_driver_v1:';
  static String _key(String printer) =>
      '$_prefix${printer.trim().toLowerCase()}';

  static Future<AppDriverMode?> load(String printer) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(printer));
    if (raw == null) return null;
    final value = jsonDecode(raw);
    if (value is! Map<String, dynamic> ||
        value['name'] is! String ||
        value['version'] is! String ||
        value['mode'] is! String) {
      throw const FormatException('저장된 앱 전용 드라이버 설정이 손상되었습니다.');
    }
    return AppDriverMode(
      name: value['name'] as String,
      version: value['version'] as String,
      bytes: base64Decode(value['mode'] as String),
    );
  }

  static Future<void> save(String printer, AppDriverMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      _key(printer),
      jsonEncode({
        'name': mode.name,
        'version': mode.version,
        'mode': base64Encode(mode.bytes),
      }),
    )) {
      throw StateError('앱 전용 드라이버 설정을 저장하지 못했습니다.');
    }
  }
}

class PrinterDriverSettingsService {
  static const _channel = MethodChannel('label_manager/bitmap_print');

  static Future<PrinterDriverSettings?> read(
    String printer, {
    AppDriverMode? mode,
  }) async {
    final result = await _call('getAppPrinterSettings', printer, mode: mode);
    return result['supported'] == false
        ? null
        : PrinterDriverSettings.fromChannel(result);
  }

  static Future<PrinterDriverSettings> update(
    String printer,
    PrinterDriverSettings settings,
    Map<String, String> values,
  ) async {
    if (settings.fields.every((field) => values[field.name] == field.value)) {
      return settings;
    }
    final updated = PrinterDriverSettings.fromChannel(
      await _call(
        'updateAppPrinterSettings',
        printer,
        mode: settings.mode,
        extra: {'deltaTicket': settings.deltaTicket(values)},
      ),
    );
    for (final field in settings.fields) {
      final expected = values[field.name];
      final actual = updated.fields
          .singleWhere((value) => _local(value.name) == _local(field.name))
          .value;
      final accepted = field.isChoice
          ? _local(actual) == _local(expected!)
          : double.tryParse(actual) == double.tryParse(expected!);
      if (!accepted) {
        throw StateError(
          '${field.label}: 드라이버가 입력값을 적용하지 않았습니다.'
          ' 요청=$expected, 드라이버=$actual',
        );
      }
    }
    return updated;
  }

  static Future<PrinterDriverSettings?> editNative(
    String printer,
    PrinterDriverSettings settings,
  ) async {
    final result = await _call(
      'editAppPrinterSettings',
      printer,
      mode: settings.mode,
    );
    if (result['changed'] == false) return null;
    final edited = PrinterDriverSettings.fromChannel(result);
    final originalOrientation = settings.ticket.rootElement.childElements.where(
      (element) =>
          _local(element.getAttribute('name') ?? '') == 'PageOrientation',
    );
    final editedOrientation = edited.ticket.rootElement.childElements.where(
      (element) =>
          _local(element.getAttribute('name') ?? '') == 'PageOrientation',
    );
    if (originalOrientation.length != 1 || editedOrientation.length != 1) {
      throw const FormatException('드라이버 페이지 방향 정보를 읽을 수 없습니다.');
    }
    if (originalOrientation.single.toXmlString() ==
        editedOrientation.single.toXmlString()) {
      return edited;
    }
    final root = XmlDocument.parse(
      edited.deltaTicket(edited.values),
    ).rootElement.copy()..children.add(originalOrientation.single.copy());
    return PrinterDriverSettings.fromChannel(
      await _call(
        'updateAppPrinterSettings',
        printer,
        mode: edited.mode,
        extra: {
          'deltaTicket': XmlDocument([root]).toXmlString(),
        },
      ),
    );
  }

  static Future<Map<String, Object?>> _call(
    String method,
    String printer, {
    AppDriverMode? mode,
    Map<String, Object?> extra = const {},
  }) async {
    final result = await _channel.invokeMapMethod<String, Object?>(method, {
      'printerName': printer,
      ...?mode?.toChannelMap(),
      ...extra,
    });
    if (result == null || result['ok'] != true) {
      throw StateError('드라이버 설정 처리 실패: ${result?['error'] ?? '응답 없음'}');
    }
    return result;
  }
}
