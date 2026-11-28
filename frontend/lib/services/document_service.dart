import '../models/document_model.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Where the Documents page lists, uploads and deletes the employee's
/// documents.
///
/// The app uses [instance]; swap in [DemoDocumentService] to work on the UI
/// without the backend.
abstract class DocumentService {
  static DocumentService instance = ApiDocumentService();

  /// The employee's own documents, newest first.
  Future<List<AppDocument>> load();

  /// Uploads the file (PDF, image, Word or Excel, up to 10 MB).
  Future<AppDocument> upload(NewDocument document);

  Future<void> delete(AppDocument document);

  /// The full link to open the stored file.
  String fileUrl(AppDocument document);
}

/// Backed by `/documents`.
class ApiDocumentService implements DocumentService {
  ApiDocumentService({ApiClient? api, int? Function()? userId})
      : _api = api ?? ApiClient.instance,
        _userId = userId ?? (() => AuthService.instance.user.value?.id);

  final ApiClient _api;
  final int? Function() _userId;

  @override
  Future<List<AppDocument>> load() async {
    final me = _userId();
    // Admins get everyone's documents unless asked for one person; this is
    // the employee's own page. Employees always get their own.
    final data = await _api.get('/documents', query: {
      if (me != null) 'user_id': '$me',
    });
    return [
      if (data is List)
        for (final d in data)
          if (d is Map) AppDocument.fromJson(Map<String, dynamic>.from(d)),
    ];
  }

  @override
  Future<AppDocument> upload(NewDocument document) async {
    final saved = await _api.postMultipart(
      '/documents',
      fields: {
        'title': document.title.trim(),
        'category': document.category.apiValue,
      },
      files: {'file': ApiUpload(document.bytes, document.fileName)},
    );
    if (saved is Map) {
      return AppDocument.fromJson(Map<String, dynamic>.from(saved));
    }
    return AppDocument(
      id: 0,
      title: document.title.trim(),
      category: document.category,
      filePath: document.fileName,
      sizeBytes: document.bytes.length,
      uploadedAt: DateTime.now(),
    );
  }

  @override
  Future<void> delete(AppDocument document) async {
    await _api.delete('/documents/${document.id}');
  }

  @override
  String fileUrl(AppDocument document) => ApiClient.fileUrl(document.filePath);
}

/// Documents kept in memory.
class DemoDocumentService implements DocumentService {
  static const Duration _latency = Duration(milliseconds: 350);

  final List<AppDocument> _documents = [];

  @override
  Future<List<AppDocument>> load() async {
    await Future<void>.delayed(_latency);
    return List.of(_documents);
  }

  @override
  Future<AppDocument> upload(NewDocument document) async {
    await Future<void>.delayed(_latency);
    final saved = AppDocument(
      id: _documents.length + 1,
      title: document.title.trim(),
      category: document.category,
      filePath: document.fileName,
      sizeBytes: document.bytes.length,
      uploadedAt: DateTime.now(),
    );
    _documents.insert(0, saved);
    return saved;
  }

  @override
  Future<void> delete(AppDocument document) async {
    await Future<void>.delayed(_latency);
    _documents.removeWhere((d) => d.id == document.id);
  }

  @override
  String fileUrl(AppDocument document) => document.filePath;
}
