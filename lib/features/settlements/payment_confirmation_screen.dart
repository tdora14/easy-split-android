import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/services/upi_service.dart';
import '../../state/app_providers.dart';

/// S-11: Payment confirmation & UPI hand-off screen (SRS FR-07, FR-08, §10, TC-07–TC-09).
/// Intentionally ad-free (SRS FR-13).
class PaymentConfirmationScreen extends ConsumerStatefulWidget {
  const PaymentConfirmationScreen({
    super.key,
    required this.groupId,
    this.initialPaidBy,
    this.initialPaidTo,
    this.initialAmountMinor,
  });

  final String groupId;
  final String? initialPaidBy;
  final String? initialPaidTo;
  final int? initialAmountMinor;

  @override
  ConsumerState<PaymentConfirmationScreen> createState() =>
      _PaymentConfirmationScreenState();
}

class _PaymentConfirmationScreenState
    extends ConsumerState<PaymentConfirmationScreen> {
  final _formKey = GlobalKey<FormState>();
  static const _uuid = Uuid();

  late String _paidBy;
  late String _paidTo;
  late String _currencyCode;
  PaymentMode _paymentMode = PaymentMode.upi;
  bool _confirmImmediatelyForManual = true;
  late String _idempotencyKey;
  bool _upiLaunched = false;
  bool _submitting = false;
  String? _handoffMessage;

  late final TextEditingController _amountCtrl;
  late final TextEditingController _upiCtrl;
  final _refCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final state = ref.read(easySplitProvider);
    final group = state.groups.firstWhere((g) => g.groupId == widget.groupId);
    final activeIds = (state.membersByGroup[widget.groupId] ?? const [])
        .where((m) => m.status == MembershipStatus.active)
        .map((m) => m.userId)
        .toList();

    _currencyCode = group.baseCurrency;
    _paidBy = widget.initialPaidBy ?? state.currentUser?.userId ?? activeIds.first;
    _paidTo = widget.initialPaidTo ??
        activeIds.firstWhere((id) => id != _paidBy, orElse: () => activeIds.first);
    _idempotencyKey = 'set_${_uuid.v4()}';

    final spec = SupportedCurrencies.of(_currencyCode);
    _amountCtrl = TextEditingController(
      text: widget.initialAmountMinor != null
          ? (widget.initialAmountMinor! / spec.minorFactor)
              .toStringAsFixed(spec.minorDigits)
          : '',
    );
    _upiCtrl = TextEditingController(
      text: state.usersById[_paidTo]?.upiId ?? '',
    );
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _upiCtrl.dispose();
    _refCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  int? get _parsedAmountMinor {
    try {
      final val = SupportedCurrencies.parseToMinor(_amountCtrl.text, _currencyCode);
      return val > 0 ? val : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _launchUpiAndRecordPending() async {
    if (!_formKey.currentState!.validate()) return;
    final amountMinor = _parsedAmountMinor;
    if (amountMinor == null) return;

    final recipientName =
        ref.read(easySplitProvider).shortName(_paidTo);
    final upiId = _upiCtrl.text.trim();
    if (!UpiService.isValidUpiId(upiId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid recipient UPI ID (e.g. name@okhdfcbank).'),
        ),
      );
      return;
    }

    // SRS FR-07: Explicit review dialog before handing off to UPI app.
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Review UPI Payment Details'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Recipient: $recipientName'),
            Text('UPI ID: $upiId', style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(
              'Amount: ${SupportedCurrencies.formatMinor(amountMinor, _currencyCode, includeCode: true)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            const Text(
              'Important: Opening a UPI app is only a payment hand-off. Your settlement will remain PENDING until you enter the transaction reference and confirm completion.',
              style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Open UPI App'),
          ),
        ],
      ),
    );
    if (proceed != true) return;

    setState(() => _submitting = true);
    try {
      final result = await UpiService.launchUpiApp(
        payeeVpa: upiId,
        payeeName: recipientName,
        amountMinor: amountMinor,
        transactionRef: _idempotencyKey.substring(0, 16),
        note: _noteCtrl.text.trim().isEmpty
            ? 'Easy Split settlement'
            : _noteCtrl.text.trim(),
      );

      // Record PENDING settlement idempotently (SRS FR-07, §10, TC-08, TC-09).
      await ref.read(easySplitProvider.notifier).recordSettlement(
            groupId: widget.groupId,
            paidBy: _paidBy,
            paidTo: _paidTo,
            amountMinor: amountMinor,
            currencyCode: _currencyCode,
            paymentMode: PaymentMode.upi,
            idempotencyKey: _idempotencyKey,
            transactionReference: _refCtrl.text.trim().isEmpty
                ? 'UPI-HANDOFF-PENDING'
                : _refCtrl.text.trim(),
            note: _noteCtrl.text.trim().isEmpty
                ? 'UPI hand-off initiated — awaiting confirmation'
                : _noteCtrl.text.trim(),
            recipientUpiId: upiId,
            confirmImmediately: false,
          );

      setState(() {
        _upiLaunched = true;
        _handoffMessage = result.launched
            ? 'UPI app opened. Settlement saved as PENDING confirmation. Enter your UTR reference below once your transfer succeeds.'
            : (result.errorMessage ??
                'Saved as PENDING. No UPI app detected on this device.');
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _saveSettlement() async {
    if (!_formKey.currentState!.validate()) return;
    final amountMinor = _parsedAmountMinor;
    if (amountMinor == null) return;

    setState(() => _submitting = true);
    try {
      final record = await ref.read(easySplitProvider.notifier).recordSettlement(
            groupId: widget.groupId,
            paidBy: _paidBy,
            paidTo: _paidTo,
            amountMinor: amountMinor,
            currencyCode: _currencyCode,
            paymentMode: _paymentMode,
            idempotencyKey: _idempotencyKey,
            transactionReference: _refCtrl.text.trim(),
            note: _noteCtrl.text.trim(),
            recipientUpiId:
                _paymentMode == PaymentMode.upi ? _upiCtrl.text.trim() : null,
            confirmImmediately: _paymentMode != PaymentMode.upi &&
                _confirmImmediatelyForManual,
          );

      if (_upiLaunched && _refCtrl.text.trim().isNotEmpty) {
        await ref.read(easySplitProvider.notifier).updateSettlementStatus(
              groupId: widget.groupId,
              settlementId: record.settlementId,
              newStatus: PaymentStatus.pending,
              transactionReference: _refCtrl.text.trim(),
            );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              record.paymentStatus == PaymentStatus.confirmed
                  ? 'Settlement confirmed and balances updated!'
                  : 'Settlement saved as PENDING confirmation.',
            ),
          ),
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(easySplitProvider);
    final activeIds = (state.membersByGroup[widget.groupId] ?? const [])
        .where((m) => m.status == MembershipStatus.active)
        .map((m) => m.userId)
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Settle Up & Payment')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            DropdownButtonFormField<String>(
              initialValue: activeIds.contains(_paidBy) ? _paidBy : activeIds.first,
              decoration: const InputDecoration(labelText: 'Payer (Who paid)'),
              items: activeIds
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
            DropdownButtonFormField<String>(
              initialValue: activeIds.contains(_paidTo) ? _paidTo : activeIds.last,
              decoration: const InputDecoration(labelText: 'Recipient (Paid to)'),
              items: activeIds
                  .map(
                    (uid) => DropdownMenuItem(
                      value: uid,
                      child: Text(state.displayName(uid)),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _paidTo = v;
                  _upiCtrl.text = state.usersById[v]?.upiId ?? '';
                });
              },
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 108,
                  child: DropdownButtonFormField<String>(
                    initialValue: _currencyCode,
                    decoration: const InputDecoration(labelText: 'Currency'),
                    items: SupportedCurrencies.all.values
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.code,
                            child: Text(c.code),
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
                      labelText: 'Amount (Partial or Full) *',
                      prefixText: '${SupportedCurrencies.of(_currencyCode).symbol} ',
                    ),
                    validator: (_) =>
                        _parsedAmountMinor == null ? 'Enter valid amount' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Payment Mode',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            const SizedBox(height: 8),
            SegmentedButton<PaymentMode>(
              segments: const [
                ButtonSegment(value: PaymentMode.upi, label: Text('UPI')),
                ButtonSegment(value: PaymentMode.cash, label: Text('Cash')),
                ButtonSegment(value: PaymentMode.bank, label: Text('Bank')),
                ButtonSegment(value: PaymentMode.other, label: Text('Other')),
              ],
              selected: {_paymentMode},
              onSelectionChanged: (s) => setState(() => _paymentMode = s.first),
            ),
            const SizedBox(height: 16),
            if (_paymentMode == PaymentMode.upi) ...[
              TextFormField(
                controller: _upiCtrl,
                decoration: const InputDecoration(
                  labelText: 'Recipient UPI ID (VPA) *',
                  hintText: 'recipient@okhdfcbank',
                  prefixIcon: Icon(Icons.qr_code_rounded),
                ),
                validator: (v) {
                  if (_paymentMode != PaymentMode.upi) return null;
                  if (!UpiService.isValidUpiId(v)) {
                    return 'Enter a valid UPI ID (e.g. name@bank)';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: EasySplitTheme.pendingAmber.withValues(alpha: 0.4),
                  ),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: EasySplitTheme.pendingAmber,
                      size: 20,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'UPI Policy (SRS §10): Launching a UPI app is only a payment hand-off. Easy Split NEVER stores UPI PINs and will keep the payment PENDING until verified/confirmed.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF78350F)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _submitting ? null : _launchUpiAndRecordPending,
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('Review & Launch UPI App'),
              ),
            ] else ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Mark manual settlement as Confirmed now'),
                subtitle: const Text(
                  'Turn off to keep as Pending until the recipient verifies.',
                ),
                value: _confirmImmediatelyForManual,
                onChanged: (v) =>
                    setState(() => _confirmImmediatelyForManual = v),
              ),
            ],
            if (_handoffMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFE0F2FE),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _handoffMessage!,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF0369A1)),
                ),
              ),
            ],
            const SizedBox(height: 14),
            TextFormField(
              controller: _refCtrl,
              decoration: const InputDecoration(
                labelText: 'UTR / Transaction Reference (optional)',
                hintText: 'e.g. UTR436512098712 or IMPS ref',
                prefixIcon: Icon(Icons.tag_rounded),
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                prefixIcon: Icon(Icons.notes_outlined),
              ),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _submitting ? null : _saveSettlement,
              icon: const Icon(Icons.check_rounded),
              label: Text(
                _paymentMode == PaymentMode.upi
                    ? 'Save Pending UPI Settlement'
                    : (_confirmImmediatelyForManual
                        ? 'Record Confirmed Settlement'
                        : 'Save Pending Settlement'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
