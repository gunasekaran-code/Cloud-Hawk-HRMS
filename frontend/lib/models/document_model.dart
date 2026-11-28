/// What a document is, as stored in `documents.category`.
enum DocumentCategory {
  idProof('id_proof', 'ID Proof'),
  certificate('certificate', 'Certificate'),
  resume('resume', 'Resume'),
  contract('contract', 'Contract'),
  other('other', 'Other');

  const DocumentCategory(this.apiValue, this.label);
  final String apiValue;
  final String label;

  /// The backend's value, e.g. `id_proof`. Labels ("ID Proof") read too, as
  /// an admin may have typed one; anything else reads as [other].
  static DocumentCategory fromApi(Object? value) {
    final key = '${value ?? ''}'.trim().toLowerCase().replaceAll(' ', '_');
    for (final c in values) {
      if (c.apiValue == key) return c;
    }
    return DocumentCategory.other;
  }
}

/// One `documents` row from `GET /documents`.
class AppDocument {
  final int id;
  final String title;
  final DocumentCategory category;

  /// Stored path, e.g. `/storage/uploads/documents/doc_7_x.pdf`.
  final String filePath;
  final String? mime;
  final int? sizeBytes;
  final DateTime uploadedAt;

  const AppDocument({
    required this.id,
    required this.title,
    required this.category,
    required this.filePath,
    required this.uploadedAt,
    this.mime,
    this.sizeBytes,
  });

  /// The stored file's name, e.g. `doc_7_20261104_101500_ab12cd34.pdf`.
  String get fileName => filePath.split('/').last;

  /// A short kind for the file: PDF, Image, Word, Excel or File.
  String get kind {
    final m = mime ?? '';
    final ext = fileName.split('.').last.toLowerCase();
    if (m == 'application/pdf' || ext == 'pdf') return 'PDF';
    if (m.startsWith('image/')) return 'Image';
    if (m.contains('word') || ext == 'doc' || ext == 'docx') return 'Word';
    if (m.contains('excel') || m.contains('sheet') || ext.startsWith('xls')) {
      return 'Excel';
    }
    return 'File';
  }

  factory AppDocument.fromJson(Map<String, dynamic> json) {
    return AppDocument(
      id: _int(json['id']) ?? 0,
      title: '${json['title'] ?? ''}'.trim(),
      category: DocumentCategory.fromApi(json['category']),
      filePath: '${json['file_path'] ?? ''}',
      mime: _text(json['mime']),
      sizeBytes: _int(json['size_bytes']),
      // "2026-11-04 10:15:00", in the server's time.
      uploadedAt: DateTime.tryParse(
              '${json['created_at'] ?? ''}'.replaceFirst(' ', 'T')) ??
          DateTime.now(),
    );
  }

  static int? _int(Object? value) =>
      value is num ? value.round() : int.tryParse('${value ?? ''}');

  static String? _text(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }
}

/// A document to upload with [DocumentService.upload].
class NewDocument {
  final String title;
  final DocumentCategory category;
  final List<int> bytes;
  final String fileName;

  const NewDocument({
    required this.title,
    required this.category,
    required this.bytes,
    required this.fileName,
  });
}
