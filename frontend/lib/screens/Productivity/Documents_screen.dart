import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/document_model.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/document_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/confirm_dialog.dart';
import '../../theme/glass_toast.dart';
import '../../utils/formatters.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/app_table.dart';
import '../../widgets/section_card.dart';
import '../../widgets/app_dropdown.dart';

// ---------------------------------------------------------------------------
// MAIN SCREEN
// ---------------------------------------------------------------------------

class DocumentsScreen extends StatefulWidget {
  /// Defaults to [DocumentService.instance].
  final DocumentService? service;

  const DocumentsScreen({super.key, this.service});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  static const double _gap = 14;

  /// The backend's limit for one document.
  static const int _maxBytes = 10 * 1024 * 1024;

  // Form State
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();

  DocumentCategory _selectedCategory = DocumentCategory.idProof;
  PlatformFile? _selectedFile;
  bool _submitting = false;


  /// Null shows every category.
  DocumentCategory? _categoryFilter;

  // Documents, newest first
  List<AppDocument> _documents = const [];
  bool _loading = true;
  Object? _error;

  /// Bumped on every reload so an older answer can't replace a newer one.
  int _request = 0;

  /// Documents being deleted, by id.
  final Set<int> _deleting = {};

  DocumentService get _service => widget.service ?? DocumentService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    // Already true on the first load, which runs before the first build.
    if (!_loading) setState(() => _loading = true);
    try {
      final documents = await _service.load();
      if (!mounted || request != _request) return;
      setState(() {
        _documents = documents;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  /// File types the backend stores.
  static const List<String> _allowedExtensions = [
    'pdf',
    'jpg',
    'jpeg',
    'png',
    'webp',
    'doc',
    'docx',
    'xls',
    'xlsx',
  ];

  /// PDF, image, Word or Excel from the device's files (or photo library).
  Future<void> _pickFile() async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Upload Document',
        type: FileType.custom,
        allowedExtensions: _allowedExtensions,
        withData: true,
      );
    } catch (e) {
      _showError("Couldn't open your files", e);
      return;
    }
    final file = result?.files.firstOrNull;
    if (file == null || !mounted) return;

    if (!_allowedExtensions.contains(file.extension?.toLowerCase())) {
      ToastService.show(
        title: 'Unsupported file',
        message: 'Please choose a PDF, image, Word or Excel file.',
        type: ToastType.error,
      );
      return;
    }
    if (file.size > _maxBytes) {
      ToastService.show(
        title: 'File too large',
        message: 'Please choose a file of 10 MB or less.',
        type: ToastType.error,
      );
      return;
    }
    setState(() => _selectedFile = file);
  }

