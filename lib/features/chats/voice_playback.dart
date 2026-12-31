import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:linyu/core/models.dart';
import 'package:linyu/ui/components.dart';

/// One active clip per chat or preview, stopped when that surface is closed.
mixin VoicePlayback<T extends StatefulWidget> on State<T> {
  int? playing;
  int _playRequest = 0;
  AudioPlayer? _player;
  Stream<double>? playProgress;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onInactive: _stopIfPlaying);
  }

  void _stopIfPlaying() {
    if (playing != null) unawaited(stopPlayback());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) _stopIfPlaying();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _playRequest++;
    unawaited(_player?.dispose());
    super.dispose();
  }

  Future<void> stopPlayback() async {
    _playRequest++;
    if (playing != null) setState(() => playing = null);
    try {
      await _player?.stop();
    } on Exception catch (error) {
      debugPrint('Failed to stop voice playback: $error');
    }
  }

  Future<void> play(Message m) async {
    final path = m.voicePath;
    if (path == null || path.isEmpty) {
      context.toast('暂无音频');
      return;
    }
    final pause = playing == m.id;
    final request = ++_playRequest;
    try {
      final sound = _player ??= AudioPlayer();
      setState(() {
        playing = pause ? null : m.id;
        playProgress = pause
            ? null
            : sound.positionStream.map((position) {
                final length = sound.duration?.inMilliseconds ?? (m.voice ?? 0) * 1000;
                return length == 0
                    ? 0.0
                    : (position.inMilliseconds / length).clamp(0.0, 1.0).toDouble();
              });
      });
      await sound.stop();
      if (pause || !mounted || request != _playRequest) return;
      if (path.startsWith('http')) {
        await sound.setUrl(path);
      } else {
        await sound.setFilePath(path);
      }
      if (mounted && request == _playRequest) await sound.play();
    } on Exception {
      if (mounted && request == _playRequest) context.toast('语音播放失败');
    } finally {
      if (mounted && request == _playRequest && playing != null) setState(() => playing = null);
    }
  }
}
