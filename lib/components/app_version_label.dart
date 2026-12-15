import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Menampilkan versi aplikasi, mis. "Versi 1.2.1 (8)", dibaca dari APK yang terpasang
/// (sumbernya `version` di pubspec.yaml). Kosong bila gagal dibaca.
class AppVersionLabel extends StatefulWidget {
  const AppVersionLabel({super.key});

  @override
  State<AppVersionLabel> createState() => _AppVersionLabelState();
}

class _AppVersionLabelState extends State<AppVersionLabel> {
  late final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: _info,
      builder: (context, snapshot) {
        final info = snapshot.data;
        if (info == null) return const SizedBox.shrink();
        return Center(
          child: Text(
            'Versi ${info.version} (${info.buildNumber})',
            style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)),
          ),
        );
      },
    );
  }
}
