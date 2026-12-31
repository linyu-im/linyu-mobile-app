import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Keep the hue, not a second copy of the portrait. NetworkImage keys include
/// the avatar revision and share Flutter's decoded cache with the avatar view.
class CoverTones {
  CoverTones({this.sample = _sample, this.capacity = 48}) : assert(capacity > 0);

  final Future<Color?> Function(ImageProvider<Object>) sample;
  final int capacity;
  final _colors = <ImageProvider<Object>, Color>{};
  final _pending = <ImageProvider<Object>, Future<Color?>>{};

  Color? lookup(ImageProvider<Object> image) {
    final color = _colors.remove(image);
    if (color != null) _colors[image] = color;
    return color;
  }

  Future<Color?> resolve(ImageProvider<Object> image) {
    final color = lookup(image);
    if (color != null) return Future.value(color);
    return _pending.putIfAbsent(image, () => _load(image));
  }

  Future<Color?> _load(ImageProvider<Object> image) async {
    try {
      final color = await Future.sync(() => sample(image));
      if (color != null) {
        if (_colors.length >= capacity) _colors.remove(_colors.keys.first);
        _colors[image] = color;
      }
      return color;
    } on Object {
      // The avatar may become available after a network retry.
      return null;
    } finally {
      unawaited(_pending.remove(image));
    }
  }

  static Future<Color?> _sample(ImageProvider<Object> provider) async {
    final stream = provider.resolve(ImageConfiguration.empty);
    final first = Completer<ImageInfo>();
    final listener = ImageStreamListener(
      (info, _) {
        if (first.isCompleted) {
          info.dispose();
        } else {
          first.complete(info);
        }
      },
      onError: (error, stack) {
        if (!first.isCompleted) first.completeError(error, stack);
      },
    );
    stream.addListener(listener);
    final ImageInfo info;
    try {
      info = await first.future;
    } finally {
      stream.removeListener(listener);
    }

    const side = 24.0;
    final recorder = ui.PictureRecorder();
    paintImage(
      canvas: Canvas(recorder),
      rect: const Rect.fromLTWH(0, 0, side, side),
      image: info.image,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.low,
    );
    final picture = recorder.endRecording();
    final ui.Image small;
    try {
      small = await picture.toImage(side.toInt(), side.toInt());
    } finally {
      picture.dispose();
      info.dispose();
    }
    try {
      final pixels = await small.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      if (pixels == null) return null;
      // Only hue is used by the gradient. Weight common hues by chroma so a
      // grey or white backdrop doesn't drown out the subject.
      final scores = List.filled(24, 0.0);
      final hues = List.filled(24, 0.0);
      for (var i = 0; i < pixels.lengthInBytes; i += 4) {
        if (pixels.getUint8(i + 3) < 128) continue;
        final color = HSLColor.fromColor(
          Color.fromARGB(255, pixels.getUint8(i), pixels.getUint8(i + 1), pixels.getUint8(i + 2)),
        );
        final chroma = color.saturation * (1 - (2 * color.lightness - 1).abs());
        final bin = color.hue ~/ 15 % 24;
        scores[bin] += chroma;
        hues[bin] += chroma * color.hue;
      }
      final peak = scores.reduce((a, b) => a > b ? a : b);
      if (peak == 0) return Colors.blueGrey;
      return HSLColor.fromAHSL(1, hues[scores.indexOf(peak)] / peak, .5, .5).toColor();
    } finally {
      small.dispose();
    }
  }
}
