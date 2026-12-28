import 'package:driver_app/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the Fleetline sign-in screen', (tester) async {
    await tester.pumpWidget(const TransportApp());

    expect(find.text('FLEETLINE'), findsOneWidget);
    expect(find.text('Good to have\nyou on the road.'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
  });
}
