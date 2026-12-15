import 'package:checklist_me_pamasuka/components/app_version_label.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  testWidgets('menampilkan versi dan nomor build dari paket terpasang', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'Checklist ME PAMASUKA',
      packageName: 'com.pamasuka.checklist_me_pamasuka',
      version: '1.3.0',
      buildNumber: '9',
      buildSignature: '',
    );

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppVersionLabel())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Versi 1.3.0 (9)'), findsOneWidget);
  });
}
