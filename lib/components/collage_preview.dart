import 'dart:typed_data';
import 'package:flutter/material.dart';

/// Menampilkan pratinjau kolase hasil render. Mengembalikan true bila
/// pengguna menekan "Unduh", false bila ditutup. [note] (opsional) tampil di
/// atas tombol, mis. peringatan bahwa foto akan dihapus setelah diunduh.
Future<bool> showCollagePreview(
    BuildContext context, {
      required String title,
      required Uint8List bytes,
      String? note,
    }) async {
  final download = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (ctx) => _CollagePreviewSheet(title: title, bytes: bytes, note: note),
  );
  return download ?? false;
}

class _CollagePreviewSheet extends StatelessWidget {
  final String title;
  final Uint8List bytes;
  final String? note;
  const _CollagePreviewSheet({required this.title, required this.bytes, this.note});

  static const Color _primaryRed = Color(0xFFE71E26);

  @override
  Widget build(BuildContext context) {
    final maxImageHeight = MediaQuery.of(context).size.height * 0.55;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxImageHeight),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 5,
                  child: Image.memory(
                    bytes,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => Container(
                      height: 160,
                      alignment: Alignment.center,
                      color: Colors.grey.shade100,
                      child: const Text('Pratinjau tidak dapat ditampilkan.'),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text('Cubit untuk memperbesar.', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
            if (note != null) ...[
              const SizedBox(height: 8),
              Text(note!, style: const TextStyle(fontSize: 12, color: Color(0xFF8A5A00))),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                    child: const Text('Tutup'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.of(context).pop(true),
                    icon: const Icon(Icons.download, size: 18, color: Colors.white),
                    label: const Text('Unduh', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primaryRed,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}