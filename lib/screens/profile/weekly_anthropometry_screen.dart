import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme_extension.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../services/anthropometry_service.dart';

class WeeklyAnthropometryScreen extends StatefulWidget {
  final bool popOnSave;

  const WeeklyAnthropometryScreen({super.key, this.popOnSave = false});

  @override
  State<WeeklyAnthropometryScreen> createState() =>
      _WeeklyAnthropometryScreenState();
}

class _WeeklyAnthropometryScreenState extends State<WeeklyAnthropometryScreen> {
  final _formKey = GlobalKey<FormState>();
  final _weightCtrl = TextEditingController();
  final _waistCtrl = TextEditingController();
  final _weekCtrl = TextEditingController();

  DateTime _selectedDate = DateTime.now();
  bool _submitting = false;
  bool _loadingHistory = true;
  String? _historyError;
  bool _savedThisSession = false;
  List<AnthropometryRecord> _history = [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _waistCtrl.dispose();
    _weekCtrl.dispose();
    super.dispose();
  }

  String _formatDate(DateTime d) {
    final y = d.year.toString();
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Future<void> _loadHistory() async {
    setState(() {
      _loadingHistory = true;
      _historyError = null;
    });
    try {
      final token = context.read<AuthProvider>().token ?? '';
      if (token.isEmpty) {
        setState(() {
          _history = [];
          _loadingHistory = false;
        });
        return;
      }
      final items = await AnthropometryService.fetchHistory(token);
      if (!mounted) return;
      setState(() {
        _history = items.reversed.toList();
        _loadingHistory = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _historyError = e.toString();
        _loadingHistory = false;
      });
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 7)),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
    }
  }

  double? _parseDecimal(String raw) {
    final cleaned = raw.trim().replaceAll(',', '.');
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final token = context.read<AuthProvider>().token ?? '';

    final pesoKg = _parseDecimal(_weightCtrl.text)!;
    final cinturaCm = _parseDecimal(_waistCtrl.text);
    final weekText = _weekCtrl.text.trim();
    final semanaNumero = weekText.isEmpty ? null : int.tryParse(weekText);
    final fechaRegistro = _formatDate(_selectedDate);

    setState(() => _submitting = true);
    try {
      await AnthropometryService.createRecord(
        token: token,
        pesoKg: pesoKg,
        cinturaCm: cinturaCm,
        semanaNumero: semanaNumero,
        fechaRegistro: fechaRegistro,
      );
      if (!mounted) return;
      _savedThisSession = true;
      _weightCtrl.clear();
      _waistCtrl.clear();
      _weekCtrl.clear();
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.anthropometrySaveSuccess)),
      );
      if (widget.popOnSave) {
        navigator.pop(true);
        return;
      }
      await _loadHistory();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.anthropometrySaveError)),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.themeColors;
    final l10n = AppLocalizations.of(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_savedThisSession);
        }
      },
      child: Scaffold(
        backgroundColor: theme.bg,
        appBar: AppBar(
          backgroundColor: theme.bg,
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back_ios_new, color: theme.white, size: 18),
            onPressed: () => Navigator.of(context).pop(_savedThisSession),
          ),
          title: Text(
            l10n.anthropometryTitle,
            style: TextStyle(
              color: theme.white,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        body: RefreshIndicator(
          color: theme.primary,
          backgroundColor: theme.card,
          onRefresh: _loadHistory,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.anthropometrySubtitle,
                  style: TextStyle(color: theme.grey, fontSize: 13),
                ),
                const SizedBox(height: 16),
                _buildFormCard(theme, l10n),
                const SizedBox(height: 24),
                Text(
                  l10n.anthropometryHistoryTitle,
                  style: TextStyle(
                    color: theme.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                _buildHistorySection(theme, l10n),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(
    AppThemeExtensionWrapper theme,
    String hint,
  ) =>
      InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: theme.grey, fontSize: 13),
        filled: true,
        fillColor: theme.cardDark,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: theme.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: theme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: theme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: theme.redMid),
        ),
      );

  Widget _buildFormCard(
    AppThemeExtensionWrapper theme,
    AppLocalizations l10n,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.border),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _FieldLabel(label: l10n.anthropometryWeightLabel, theme: theme),
            const SizedBox(height: 6),
            TextFormField(
              controller: _weightCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(color: theme.white, fontSize: 14),
              decoration: _inputDecoration(theme, l10n.anthropometryWeightHint),
              validator: (v) {
                if (v == null || v.trim().isEmpty) {
                  return l10n.anthropometryWeightRequired;
                }
                final parsed = _parseDecimal(v);
                if (parsed == null || parsed <= 0) {
                  return l10n.anthropometryWeightInvalid;
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            _FieldLabel(label: l10n.anthropometryWaistLabel, theme: theme),
            const SizedBox(height: 6),
            TextFormField(
              controller: _waistCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(color: theme.white, fontSize: 14),
              decoration: _inputDecoration(theme, l10n.anthropometryWaistHint),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return null;
                final parsed = _parseDecimal(v);
                if (parsed == null || parsed <= 0) {
                  return l10n.anthropometryWaistInvalid;
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FieldLabel(
                        label: l10n.anthropometryWeekLabel,
                        theme: theme,
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _weekCtrl,
                        keyboardType: TextInputType.number,
                        style: TextStyle(color: theme.white, fontSize: 14),
                        decoration:
                            _inputDecoration(theme, l10n.anthropometryWeekHint),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FieldLabel(
                        label: l10n.anthropometryDateLabel,
                        theme: theme,
                      ),
                      const SizedBox(height: 6),
                      GestureDetector(
                        onTap: _pickDate,
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: theme.cardDark,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: theme.border),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.calendar_today_outlined,
                                color: theme.primary,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _formatDate(_selectedDate),
                                  style: TextStyle(
                                    color: theme.white,
                                    fontSize: 13,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: theme.disabledBg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Text(
                        l10n.anthropometrySaveBtn,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistorySection(
    AppThemeExtensionWrapper theme,
    AppLocalizations l10n,
  ) {
    if (_loadingHistory) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_historyError != null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.border),
        ),
        child: Column(
          children: [
            Text(
              l10n.anthropometryHistoryError,
              style: TextStyle(color: theme.redText, fontSize: 13),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _loadHistory,
              child: Text(l10n.profileMenuWeeklyAnthropometry),
            ),
          ],
        ),
      );
    }

    if (_history.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: theme.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.border),
        ),
        child: Text(
          l10n.anthropometryHistoryEmpty,
          textAlign: TextAlign.center,
          style: TextStyle(color: theme.grey, fontSize: 13),
        ),
      );
    }

    return Column(
      children: _history.map((item) {
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.border),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.monitor_weight_outlined,
                  color: theme.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${item.pesoKg.toStringAsFixed(1)} kg',
                          style: TextStyle(
                            color: theme.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (item.cinturaCm != null) ...[
                          const SizedBox(width: 10),
                          Text(
                            '•  ${item.cinturaCm!.toStringAsFixed(1)} cm',
                            style: TextStyle(
                              color: theme.greyLight,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.fechaRegistro ?? '—',
                      style: TextStyle(color: theme.grey, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (item.semanaNumero != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: theme.cardDark,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: theme.border),
                  ),
                  child: Text(
                    l10n.anthropometryWeekBadge(item.semanaNumero!),
                    style: TextStyle(
                      color: theme.greyLight,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String label;
  final AppThemeExtensionWrapper theme;

  const _FieldLabel({required this.label, required this.theme});

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        color: theme.greyLight,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
