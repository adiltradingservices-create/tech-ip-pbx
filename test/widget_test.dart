import 'package:flutter_test/flutter_test.dart';
import 'package:techskoop_cloud_pbx/main.dart';

void main() {
  testWidgets('Techskoop Cloud PBX app boots', (WidgetTester tester) async {
    await tester.pumpWidget(const TechskoopCloudPbxApp());
    expect(find.byType(TechskoopCloudPbxApp), findsOneWidget);
  });
}
