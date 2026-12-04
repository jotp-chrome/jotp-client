import 'dart:async';
import 'dart:ui';

// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AppleSurface extends StatefulWidget {
  const AppleSurface({super.key, required this.desktop, required this.child});

  final bool desktop;
  final Widget child;

  @override
  State<AppleSurface> createState() => _AppleSurfaceState();
}

class _AppleSurfaceState extends State<AppleSurface> {
  late final _channel = MethodChannel(
    widget.desktop ? 'jotp/macos' : 'jotp/iphone',
  );
  bool _hasNativeToolbar = false;
  bool? _regularWidth;
  List<DisplayFeature> _divisions = const [];
  Map<String, bool>? _toolbar;
  ValueChanged<String>? _onAction;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'layoutChanged') {
        _readGeometry(call.arguments);
      } else if (call.method == 'action' && call.arguments is String) {
        _onAction?.call(call.arguments as String);
      }
    });
    unawaited(_readInitialGeometry());
  }

  Future<void> _readInitialGeometry() async {
    try {
      _readGeometry(await _channel.invokeMethod<Object?>('layout'));
    } on MissingPluginException {
      // Widget tests and embedders use the Cupertino toolbar.
    }
  }

  void _readGeometry(Object? raw) {
    if (!mounted || raw is! Map) return;
    final divisions = <DisplayFeature>[];
    for (final value in (raw['divisions'] as List? ?? const [])) {
      if (value is! List || value.length != 4 || value.any((x) => x is! num)) {
        continue;
      }
      divisions.add(
        DisplayFeature(
          bounds: Rect.fromLTRB(
            (value[0] as num).toDouble(),
            (value[1] as num).toDouble(),
            (value[2] as num).toDouble(),
            (value[3] as num).toDouble(),
          ),
          type: DisplayFeatureType.fold,
          state: DisplayFeatureState.postureHalfOpened,
        ),
      );
    }
    final regular = raw['regularWidth'] as bool?;
    if (_hasNativeToolbar &&
        regular == _regularWidth &&
        listEquals(divisions, _divisions)) {
      return;
    }
    setState(() {
      _hasNativeToolbar = true;
      _regularWidth = regular;
      _divisions = divisions;
    });
  }

  void configureToolbar(
    Map<String, bool> toolbar,
    ValueChanged<String> action,
  ) {
    _onAction = action;
    if (!_hasNativeToolbar || mapEquals(_toolbar, toolbar)) return;
    _toolbar = toolbar;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(_toolbar, toolbar)) {
        unawaited(_channel.invokeMethod<void>('toolbar', toolbar));
      }
    });
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return AppleChrome(
      hasNativeToolbar: _hasNativeToolbar,
      regularWidth: _regularWidth,
      configureToolbar: configureToolbar,
      child: MediaQuery(
        data: media.copyWith(
          displayFeatures: {...media.displayFeatures, ..._divisions}.toList(),
        ),
        child: CupertinoTheme(
          data: CupertinoThemeData(
            brightness: media.platformBrightness,
            primaryColor: CupertinoColors.activeBlue,
          ),
          child: Builder(
            builder: (context) => DefaultTextStyle(
              style: CupertinoTheme.of(context).textTheme.textStyle.copyWith(
                fontSize: widget.desktop ? 14 : null,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class AppleChrome extends InheritedWidget {
  const AppleChrome({
    super.key,
    required this.hasNativeToolbar,
    required this.regularWidth,
    required this.configureToolbar,
    required super.child,
  });

  final bool? regularWidth;
  final void Function(Map<String, bool>, ValueChanged<String>) configureToolbar;
  final bool hasNativeToolbar;

  static AppleChrome? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppleChrome>();

  @override
  bool updateShouldNotify(AppleChrome oldWidget) =>
      regularWidth != oldWidget.regularWidth ||
      hasNativeToolbar != oldWidget.hasNativeToolbar;
}

typedef VaultPanes = ({Rect list, Rect? detail});

VaultPanes vaultPanes(
  Rect safe,
  List<DisplayFeature> features,
  bool? regular, {
  bool desktop = false,
}) {
  for (final feature in features) {
    if (feature.type != DisplayFeatureType.fold &&
        feature.type != DisplayFeatureType.hinge) {
      continue;
    }
    final hinge = feature.bounds;
    final vertical = hinge.height >= hinge.width;
    if (vertical &&
        hinge.left > safe.left &&
        hinge.right < safe.right &&
        hinge.top < safe.bottom &&
        hinge.bottom > safe.top) {
      final list = Rect.fromLTRB(safe.left, safe.top, hinge.left, safe.bottom);
      final detail = Rect.fromLTRB(
        hinge.right,
        safe.top,
        safe.right,
        safe.bottom,
      );
      if (list.width >= 220 && detail.width >= 220) {
        return (list: list, detail: detail);
      }
      return (list: list.width >= detail.width ? list : detail, detail: null);
    }
    if (!vertical &&
        hinge.top > safe.top &&
        hinge.bottom < safe.bottom &&
        hinge.left < safe.right &&
        hinge.right > safe.left) {
      final list = Rect.fromLTRB(safe.left, safe.top, safe.right, hinge.top);
      final detail = Rect.fromLTRB(
        safe.left,
        hinge.bottom,
        safe.right,
        safe.bottom,
      );
      if (list.height >= 180 && detail.height >= 180) {
        return (list: list, detail: detail);
      }
      return (list: list.height >= detail.height ? list : detail, detail: null);
    }
  }
  if ((regular ?? (safe.width >= 600)) && safe.width >= 500) {
    final listWidth = desktop
        ? (safe.width * .32).clamp(230.0, 320.0)
        : (safe.width * .43).clamp(220.0, safe.width - 240);
    final split = safe.left + listWidth;
    return (
      list: Rect.fromLTRB(safe.left, safe.top, split - .5, safe.bottom),
      detail: Rect.fromLTRB(split + .5, safe.top, safe.right, safe.bottom),
    );
  }
  return (list: safe, detail: null);
}
