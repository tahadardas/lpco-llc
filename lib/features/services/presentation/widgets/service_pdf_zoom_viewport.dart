import 'dart:math' as math;
import 'service_pdf_print.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class ServicePdfZoomViewport extends StatefulWidget {
  final double height;
  final Widget Function(ScrollController controller, ScrollPhysics physics)
  builder;
  const ServicePdfZoomViewport({
    super.key,
    required this.height,
    required this.builder,
  });

  @override
  State<ServicePdfZoomViewport> createState() => _ServicePdfZoomViewportState();
}

class _ServicePdfZoomViewportState extends State<ServicePdfZoomViewport> {
  static const _minimumScale = 0.5;
  static const _maximumScale = 3.0;
  final _scale = ValueNotifier(1.0);
  final _x = ScrollController();
  final _y = ScrollController();
  final _touches = <int, Offset>{};
  double _width = 0;
  double? _span;
  Offset get _center => Offset(_width / 2, widget.height / 2);

  @override
  void initState() {
    super.initState();
    _release = guardPdfWheel((point) {
      final box = _surface.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return false;
      final hit = HitTestResult();
      GestureBinding.instance.hitTestInView(
        hit,
        point,
        View.of(context).viewId,
      );
      return hit.path.any((entry) => entry.target == box);
    });
  }

  final _surface = GlobalKey();
  late final VoidCallback _release;
  @override
  void dispose() {
    _release();
    _x.dispose();
    _y.dispose();
    _scale.dispose();
    super.dispose();
  }

  void _zoom(double value, [Offset? anchor]) {
    final next = value.clamp(_minimumScale, _maximumScale).toDouble();
    final old = _scale.value;
    if (next == old || !_x.hasClients || !_y.hasClients) return;
    final focal = anchor ?? _center;
    // Keep the same point on the page under the pointer, including centered margins.
    final left = math.max(0.0, 1 - old) * _width / 2;
    final newLeft = math.max(0.0, 1 - next) * _width / 2;
    final x = (_x.offset + focal.dx - left) * next / old + newLeft - focal.dx;
    final y = (_y.offset + focal.dy) * next / old - focal.dy;
    _scale.value = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || next != _scale.value) return;
      void restore(ScrollController controller, double offset) {
        if (controller.hasClients) {
          controller.jumpTo(
            offset.clamp(0.0, controller.position.maxScrollExtent).toDouble(),
          );
        }
      }

      restore(_x, x);
      restore(_y, y);
    });
  }

  void _touch(PointerEvent e) {
    if (e.kind != PointerDeviceKind.touch) return;
    if (e is PointerUpEvent || e is PointerCancelEvent) {
      _touches.remove(e.pointer);
    } else {
      _touches[e.pointer] = e.localPosition;
    }
    if (_touches.length != 2) {
      if (_span != null) setState(() => _span = null);
      return;
    }
    final a = _touches.values.first, b = _touches.values.last;
    final distance = (a - b).distance;
    final previous = _span;
    if (previous == null) {
      setState(() => _span = distance);
    } else if (previous > 0 && distance > 0) {
      _zoom(_scale.value * distance / previous, (a + b) / 2);
      _span = distance;
    }
  }

  @override
  Widget build(BuildContext context) {
    final physics = _span == null
        ? const ClampingScrollPhysics()
        : const NeverScrollableScrollPhysics();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PdfZoomControls(
          scaleListenable: _scale,
          onZoomOut: () => _zoom(_scale.value - .25),
          onReset: () => _zoom(1),
          onZoomIn: () => _zoom(_scale.value + .25),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            key: _surface,
            height: widget.height,
            child: LayoutBuilder(
              builder: (context, c) {
                _width = c.maxWidth;
                return Directionality(
                  textDirection: TextDirection.ltr,
                  child: Listener(
                    key: const ValueKey('service_pdf_zoom_viewport'),
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _touch,
                    onPointerMove: _touch,
                    onPointerUp: _touch,
                    onPointerCancel: _touch,
                    // Inner scrollables claim the signal first. Consume any remainder at their edges.
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        GestureBinding.instance.pointerSignalResolver.register(
                          event,
                          (_) {},
                        );
                      }
                    },
                    child: ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: Scrollbar(
                        controller: _x,
                        thumbVisibility: true,
                        notificationPredicate: (n) =>
                            n.metrics.axis == Axis.horizontal,
                        child: SingleChildScrollView(
                          controller: _x,
                          physics: physics,
                          scrollDirection: Axis.horizontal,
                          child: ValueListenableBuilder<double>(
                            valueListenable: _scale,
                            child: widget.builder(_y, physics),
                            builder: (context, scale, child) => SizedBox(
                              width: math.max(1.0, scale) * _width,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: SizedBox(
                                  width: _width * scale,
                                  child: child,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _PdfZoomControls extends StatelessWidget {
  final ValueListenable<double> scaleListenable;
  final VoidCallback onZoomOut;
  final VoidCallback onReset;
  final VoidCallback onZoomIn;

  const _PdfZoomControls({
    required this.scaleListenable,
    required this.onZoomOut,
    required this.onReset,
    required this.onZoomIn,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: scaleListenable,
      builder: (context, scale, _) {
        final rtl = Directionality.of(context) == TextDirection.rtl;
        final percentage = (scale * 100).round();
        return DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Theme.of(context).dividerColor),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              key: const ValueKey<String>('service_pdf_zoom_controls'),
              children: <Widget>[
                Expanded(
                  child: Text(
                    rtl ? 'تكبير ملف PDF' : 'PDF zoom',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.start,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
                _PdfZoomButton(
                  key: const ValueKey<String>('service_pdf_zoom_out'),
                  tooltip: rtl ? 'تصغير ملف PDF' : 'Zoom out',
                  icon: Icons.remove_rounded,
                  onPressed: scale <= _ServicePdfZoomViewportState._minimumScale
                      ? null
                      : onZoomOut,
                ),
                SizedBox(
                  width: 52,
                  height: 34,
                  child: TextButton(
                    key: const ValueKey<String>('service_pdf_zoom_reset'),
                    onPressed: onReset,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: const Color(0xFFD31225),
                      textStyle: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    child: Text('$percentage%'),
                  ),
                ),
                _PdfZoomButton(
                  key: const ValueKey<String>('service_pdf_zoom_in'),
                  tooltip: rtl ? 'تكبير ملف PDF' : 'Zoom in',
                  icon: Icons.add_rounded,
                  onPressed: scale >= _ServicePdfZoomViewportState._maximumScale
                      ? null
                      : onZoomIn,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PdfZoomButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  const _PdfZoomButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 38, height: 34),
      visualDensity: VisualDensity.compact,
    );
  }
}
