import 'package:artist_app/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the app title and studio sections', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugin.csdcorp.com/speech_to_text'),
      (call) async => false,
    );

    await tester.pumpWidget(const DigiArtistApp());
    await tester.pump();

    expect(find.text(appTitle), findsOneWidget);
    expect(find.text('Art Studio'), findsOneWidget);
    expect(find.text('Chat Studio'), findsOneWidget);
  });
}