  Future<void> _uploadDocument() async {
    if (!_formKey.currentState!.validate()) return;

    final file = _selectedFile;
    if (file == null) {
      ToastService.show(
        title: 'Missing file',
        message: 'Please select a file to upload.',
        type: ToastType.error,
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      // Read in by the picker (`withData`).
      final bytes = file.bytes;
      if (bytes == null) {
        ToastService.show(
          title: "Couldn't read the file",
          message: 'Please choose it again.',
          type: ToastType.error,
        );
        return;
      }
      await _service.upload(NewDocument(
        title: _titleCtrl.text,
        category: _selectedCategory,
        bytes: bytes,
        fileName: file.name,
      ));
      if (!mounted) return;

      // Reset form
      setState(() {
        _titleCtrl.clear();
        _selectedCategory = DocumentCategory.idProof;
        _selectedFile = null;
      });
      ToastService.show(
        title: 'Upload Complete',
        message: 'Document uploaded successfully.',
        type: ToastType.success,
      );
      await _load();
    } catch (e) {
      _showError("Couldn't upload", e);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _deleteDocument(AppDocument doc) async {
    final confirm = await AppConfirmDialog.show(
      context: context,
      title: 'Delete document?',
      message: '"${doc.title}" will be removed.',
    );
    if (confirm != true || !mounted) return;

    setState(() => _deleting.add(doc.id));
    try {
      await _service.delete(doc);
      if (!mounted) return;
      setState(
          () => _documents = _documents.where((d) => d.id != doc.id).toList());
      ToastService.show(
          title: 'Deleted',
          message: 'Document removed.',
          type: ToastType.success);
    } catch (e) {
      _showError("Couldn't delete", e);
      // It may already be gone.
      if (e is ApiException && e.statusCode == 404) _load();
    } finally {
      if (mounted) setState(() => _deleting.remove(doc.id));
    }
  }

  /// Opens the stored file in the browser or the device's viewer.
  Future<void> _viewDocument(AppDocument doc) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(_service.fileUrl(doc)),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!opened) {
      ToastService.show(
        title: "Couldn't open the document",
        message: 'Please try again.',
        type: ToastType.error,
      );
    }
  }

  void _showError(String title, Object error) {
    ToastService.show(
      title: title,
      message: error is ApiException ? error.message : 'Please try again.',
      type: ToastType.error,
    );
  }

  @override
  Widget build(BuildContext context) {
    final gutter = responsiveValue<double>(
      context,
      mobile: 12,
      tablet: 20,
      desktop: 24,
    );

    return AppShell(
      currentRoute: AppRoutes.myDocuments,
      title: 'Documents',
      titleWidget: const AppLogo(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
              gutter, 16, gutter, 28 + context.navBarClearance),
          children: [
            const _PageTitle(
              title: 'Documents',
              subtitle: 'Upload your ID proofs, certificates & more',
            ),
            const SizedBox(height: _gap + 6),

            // Main Content Layout
            LayoutBuilder(builder: (context, constraints) {
              final uploadForm = _buildUploadForm(context);
              final documentsTable = _buildDocumentsTable(context);

              if (constraints.maxWidth < 900) {
                // Mobile / Tablet Portrait: Stack vertically
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    uploadForm,
                    const SizedBox(height: _gap),
                    documentsTable,
                  ],
                );
              }
              // Web / Desktop: Form on left (smaller), Table on right (larger)
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: uploadForm),
                  const SizedBox(width: _gap),
                  Expanded(flex: 7, child: documentsTable),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildUploadForm(BuildContext context) {
    return SectionCard(
      title: 'Upload',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Title',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            TextFormField(
              controller: _titleCtrl,
              decoration: const InputDecoration(
                hintText: 'e.g. Aadhaar Card',
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              validator: (val) =>
                  val == null || val.trim().isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 14),

            const Text('Category',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            AppDropdown<DocumentCategory>(
              value: _selectedCategory,
              items: DocumentCategory.values
                  .map((c) => DropdownMenuItem(
                        value: c,
                        child: Text(c.label, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (val) => setState(() => _selectedCategory = val!),
            ),
            const SizedBox(height: 14),

            const Text('File',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            // Custom File Upload Input Box
            Container(
              decoration: BoxDecoration(
                border: Border.all(
                    color: context.isDarkMode
                        ? AppColors.ink700
                        : AppColors.ink300),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  InkWell(
                    onTap: _pickFile,
                    borderRadius:
                        const BorderRadius.horizontal(left: Radius.circular(9)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: context.isDarkMode
                            ? AppColors.ink800
                            : AppColors.ink50,
                        border: Border(
                          right: BorderSide(
                              color: context.isDarkMode
                                  ? AppColors.ink700
                                  : AppColors.ink300),
                        ),
                        borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(9)),
                      ),
                      child: Text(
                        'Choose file',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: context.textStrong,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        _selectedFile?.name ?? 'No file chosen',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: _selectedFile != null
                              ? context.textStrong
                              : context.textSubtle,
                        ),
                      ),
                    ),
                  ),
                  if (_selectedFile != null)
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      color: context.textSubtle,
                      onPressed: () => setState(() => _selectedFile = null),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'PDF, Image, Word or Excel - max 10 MB',
              style: TextStyle(fontSize: 11, color: context.textSubtle),
            ),
            const SizedBox(height: 20),

            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _submitting ? null : _uploadDocument,
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      AppColors.ink600, // Matches standard blue button
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      AppColors.ink600.withValues(alpha: 0.45),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
                icon: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.upload_rounded, size: 18),
                label: Text(
                  _submitting ? 'Uploading...' : 'Upload Document',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDocumentsTable(BuildContext context) {
    final filter = _categoryFilter;
    final filteredDocs = filter == null
        ? _documents
        : _documents.where((d) => d.category == filter).toList();
    final valueStyle = AppTable.valueStyle(context);
    final error = _error;

    return SectionCard(
      title: 'My Documents',
      subtitle: '${_documents.length}',
      trailing: AppTableFilter(
        value: filter?.label ?? 'All',
        options: ['All', for (final c in DocumentCategory.values) c.label],
        onChanged: (val) => setState(() => _categoryFilter =
            DocumentCategory.values.where((c) => c.label == val).firstOrNull),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 2,
            child: _loading && _documents.isNotEmpty
                ? const LinearProgressIndicator()
                : null,
          ),
          AppTable(
            headers: const ['DOCUMENT', 'CATEGORY', 'UPLOADED', 'ACTIONS'],
            columnWidths: const {
              0: FlexColumnWidth(2.4),
              1: FlexColumnWidth(1.4),
              2: FlexColumnWidth(1.6),
              3: FlexColumnWidth(1.2),
            },
            loading: _loading,
            emptyMessage: error != null
                ? (error is ApiException
                    ? error.message
                    : "Couldn't load your documents.")
                : filter == null
                    ? 'No documents yet.'
                    : 'No ${filter.label.toLowerCase()} documents.',
            rows: [
              for (final doc in filteredDocs)
                [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        doc.title,
                        style: valueStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          doc.kind,
                          if (doc.sizeBytes case final size?) _formatSize(size),
                        ].join(' · '),
                        style: TextStyle(
                            fontSize: 11.5, color: context.textSubtle),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                  Text(doc.category.label, style: valueStyle),
                  Text(
                    '${formatDate(doc.uploadedAt)}, ${formatTime(doc.uploadedAt)}',
                    style: valueStyle,
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove_red_eye_outlined),
                        iconSize: 20,
                        color: AppColors.ink500,
                        tooltip: 'View',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _viewDocument(doc),
                      ),
                      _deleting.contains(doc.id)
                          ? const Padding(
                              padding: EdgeInsets.all(10),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : IconButton(
                              icon: const Icon(Icons.delete_outline_rounded),
                              iconSize: 20,
                              color: AppColors.rose,
                              tooltip: 'Delete',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _deleteDocument(doc),
                            ),
                    ],
                  ),
                ],
            ],
          ),
          if (error != null && !_loading && _documents.isEmpty)
            Center(
              child: TextButton(
                onPressed: _load,
                child: const Text('Try again'),
              ),
            ),
        ],
      ),
    );
  }
}

/// "240 KB", "1.4 MB".
String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

// ---------------------------------------------------------------------------
// SHARED PIECES
// ---------------------------------------------------------------------------

class _PageTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  const _PageTitle({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: AppTypography.heading,
            fontSize: context.typography.headingSize(24),
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: context.textStrong,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: TextStyle(fontSize: 14, color: context.textSubtle),
        ),
      ],
    );
  }
}
