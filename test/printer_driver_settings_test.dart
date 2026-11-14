import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_manager/features/label_print/domain/label_print.dart';
import 'package:label_manager/features/label_print/presentation/label_print_settings_dialog.dart';
import 'package:label_manager/printing/printer_driver_settings.dart';
import 'package:label_manager/widgets/printer_driver_settings_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

const _f =
    'http://schemas.microsoft.com/windows/2003/08/printing/printschemaframework';
const _g =
    'http://schemas.seagullscientific.com/print/seagull/driver/printer/gdx';
const _b = 'http://schemas.seagullscientific.com/print/seagull/driver/base';
const _header =
    'xmlns:psf="$_f" xmlns:g="$_g" xmlns:b="$_b" '
    'xmlns:psk="http://schemas.microsoft.com/windows/2003/08/printing/printschemakeywords"';

String _property(String name, String value) =>
    '<psf:Property name="g:$name"><psf:Value>$value</psf:Value></psf:Property>';

String _choice(
  String name,
  String label,
  List<String> options, {
  String? condition,
}) =>
    '<psf:Feature name="g:$name">${_property('DisplayName', label)}'
    '${_property('ControlType', 'DropList')}'
    '${condition == null ? '' : _property('EnableWhen', condition)}'
    '${options.map((value) => '<psf:Option name="g:$value"/>').join()}'
    '</psf:Feature>';

String _number(
  String name,
  String label, {
  bool measurement = false,
  String min = '0',
  String max = '19',
  String? condition,
}) =>
    '<psf:ParameterDef name="g:$name">${_property('DisplayName', label)}'
    '${_property('ControlType', measurement ? 'MeasurementBox' : 'IntRange')}'
    '${_property(measurement ? 'String_MinValue' : 'MinValue', min)}'
    '${_property(measurement ? 'String_MaxValue' : 'MaxValue', max)}'
    '${condition == null ? '' : _property('EnableWhen', condition)}'
    '</psf:ParameterDef>';

