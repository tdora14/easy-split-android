import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../core/ledger/split_calculator.dart';
import '../../core/models/models.dart';
import '../../state/app_providers.dart';

class SplitEditorOutput {
  const SplitEditorOutput({
    required this.splitType,
    required this.participantIds,
    required this.exactMinorByUser,
    required this.percentageByUser,
    required this.sharesByUser,
  });

  final SplitType splitType;
  final List<String> participantIds;
  final Map<String, int> exactMinorByUser;
  final Map<String, double> percentageByUser;
  final Map<String, double> sharesByUser;
}

/// S-08: Split editor screen supporting Equal, Exact, Percentage, and Shares
/// with live minor-unit validation and remainder preview (SRS FR-04 & §9).
class SplitEditorScreen extends ConsumerStatefulWidget {
  const SplitEditorScreen({
    super.key,
    required this.totalAmountMinor,
    required this.currencyCode,
    required this.allMemberIds,
    required this.initialSplitType,
    required this.initialParticipantIds,
    this.initialExactMinor = const {},
    this.initialPercentage = const {},
    this.initialShares = const {},
  });

  final int totalAmountMinor;
  final String currencyCode;
  final List<String> allMemberIds;
  final SplitType initialSplitType;
  final List<String> initialParticipantIds;
  final Map<String, int> initialExactMinor;
  final Map<String, double> initialPercentage;
  final Map<String, double> initialShares;

  @override
  ConsumerState<SplitEditorScreen> createState() => _SplitEditorScreenState();
}

class _SplitEditorScreenState extends ConsumerState<SplitEditorScreen> {
  late SplitType _splitType;
  late Set<String> _selectedIds;
  final Map<String, TextEditingController> _controllers = {};

