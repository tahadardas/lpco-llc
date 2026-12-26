import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class ServicePdfZoomViewport extends StatefulWidget {
  final double height;
  final Widget child;

  const ServicePdfZoomViewport({
    super.key,
    required this.height,
    required this.child,
  });

  @override
  State<ServicePdfZoomViewport> createState() => _ServicePdfZoomViewportState();
}

class _ServicePdfZoomViewportState extends State<ServicePdfZoomViewport> {
  static const double _minimumScale = 0.5;
  static const double _maximumScale = 3;
  static const double _scaleStep = 0.25;
  static const double _scaleEpsilon = 0.001;

  final TransformationController _controller = TransformationController();
  final ValueNotifier<double> _scale = ValueNotifier<double>(1);
  final GlobalKey _viewportKey = GlobalKey();
  final Map<int, Offset> _activePointers = <int, Offset>{};
  Offset? _gestureSceneAnchor;
  bool _panEnabled = false;

  @override
  void dispose() {
    _controller.dispose();
    _scale.dispose();
    super.dispose();
  }

  void _setScale(double value) {
    final normalized = value.clamp(_minimumScale, _maximumScale).toDouble();
    final size = _viewportSize;
    if (normalized <= _minimumScale + _scaleEpsilon || size == null) {
      _controller.value = Matrix4.identity();
    } else {
      final focalPoint = Offset(size.width / 2, size.height / 2);
      final scenePoint = _controller.toScene(focalPoint);
      final translation = _clampedTranslation(
        size: size,
        scale: normalized,
        translation: Offset(
          focalPoint.dx - (scenePoint.dx * normalized),
          focalPoint.dy - (scenePoint.dy * normalized),
        ),
      );
      _controller.value = _matrix(normalized, translation);
    }
    _scale.value = normalized;
    _updatePanEnabled(normalized);
  }

  Size? get _viewportSize {
    final renderObject = _viewportKey.currentContext?.findRenderObject();
    return renderObject is RenderBox && renderObject.hasSize
        ? renderObject.size
        : null;
  }

  Matrix4 _matrix(double scale, Offset translation) {
    final matrix = Matrix4.identity();
    matrix.setEntry(0, 0, scale);
    matrix.setEntry(1, 1, scale);
    matrix.setTranslationRaw(translation.dx, translation.dy, 0);
    return matrix;
  }

  Offset _clampedTranslation({
    required Size size,
    required double scale,
    required Offset translation,
  }) {
    final minimumX = size.width * (1 - scale);
    final minimumY = size.height * (1 - scale);
    return Offset(
      translation.dx.clamp(minimumX, 0).toDouble(),
      translation.dy.clamp(minimumY, 0).toDouble(),
    );
  }

  void _updatePanEnabled(double scale) {
    final next = scale > _minimumScale + _scaleEpsilon;
    if (next != _panEnabled && mounted) {
      setState(() => _panEnabled = next);
    }
  }

  void _syncScale({bool settle = false}) {
    final current = _controller.value
        .getMaxScaleOnAxis()
        .clamp(_minimumScale, _maximumScale)
        .toDouble();
    if (settle) {
      final size = _viewportSize;
      if (current <= _minimumScale + _scaleEpsilon || size == null) {
        _controller.value = Matrix4.identity();
      } else {
        final translation = _controller.value.getTranslation();
        _controller.value = _matrix(
          current,
          _clampedTranslation(
            size: size,
            scale: current,
            translation: Offset(translation.x, translation.y),
          ),
        );
      }
      _updatePanEnabled(current);
    }
    if ((_scale.value - current).abs() >= 0.005) {
      _scale.value = current;
    }
  }

  void _handleInteractionStart(ScaleStartDetails details) {
    _gestureSceneAnchor ??= _controller.toScene(details.localFocalPoint);
  }

  void _handleInteractionUpdate(ScaleUpdateDetails details) {
    final size = _viewportSize;
    final anchor = _gestureSceneAnchor;
    final focalPoint = _activeFocalPoint ?? details.localFocalPoint;
    final current = _controller.value
        .getMaxScaleOnAxis()
        .clamp(_minimumScale, _maximumScale)
        .toDouble();
    if (size != null && anchor != null) {
      final translation = _clampedTranslation(
        size: size,
        scale: current,
        translation: Offset(
          focalPoint.dx - (anchor.dx * current),
          focalPoint.dy - (anchor.dy * current),
        ),
      );
      _controller.value = _matrix(current, translation);
    }
    _syncScale();
  }

  void _handleInteractionEnd(ScaleEndDetails details) {
    if (_activePointers.isEmpty) {
      _gestureSceneAnchor = null;
    }
    _syncScale(settle: true);
  }

  Offset? get _activeFocalPoint {
    if (_activePointers.isEmpty) return null;
    var sum = Offset.zero;
    for (final position in _activePointers.values) {
      sum += position;
    }
    return sum / _activePointers.length.toDouble();
  }

  void _handlePointerDown(PointerDownEvent event) {
    _activePointers[event.pointer] = event.localPosition;
    final focalPoint = _activeFocalPoint;
    if (focalPoint != null) {
      _gestureSceneAnchor = _controller.toScene(focalPoint);
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_activePointers.containsKey(event.pointer)) {
      _activePointers[event.pointer] = event.localPosition;
    }
  }

  void _handlePointerEnd(PointerEvent event) {
    _activePointers.remove(event.pointer);
    final focalPoint = _activeFocalPoint;
    _gestureSceneAnchor = focalPoint == null
        ? null
        : _controller.toScene(focalPoint);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _PdfZoomControls(
          scaleListenable: _scale,
          onZoomOut: () => _setScale(_scale.value - _scaleStep),
          onReset: () => _setScale(1),
          onZoomIn: () => _setScale(_scale.value + _scaleStep),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            key: _viewportKey,
            height: widget.height,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Directionality(
                  textDirection: TextDirection.ltr,
                  child: Listener(
                    onPointerDown: _handlePointerDown,
                    onPointerMove: _handlePointerMove,
                    onPointerUp: _handlePointerEnd,
                    onPointerCancel: _handlePointerEnd,
                    child: InteractiveViewer(
                      key: const ValueKey<String>('service_pdf_zoom_viewport'),
                      transformationController: _controller,
                      minScale: _minimumScale,
                      maxScale: _maximumScale,
                      panEnabled: _panEnabled,
                      panAxis: PanAxis.free,
                      scaleEnabled: true,
                      constrained: true,
                      clipBehavior: Clip.hardEdge,
                      alignment: Alignment.topCenter,
                      boundaryMargin: EdgeInsets.zero,
                      onInteractionStart: _handleInteractionStart,
                      onInteractionUpdate: _handleInteractionUpdate,
                      onInteractionEnd: _handleInteractionEnd,
                      child: SizedBox(
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                        child: AbsorbPointer(
                          absorbing: _panEnabled,
                          child: widget.child,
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
        final percentage = (scale * 100).round();
        return DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFFF7F8FA),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E5EA)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              key: const ValueKey<String>('service_pdf_zoom_controls'),
              children: <Widget>[
                const Expanded(
                  child: Text(
                    'تكبير ملف PDF',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF475467),
                    ),
                  ),
                ),
                _PdfZoomButton(
                  key: const ValueKey<String>('service_pdf_zoom_out'),
                  tooltip: 'تصغير ملف PDF',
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
                  tooltip: 'تكبير ملف PDF',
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
