import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/models.dart';
import '../../state/app_providers.dart';
import 'group_details_screen.dart';

/// S-05: Create / edit group screen with member invitation controls (SRS FR-02, §9, TC-02).
class CreateEditGroupScreen extends ConsumerStatefulWidget {
  const CreateEditGroupScreen({super.key, this.existingGroup});

  final ExpenseGroup? existingGroup;

  @override
  ConsumerState<CreateEditGroupScreen> createState() =>
      _CreateEditGroupScreenState();
}

class _CreateEditGroupScreenState extends ConsumerState<CreateEditGroupScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  final _inviteCtrl = TextEditingController();
  late String _category;
  late String _baseCurrency;
  final List<String> _pendingInvites = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final g = widget.existingGroup;
    _nameCtrl = TextEditingController(text: g?.groupName ?? '');
    _descCtrl = TextEditingController(text: g?.description ?? '');
    _category = g?.category ?? GroupCategory.defaults.first;
    _baseCurrency = g?.baseCurrency ??
        ref.read(easySplitProvider).currentUser?.defaultCurrency ??
        'INR';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _inviteCtrl.dispose();
    super.dispose();
  }

  void _addInvite() {
    final val = _inviteCtrl.text.trim();
    if (val.isEmpty) return;
    if (!_pendingInvites.contains(val)) {
      setState(() => _pendingInvites.add(val));
    }
    _inviteCtrl.clear();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final notifier = ref.read(easySplitProvider.notifier);
      if (widget.existingGroup == null) {
        final created = await notifier.createGroup(
          groupName: _nameCtrl.text,
          description: _descCtrl.text,
          category: _category,
          baseCurrency: _baseCurrency,
          inviteeIdentifiers: _pendingInvites,
        );
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => GroupDetailsScreen(groupId: created.groupId),
          ),
        );
      } else {
        await notifier.updateGroup(
          widget.existingGroup!.copyWith(
            groupName: _nameCtrl.text.trim(),
            description: _descCtrl.text.trim(),
            category: _category,
            baseCurrency: _baseCurrency,
          ),
        );
        for (final id in _pendingInvites) {
          await notifier.inviteMember(
            groupId: widget.existingGroup!.groupId,
            inviteeIdentifier: id,
          );
        }
        if (mounted) Navigator.of(context).pop();
      }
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
    final isEdit = widget.existingGroup != null;

    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? 'Edit Group' : 'Create Group')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextFormField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Group Name *',
                hintText: 'e.g. Manali Road Trip, Flat 4B, Office Team',
                prefixIcon: Icon(Icons.group_outlined),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Group name is required' : null,
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(
                labelText: 'Category',
                prefixIcon: Icon(Icons.category_outlined),
              ),
              items: GroupCategory.defaults
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _category = v);
              },
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _baseCurrency,
              decoration: const InputDecoration(
                labelText: 'Group Base Currency',
                helperText: 'Consolidated balances are calculated in this currency.',
                prefixIcon: Icon(Icons.currency_exchange_rounded),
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
                if (v != null) setState(() => _baseCurrency = v);
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _descCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
                hintText: 'What expenses will this group track?',
                prefixIcon: Icon(Icons.notes_outlined),
              ),
            ),
            const SizedBox(height: 22),
            const Text(
              'Invite Members (Email or Mobile)',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inviteCtrl,
                    decoration: const InputDecoration(
                      hintText: 'friend@example.com or +9198...',
                    ),
                    onSubmitted: (_) => _addInvite(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _addInvite,
                  child: const Text('Add'),
                ),
              ],
            ),
            if (_pendingInvites.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _pendingInvites
                    .map(
                      (id) => Chip(
                        label: Text(id),
                        onDeleted: () =>
                            setState(() => _pendingInvites.remove(id)),
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 28),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check_rounded),
              label: Text(isEdit ? 'Save Group Settings' : 'Create Group'),
            ),
          ],
        ),
      ),
    );
  }
}