  @override
  void initState() {
    super.initState();
    _splitType = widget.initialSplitType;
    _selectedIds = widget.initialParticipantIds.toSet();
    final spec = SupportedCurrencies.of(widget.currencyCode);
    for (final uid in widget.allMemberIds) {
      String initialText = '';
      if (_splitType == SplitType.exact &&
          widget.initialExactMinor.containsKey(uid)) {
        initialText = (widget.initialExactMinor[uid]! / spec.minorFactor)
            .toStringAsFixed(spec.minorDigits);
      } else if (_splitType == SplitType.percentage &&
          widget.initialPercentage.containsKey(uid)) {
        initialText = widget.initialPercentage[uid]!.toStringAsFixed(2);
      } else if (_splitType == SplitType.shares) {
        initialText = (widget.initialShares[uid] ?? 1.0).toString();
      }
      _controllers[uid] = TextEditingController(text: initialText);
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _prefillForType(SplitType type) {
    final active = _selectedIds.toList()..sort();
    final spec = SupportedCurrencies.of(widget.currencyCode);
    setState(() {
      _splitType = type;
      if (type == SplitType.exact && active.isNotEmpty) {
        final eq = SplitCalculator.calculate(
          expenseId: 'tmp',
          totalAmountMinor: widget.totalAmountMinor,
          splitType: SplitType.equal,
          participantIds: active,
        );
        for (final s in eq.splits) {
          _controllers[s.userId]?.text =
              (s.shareAmountMinor / spec.minorFactor)
                  .toStringAsFixed(spec.minorDigits);
        }
      } else if (type == SplitType.percentage && active.isNotEmpty) {
        final basePct = (10000 ~/ active.length);
        var rem = 10000 % active.length;
        for (final uid in active) {
          final bps = basePct + (rem > 0 ? 1 : 0);
          if (rem > 0) rem--;
          _controllers[uid]?.text = (bps / 100.0).toStringAsFixed(2);
        }
      } else if (type == SplitType.shares) {
        for (final uid in widget.allMemberIds) {
          _controllers[uid]?.text = _selectedIds.contains(uid) ? '1' : '0';
        }
      }
    });
  }

  ({
    SplitCalculationResult? result,
    String? error,
    Map<String, int> exactMap,
    Map<String, double> pctMap,
    Map<String, double> sharesMap,
  })
  _evaluate() {
    final participants = _selectedIds.toList()..sort();
    final exactMap = <String, int>{};
    final pctMap = <String, double>{};
    final sharesMap = <String, double>{};

    try {
      if (_splitType == SplitType.exact) {
        for (final uid in participants) {
          final raw = _controllers[uid]?.text.trim() ?? '';
          exactMap[uid] = raw.isEmpty
              ? 0
              : SupportedCurrencies.parseToMinor(raw, widget.currencyCode);
        }
      } else if (_splitType == SplitType.percentage) {
        for (final uid in participants) {
          final raw = _controllers[uid]?.text.trim() ?? '';
          pctMap[uid] = raw.isEmpty ? 0.0 : double.parse(raw);
        }
      } else if (_splitType == SplitType.shares) {
        for (final uid in participants) {
          final raw = _controllers[uid]?.text.trim() ?? '';
          sharesMap[uid] = raw.isEmpty ? 0.0 : double.parse(raw);
        }
      }

      final calc = SplitCalculator.calculate(
        expenseId: 'preview',
        totalAmountMinor: widget.totalAmountMinor,
        splitType: _splitType,
        participantIds: participants,
        exactMinorByUser: exactMap,
        percentageByUser: pctMap,
        sharesByUser: sharesMap,
      );
      return (
        result: calc,
        error: null,
        exactMap: exactMap,
        pctMap: pctMap,
        sharesMap: sharesMap,
      );
    } catch (e) {
      return (
        result: null,
        error: e.toString().replaceFirst('FormatException: ', ''),
        exactMap: exactMap,
        pctMap: pctMap,
        sharesMap: sharesMap,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(easySplitProvider);
    final eval = _evaluate();
    final splitByUser = {
      for (final s in eval.result?.splits ?? const <ExpenseSplit>[])
        s.userId: s.shareAmountMinor,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Split Editor'),
        actions: [
          TextButton(
            onPressed: eval.result == null
                ? null
                : () => Navigator.of(context).pop(
                      SplitEditorOutput(
                        splitType: _splitType,
                        participantIds: _selectedIds.toList()..sort(),
                        exactMinorByUser: eval.exactMap,
                        percentageByUser: eval.pctMap,
                        sharesByUser: eval.sharesMap,
                      ),
                    ),
            child: const Text('Apply'),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Total to split: ${SupportedCurrencies.formatMinor(widget.totalAmountMinor, widget.currencyCode, includeCode: true)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 10),
                SegmentedButton<SplitType>(
                  segments: const [
                    ButtonSegment(value: SplitType.equal, label: Text('Equal')),
                    ButtonSegment(value: SplitType.exact, label: Text('Exact')),
                    ButtonSegment(value: SplitType.percentage, label: Text('%')),
                    ButtonSegment(value: SplitType.shares, label: Text('Shares')),
                  ],
                  selected: {_splitType},
                  onSelectionChanged: (s) => _prefillForType(s.first),
                ),
                const SizedBox(height: 10),
                if (eval.error != null)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: EasySplitTheme.owedRed.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      eval.error!,
                      style: const TextStyle(
                        color: EasySplitTheme.owedRed,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: EasySplitTheme.receivableGreen
                          .withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      eval.result!.remainderMinor > 0
                          ? 'Valid split! ${eval.result!.remainderMinor} remainder minor unit(s) assigned deterministically.'
                          : 'Valid split! Shares match the total exactly.',
                      style: const TextStyle(
                        color: EasySplitTheme.receivableGreen,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: widget.allMemberIds.map((uid) {
                final selected = _selectedIds.contains(uid);
                final previewShare = splitByUser[uid];
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          value: selected,
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _selectedIds.add(uid);
                              } else {
                                _selectedIds.remove(uid);
                              }
                            });
                          },
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                state.displayName(uid),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                selected && previewShare != null
                                    ? 'Share: ${SupportedCurrencies.formatMinor(previewShare, widget.currencyCode)}'
                                    : (selected ? 'Enter value' : 'Excluded'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_splitType != SplitType.equal && selected)
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: _controllers[uid],
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                suffixText: _splitType == SplitType.percentage
                                    ? '%'
                                    : (_splitType == SplitType.shares
                                        ? 'x'
                                        : null),
                                prefixText: _splitType == SplitType.exact
                                    ? SupportedCurrencies.of(
                                        widget.currencyCode,
                                      ).symbol
                                    : null,
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
