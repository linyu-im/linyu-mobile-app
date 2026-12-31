import 'dart:async';

import 'package:flutter/services.dart';

/// Upper bound in physical pixels, before Android dispatches its first moving
/// inset. Only the endpoint crosses the channel. Flutter provides each frame.
final Stream<int> imeHeights = _observeIme();

// The engine and its platform channel live across route and activity changes.
final _heights = StreamController<int>.broadcast(sync: true);

Stream<int> _observeIme() {
  const MethodChannel('chat.linyu.mobile/ime').setMethodCallHandler((call) async {
    if (call.method == 'height' && call.arguments is int) {
      _heights.add(call.arguments as int);
    }
  });
  return _heights.stream;
}
