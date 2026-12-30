import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/services/ocr_service.dart';
import '../../state/app_providers.dart';

class ReceiptScanResult {
  const ReceiptScanResult({
    required this.imagePath,
    required this.extractedData,
  });

  final String imagePath;
  final OcrExtractedData extractedData;
}

/// S-12: Receipt scanner & OCR review screen (SRS FR-10, §9, TC-10).
/// Extracted values always require explicit user review and confirmation before
/// populating an expense.
class ReceiptScannerScreen extends ConsumerStatefulWidget {
  const ReceiptScannerScreen({
    super.key,
    required this.groupId,
    this.defaultCurrency = 'INR',
  });

  final String groupId;
  final String defaultCurrency;

  @override
  ConsumerState<ReceiptScannerScreen> createState() =>
      _ReceiptScannerScreenState();
}

class _ReceiptScannerScreenState extends ConsumerState<ReceiptScannerScreen> {
  static const _uuid = Uuid();
  final _picker = ImagePicker();

  String? _imagePath;
  bool _processing = false;
  OcrExtractedData? _extracted;
  String? _error;

  final _merchantCtrl = TextEditingController();
  final _totalCtrl = TextEditingController();
  final _taxCtrl = TextEditingController();
  DateTime _selectedDate = DateTime.now();
  late String _currency;

  @override
  void initState() {
    super.initState();
    _currency = widget.defaultCurrency;
  }

  @override
  void dispose() {
    _merchantCtrl.dispose();
    _totalCtrl.dispose();
    _taxCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndScan(ImageSource source) async {
    final user = ref.read(easySplitProvider).currentUser;
    if (user != null && !user.preferences.ocrConsent) {
      setState(() {
        _error =
            'Receipt OCR processing is disabled in your Privacy Settings. Enable OCR consent in Profile → Settings to scan receipts.';
      });
      return;
    }

    setState(() {
      _processing = true;
      _error = null;
    });
    try {
      final file = await _picker.pickImage(source: source, imageQuality: 85);
      if (file == null) {
        setState(() => _processing = false);
        return;
      }
      _imagePath = file.path;
      final data = await ReceiptOcrService.recognizeFromImagePath(
        file.path,
        fallbackCurrency: _currency,
      );
      _applyCandidate(data, file.path);
    } catch (e) {
      setState(() => _error = 'OCR could not read image: $e');
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  /// Demo receipt sample so reviewers can test OCR extraction and mandatory
  /// user confirmation flow even without a physical camera.
  void _runSampleReceiptOcr() {
    const sampleText = '''
THALASSA BEACH RESTAURANT
TAX INVOICE #INV-2026-4412
Date: 29/12/2026
Grilled Prawns Platter 1450.00
Wood Fired Pizza 850.00
Fresh Lime Soda x4 480.00
CGST 2.5% 69.50
SGST 2.5% 69.50
Grand Total ₹2,919.00
''';
    final parsed = ReceiptOcrService.parseReceiptText(
      sampleText,
      defaultCurrency: _currency,
    );
    _applyCandidate(parsed, 'sample_receipt_thalassa.jpg');
  }

  void _applyCandidate(OcrExtractedData data, String path) {
    final spec = SupportedCurrencies.of(data.currencyCode);
    setState(() {
      _imagePath = path;
      _extracted = data;
      _currency = data.currencyCode;
      _merchantCtrl.text = data.merchant ?? '';
      _totalCtrl.text = data.totalMinor != null
          ? (data.totalMinor! / spec.minorFactor)
              .toStringAsFixed(spec.minorDigits)
          : '';
      _taxCtrl.text = data.taxMinor != null
          ? (data.taxMinor! / spec.minorFactor).toStringAsFixed(spec.minorDigits)
          : '';
      if (data.date != null) _selectedDate = data.date!;
    });
  }

  Future<void> _confirmAndUse() async {
    int? totalMinor;
    int? taxMinor;
    try {
      if (_totalCtrl.text.trim().isNotEmpty) {
        totalMinor = SupportedCurrencies.parseToMinor(_totalCtrl.text, _currency);
      }
      if (_taxCtrl.text.trim().isNotEmpty) {
        taxMinor = SupportedCurrencies.parseToMinor(_taxCtrl.text, _currency);
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Check total/tax format: $e')),
      );
      return;
    }

    final confirmed = (_extracted ?? const OcrExtractedData()).copyWith(
      merchant: _merchantCtrl.text.trim(),
      date: _selectedDate,
      totalMinor: totalMinor,
      taxMinor: taxMinor,
      currencyCode: _currency,
      userConfirmed: true,
    );

    final uid = ref.read(easySplitProvider).currentUser?.userId;
    if (uid != null && _imagePath != null) {
      await ref.read(easySplitProvider.notifier).saveOcrJob(
            ReceiptOcrJob(
              jobId: _uuid.v4(),
              userId: uid,
              groupId: widget.groupId,
              imagePath: _imagePath!,
              status: OcrJobStatus.completed,
              extractedData: confirmed,
              createdAt: DateTime.now(),
            ),
          );
    }

    if (mounted) {
      Navigator.of(context).pop(
        ReceiptScanResult(
          imagePath: _imagePath ?? 'receipt.jpg',
          extractedData: confirmed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan Receipt (OCR)')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFE0F2FE),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              children: [
                Icon(Icons.verified_user_outlined, color: Color(0xFF0369A1)),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'OCR values are suggestions only. Always review and correct extracted amounts before confirming (SRS FR-10).',
                    style: TextStyle(fontSize: 12, color: Color(0xFF0369A1)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _processing
                      ? null
                      : () => _pickAndScan(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('Camera'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _processing
                      ? null
                      : () => _pickAndScan(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Gallery'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _processing ? null : _runSampleReceiptOcr,
            icon: const Icon(Icons.science_outlined, size: 18),
            label: const Text('Try Sample Restaurant Receipt OCR'),
          ),
          if (_processing) ...[
            const SizedBox(height: 24),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 10),
            const Center(child: Text('Extracting merchant, date & totals...')),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: EasySplitTheme.owedRed)),
          ],
          if (_imagePath != null && File(_imagePath!).existsSync()) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(_imagePath!),
                height: 180,
                fit: BoxFit.cover,
              ),
            ),
          ],
          if (_extracted != null) ...[
            const SizedBox(height: 18),
            const Text(
              'Review & Correct Extracted Fields',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _merchantCtrl,
              decoration: const InputDecoration(
                labelText: 'Merchant / Description',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _totalCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Total ($_currency)',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _taxCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Tax / GST ($_currency)',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _selectedDate,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _selectedDate = picked);
              },
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Receipt Date'),
                child: Text(DateFormat('dd MMM yyyy').format(_selectedDate)),
              ),
            ),
            if (_extracted!.lineItems.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text(
                'Detected Line Items',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Card(
                child: Column(
                  children: _extracted!.lineItems
                      .map(
                        (item) => ListTile(
                          dense: true,
                          title: Text(item.name),
                          trailing: Text(
                            SupportedCurrencies.formatMinor(
                              item.amountMinor,
                              _currency,
                            ),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _confirmAndUse,
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('Confirm & Apply to Expense'),
            ),
          ],
        ],
      ),
    );
  }
}
