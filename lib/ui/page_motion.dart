import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Run nonessential work once the route has actually slid into place. A
/// cancelled push must not kick off another refresh on the way back out.
void afterPageEntrance(BuildContext context, VoidCallback action) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    final route = ModalRoute.of(context);
    final animation = route?.animation;
    if (animation == null || animation.isCompleted) {
      if (route?.isActive ?? true) action();
      return;
    }
    void onStatus(AnimationStatus status) {
      if (status != AnimationStatus.completed && status != AnimationStatus.dismissed) return;
      animation.removeStatusListener(onStatus);
      if (status == AnimationStatus.completed && context.mounted && route!.isActive) action();
    }

    animation.addStatusListener(onStatus);
  });
}

/// Both routes use the same progress. The departing page stays opaque until
/// its trailing edge is off screen, including during Android predictive back.
class HorizontalPageTransitions extends PageTransitionsBuilder {
  const HorizontalPageTransitions({this.reducedMotion = false});
  final bool reducedMotion;

  @override
  Duration get transitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 270);
  @override
  Duration get reverseTransitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 160);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _BackGesture(
    route: route,
    child: ValueListenableBuilder<bool>(
      valueListenable: Navigator.of(context).userGestureInProgressNotifier,
      child: child,
      builder: (context, dragging, child) => PageSlide(
        entering: animation,
        covering: secondaryAnimation,
        linear: dragging,
        reducedMotion: reducedMotion,
        child: child!,
      ),
    ),
  );
}

class PageSlide extends StatefulWidget {
  const PageSlide({
    super.key,
    required this.entering,
    required this.covering,
    required this.child,
    this.linear = false,
    this.reducedMotion = false,
  });

  final Animation<double> entering;
  final Animation<double> covering;
  final Widget child;
  final bool linear;
  final bool reducedMotion;

  @override
  State<PageSlide> createState() => _PageSlideState();
}

class _PageSlideState extends State<PageSlide> {
  // Back runs from 1 to 0. Start moving immediately, then settle gently.
  // Keep these curves alive so an interrupted push reverses on its own path.
  static CurvedAnimation _motion(Animation<double> parent) => CurvedAnimation(
    parent: parent,
    curve: const Cubic(.30, .10, .42, 1),
    reverseCurve: const Cubic(.44, .02, .72, .54),
  );

  late CurvedAnimation _entering = _motion(widget.entering);
  late CurvedAnimation _covering = _motion(widget.covering);

  @override
  void didUpdateWidget(PageSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entering != widget.entering) {
      _entering.dispose();
      _entering = _motion(widget.entering);
    }
    if (oldWidget.covering != widget.covering) {
      _covering.dispose();
      _covering = _motion(widget.covering);
    }
  }

  @override
  void dispose() {
    _entering.dispose();
    _covering.dispose();
    super.dispose();
  }

  static final _slide = Tween(begin: const Offset(1, 0), end: Offset.zero);
  static final _parallax = Tween(begin: Offset.zero, end: const Offset(-.20, 0));
  static final _shade = DecorationTween(
    begin: const BoxDecoration(color: Color(0x00081220)),
    end: const BoxDecoration(color: Color(0x19081220)),
  );

  @override
  Widget build(BuildContext context) {
    final primary = widget.reducedMotion
        ? kAlwaysCompleteAnimation
        : widget.linear
        ? widget.entering
        : _entering;
    final secondary = widget.reducedMotion
        ? kAlwaysDismissedAnimation
        : widget.linear
        ? widget.covering
        : _covering;
    return SlideTransition(
      position: primary.drive(_slide),
      child: SlideTransition(
        position: secondary.drive(_parallax),
        child: DecoratedBoxTransition(
          decoration: secondary.drive(_shade),
          position: DecorationPosition.foreground,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).scaffoldBackgroundColor,
              boxShadow: const [
                BoxShadow(color: Color(0x18000F20), blurRadius: 12, offset: Offset(-2, 0)),
              ],
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _BackGesture extends StatefulWidget {
  const _BackGesture({required this.route, required this.child});
  final PageRoute<dynamic> route;
  final Widget child;

  @override
  State<_BackGesture> createState() => _BackGestureState();
}

class _BackGestureState extends State<_BackGesture> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    final route = widget.route;
    if (event.isButtonEvent ||
        MediaQuery.disableAnimationsOf(context) ||
        !route.isCurrent ||
        !route.popGestureEnabled ||
        route.popGestureInProgress ||
        !(route.secondaryAnimation?.isDismissed ?? true)) {
      return false;
    }
    route.handleStartBackGesture(progress: 1 - event.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    widget.route.handleUpdateBackGestureProgress(progress: 1 - event.progress);
  }

  @override
  void handleCancelBackGesture() => widget.route.handleCancelBackGesture();

  @override
  void handleCommitBackGesture() {
    final route = widget.route;
    final navigator = route.navigator;
    if (!route.isCurrent ||
        navigator == null ||
        route.popDisposition == RoutePopDisposition.doNotPop) {
      route.handleCancelBackGesture();
      return;
    }
    // The SDK's default commit restarts its fade from the upper bound. A
    // horizontal slide must instead continue from the last finger position.
    navigator.pop();
    unawaited(
      route.completed.then<void>((_) {
        if (navigator.mounted) navigator.didStopUserGesture();
      }),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
