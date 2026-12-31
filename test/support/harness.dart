import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linyu/app/application.dart';
import 'package:linyu/app/workspace.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/features/settings/storage_usage.dart';
import 'package:linyu/platform/album.dart';
import 'package:linyu/ui/typography.dart';

import 'fixtures.dart';

final captureKey = GlobalKey();
Future<ProviderContainer> start(
  WidgetTester t, {
  Size size = const Size(393, 852),
  Workspace? initial,
  LayoutSession? session,
  AlbumSource? album,
  StorageReader? storageReader,
  bool dark = false,
  double scale = 1,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  t.view.padding = const FakeViewPadding(top: 54, bottom: 34);
  t.view.viewPadding = const FakeViewPadding(top: 54, bottom: 34);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    t.view.reset();
    t.platformDispatcher.clearTextScaleFactorTestValue();
  });
  final api = session ?? LayoutSession();
  addTearDown(api.close);
  await t.runAsync(loadTypography);
  final seed = initial ?? await restore(api);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        if (album != null) albumProvider.overrideWithValue(album),
        if (storageReader != null) storageReaderProvider.overrideWithValue(storageReader),
        sessionProvider.overrideWithValue(api),
        initialProvider.overrideWithValue(seed.copyWith(dark: dark)),
      ],
      child: RepaintBoundary(key: captureKey, child: const LinyuApp()),
    ),
  );
  await settle(t);
  return ProviderScope.containerOf(t.element(find.byType(LinyuApp)), listen: false);
}

Future<void> settle(WidgetTester t) async {
  await t.pumpAndSettle(const Duration(milliseconds: 60));
  if (const bool.fromEnvironment('CAPTURE')) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 180)));
    await t.pumpAndSettle();
  }
}

Future<void> snap(WidgetTester t, String name) async {
  const out = String.fromEnvironment('CAPTURE_DIR');
  if (!const bool.fromEnvironment('CAPTURE') || out.isEmpty) return;
  await settle(t);
  await t.runAsync(() async {
    final render = captureKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$out/app-$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> tap(WidgetTester t, String text) async {
  final match = find.text(text).hitTestable();
  expect(match, findsWidgets, reason: text);
  await t.tap(match.first);
  await settle(t);
}

Future<void> icon(WidgetTester t, String text) async {
  await t.tap(find.bySemanticsLabel(text).hitTestable().first);
  await settle(t);
}

Future<void> back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await settle(t);
}
