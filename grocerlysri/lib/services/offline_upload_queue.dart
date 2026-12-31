import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';

class QueuedReceipt {
  QueuedReceipt({
    required this.fileName,
    required this.bytes,
    required this.contentType,
    required this.queuedAt,
    this.lastError,
  });

  final String fileName;
  final Uint8List bytes;
  final String contentType;
  final DateTime queuedAt;
  String? lastError;
}

/// Offline / retry queue for receipt uploads that failed due to connectivity
/// or transient errors.
class OfflineUploadQueue {
  OfflineUploadQueue._();
  static final OfflineUploadQueue instance = OfflineUploadQueue._();

  final List<QueuedReceipt> _queue = [];

  List<QueuedReceipt> get pending => List.unmodifiable(_queue);
  int get length => _queue.length;

  void enqueue(QueuedReceipt item) {
    _queue.add(item);
  }

  /// Attempts to upload and parse all queued receipts. Returns the number of
  /// items that succeeded.
  Future<int> retryAll(SupabaseClient client) async {
    final user = client.auth.currentUser;
    if (user == null || _queue.isEmpty) return 0;

    int succeeded = 0;
    final remaining = <QueuedReceipt>[];

    for (final item in _queue) {
      try {
        final sanitized =
            item.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
        final storagePath =
            '${user.id}/${DateTime.now().millisecondsSinceEpoch}_$sanitized';

        await client.storage.from('grocerlysri-receipts').uploadBinary(
              storagePath,
              item.bytes,
              fileOptions: FileOptions(contentType: item.contentType),
            );

        final res = await client.functions.invoke(
          'parse-receipt',
          body: {'storage_path': storagePath},
        );
        if (res.status != 200) {
          throw Exception('parse-receipt failed (${res.status})');
        }
        succeeded++;
      } catch (e) {
        item.lastError = e.toString();
        remaining.add(item);
      }
    }

    _queue
      ..clear()
      ..addAll(remaining);
    return succeeded;
  }
}
