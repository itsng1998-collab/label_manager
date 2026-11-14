import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_manager/printing/printer_profiles.dart';
import 'package:label_manager/printing/raw_printer_win32.dart';
import 'package:label_manager/printing/windows_bitmap_printer.dart';
import 'package:label_manager/printing/printer_driver_settings.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('label_manager/bitmap_print');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory captureDirectory;
  final driverBytes = Uint8List.fromList([94, 67, 49, 13, 69, 13]);
  var rawCalls = 0;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    captureDirectory = await Directory.systemTemp.createTemp('bitmap_request_');
    WindowsBitmapPrinter.debugCaptureDirectory = captureDirectory;
    rawCalls = 0;
    WindowsBitmapPrinter.rawSender = (printer, bytes) async {
      rawCalls++;
      expect(printer.name, 'Godex G500');
      expect(bytes, driverBytes);
      return RawPrinterWriteResult(jobId: 1,
          requestedBytes: bytes.length, writtenBytes: bytes.length);
    };
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    WindowsBitmapPrinter.debugCaptureDirectory = null;
    WindowsBitmapPrinter.rawSender = RawPrinterWin32.sendRaw;
    await captureDirectory.delete(recursive: true);
  });

  Future<WindowsBitmapPrintResult> printSample({
    LegacyPrinterType type = LegacyPrinterType.godex,
    int copies = 1,
  }) => WindowsBitmapPrinter.print(
    printer: const Printer(url: 'test', name: 'Godex G500'),
    portName: 'USB001',
    documentName: 'file-capture-contract',
    bgraBytes: Uint8List.fromList([255, 255, 255, 255]),
    sourceWidth: 1,
    sourceHeight: 1,
    pageWidthMm: 80,
    pageHeightMm: 60,
    copies: copies,
    widthAppendMm: 0,
    legacyPrinterType: type,
  );

  test('saved app mode is attached to GoDEX jobs without changing print geometry', () async {
    final mode = AppDriverMode(name: 'Godex G500', version: '12.8',
        bytes: Uint8List.fromList([1, 2, 3]));
    await PrinterDriverSettingsStore.save('Godex G500', mode);
    messenger.setMockMethodCallHandler(channel, (call) async {
      final arguments = call.arguments as Map;
      expect(arguments['appDriverMode'], mode.bytes);
      expect(arguments['appDriverVersion'], '12.8');
      expect(arguments['pageWidthMm'], 80);
      expect(arguments['pageHeightMm'], 60);
      return {'ok': true, 'prnBytes': driverBytes};
    });
    await printSample();
    expect(rawCalls, 1);
  }, skip: !Platform.isWindows);

  for (final changed in [true, false]) {
    test('driver preferences confirmation changed=$changed', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'showPrinterPreferences');
        expect(call.arguments, {'printerName': 'Godex G500'});
        return {'ok': true, 'changed': changed};
      });
      expect(await WindowsBitmapPrinter.showPrinterPreferences('Godex G500'), changed);
      expect(rawCalls, 0);
    }, skip: !Platform.isWindows);
  }

  test('driver preferences propagates save failure without printing', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => {
      'ok': false,
      'error': 'Save user printer preferences failed: 5',
    });
    await expectLater(
      WindowsBitmapPrinter.showPrinterPreferences('Godex G500'),
      throwsA(isA<StateError>()),
    );
    expect(rawCalls, 0);
  }, skip: !Platform.isWindows);

  test('file-only capture cannot become an accepted print', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'renderBitmapToPrn');
      return <String, Object>{
        'ok': false,
        'diagnostics': 'debugFileCaptured=true physicalPrintSubmitted=false',
        'error': 'Debug print file captured; no physical print was submitted.',
      };
    });
    await expectLater(
      printSample(),
      throwsA(isA<StateError>().having(
        (error) => error.message,
        'message',
        contains('debugFileCaptured=true'),
      )),
    );
    expect(rawCalls, 0);
  }, skip: !Platform.isWindows);

  test('GoDEX submits driver PRN unchanged and only then accepts print', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => <String, Object>{
      'ok': true,
      'diagnostics': 'normal-driver-output',
      'prnBytes': driverBytes,
    });
    final result = await printSample();
    expect(result.accepted, isTrue);
    expect(result.diagnostics, contains('driverTransport=generatedPrnRaw'));
    expect(rawCalls, 1);
    final files = await captureDirectory.list().where((entry) => entry.path.endsWith('.prn')).toList();
    expect(files, hasLength(1));
    expect(await File(files.single.path).readAsBytes(), driverBytes);
  }, skip: !Platform.isWindows);

  for (final type in [
    LegacyPrinterType.godex,
    LegacyPrinterType.bixolon,
    LegacyPrinterType.other,
  ]) {
    test('three copies use one driver request for ${type.name}', () async {
      var channelCalls = 0;
      final threeCopyPrn = Uint8List.fromList([94, 80, 51, 13, 69, 13]);
      WindowsBitmapPrinter.rawSender = (printer, bytes) async {
        rawCalls++;
        expect(bytes, threeCopyPrn);
        return RawPrinterWriteResult(
          jobId: 1,
          requestedBytes: bytes.length,
          writtenBytes: bytes.length,
        );
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        channelCalls++;
        expect(
          call.method,
          type == LegacyPrinterType.godex ? 'renderBitmapToPrn' : 'printBitmap',
        );
        final arguments = call.arguments as Map;
        expect(arguments['copies'], 3);
        expect(arguments['legacyPrinterType'], type.name);
        return <String, Object>{
          'ok': true,
          'diagnostics': 'three-copy-request',
          if (type == LegacyPrinterType.godex) 'prnBytes': threeCopyPrn,
        };
      });
      final result = await printSample(type: type, copies: 3);
      expect(result.accepted, isTrue);
      expect(channelCalls, 1);
      expect(rawCalls, type == LegacyPrinterType.godex ? 1 : 0);
    }, skip: !Platform.isWindows);
  }

  test('capture preserves the exact channel request before dispatch', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      final files = await captureDirectory.list().where((entry) => entry is File).toList();
      expect(files, hasLength(1));
      final bytes = await File(files.single.path).readAsBytes();
      final capture = const StandardMessageCodec().decodeMessage(
        ByteData.sublistView(bytes),
      ) as Map;
      expect(capture['schemaVersion'], 1);
      expect(capture['arguments'], call.arguments);
      expect((capture['arguments'] as Map)['bgra'], isA<Uint8List>());
      return <String, Object>{'ok': true, 'diagnostics': 'captured', 'prnBytes': driverBytes};
    });
    await printSample();
  }, skip: !Platform.isWindows);

  test('replay preserves binary and nested descriptors and uses file-only method', () async {
    final arguments = <String, Object?>{
      'bgra': Uint8List.fromList([0, 255, 128, 255]),
      'sourceWidth': 1,
      'sourceHeight': 1,
      'copies': 1,
      'textDescriptors': [
        {'text': '역상\n둘째줄', 'bold': true, 'left': 15, 'color': 0xffffff},
      ],
      'borderDescriptors': [
        {'thicknessDots': 1, 'horizontal': true},
      ],
    };
    final data = const StandardMessageCodec().encodeMessage({
      'schemaVersion': 1, 'arguments': arguments,
    })!;
    final file = File('${captureDirectory.path}/replay.bin');
    await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'replayBitmapToFile');
      expect(call.arguments, arguments);
      return <String, Object>{
        'ok': false,
        'diagnostics': 'debugFileCaptured=true physicalPrintSubmitted=false',
      };
    });
    expect(await WindowsBitmapPrinter.replayDebugRequest(file),
        contains('physicalPrintSubmitted=false'));
    messenger.setMockMethodCallHandler(channel, (_) async => <String, Object>{
      'ok': true, 'diagnostics': 'normal-driver-output',
    });
    await expectLater(WindowsBitmapPrinter.replayDebugRequest(file), throwsStateError);
  }, skip: !Platform.isWindows);

  test('unsupported capture never invokes the print channel', () async {
    var invoked = false;
    messenger.setMockMethodCallHandler(channel, (_) async {
      invoked = true;
      return null;
    });
    final data = const StandardMessageCodec().encodeMessage({'schemaVersion': 2})!;
    final file = File('${captureDirectory.path}/unsupported.bin');
    await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    await expectLater(WindowsBitmapPrinter.replayDebugRequest(file), throwsFormatException);
    expect(invoked, isFalse);
  }, skip: !Platform.isWindows);

  test('capture filesystem failure does not change native print result', () async {
    final blocker = File('${captureDirectory.path}/not_a_directory');
    await blocker.writeAsString('test');
    WindowsBitmapPrinter.debugCaptureDirectory = Directory(blocker.path);
    messenger.setMockMethodCallHandler(channel, (_) async => <String, Object>{
      'ok': true, 'diagnostics': 'normal-driver-output',
      'prnBytes': driverBytes,
    });
    expect((await printSample()).accepted, isTrue);
  }, skip: !Platform.isWindows);

  test('missing PRN and RAW failure never become accepted prints', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => <String, Object>{
      'ok': true, 'diagnostics': 'rendered',
    });
    await expectLater(printSample(), throwsStateError);
    expect(rawCalls, 0);
    messenger.setMockMethodCallHandler(channel, (_) async => <String, Object>{
      'ok': true, 'diagnostics': 'rendered', 'prnBytes': driverBytes,
    });
    WindowsBitmapPrinter.rawSender = (printer, bytes) async => throw StateError('write failed');
    await expectLater(printSample(), throwsStateError);
    WindowsBitmapPrinter.rawSender = (_, bytes) async => RawPrinterWriteResult(
      jobId: 2, requestedBytes: bytes.length, writtenBytes: bytes.length - 1,
    );
    await expectLater(printSample(), throwsStateError);
  }, skip: !Platform.isWindows);

  for (final type in LegacyPrinterType.values) {
    if (type == LegacyPrinterType.godex) continue;
    test('${type.name} retains direct GDI submission', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'printBitmap');
        expect((call.arguments as Map)['legacyPrinterType'], type.name);
        return <String, Object>{'ok': true, 'diagnostics': 'direct'};
      });
      expect((await printSample(type: type)).accepted, isTrue);
      expect(rawCalls, 0);
    }, skip: !Platform.isWindows);
  }
}
