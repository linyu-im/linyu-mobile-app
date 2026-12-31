import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:linyu/core/storage.dart';
import 'package:linyu/features/auth/connect.dart';
import 'package:linyu/ui/brand.dart';
import 'package:linyu/ui/typography.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Phosphor Icons',
    ], await rootBundle.loadString('assets/PHOSPHOR-LICENSE.txt'));
  });
  await launch(assets: Future.wait([_prepare(loadTypography), _prepare(_cacheMark)]));
}

Future<void> _prepare(Future<void> Function() load) async {
  try {
    await load();
  } on Object catch (error) {
    if (kDebugMode) debugPrint('Startup asset unavailable: ${error.runtimeType}');
  }
}

// Decode in parallel with fonts and local storage. The native launch screen
// can hand off to a matching first frame without waiting for the network.
Future<void> _cacheMark() async {
  final stream = LinyuMark.image.resolve(ImageConfiguration.empty);
  final ready = Completer<void>();
  final listener = ImageStreamListener((image, _) {
    image.dispose();
    ready.complete();
  }, onError: ready.completeError);
  stream.addListener(listener);
  try {
    await ready.future;
  } finally {
    stream.removeListener(listener);
  }
}

Future<void> launch({Future<void>? assets}) async {
  LocalStore? store;
  try {
    store = await LocalStore.open();
    await assets;
    runApp(AccountGate(store));
  } on Object catch (error) {
    await store?.close();
    if (kDebugMode) debugPrint('Startup failed: ${error.runtimeType}');
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('暂时无法读取本地数据，请检查存储空间。'),
                TextButton(onPressed: launch, child: const Text('重试')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