Map<String, Object?> _response({
  int darkness = 8,
  int speed = 127000,
  String orientation = 'Portrait',
}) => {
  'ok': true,
  'supported': true,
  'appDriverName': 'Godex G500',
  'appDriverVersion': '12.8',
  'appDriverMode': Uint8List.fromList([1, 2, darkness]),
  'capabilities':
      '<psf:PrintCapabilities $_header>'
      '${_choice('JobUsePrinterSpeedSettings', '현재 프린터 속도 설정 사용', ['OptYes', 'OptNo'])}'
      '${_choice('JobPrintSpeed', '인쇄 속도', ['opt50800', 'opt127000'], condition: 'UsePrinterSpeedSettings == "false"')}'
      '${_choice('JobUsePrinterDarknessSettings', '현재 프린터 어두움 설정 사용', ['OptYes', 'OptNo'])}'
      '${_number('JobDarknessLevel', '어두움', condition: 'UsePrinterDarknessSettings == "false"')}'
      '${_number('JobStartPosition', '전방 길이', measurement: true, min: '-1251231', max: '1251231')}'
      '</psf:PrintCapabilities>',
  'ticket':
      '<psf:PrintTicket $_header>'
      '<psf:Feature name="psk:PageOrientation"><psf:Option name="psk:$orientation"/></psf:Feature>'
      '<psf:Feature name="g:JobUsePrinterSpeedSettings"><psf:Option name="g:OptNo"/></psf:Feature>'
      '<psf:Feature name="g:JobPrintSpeed"><psf:Option name="g:opt$speed"/></psf:Feature>'
      '<psf:Feature name="g:JobUsePrinterDarknessSettings"><psf:Option name="g:OptNo"/></psf:Feature>'
      '<psf:ParameterInit name="g:JobDarknessLevel"><psf:Value>$darkness</psf:Value></psf:ParameterInit>'
      '<psf:ParameterInit name="g:JobStartPosition"><psf:Value>0.00 mm</psf:Value></psf:ParameterInit>'
      '<psf:Feature name="b:JobCommonValueDefinitions"><psf:Option name="b:strSeagullDriver">'
      '<psf:ScoredProperty name="b:Ptxcn_PrintSpeed"><psf:Value>127 mms</psf:Value></psf:ScoredProperty>'
      '<psf:ScoredProperty name="b:Ptxcn_PrintDarkness"><psf:Value>42 pct</psf:Value></psf:ScoredProperty>'
      '</psf:Option></psf:Feature></psf:PrintTicket>',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('label_manager/bitmap_print');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'editAppPrinterSettings') {
        return {'ok': true, 'changed': false};
      }
      return _response();
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  const nativeCapture = String.fromEnvironment('G500_DRIVER_CAPTURE');
  testWidgets('actual G500 capabilities populate all four tabs', (
    tester,
  ) async {
    final bytes = File(nativeCapture).readAsBytesSync();
    final decoded =
        const StandardMessageCodec().decodeMessage(ByteData.sublistView(bytes))
            as Map;
    final data = Map<String, Object?>.from(decoded);
    final settings = PrinterDriverSettings.fromChannel(data);
    expect(settings.fields, hasLength(20));
    for (final field in settings.fields) {
      expect(field.validate(field.value), isNull, reason: field.name);
    }
    messenger.setMockMethodCallHandler(channel, (_) async => data);
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPrinterDriverSettingsDialog(
              context: context,
              printerName: 'G500 actual',
              orientation: 'horizontal',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (final label in ['페이지 설정', '그래픽', '용지', '옵션']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(find.text('인쇄 속도'), findsOneWidget);
    expect(find.text('어두움'), findsOneWidget);
  }, skip: nativeCapture.isEmpty);

  test(
    'native editor page orientation is restored to the application-owned baseline',
    () async {
      final initial = PrinterDriverSettings.fromChannel(_response());
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'editAppPrinterSettings') {
          return {
            ..._response(orientation: 'ReverseLandscape'),
            'changed': true,
          };
        }
        final arguments = call.arguments as Map;
        expect(arguments['deltaTicket'], contains('psk:Portrait'));
        expect(arguments['deltaTicket'], isNot(contains('ReverseLandscape')));
        return _response();
      });
      final restored = await PrinterDriverSettingsService.editNative(
        'G500',
        initial,
      );
      expect(restored!.ticket.toXmlString(), contains('psk:Portrait'));
      expect(calls, ['editAppPrinterSettings', 'updateAppPrinterSettings']);
    },
  );

  test(
    'pretty-printed driver XML preserves measurement types and current values',
    () {
      final response = _response();
      for (final key in ['capabilities', 'ticket']) {
        response[key] = (response[key] as String)
            .replaceAll('<psf:Value>', '<psf:Value>\n  ')
            .replaceAll('</psf:Value>', '  \n</psf:Value>');
      }
      final settings = PrinterDriverSettings.fromChannel(response);
      final start = settings.fields.singleWhere(
        (field) => field.name == 'g:JobStartPosition',
      );
      expect(start.isMeasurement, isTrue);
      expect(start.value, '0.00');
      expect(start.minimum, -12.51231);
      expect(
        settings.fields.every((field) => field.validate(field.value) == null),
        isTrue,
      );
    },
  );

  test('capabilities drive measurement limits and dependent controls', () {
    final settings = PrinterDriverSettings.fromChannel(_response());
    final start = settings.fields.singleWhere(
      (field) => field.name == 'g:JobStartPosition',
    );
    expect(start.minimum, -12.51231);
    expect(start.maximum, 12.51231);
    expect(start.validate('12.52'), isNotNull);
    expect(start.validate('NaN'), isNotNull);
    final darkness = settings.fields.singleWhere(
      (field) => field.name == 'g:JobDarknessLevel',
    );
    expect(darkness.validate('1.5'), isNotNull);
    expect(darkness.validate('20'), isNotNull);
    expect(settings.enabled(darkness, settings.values), isTrue);
    expect(
      settings.enabled(darkness, {
        ...settings.values,
        'g:JobUsePrinterDarknessSettings': 'g:OptYes',
      }),
      isFalse,
    );
  });

  test('speed and darkness delta includes authoritative common values', () {
    final settings = PrinterDriverSettings.fromChannel(_response());
    final delta = XmlDocument.parse(
      settings.deltaTicket({
        ...settings.values,
        'g:JobPrintSpeed': 'g:opt50800',
        'g:JobDarknessLevel': '12',
      }),
    );
    expect(delta.toXmlString(), contains('50.8 mms'));
    expect(delta.toXmlString(), contains('64 pct'));
    expect(delta.toXmlString(), isNot(contains('PageOrientation')));
    expect(delta.toXmlString(), isNot(contains('PageMediaSize')));
    expect(
      () => settings.deltaTicket({
        ...settings.values,
        'g:JobDarknessLevel': '99',
      }),
      throwsFormatException,
    );
  });

  test(
    'unrelated edits retain current speed and exact darkness in common definitions',
    () {
      final settings = PrinterDriverSettings.fromChannel(_response());
      final delta = settings.deltaTicket({
        ...settings.values,
        'g:JobStartPosition': '1.25',
      });
      expect(delta, contains('127.0 mms'));
      expect(delta, contains('43 pct'));
      expect(delta, contains('1.25 mm'));
    },
  );

  test('driver refusing a value cannot produce success-shaped save', () async {
    final settings = PrinterDriverSettings.fromChannel(_response());
    await expectLater(
      PrinterDriverSettingsService.update('G500', settings, {
        ...settings.values,
        'g:JobDarknessLevel': '12',
      }),
      throwsStateError,
    );
    expect(await PrinterDriverSettingsStore.load('G500'), isNull);
  });

  test(
    'opaque app settings persist per queue without other preferences changes',
    () async {
      final mode = AppDriverMode.fromChannel(_response());
      await PrinterDriverSettingsStore.save(' Renamed G500 Queue ', mode);
      final restored = await PrinterDriverSettingsStore.load(
        'renamed g500 queue',
      );
      expect(restored!.bytes, mode.bytes);
      expect(restored.version, mode.version);
      expect(await PrinterDriverSettingsStore.load('Other G500'), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), {'app_printer_driver_v1:renamed g500 queue'});
    },
  );

  testWidgets(
    'native liner cancellation preserves draft and does not save defaults',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPrinterDriverSettingsDialog(
                context: context,
                printerName: 'G500 alias',
                orientation: 'vertical',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('출력 방향: 세로'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('driver-native-liner')));
      await tester.pumpAndSettle();
      expect(calls, ['getAppPrinterSettings', 'editAppPrinterSettings']);
      expect(await PrinterDriverSettingsStore.load('G500 alias'), isNull);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('app-printer-driver-settings')),
        findsNothing,
      );
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'edited darkness is validated by driver before returning an unsaved draft',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      AppDriverMode? selected;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'updateAppPrinterSettings') {
          final arguments = call.arguments as Map;
          expect(arguments['deltaTicket'], contains('64 pct'));
          return _response(darkness: 12);
        }
        return _response();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await showPrinterDriverSettingsDialog(
                  context: context,
                  printerName: 'G500 alias',
                  orientation: 'horizontal',
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('옵션'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('driver-g:JobDarknessLevel')),
        '12',
      );
      await tester.tap(find.byKey(const ValueKey('driver-settings-apply')));
      await tester.pumpAndSettle();
      expect(selected!.bytes.last, 12);
      expect(calls, ['getAppPrinterSettings', 'updateAppPrinterSettings']);
      expect(await PrinterDriverSettingsStore.load('G500 alias'), isNull);
    },
    skip: !Platform.isWindows,
  );

  for (final apply in [false, true]) {
    testWidgets('outer apply=$apply controls app settings persistence', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1100, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLabelPrintSettingsDialog(
                context: context,
                showPdfSingleFileOption: false,
                initial: const LabelPrintSettingsSnapshot(
                  printerName: 'G500 alias',
                  leftMarginMm: 0,
                  rightMarginMm: 0,
                  topMarginMm: 0,
                  leftPushMm: 0,
                  topPushMm: 0,
                  lineSpacingPercent: 100,
                  extraAreaMm: 0,
                  orientation: LabelPrintOrientation.horizontal,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('label-print-driver-settings')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('driver-settings-apply')));
      await tester.pumpAndSettle();
      expect(await PrinterDriverSettingsStore.load('G500 alias'), isNull);
      await tester.tap(find.text(apply ? '적용' : '취소'));
      await tester.pumpAndSettle();
      expect(
        await PrinterDriverSettingsStore.load('G500 alias'),
        apply ? isNotNull : isNull,
      );
      expect(calls, ['getAppPrinterSettings']);
    }, skip: !Platform.isWindows);
  }
}
