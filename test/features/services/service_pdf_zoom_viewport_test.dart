import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/services/presentation/widgets/service_pdf_zoom_viewport.dart';

void main() {
  testWidgets('PDF zoom stays axis aligned, focal and scroll friendly', (
    tester,
  ) async {
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            controller: scrollController,
            child: Center(
              child: const SizedBox(
                width: 390,
                child: ServicePdfZoomViewport(
                  height: 600,
                  child: ColoredBox(
                    key: ValueKey<String>('pdf_content'),
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final viewport = find.byKey(
      const ValueKey<String>('service_pdf_zoom_viewport'),
    );
    expect(viewport, findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('service_pdf_zoom_controls')),
      findsOneWidget,
    );
    expect(find.text('100%'), findsOneWidget);
    expect(tester.widget<InteractiveViewer>(viewport).minScale, 1);
    expect(tester.widget<InteractiveViewer>(viewport).panEnabled, isFalse);

    await tester.drag(viewport, const Offset(0, -120));
    await tester.pump();
    expect(scrollController.offset, greaterThan(0));
    scrollController.jumpTo(0);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('service_pdf_zoom_in')));
    await tester.pump();
    expect(find.text('125%'), findsOneWidget);
    expect(
      tester
          .widget<InteractiveViewer>(viewport)
          .transformationController!
          .value
          .getMaxScaleOnAxis(),
      closeTo(1.25, 0.001),
    );
    expect(tester.widget<InteractiveViewer>(viewport).panEnabled, isTrue);

    await tester.tap(
      find.byKey(const ValueKey<String>('service_pdf_zoom_reset')),
    );
    await tester.pump();
    expect(find.text('100%'), findsOneWidget);
    expect(tester.widget<InteractiveViewer>(viewport).panEnabled, isFalse);

    final bounds = tester.getRect(viewport);
    final focal = Offset(bounds.left + 115, bounds.top + 180);
    final controller = tester
        .widget<InteractiveViewer>(viewport)
        .transformationController!;
    final sceneBefore = controller.toScene(focal - bounds.topLeft);
    final firstFinger = await tester.startGesture(
      focal - const Offset(24, 0),
      pointer: 1,
    );
    final secondFinger = await tester.startGesture(
      focal + const Offset(24, 0),
      pointer: 2,
    );
    await firstFinger.moveTo(focal - const Offset(72, 0));
    await secondFinger.moveTo(focal + const Offset(72, 0));
    await tester.pump();
    final matrixDuringPinch = controller.value;
    expect(matrixDuringPinch.getMaxScaleOnAxis(), greaterThan(1));
    expect(matrixDuringPinch.storage[1], closeTo(0, 0.0001));
    expect(matrixDuringPinch.storage[4], closeTo(0, 0.0001));
    final sceneAfter = controller.toScene(focal - bounds.topLeft);
    expect(sceneAfter.dx, closeTo(sceneBefore.dx, 1));
    expect(sceneAfter.dy, closeTo(sceneBefore.dy, 1));
    await firstFinger.up();
    await secondFinger.up();
    await tester.pump();

    final settledViewer = tester.widget<InteractiveViewer>(viewport);
    final settledMatrix = settledViewer.transformationController!.value;
    expect(settledViewer.panEnabled, isTrue);
    expect(settledMatrix.storage[1], closeTo(0, 0.0001));
    expect(settledMatrix.storage[4], closeTo(0, 0.0001));
  });
}
