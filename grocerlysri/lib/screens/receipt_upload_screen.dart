import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
      final safeName = '${DateTime.now().millisecondsSinceEpoch}_$_fileName';
      final storagePath = '${user.id}/$safeName';

      await client.storage
          .from('grocerlysri-receipts')
          .uploadBinary(storagePath, _bytes!);
      
      final res = await Supabase.instance.client.functions.invoke(
        'parse-receipt',
        body: {'storage_path': storagePath},
      );

      if (res.status != 200) {
        throw Exception('parse-receipt failed (${res.status}): ${res.data}');
      }

      setState(() => _status = 'Parsed: ${res.data}');
      // Uncomment once parse-receipt Edge Function is deployed:
      // final res = await client.functions.invoke(
      //   'parse-receipt',
      //   body: {'storage_path': storagePath},
      // );
      // setState(() => _status = 'Parsed: ${res.data}');
    } catch (e) {
      setState(() => _status = 'Error: $e');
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