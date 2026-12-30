import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/ledger/currency_converter.dart';
import '../../core/ledger/split_calculator.dart';
import '../../core/models/models.dart';
import '../../state/app_providers.dart';
import '../ocr/receipt_scanner_screen.dart';
import 'split_editor_screen.dart';

/// S-07: Add / Edit expense screen with OCR launch, multi-currency conversion
/// preview, split editor integration, and confirmation summary before save
/// (SRS FR-03, FR-04, FR-10, FR-11, §9.2). Intentionally ad-free (FR-13).
class AddExpenseScreen extends ConsumerStatefulWidget {
  const AddExpenseScreen({
    super.key,
    required this.initialGroupId,
    this.existingExpense,
  });

  final String initialGroupId;
  final ExpenseRecord? existingExpense;

  @override
  ConsumerState<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends ConsumerState<AddExpenseScreen> {
  final _formKey = GlobalKey<FormState>();
  late String _groupId;
  late String _currencyCode;
  late String _category;
  late String _paidBy;
  late DateTime _expenseDate;
  late SplitType _splitType;
  List<String> _participantIds = [];
  Map<String, int> _exactMinorByUser = {};
  Map<String, double> _percentageByUser = {};
  Map<String, double> _sharesByUser = {};
  String? _receiptPath;
  bool _saving = false;

  late final TextEditingController _descCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _notesCtrl;

  @override
  void initState() {
    super.initState();
    final state = ref.read(easySplitProvider);
    final existing = widget.existingExpense;
    _groupId = existing?.groupId ?? widget.initialGroupId;
    final group = state.groups.firstWhere(
      (g) => g.groupId == _groupId,
      orElse: () => state.groups.first,
    );
    _groupId = group.groupId;

    final activeMembers = (state.membersByGroup[_groupId] ?? const [])
        .where((m) => m.status == MembershipStatus.active)
        .map((m) => m.userId)
        .toList();

    _currencyCode = existing?.currencyCode ?? group.baseCurrency;
    _category = existing?.category ?? ExpenseCategory.defaults.first;
    _paidBy = existing?.paidBy ?? state.currentUser?.userId ?? activeMembers.first;
    _expenseDate = existing?.expenseDate ?? DateTime.now();
    _splitType = existing?.splitType ?? SplitType.equal;
    _receiptPath = existing?.receiptUrl;

    if (existing != null) {
      _participantIds = existing.splits.map((s) => s.userId).toList();
      _exactMinorByUser = {
        for (final s in existing.splits) s.userId: s.shareAmountMinor,
      };
      _percentageByUser = {
        for (final s in existing.splits)
          if (s.percentage != null) s.userId: s.percentage!,
      };
      _sharesByUser = {
        for (final s in existing.splits)
          if (s.shares != null) s.userId: s.shares!,
      };
    } else {
      _participantIds = List<String>.from(activeMembers);
    }

    _descCtrl = TextEditingController(text: existing?.description ?? '');
    final spec = SupportedCurrencies.of(_currencyCode);
    _amountCtrl = TextEditingController(
      text: existing != null
          ? (existing.totalAmountMinor / spec.minorFactor)
              .toStringAsFixed(spec.minorDigits)
          : '',
    );
    _notesCtrl = TextEditingController(text: existing?.notes ?? '');
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    _amountCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  int? get _parsedAmountMinor {
    final text = _amountCtrl.text.trim();
    if (text.isEmpty) return null;
    try {
      final val = SupportedCurrencies.parseToMinor(text, _currencyCode);
      return val > 0 ? val : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _openSplitEditor(List<String> groupMemberIds) async {
    final amountMinor = _parsedAmountMinor;
    if (amountMinor == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid expense amount before editing splits.'),
        ),
      );
      return;
    }

    final result = await Navigator.of(context).push<SplitEditorOutput>(
      MaterialPageRoute(
        builder: (_) => SplitEditorScreen(
          totalAmountMinor: amountMinor,
          currencyCode: _currencyCode,
          allMemberIds: groupMemberIds,
          initialSplitType: _splitType,
          initialParticipantIds: _participantIds,
          initialExactMinor: _exactMinorByUser,
          initialPercentage: _percentageByUser,
          initialShares: _sharesByUser,
        ),
      ),
    );

    if (result != null) {
      setState(() {
        _splitType = result.splitType;
        _participantIds = result.participantIds;
        _exactMinorByUser = result.exactMinorByUser;
        _percentageByUser = result.percentageByUser;
        _sharesByUser = result.sharesByUser;
      });
    }
  }

  Future<void> _openReceiptScanner() async {
    final result = await Navigator.of(context).push<ReceiptScanResult>(
      MaterialPageRoute(
        builder: (_) => ReceiptScannerScreen(
          groupId: _groupId,
          defaultCurrency: _currencyCode,
        ),
      ),
    );
    if (result != null && result.extractedData.userConfirmed) {
      final data = result.extractedData;
      setState(() {
        _receiptPath = result.imagePath;
        if (data.merchant != null && data.merchant!.isNotEmpty) {
          _descCtrl.text = data.merchant!;
        }
        _currencyCode = data.currencyCode;
        if (data.totalMinor != null && data.totalMinor! > 0) {
          final spec = SupportedCurrencies.of(data.currencyCode);
          _amountCtrl.text = (data.totalMinor! / spec.minorFactor)
              .toStringAsFixed(spec.minorDigits);
        }
        if (data.date != null) {
          _expenseDate = data.date!;
        }
      });
    }
  }

  Future<void> _reviewAndSave() async {
    if (!_formKey.currentState!.validate()) return;
    final amountMinor = _parsedAmountMinor;
    if (amountMinor == null) return;

    // Validate splits before showing review sheet (SRS FR-04 & §9.2).
    SplitCalculationResult preview;
    try {
      preview = SplitCalculator.calculate(
        expenseId: 'preview',
        totalAmountMinor: amountMinor,
        splitType: _splitType,
        participantIds: _participantIds,
        exactMinorByUser: _exactMinorByUser,
        percentageByUser: _percentageByUser,
        sharesByUser: _sharesByUser,
      );
    } on SplitValidationException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
      return;
    }

    final state = ref.read(easySplitProvider);
    final group = state.groups.firstWhere((g) => g.groupId == _groupId);

    // Show mandatory confirmation summary before saving (SRS FR-04 & §9.2).
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Confirm Expense & Shares',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Text(
                '${_descCtrl.text.trim()} • ${SupportedCurrencies.formatMinor(amountMinor, _currencyCode, includeCode: true)}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              Text(
                'Paid by ${state.shortName(_paidBy)} • Group: ${group.groupName} • Split: ${_splitType.name.toUpperCase()}',
                style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
              ),
              if (preview.remainderMinor > 0) ...[
                const SizedBox(height: 6),
                Text(
                  'Deterministic rounding: ${preview.remainderMinor} minor unit(s) distributed cleanly so shares sum exactly to total.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: EasySplitTheme.brandPrimary,
                  ),
                ),
              ],
              const Divider(height: 20),
              ...preview.splits.map(
                (s) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(state.displayName(s.userId)),
                      Text(
                        SupportedCurrencies.formatMinor(
                          s.shareAmountMinor,
                          _currencyCode,
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Confirm & Save Expense'),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true) return;
    setState(() => _saving = true);
    try {
      final notifier = ref.read(easySplitProvider.notifier);
      if (widget.existingExpense == null) {
        await notifier.createExpense(
          groupId: _groupId,
          description: _descCtrl.text,
          totalAmountMinor: amountMinor,
          currencyCode: _currencyCode,
          paidBy: _paidBy,
          category: _category,
          splitType: _splitType,
          expenseDate: _expenseDate,
          participantIds: _participantIds,
          exactMinorByUser: _exactMinorByUser,
          percentageByUser: _percentageByUser,
          sharesByUser: _sharesByUser,
          receiptUrl: _receiptPath,
          notes: _notesCtrl.text,
        );
      } else {
        await notifier.updateExpense(
          expenseId: widget.existingExpense!.expenseId,
          groupId: _groupId,
          description: _descCtrl.text,
          totalAmountMinor: amountMinor,
          currencyCode: _currencyCode,
          paidBy: _paidBy,
          category: _category,
          splitType: _splitType,
          expenseDate: _expenseDate,
          participantIds: _participantIds,
          exactMinorByUser: _exactMinorByUser,
          percentageByUser: _percentageByUser,
          sharesByUser: _sharesByUser,
          receiptUrl: _receiptPath,
          notes: _notesCtrl.text,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(easySplitProvider);
    final group = state.groups.firstWhere((g) => g.groupId == _groupId);
    final groupMemberIds = (state.membersByGroup[_groupId] ?? const [])
        .where((m) => m.status == MembershipStatus.active)
        .map((m) => m.userId)
        .toList();

    final parsedMinor = _parsedAmountMinor;
    CurrencyConversionSnapshot? liveConversion;
    if (parsedMinor != null &&
        _currencyCode.toUpperCase() != group.baseCurrency.toUpperCase()) {
      liveConversion = CurrencyConverter.buildExpenseSnapshot(
        originalAmountMinor: parsedMinor,
        originalCurrency: _currencyCode,
        groupBaseCurrency: group.baseCurrency,
        customRates: state.exchangeRates,
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.existingExpense == null ? 'Add Expense' : 'Edit Expense',
        ),
        actions: [
          TextButton.icon(
            onPressed: _openReceiptScanner,
            icon: const Icon(Icons.document_scanner_outlined, size: 18),
            label: const Text('Scan Receipt'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            DropdownButtonFormField<String>(
              initialValue: _groupId,
              decoration: const InputDecoration(
                labelText: 'Group',
                prefixIcon: Icon(Icons.groups_outlined),
              ),
              items: state.groups
                  .where((g) => g.status == GroupStatus.active)
                  .map(
                    (g) => DropdownMenuItem(
                      value: g.groupId,
                      child: Text('${g.groupName} (${g.baseCurrency})'),
                    ),
                  )
                  .toList(),
              onChanged: widget.existingExpense != null
                  ? null
                  : (v) {
                      if (v == null) return;
                      final newMembers = (state.membersByGroup[v] ?? const [])
                          .where((m) => m.status == MembershipStatus.active)
                          .map((m) => m.userId)
                          .toList();
                      final newGroup =
                          state.groups.firstWhere((g) => g.groupId == v);
                      setState(() {
                        _groupId = v;
                        _currencyCode = newGroup.baseCurrency;
                        _participantIds = newMembers;
                        if (!newMembers.contains(_paidBy) &&
                            newMembers.isNotEmpty) {
                          _paidBy = newMembers.first;
                        }
                      });
                    },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _descCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Description *',
                hintText: 'e.g. Dinner at Thalassa, Uber to Airport',
                prefixIcon: Icon(Icons.edit_note_rounded),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Enter a description' : null,
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 112,
                  child: DropdownButtonFormField<String>(
                    initialValue: _currencyCode,
                    decoration: const InputDecoration(labelText: 'Currency'),
                    items: SupportedCurrencies.all.values
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.code,
                            child: Text('${c.code} ${c.symbol}'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _currencyCode = v);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Amount *',
                      hintText: '0.00',
                      prefixText: '${SupportedCurrencies.of(_currencyCode).symbol} ',
                    ),
                    onChanged: (_) => setState(() {}),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return 'Enter amount';
                      }
                      if (_parsedAmountMinor == null) {
                        return 'Enter a valid positive amount';
                      }
                      return null;
                    },
                  ),
                ),
              ],
            ),
            if (liveConversion != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFE0F2FE),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Converted to group currency (${liveConversion.baseCurrency}): '
                  '${SupportedCurrencies.formatMinor(liveConversion.convertedTotalMinor, liveConversion.baseCurrency)} '
                  'at rate 1 $_currencyCode = ${liveConversion.conversionRate} ${liveConversion.baseCurrency} '
                  '(${liveConversion.rateSource}). Fixed at save time.',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF0369A1)),
                ),
              ),
            ],
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: groupMemberIds.contains(_paidBy)
                  ? _paidBy
                  : groupMemberIds.first,
              decoration: const InputDecoration(
                labelText: 'Paid By',
                prefixIcon: Icon(Icons.person_outline),
              ),
              items: groupMemberIds
                  .map(
                    (uid) => DropdownMenuItem(
                      value: uid,
                      child: Text(state.displayName(uid)),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _paidBy = v);
              },
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _category,
                    decoration: const InputDecoration(
                      labelText: 'Category',
                      prefixIcon: Icon(Icons.label_outline),
                    ),
                    items: ExpenseCategory.defaults
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _category = v);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _expenseDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now().add(const Duration(days: 1)),
                      );
                      if (picked != null) setState(() => _expenseDate = picked);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Date',
                        prefixIcon: Icon(Icons.calendar_today_outlined),
                      ),
                      child: Text(DateFormat('dd MMM yyyy').format(_expenseDate)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Split summary card opening S-08 Split Editor
            Card(
              child: ListTile(
                leading: const Icon(
                  Icons.pie_chart_outline_rounded,
                  color: EasySplitTheme.brandPrimary,
                ),
                title: Text(
                  'Split: ${_splitType.name.toUpperCase()} (${_participantIds.length} participants)',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text('Tap to configure equal, exact, %, or shares'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _openSplitEditor(groupMemberIds),
              ),
            ),
            if (_receiptPath != null) ...[
              const SizedBox(height: 10),
              Chip(
                avatar: const Icon(Icons.receipt_outlined, size: 18),
                label: Text('Receipt attached: ${_receiptPath!.split('/').last}'),
                onDeleted: () => setState(() => _receiptPath = null),
              ),
            ],
            const SizedBox(height: 14),
            TextFormField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                prefixIcon: Icon(Icons.notes_outlined),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _saving ? null : _reviewAndSave,
              icon: const Icon(Icons.check_circle_outline),
              label: Text(
                widget.existingExpense == null
                    ? 'Review & Save Expense'
                    : 'Review & Update Expense',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
