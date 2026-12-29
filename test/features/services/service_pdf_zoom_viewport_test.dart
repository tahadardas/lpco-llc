import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lpco_llc/features/services/presentation/widgets/service_pdf_zoom_viewport.dart';

void main() {
  testWidgets(
    'Wheel stays inside PDF, buttons preserve position and enforce bounds',
    (tester) async {
      final outer = ScrollController();
      addTearDown(outer.dispose);
      late ScrollController inner;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: outer,
              child: Column(
                children: [
                  ServicePdfZoomViewport(
                    height: 300,
                    builder: (controller, physics) {
                      inner = controller;
                      return ListView.builder(
                        controller: controller,
                        physics: physics,
                        itemCount: 12,
                        itemBuilder: (_, i) =>
                            AspectRatio(aspectRatio: 1, child: Text('Page $i')),
                      );
                    },
                  ),
                  const SizedBox(height: 1000),
                ],
              ),
            ),
          ),
        ),
      );
      Finder control(String id) => find.byKey(ValueKey('service_pdf_zoom_$id'));
      final box = control('viewport');
      final bounds = tester.getRect(box);
      Future<void> tap(String id) async {
        await tester.tap(control(id));
        await tester.pumpAndSettle();
        expect(tester.getRect(box), bounds);
      }

      Future<void> wheel(double dy) async {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: bounds.center,
            scrollDelta: Offset(0, dy),
          ),
        );
        await tester.pumpAndSettle();
      }

      await wheel(250);
      expect(inner.offset, 250);
      await tap('in');
      expect(find.text('125%'), findsOneWidget);
      expect(inner.offset, closeTo(350, 1));
      await wheel(100);
      expect(inner.offset, 450);
      expect(find.text('125%'), findsOneWidget);
      await tap('out');
      expect(find.text('100%'), findsOneWidget);
      for (int i = 0; i < 3; i++) {
        await tap('out');
      }
      expect(find.text('50%'), findsOneWidget);
      for (int i = 0; i < 11; i++) {
        await tap('in');
      }
      expect(find.text('300%'), findsOneWidget);
      await wheel(50000);
      await wheel(500);
      expect(outer.offset, 0);
      await tap('reset');
      expect(find.text('100%'), findsOneWidget);
      final a = await tester.startGesture(bounds.center - const Offset(40, 0));
      final b = await tester.startGesture(bounds.center + const Offset(40, 0));
      await b.moveBy(const Offset(40, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(find.text('150%'), findsOneWidget);
    },
  );
}
