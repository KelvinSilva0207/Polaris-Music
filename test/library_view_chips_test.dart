import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/features/library/domain/library_view.dart';
import 'package:polaris_music/features/library/presentation/library_screen.dart';

void main() {
  testWidgets('los chips de Biblioteca se desplazan sin recortarse', (
    WidgetTester tester,
  ) async {
    LibraryView? picked;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              height: 56,
              child: Material(
                type: MaterialType.transparency,
                child: LibraryViewChips(
                  selected: LibraryView.all,
                  onSelected: (LibraryView view) => picked = view,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byType(ChoiceChip), findsNWidgets(LibraryView.values.length));
    expect(find.byType(SingleChildScrollView), findsOneWidget);

    final Finder last = find.text(LibraryView.values.last.fullLabel);
    final Rect viewport = tester.getRect(find.byType(SingleChildScrollView));
    expect(last, findsOneWidget);
    // Con 240 px de ancho el último chip empieza fuera de pantalla: tiene que
    // ser alcanzable desplazando, no quedar cortado por un Row sin `min`.
    expect(tester.getRect(last).left, greaterThan(viewport.right));

    final ScrollableState scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable),
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pump();

    expect(tester.getRect(last).right, lessThanOrEqualTo(viewport.right));
    expect(tester.takeException(), isNull);

    await tester.tap(last);
    await tester.pump();
    expect(picked, LibraryView.folders);
  });
}
