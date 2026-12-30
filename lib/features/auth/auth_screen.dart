import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/services/upi_service.dart';
import '../../state/app_providers.dart';

/// S-02: Login and registration screen (SRS FR-01, §9, TC-01).
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, this.initialRegisterMode = false});

  final bool initialRegisterMode;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  late bool _isRegister;
  bool _useMobileOtp = false;
  bool _acceptedPolicies = true;
  String _selectedCurrency = 'INR';
  String? _error;
  bool _submitting = false;

  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _secretCtrl = TextEditingController();
  final _upiCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _isRegister = widget.initialRegisterMode;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _mobileCtrl.dispose();
    _secretCtrl.dispose();
    _upiCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isRegister && !_acceptedPolicies) {
      setState(() {
        _error =
            'Please review and accept the Privacy Policy & Terms to create an account.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final notifier = ref.read(easySplitProvider.notifier);
      if (_isRegister) {
        await notifier.register(
          fullName: _nameCtrl.text,
          email: _useMobileOtp ? null : _emailCtrl.text,
          mobileNumber: _useMobileOtp ? _mobileCtrl.text : _mobileCtrl.text.trim().isEmpty ? null : _mobileCtrl.text,
          passwordOrOtp: _secretCtrl.text,
          defaultCurrency: _selectedCurrency,
          upiId: _upiCtrl.text.trim().isEmpty ? null : _upiCtrl.text.trim(),
        );
      } else {
        final identifier = _useMobileOtp ? _mobileCtrl.text : _emailCtrl.text;
        await notifier.login(
          identifier: identifier,
          passwordOrOtp: _secretCtrl.text,
        );
      }
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _showRecoveryDialog() async {
    final ctrl = TextEditingController(
      text: _useMobileOtp ? _mobileCtrl.text : _emailCtrl.text,
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Account Recovery'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Registered Email or Mobile',
            hintText: 'aarav@easysplit.demo',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                final msg = await ref
                    .read(easySplitProvider.notifier)
                    .requestAccountRecovery(ctrl.text);
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(msg)),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString())),
                  );
                }
              }
            },
            child: const Text('Send Recovery Link'),
          ),
        ],
      ),
    );
  }

  void _showConsentSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => const Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Privacy Policy & Data Protection',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 10),
              Text(
                '• Easy Split collects only your profile details, group expenses, and settlement records needed to calculate balances.\n'
                '• We NEVER store UPI PINs, bank passwords, or card credentials.\n'
                '• Receipt images are access-controlled for group members only.\n'
                '• You can manage notification, OCR, analytics, and ad consent anytime in Profile → Settings, or request account deletion.\n'
                '• Grievance contact: privacy@easysplit.app',
                style: TextStyle(height: 1.5, color: Color(0xFF334155)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isRegister ? 'Create Account' : 'Sign In'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: false,
                      label: Text('Email'),
                      icon: Icon(Icons.email_outlined),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text('Mobile + OTP'),
                      icon: Icon(Icons.phone_android_outlined),
                    ),
                  ],
                  selected: {_useMobileOtp},
                  onSelectionChanged: (s) =>
                      setState(() => _useMobileOtp = s.first),
                ),
                const SizedBox(height: 20),
                if (_isRegister) ...[
                  TextFormField(
                    controller: _nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Full Name *',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter your full name'
                        : null,
                  ),
                  const SizedBox(height: 14),
                ],
                if (!_useMobileOtp)
                  TextFormField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email Address *',
                      hintText: 'aarav@easysplit.demo',
                      prefixIcon: Icon(Icons.alternate_email),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty || !v.contains('@')) {
                        return 'Enter a valid email address';
                      }
                      return null;
                    },
                  )
                else
                  TextFormField(
                    controller: _mobileCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Mobile Number *',
                      hintText: '+919876543210',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().length < 10) {
                        return 'Enter a valid 10+ digit mobile number';
                      }
                      return null;
                    },
                  ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _secretCtrl,
                  obscureText: !_useMobileOtp,
                  keyboardType: _useMobileOtp
                      ? TextInputType.number
                      : TextInputType.visiblePassword,
                  decoration: InputDecoration(
                    labelText: _useMobileOtp
                        ? 'Verification OTP (Demo: 123456) *'
                        : 'Password (Demo: 123456) *',
                    prefixIcon: Icon(
                      _useMobileOtp ? Icons.sms_outlined : Icons.lock_outline,
                    ),
                  ),
                  validator: (v) => (v == null || v.trim().length < 4)
                      ? 'Minimum 4 characters required'
                      : null,
                ),
                if (_isRegister) ...[
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedCurrency,
                    decoration: const InputDecoration(
                      labelText: 'Preferred Currency',
                      prefixIcon: Icon(Icons.currency_rupee_rounded),
                    ),
                    items: SupportedCurrencies.all.values
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.code,
                            child: Text('${c.code} (${c.symbol}) — ${c.name}'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedCurrency = v);
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _upiCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Optional UPI ID (VPA)',
                      hintText: 'yourname@okhdfcbank',
                      helperText:
                          'Used only to pre-fill recipient details during UPI hand-off. Never enter a UPI PIN.',
                      prefixIcon: Icon(Icons.qr_code_rounded),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      if (!UpiService.isValidUpiId(v)) {
                        return 'Enter a valid UPI ID (e.g. name@bank)';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    value: _acceptedPolicies,
                    onChanged: (v) =>
                        setState(() => _acceptedPolicies = v ?? false),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'I agree to the ',
                          style: TextStyle(fontSize: 13),
                        ),
                        InkWell(
                          onTap: _showConsentSheet,
                          child: const Text(
                            'Privacy Policy & Data Consent',
                            style: TextStyle(
                              fontSize: 13,
                              color: EasySplitTheme.brandPrimary,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: EasySplitTheme.owedRed.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: EasySplitTheme.owedRed.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline,
                          color: EasySplitTheme.owedRed,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _error!,
                            style: const TextStyle(
                              color: EasySplitTheme.owedRed,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(_isRegister ? 'Create Account' : 'Sign In'),
                ),
                const SizedBox(height: 10),
                if (!_isRegister)
                  TextButton(
                    onPressed: _showRecoveryDialog,
                    child: const Text('Forgot password / Account recovery?'),
                  ),
                TextButton(
                  onPressed: () => setState(() {
                    _isRegister = !_isRegister;
                    _error = null;
                  }),
                  child: Text(
                    _isRegister
                        ? 'Already have an account? Sign In'
                        : 'New to Easy Split? Create Account',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
