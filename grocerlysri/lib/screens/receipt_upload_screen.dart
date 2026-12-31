import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/offline_upload_queue.dart';

class ReceiptUploadScreen extends StatefulWidget {
  const ReceiptUploadScreen({super.key});

  @override
  State<ReceiptUploadScreen> createState() => _ReceiptUploadScreenState();
}

class _ReceiptUploadScreenState extends State<ReceiptUploadScreen> {
  Uint8List? _bytes;
  String? _fileName;
  String? _status;
  bool _uploading = false;

  Future<void> _pickFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
    );
    if (file == null) return;

    final bytes = await file.readAsBytes();
    if (!mounted) return;
    setState(() {
      _bytes = bytes;
      _fileName = file.name;
      _status = null;
    });
  }

  Future<void> _uploadAndParse() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (_bytes == null || _fileName == null || user == null) return;

    setState(() {
      _uploading = true;
      _status = 'Uploading receipt...';
    });

    try {
      final sanitized = _fileName!.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final safeName = '${DateTime.now().millisecondsSinceEpoch}_$sanitized';
      final storagePath = '${user.id}/$safeName';
      final lower = sanitized.toLowerCase();
      final contentType = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.pdf')
              ? 'application/pdf'
              : 'image/jpeg';

      await client.storage
          .from('grocerlysri-receipts')
          .uploadBinary(
            storagePath,
            _bytes!,
            fileOptions: FileOptions(contentType: contentType),
          );

      final res = await client.functions.invoke(
        'parse-receipt',
        body: {'storage_path': storagePath},
      );

      if (res.status != 200) {
        throw Exception('parse-receipt failed (${res.status}): ${res.data}');
      }

      if (!mounted) return;
      setState(() => _status = 'Parsed: ${res.data}');
    } catch (e) {
      final sanitized = _fileName!.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final lower = sanitized.toLowerCase();
      final contentType = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.pdf')
              ? 'application/pdf'
              : 'image/jpeg';
      OfflineUploadQueue.instance.enqueue(
        QueuedReceipt(
          fileName: sanitized,
          bytes: _bytes!,
          contentType: contentType,
          queuedAt: DateTime.now(),
          lastError: e.toString(),
        ),
      );
      if (!mounted) return;
      setState(() => _status = 'Queued for retry (${OfflineUploadQueue.instance.length} pending): $e');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = Supabase.instance.client;
    return Scaffold(
      appBar: AppBar(
        title: const Text('GrocerlySri — Upload Receipt'),
        actions: [
          IconButton(
            onPressed: () => client.auth.signOut(),
            icon: const Icon(Icons.logout),
            tooltip: 'Sign out',
          ),
        ],
      ),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ElevatedButton.icon(
              onPressed: _uploading ? null : _pickFile,
              icon: const Icon(Icons.upload_file),
              label: Text(_fileName ?? 'Choose Receipt (JPG/PNG/PDF)'),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: (_bytes == null || _uploading) ? null : _uploadAndParse,
              child: const Text('Upload Receipt'),
            ),
            if (_status != null) ...[
              const SizedBox(height: 16),
              Text(_status!),
            ],
          ],
        ),
      ),
    );
  }
}