import 'package:flutter_test/flutter_test.dart';
import 'package:chad/main.dart';

void main() {
  testWidgets('muestra la identidad de CHAD', (tester) async {
    await tester.pumpWidget(const ChadApp());

    expect(find.text('Chess Advanced Databases'), findsOneWidget);
    expect(find.text('CHAD'), findsOneWidget);
  });
}
