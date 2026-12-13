import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/app_constants.dart';
import '../../config/app_theme_extension.dart';
import '../../config/workout_types.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/l10n_helpers.dart';
import '../../models/daily_checkin_models.dart';
import '../../providers/auth_provider.dart';
import '../../services/cached_http.dart';
import '../../widgets/bottom_nav.dart';
import '../../widgets/today_session_card.dart';

// ═══════════════════════════════════════════════════════════════
// DAILY CHECK-IN SCREEN
// ═══════════════════════════════════════════════════════════════
class DailyCheckinScreen extends StatefulWidget {
  final Map<String, dynamic>? selectedSession;
  final DateTime? selectedDate;

  const DailyCheckinScreen({
    super.key,
    this.selectedSession,
    this.selectedDate,
  });

  @override
  State<DailyCheckinScreen> createState() => _DailyCheckinScreenState();
}

class _DailyCheckinScreenState extends State<DailyCheckinScreen> {
  // Respuestas base
  int? _sleep; // 0-4
  double? _horasSueno; // 0.0 - 24.0 (opcional)
  int? _energy; // 0-4
  bool? _hasPain;
  String? _painZone;
  int? _nivelDolorEva; // 0-10 (opcional si hay dolor)
  String? _tipoDolor; // "muscular" | "articular" | "oseo"
  bool _dolorArticularAgudoConHinchazon = false;
  int? _timeIdx; // 0-4
  int? _fcReposo;

  // Protocolo clínico v3.9 (Partes 6 y 7)
  String _fiebreOInfeccion = 'ninguna';
  final Set<String> _sintomasAlarma = {};
  final TextEditingController _detallesDolorController = TextEditingController();
  final TextEditingController _hrvRmssdController = TextEditingController();
  final TextEditingController _hrvDiasController = TextEditingController();

  // Resultado
  _Semaforo? _result;
  DailyCheckinResponse? _parsedResponse;
  Map<String, dynamic>? _updatedSession;
  bool _submitting = false;

  bool get _allAnswered =>
      _sleep != null &&
      _energy != null &&
      _hasPain != null &&
      _timeIdx != null &&
      _fcReposo != null;

  static const _bodyZones = [
    'Cuello',
    'Hombro',
    'Espalda alta',
    'Lumbar',
    'Cadera',
    'Rodilla',
    'Tobillo',
    'Otro',
  ];

  static const _alarmSymptomOptions = [
    'Dolor, presión u opresión en el pecho',
    'Falta de aire inusual en reposo',
    'Mareos o pérdida del conocimiento',
    'Palpitaciones o latidos irregulares',
    'Hinchazón o dolor súbito en pantorrilla',
  ];

  @override
  void initState() {
    super.initState();
    _updatedSession = widget.selectedSession;
  }

  @override
  void dispose() {
    _detallesDolorController.dispose();
    _hrvRmssdController.dispose();
    _hrvDiasController.dispose();
    super.dispose();
  }

  String _formatDateYmd(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<bool> _registerDailyState() async {
    if (_submitting) return false;
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    final token = context.read<AuthProvider>().token ?? '';
    final themeColors = context.themeColors;
    const timeInMinutesMap = [30, 45, 60, 90, 120];

    final hrvRmssd = double.tryParse(
      _hrvRmssdController.text.trim().replaceAll(',', '.'),
    );
    final hrvDias = int.tryParse(_hrvDiasController.text.trim());

    final payload = <String, dynamic>{
      'fecha': _formatDateYmd(DateTime.now()),
      'calidad_sueno': _sleep! + 1,
      'nivel_energia': _energy! + 1,
      'tiempo_disponible_minutos': timeInMinutesMap[_timeIdx!],
      'dolor_o_molestia': _hasPain!,
      'texto_dolor_o_molestia':
          _hasPain! && _detallesDolorController.text.isNotEmpty
          ? _detallesDolorController.text.trim()
          : '',
      'zona_lesion': _hasPain! && _painZone != null ? _painZone : '',
      'fc_reposo': (_fcReposo ?? 0) * 4,
      if (_horasSueno != null) 'horas_sueno': _horasSueno,
      if (_hasPain == true && _nivelDolorEva != null)
        'nivel_dolor_eva': _nivelDolorEva,
      if (_hasPain == true && _tipoDolor != null) 'tipo_dolor': _tipoDolor,
      if (_hasPain == true)
        'dolor_articular_agudo_con_hinchazon': _dolorArticularAgudoConHinchazon,
      'sintomas_alarma': _sintomasAlarma.toList(),
      'fiebre_o_infeccion': _fiebreOInfeccion,
      if (hrvRmssd != null) 'hrv_ln_rmssd': hrvRmssd,
      if (hrvDias != null) 'hrv_bajo_rango_dias': hrvDias,
    };

    try {
      final res = await CachedHttp.post(
        Uri.parse('${AppConstants.baseUrl}/users/registrar-estado'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(payload),
      );
      debugPrint('DAILY CHECKIN STATUS: ${res.statusCode}');
      debugPrint('DAILY CHECKIN BODY: ${res.body}');

      if (res.statusCode == 200 || res.statusCode == 201) {
        DailyCheckinResponse? parsed;
        if (res.body.isNotEmpty) {
          try {
            final decoded = jsonDecode(res.body);
            if (decoded is Map<String, dynamic>) {
              parsed = DailyCheckinResponse.fromJson(decoded);
            } else if (decoded is String) {
              final doubleDecoded = jsonDecode(decoded);
              if (doubleDecoded is Map<String, dynamic>) {
                parsed = DailyCheckinResponse.fromJson(doubleDecoded);
              }
            }
          } catch (e) {
            debugPrint('DAILY CHECKIN PARSE ERROR: $e');
          }
        }
        _parsedResponse = parsed;

        await _refreshTodaySession();

        // Fallback if backend suspended plan but GET didn't reflect Descanso yet
        if (_parsedResponse?.semaforo?.suspenderPlan == true &&
            WorkoutTypes.isWorkoutSession(_updatedSession)) {
          _updatedSession = {
            ...?_updatedSession,
            'tipo': 'Descanso',
          };
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context).dailyCheckinSaveSuccess),
              backgroundColor: themeColors.successBorder,
            ),
          );
        }
        return true;
      } else {
        throw Exception('Error al registrar estado: ${res.statusCode}');
      }
    } catch (e) {
      debugPrint('DAILY CHECKIN ERROR: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).dailyCheckinSaveError),
            backgroundColor: themeColors.redMid,
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _refreshTodaySession() async {
    final token = context.read<AuthProvider>().token ?? '';
    if (token.isEmpty) return;

    final targetDate = widget.selectedDate ?? DateTime.now();
    final monday = targetDate.subtract(Duration(days: targetDate.weekday - 1));

    final startDateQuery = _formatDateYmd(monday);
    final targetDayKey = _formatDateYmd(targetDate);

    try {
      final planRes = await CachedHttp.get(
        Uri.parse(
          '${AppConstants.baseUrl}/entrenamientos/semana?start_date=$startDateQuery',
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (planRes.statusCode != 200) return;

      final decoded = jsonDecode(planRes.body);
      if (decoded is! Map<String, dynamic>) return;
      final planRaw = decoded['plan'] as List<dynamic>? ?? [];

      Map<String, dynamic>? matched;
      for (final item in planRaw) {
        if (item is! Map) continue;
        final mapItem = Map<String, dynamic>.from(item);
        final rawFecha = mapItem['fecha_programada'] as String?;
        if (rawFecha == null || rawFecha.isEmpty) continue;
        final fechaKey = rawFecha.split('T')[0].split(' ')[0];
        if (fechaKey != targetDayKey) continue;

        if (matched == null) {
          matched = mapItem;
        } else if (!WorkoutTypes.isWorkoutSession(matched) &&
            WorkoutTypes.isWorkoutSession(mapItem)) {
          matched = mapItem;
        }
      }

      if (mounted && matched != null) {
        setState(() => _updatedSession = matched);
      }
    } catch (e) {
      debugPrint('DAILY CHECKIN REFRESH SESSION ERROR: $e');
    }
  }

  void _applyResult() {
    final backendColor = _parsedResponse?.semaforo?.color;
    if (backendColor == 'rojo') {
      setState(() => _result = _Semaforo.red);
      return;
    }
    if (backendColor == 'naranja' || backendColor == 'amarillo') {
      setState(() => _result = _Semaforo.orange);
      return;
    }
    if (backendColor == 'verde') {
      setState(() => _result = _Semaforo.green);
      return;
    }

    // Fallback local solo si el backend no devolvió semaforo
    final s = _sleep!;
    final e = _energy!;
    final p = _hasPain!;
    if (s <= 1 || e <= 1 || (p && _painZone != null)) {
      setState(() => _result = _Semaforo.red);
    } else if (s <= 2 || e <= 2 || p) {
      setState(() => _result = _Semaforo.orange);
    } else {
      setState(() => _result = _Semaforo.green);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.themeColors;
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: theme.bg,
        body: SafeArea(
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Icon(Icons.arrow_back, color: theme.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Consumer<AuthProvider>(
                        builder: (context, auth, _) {
                          final user = auth.user;
                          String nombreUsuario =
                              user?.apodo ??
                              (user?.nombre != null
                                  ? user!.nombre.split(' ').first
                                  : 'Campeón');
                          final isMockUsername = RegExp(
                            r'^[a-z0-9]{8,15}$',
                          ).hasMatch(nombreUsuario);
                          if (isMockUsername) {
                            nombreUsuario = 'Campeón';
                          }

                          final now = DateTime.now();
                          final isEs =
                              Localizations.localeOf(context).languageCode ==
                              'es';
                          String saludo;
                          if (now.hour >= 12 && now.hour < 19) {
                            saludo = isEs ? 'Buenas tardes' : 'Good afternoon';
                          } else if (now.hour >= 19 || now.hour < 6) {
                            saludo = isEs ? 'Buenas noches' : 'Good evening';
                          } else {
                            saludo = isEs ? 'Buenos días' : 'Good morning';
                          }
                          final finalGreeting = '$saludo, $nombreUsuario 👋';

                          final date = widget.selectedDate ?? DateTime.now();
                          const diasEs = [
                            'Lunes',
                            'Martes',
                            'Miércoles',
                            'Jueves',
                            'Viernes',
                            'Sábado',
                            'Domingo',
                          ];
                          const diasEn = [
                            'Monday',
                            'Tuesday',
                            'Wednesday',
                            'Thursday',
                            'Friday',
                            'Saturday',
                            'Sunday',
                          ];
                          final diaSemanaName = isEs
                              ? diasEs[date.weekday - 1]
                              : diasEn[date.weekday - 1];

                          final activeSession =
                              _updatedSession ?? widget.selectedSession;
                          final isWorkout = WorkoutTypes.isWorkoutSession(
                            activeSession,
                          );
                          final sessionTitle = WorkoutTypes.extractTitle(
                            activeSession,
                          );
                          final displayTitle = sessionTitle.isNotEmpty
                              ? sessionTitle
                              : (isEs ? 'Entrenamiento' : 'Workout');
                          final subtitleText = isWorkout
                              ? (isEs
                                    ? '$diaSemanaName · Sesión de hoy: $displayTitle'
                                    : "$diaSemanaName · Today's session: $displayTitle")
                              : (isEs
                                    ? '$diaSemanaName · Día de descanso'
                                    : '$diaSemanaName · Rest day');

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                finalGreeting,
                                style: TextStyle(
                                  color: theme.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                subtitleText,
                                style: TextStyle(
                                  color: theme.grey,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Divider(color: theme.border, height: 20),
              Expanded(
                child: _result == null
                    ? _buildQuestions(theme)
                    : _buildResult(theme),
              ),
              const AppBottomNav(selectedIndex: 0),
            ],
          ),
        ),
      ),
    );
  }

  // ── CUESTIONARIO ─────────────────────────────────────────────
  Widget _buildQuestions(AppThemeExtensionWrapper theme) {
    final answered = [
      _sleep,
      _energy,
      _hasPain,
      _timeIdx,
      _fcReposo,
    ].where((v) => v != null).length;
    final sleepOpts = L10nHelpers.getSleepOptions(context);
    final energyOpts = L10nHelpers.getEnergyOptions(context);
    final timeOpts = L10nHelpers.getTimeOptions(context);
    final isEs = Localizations.localeOf(context).languageCode == 'es';

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Text(
            AppLocalizations.of(context).dailyCheckinHeaderDesc,
            style: TextStyle(color: theme.grey, fontSize: 12, height: 1.5),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),

          // Progress dots
          Row(
            children: List.generate(
              5,
              (i) => Expanded(
                child: Container(
                  margin: EdgeInsets.only(right: i < 4 ? 6 : 0),
                  height: 4,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    color: i < answered
                        ? theme.orange
                        : i == answered
                        ? theme.orange.withValues(alpha: 0.3)
                        : theme.cardDark,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // P1 Sueño + Horas de sueño opcionales
          _QuestionCard(
            number: '1',
            label: AppLocalizations.of(context).dailyCheckinLabelSleep,
            question: AppLocalizations.of(context).dailyCheckinQuestionSleep,
            done: _sleep != null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: List.generate(5, (i) {
                    final sel = _sleep == i;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _sleep = i),
                        child: _ScaleBtn(
                          emoji: sleepOpts[i].$1,
                          label: sel ? '${sleepOpts[i].$2} ✓' : sleepOpts[i].$2,
                          selected: sel,
                          activeColor: theme.greenText,
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 12),
                _buildSleepHoursSection(theme, isEs),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // P2 Energía
          _QuestionCard(
            number: '2',
            label: AppLocalizations.of(context).dailyCheckinLabelEnergy,
            question: AppLocalizations.of(context).dailyCheckinQuestionEnergy,
            done: _energy != null,
            child: Row(
              children: List.generate(5, (i) {
                final sel = _energy == i;
                return Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _energy = i),
                    child: _ScaleBtn(
                      emoji: energyOpts[i].$1,
                      label: sel ? '${energyOpts[i].$2} ✓' : energyOpts[i].$2,
                      selected: sel,
                      activeColor: theme.orange,
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 10),

          // P3 Dolor + EVA + Tipo de dolor + Hinchazón articular
          _QuestionCard(
            number: '3',
            label: AppLocalizations.of(context).dailyCheckinLabelPain,
            question: AppLocalizations.of(context).dailyCheckinQuestionPain,
            done: _hasPain != null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() {
                          _hasPain = false;
                          _painZone = null;
                          _nivelDolorEva = null;
                          _tipoDolor = null;
                          _dolorArticularAgudoConHinchazon = false;
                        }),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: _hasPain == false
                                ? theme.greenBg
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _hasPain == false
                                  ? theme.greenText
                                  : theme.border,
                            ),
                          ),
                          child: Center(
                            child: Text(
                              AppLocalizations.of(context).dailyCheckinPainNo,
                              style: TextStyle(
                                color: _hasPain == false
                                    ? theme.greenText
                                    : theme.grey,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _hasPain = true),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: _hasPain == true
                                ? theme.redText.withValues(alpha: 0.12)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _hasPain == true
                                  ? theme.redText
                                  : theme.border,
                            ),
                          ),
                          child: Center(
                            child: Text(
                              AppLocalizations.of(context).dailyCheckinPainYes,
                              style: TextStyle(
                                color: _hasPain == true
                                    ? theme.redText
                                    : theme.grey,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_hasPain == true) ...[
                  const SizedBox(height: 12),
                  Text(
                    AppLocalizations.of(context).dailyCheckinPainWhere,
                    style: TextStyle(color: theme.grey, fontSize: 11),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _bodyZones.map((z) {
                      final sel = _painZone == z;
                      return GestureDetector(
                        onTap: () => setState(() => _painZone = z),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: sel
                                ? theme.redText.withValues(alpha: 0.12)
                                : theme.cardDark,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: sel ? theme.redText : theme.border,
                            ),
                          ),
                          child: Text(
                            L10nHelpers.getPainZoneLabel(context, z),
                            style: TextStyle(
                              color: sel ? theme.redText : theme.grey,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  _buildPainClinicalFields(theme, isEs),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _detallesDolorController,
                    style: TextStyle(color: theme.white, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: AppLocalizations.of(
                        context,
                      ).dailyCheckinPainDetailsHint,
                      hintStyle: TextStyle(color: theme.grey),
                      filled: true,
                      fillColor: theme.cardDark,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),

          // P4 Tiempo
          _QuestionCard(
            number: '4',
            label: AppLocalizations.of(context).dailyCheckinLabelTime,
            question: AppLocalizations.of(context).dailyCheckinQuestionTime,
            done: _timeIdx != null,
            child: Row(
              children: List.generate(5, (i) {
                final sel = _timeIdx == i;
                return Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _timeIdx = i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      margin: EdgeInsets.only(right: i < 4 ? 5 : 0),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: sel ? theme.orange : theme.cardDark,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: sel ? theme.orange : theme.border,
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            timeOpts[i].$1,
                            style: TextStyle(
                              color: sel ? Colors.white : theme.greyLight,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            timeOpts[i].$2,
                            style: TextStyle(
                              color: sel ? Colors.white70 : theme.grey,
                              fontSize: 9,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 10),

          // P5 Pulsaciones
          _QuestionCard(
            number: '5',
            label: AppLocalizations.of(context).dailyCheckinLabelPulse,
            question: AppLocalizations.of(context).dailyCheckinQuestionPulse,
            done: _fcReposo != null,
            child: _PulseTimerCard(
              initialValue: _fcReposo,
              onPulseChanged: (v) => setState(() => _fcReposo = v),
            ),
          ),
          const SizedBox(height: 10),

          // P6 Salud y señales de alerta (Protocolo Clínico v3.9)
          _buildClinicalScreeningCard(theme, isEs),
          const SizedBox(height: 10),

          // Métricas avanzadas HRV (opcional)
          _buildHrvOptionalCard(theme, isEs),
          const SizedBox(height: 20),

          // CTA
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: (_allAnswered && !_submitting)
                  ? () async {
                      FocusScope.of(context).unfocus();
                      final success = await _registerDailyState();
                      if (success) {
                        _applyResult();
                      }
                    }
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: _allAnswered ? theme.orange : theme.disabledBg,
                disabledBackgroundColor: theme.disabledBg,
                foregroundColor: Colors.white,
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
                      _allAnswered
                          ? AppLocalizations.of(context).dailyCheckinBtnResult
                          : AppLocalizations.of(
                              context,
                            ).dailyCheckinBtnAnswerAll,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _allAnswered
                ? AppLocalizations.of(context).dailyCheckinProgressReady
                : AppLocalizations.of(
                    context,
                  ).dailyCheckinProgressStatus(answered, 5),
            style: TextStyle(color: theme.grey, fontSize: 12),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildSleepHoursSection(AppThemeExtensionWrapper theme, bool isEs) {
    final quickHours = [5.0, 6.0, 7.0, 8.0, 9.0];
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.cardDark,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isEs
                      ? 'Horas de sueño (opcional)'
                      : 'Sleep hours (optional)',
                  style: TextStyle(
                    color: theme.greyLight,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (_horasSueno != null)
                GestureDetector(
                  onTap: () => setState(() => _horasSueno = null),
                  child: Text(
                    isEs
                        ? '${_horasSueno!.toStringAsFixed(1)} h · Limpiar'
                        : '${_horasSueno!.toStringAsFixed(1)} h · Clear',
                    style: TextStyle(
                      color: theme.orange,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: quickHours.map((h) {
              final sel = _horasSueno == h;
              return GestureDetector(
                onTap: () => setState(() => _horasSueno = h),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: sel
                        ? theme.greenText.withValues(alpha: 0.15)
                        : theme.card,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: sel ? theme.greenText : theme.border,
                    ),
                  ),
                  child: Text(
                    '${h.toInt()} h',
                    style: TextStyle(
                      color: sel ? theme.greenText : theme.grey,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            ),
            child: Slider(
              value: _horasSueno ?? 7.0,
              min: 0,
              max: 24,
              divisions: 48,
              activeColor: _horasSueno != null ? theme.greenText : theme.grey,
              inactiveColor: theme.border,
              onChanged: (v) => setState(() => _horasSueno = v),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPainClinicalFields(AppThemeExtensionWrapper theme, bool isEs) {
    final painTypes = [
      ('muscular', isEs ? 'Muscular' : 'Muscular'),
      ('articular', isEs ? 'Articular' : 'Joint'),
      ('oseo', isEs ? 'Óseo' : 'Bone'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isEs
              ? 'Intensidad del dolor (EVA 0-10)'
              : 'Pain intensity (VAS 0-10)',
          style: TextStyle(color: theme.grey, fontSize: 11),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: List.generate(11, (i) {
              final sel = _nivelDolorEva == i;
              final Color badgeColor = i <= 3
                  ? theme.greenText
                  : i <= 6
                  ? const Color(0xFFEF9F27)
                  : theme.redText;
              return GestureDetector(
                onTap: () => setState(() => _nivelDolorEva = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 30,
                  height: 30,
                  margin: const EdgeInsets.only(right: 5),
                  decoration: BoxDecoration(
                    color: sel
                        ? badgeColor.withValues(alpha: 0.2)
                        : theme.cardDark,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: sel ? badgeColor : theme.border,
                      width: sel ? 1.5 : 1,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      '$i',
                      style: TextStyle(
                        color: sel ? badgeColor : theme.grey,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          isEs ? 'Tipo de dolor' : 'Pain type',
          style: TextStyle(color: theme.grey, fontSize: 11),
        ),
        const SizedBox(height: 6),
        Row(
          children: painTypes.map((t) {
            final sel = _tipoDolor == t.$1;
            return Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _tipoDolor = t.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: sel
                        ? theme.redText.withValues(alpha: 0.14)
                        : theme.cardDark,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: sel ? theme.redText : theme.border,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      t.$2,
                      style: TextStyle(
                        color: sel ? theme.redText : theme.grey,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: theme.cardDark,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _dolorArticularAgudoConHinchazon
                  ? theme.redText.withValues(alpha: 0.6)
                  : theme.border,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  isEs
                      ? '¿Dolor articular agudo con hinchazón?'
                      : 'Acute joint pain with swelling?',
                  style: TextStyle(
                    color: theme.greyLight,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Switch(
                value: _dolorArticularAgudoConHinchazon,
                activeThumbColor: theme.redText,
                onChanged: (v) =>
                    setState(() => _dolorArticularAgudoConHinchazon = v),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildClinicalScreeningCard(
    AppThemeExtensionWrapper theme,
    bool isEs,
  ) {
    final feverOptions = [
      ('ninguna', isEs ? 'Sin síntomas' : 'No symptoms'),
      (
        'leve_encima_cuello',
        isEs ? 'Leve encima del cuello' : 'Mild above neck',
      ),
      (
        'fiebre_o_debajo_cuello',
        isEs ? 'Fiebre / debajo del cuello' : 'Fever / below neck',
      ),
    ];

    return _QuestionCard(
      number: '6',
      label: isEs ? 'Chequeo clínico (opcional)' : 'Clinical check (optional)',
      question: isEs
          ? '¿Tenés fiebre, infección o señales de alarma?'
          : 'Do you have fever, infection, or warning symptoms?',
      done:
          _fiebreOInfeccion != 'ninguna' || _sintomasAlarma.isNotEmpty,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isEs ? 'Fiebre o infección' : 'Fever or infection',
            style: TextStyle(color: theme.grey, fontSize: 11),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: feverOptions.map((opt) {
              final sel = _fiebreOInfeccion == opt.$1;
              final Color active = opt.$1 == 'ninguna'
                  ? theme.greenText
                  : opt.$1 == 'leve_encima_cuello'
                  ? const Color(0xFFEF9F27)
                  : theme.redText;
              return GestureDetector(
                onTap: () => setState(() => _fiebreOInfeccion = opt.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: sel ? active.withValues(alpha: 0.14) : theme.cardDark,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: sel ? active : theme.border),
                  ),
                  child: Text(
                    opt.$2,
                    style: TextStyle(
                      color: sel ? active : theme.grey,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Text(
            isEs
                ? 'Síntomas de alarma (tocá si presentás alguno)'
                : 'Warning symptoms (tap if any apply)',
            style: TextStyle(color: theme.grey, fontSize: 11),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _alarmSymptomOptions.map((sym) {
              final sel = _sintomasAlarma.contains(sym);
              return GestureDetector(
                onTap: () {
                  setState(() {
                    if (sel) {
                      _sintomasAlarma.remove(sym);
                    } else {
                      _sintomasAlarma.add(sym);
                    }
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: sel
                        ? theme.redText.withValues(alpha: 0.15)
                        : theme.cardDark,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: sel ? theme.redText : theme.border,
                    ),
                  ),
                  child: Text(
                    sym,
                    style: TextStyle(
                      color: sel ? theme.redText : theme.grey,
                      fontSize: 11,
                      fontWeight: sel ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildHrvOptionalCard(AppThemeExtensionWrapper theme, bool isEs) {
    return Container(
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.border),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          iconColor: theme.grey,
          collapsedIconColor: theme.grey,
          title: Text(
            isEs
                ? 'Métricas HRV de wearable (opcional)'
                : 'Wearable HRV metrics (optional)',
            style: TextStyle(
              color: theme.greyLight,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _hrvRmssdController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: TextStyle(color: theme.white, fontSize: 13),
                    decoration: InputDecoration(
                      labelText: 'HRV ln(rMSSD)',
                      labelStyle: TextStyle(color: theme.grey, fontSize: 11),
                      hintText: 'Ej: 4.2',
                      hintStyle: TextStyle(color: theme.grey),
                      filled: true,
                      fillColor: theme.cardDark,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _hrvDiasController,
                    keyboardType: TextInputType.number,
                    style: TextStyle(color: theme.white, fontSize: 13),
                    decoration: InputDecoration(
                      labelText: isEs ? 'Días bajo rango' : 'Days below range',
                      labelStyle: TextStyle(color: theme.grey, fontSize: 11),
                      hintText: 'Ej: 0',
                      hintStyle: TextStyle(color: theme.grey),
                      filled: true,
                      fillColor: theme.cardDark,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── RESULTADO ────────────────────────────────────────────────
  Widget _buildResult(AppThemeExtensionWrapper theme) {
    final sleepOpts = L10nHelpers.getSleepOptions(context);
    final energyOpts = L10nHelpers.getEnergyOptions(context);
    final timeOpts = L10nHelpers.getTimeOptions(context);
    final isEs = Localizations.localeOf(context).languageCode == 'es';

    final semaforo = _parsedResponse?.semaforo;
    final ajusteIa = _parsedResponse?.ajusteIa;
    final isEmergency = semaforo?.emergencia == true;
    final suspendPlan = semaforo?.suspenderPlan == true;

    final sleepValue = _horasSueno != null
        ? '${_sleep! + 1}/5 · ${_horasSueno!.toStringAsFixed(1)}h'
        : '${_sleep! + 1}/5';
    final painValue = _hasPain!
        ? (_nivelDolorEva != null
              ? 'EVA $_nivelDolorEva/10'
              : L10nHelpers.getPainZoneLabel(context, _painZone ?? 'Leve'))
        : AppLocalizations.of(context).dailyCheckinPainValueNo;

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Score row
          Row(
            children: [
              _ScoreItem(
                emoji: sleepOpts[_sleep!].$1,
                value: sleepValue,
                label: AppLocalizations.of(context).dailyCheckinScoreSleep,
                color: _scoreColor(_sleep!, theme),
              ),
              const SizedBox(width: 8),
              _ScoreItem(
                emoji: energyOpts[_energy!].$1,
                value: '${_energy! + 1}/5',
                label: AppLocalizations.of(context).dailyCheckinScoreEnergy,
                color: _scoreColor(_energy!, theme),
              ),
              const SizedBox(width: 8),
              _ScoreItem(
                emoji: _hasPain! ? '⚠️' : '✅',
                value: painValue,
                label: AppLocalizations.of(context).dailyCheckinScorePain,
                color: _hasPain! ? const Color(0xFFEF9F27) : theme.greenText,
              ),
              const SizedBox(width: 8),
              _ScoreItem(
                emoji: '⏱️',
                value: timeOpts[_timeIdx!].$1,
                label: AppLocalizations.of(context).dailyCheckinScoreTime,
                color: theme.orange,
              ),
              const SizedBox(width: 8),
              _ScoreItem(
                emoji: '❤️',
                value: '${_fcReposo != null ? _fcReposo! * 4 : 0}',
                label: AppLocalizations.of(context).dailyCheckinScorePulse,
                color: theme.orange,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Semáforo card (backend-driven)
          _SemaforoCard(
            semaforo: _result!,
            backendSemaforo: semaforo,
            ajusteIa: ajusteIa,
          ),
          const SizedBox(height: 12),

          // Tarjeta de entrenamiento del Home (sin botón de ajustar)
          TodaySessionCard(
            data: _updatedSession ?? widget.selectedSession,
            showAdjustButton: false,
            onAdjusted: _refreshTodaySession,
          ),
          const SizedBox(height: 12),

          // Pain alert if needed (when not already covered by emergency red signals)
          if (_hasPain == true && !isEmergency) ...[
            _PainAlert(
              zone: _painZone ?? 'zona no especificada',
              isUrgent: _result == _Semaforo.red,
            ),
            const SizedBox(height: 12),
          ],

          // IA insight
          _AIInsight(
            semaforo: _result!,
            apiReason: ajusteIa?.razon ?? semaforo?.mensajeUsuario,
            tipoAjuste: ajusteIa?.tipoAjuste,
          ),
          const SizedBox(height: 20),

          // CTA button(s)
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: _result == _Semaforo.green
                    ? theme.orange
                    : _result == _Semaforo.orange
                    ? const Color(0xFFEF9F27)
                    : theme.redMid,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
              child: Text(
                (isEmergency || suspendPlan || _result == _Semaforo.red)
                    ? (isEs
                          ? 'Entendido · Volver al inicio'
                          : 'Got it · Back to home')
                    : (isEs ? 'Volver al inicio' : 'Back to home'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            AppLocalizations.of(context).dailyCheckinCtaBottomNote,
            style: TextStyle(color: theme.grey, fontSize: 11),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Color _scoreColor(int v, AppThemeExtensionWrapper theme) {
    if (v >= 3) return theme.greenText;
    if (v == 2) return const Color(0xFFEF9F27);
    return theme.redText;
  }
}

// ═══════════════════════════════════════════════════════════════
// SEMAFORO ENUM
// ═══════════════════════════════════════════════════════════════
enum _Semaforo { green, orange, red }

// ═══════════════════════════════════════════════════════════════
// QUESTION CARD
// ═══════════════════════════════════════════════════════════════
class _QuestionCard extends StatelessWidget {
  final String number, label, question;
  final bool done;
  final Widget child;
  const _QuestionCard({
    required this.number,
    required this.label,
    required this.question,
    required this.done,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.themeColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(14),
        border: done ? Border.all(color: theme.successBorder) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (done)
                Text(
                  '✓ ',
                  style: TextStyle(color: theme.greenText, fontSize: 11),
                ),
              Text(
                AppLocalizations.of(
                  context,
                ).dailyCheckinQuestionLabel(int.tryParse(number) ?? 0, label),
                style: TextStyle(
                  color: done ? theme.greenText : theme.orange,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            question,
            style: TextStyle(
              color: theme.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// SCALE BUTTON
// ═══════════════════════════════════════════════════════════════
class _ScaleBtn extends StatelessWidget {
  final String emoji, label;
  final bool selected;
  final Color activeColor;
  const _ScaleBtn({
    required this.emoji,
    required this.label,
    required this.selected,
    required this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.themeColors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
      decoration: BoxDecoration(
        color: selected ? activeColor.withValues(alpha: 0.15) : theme.cardDark,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected ? activeColor : theme.border,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Column(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 18)),
          const SizedBox(height: 3),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? activeColor : theme.grey,
              fontSize: 8,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// SCORE ITEM
// ═══════════════════════════════════════════════════════════════
class _ScoreItem extends StatelessWidget {
  final String emoji, value, label;
  final Color color;
  const _ScoreItem({
    required this.emoji,
    required this.value,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.themeColors;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: theme.card,
          borderRadius: BorderRadius.circular(10),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 16)),
              const SizedBox(height: 4),
              Text(
                value,
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(label, style: TextStyle(color: theme.grey, fontSize: 9)),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// SEMÁFORO CARD
// ═══════════════════════════════════════════════════════════════
class _SemaforoCard extends StatelessWidget {
  final _Semaforo semaforo;
  final SemaforoResult? backendSemaforo;
  final AjusteIaResult? ajusteIa;

  const _SemaforoCard({
    required this.semaforo,
    this.backendSemaforo,
    this.ajusteIa,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.themeColors;
    final l10n = AppLocalizations.of(context);
    final isEs = Localizations.localeOf(context).languageCode == 'es';

    final isGreen = semaforo == _Semaforo.green;
    final isOrange = semaforo == _Semaforo.orange;
    final isEmergency = backendSemaforo?.emergencia == true;
    final requiresMedical = backendSemaforo?.requiereEvaluacionMedica == true;

    final color = isGreen
        ? theme.greenText
        : isOrange
        ? const Color(0xFFEF9F27)
        : theme.redText;
    final bg = isGreen
        ? theme.greenBg
        : isOrange
        ? theme.orange.withValues(alpha: 0.12)
        : theme.redText.withValues(alpha: 0.10);
    final emoji = isGreen ? '🟢' : isOrange ? '🟠' : '🔴';

    final String title;
    if (isEmergency) {
      title = isEs ? 'EMERGENCIA · DETÉN EL EJERCICIO' : 'EMERGENCY · STOP EXERCISE';
    } else if (backendSemaforo?.ajusteSesion != null &&
        backendSemaforo!.ajusteSesion!.trim().isNotEmpty) {
      title = backendSemaforo!.ajusteSesion!;
    } else if (ajusteIa?.debeAjustar == true && ajusteIa?.tipoAjuste != null) {
      title = '${l10n.dailyCheckinSemaforoYellowTitle} · ${ajusteIa!.tipoAjuste}';
    } else {
      title = isGreen
          ? l10n.dailyCheckinSemaforoGreenTitle
          : isOrange
          ? l10n.dailyCheckinSemaforoYellowTitle
          : l10n.dailyCheckinSemaforoRedTitle;
    }

    final String sub =
        (backendSemaforo?.mensajeUsuario?.trim().isNotEmpty == true)
        ? backendSemaforo!.mensajeUsuario!
        : (ajusteIa?.razon?.trim().isNotEmpty == true)
        ? ajusteIa!.razon!
        : (isGreen
              ? l10n.dailyCheckinSemaforoGreenDesc
              : isOrange
              ? l10n.dailyCheckinSemaforoYellowDesc
              : l10n.dailyCheckinSemaforoRedDesc);

    final intensidad = backendSemaforo?.intensidadPct;
    final volumen = backendSemaforo?.volumenPct;
    final senalesRojas = backendSemaforo?.senalesRojas ?? const [];
    final senalesNaranjas = backendSemaforo?.senalesNaranjas ?? const [];
    final acciones = backendSemaforo?.acciones ?? const [];
    final ajusteSueno = backendSemaforo?.ajusteSueno;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 2),
      ),
      child: Column(
        children: [
          if (isEmergency) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: theme.redMid,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                isEs ? '🚨 ALERTA MÉDICA INMEDIATA' : '🚨 IMMEDIATE MEDICAL ALERT',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Text(emoji, style: const TextStyle(fontSize: 40)),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: color,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            sub,
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.white, fontSize: 12, height: 1.5),
          ),
          if (requiresMedical) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: theme.redText.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: theme.redText.withValues(alpha: 0.5),
                ),
              ),
              child: Text(
                isEs
                    ? 'Requiere evaluación médica previa'
                    : 'Medical evaluation required',
                style: TextStyle(
                  color: theme.redText,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          if (!isGreen && (intensidad != null || volumen != null)) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                if (intensidad != null)
                  _MetricChip(
                    label: isEs
                        ? 'Intensidad: $intensidad%'
                        : 'Intensity: $intensidad%',
                    color: color,
                  ),
                if (volumen != null)
                  _MetricChip(
                    label: isEs ? 'Volumen: $volumen%' : 'Volume: $volumen%',
                    color: color,
                  ),
              ],
            ),
          ],
          if (senalesRojas.isNotEmpty) ...[
            const SizedBox(height: 10),
            _SignalList(
              title: isEs ? 'Señales rojas detectadas' : 'Red flags detected',
              items: senalesRojas,
              color: theme.redText,
            ),
          ],
          if (senalesNaranjas.isNotEmpty) ...[
            const SizedBox(height: 8),
            _SignalList(
              title: isEs
                  ? 'Señales de precaución'
                  : 'Warning signals',
              items: senalesNaranjas,
              color: const Color(0xFFEF9F27),
            ),
          ],
          if (acciones.isNotEmpty) ...[
            const SizedBox(height: 8),
            _SignalList(
              title: isEs ? 'Acciones recomendadas' : 'Recommended actions',
              items: acciones,
              color: theme.greyLight,
            ),
          ],
          if (ajusteSueno?.mensaje != null &&
              ajusteSueno!.mensaje!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.cardDark.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '😴 ${ajusteSueno.mensaje!}',
                style: TextStyle(
                  color: theme.greyLight,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ),
          ],
          if (isGreen) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: theme.greenText.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                l10n.dailyCheckinSemaforoGreenBadge,
                style: TextStyle(
                  color: theme.greenText,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  final String label;
  final Color color;
  const _MetricChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SignalList extends StatelessWidget {
  final String title;
  final List<String> items;
  final Color color;
  const _SignalList({
    required this.title,
    required this.items,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.themeColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.cardDark.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          ...items.map(
            (item) => Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '• $item',
                style: TextStyle(
                  color: theme.greyLight,
                  fontSize: 11,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// PAIN ALERT
// ═══════════════════════════════════════════════════════════════
class _PainAlert extends StatelessWidget {
  final String zone;
  final bool isUrgent;
  const _PainAlert({required this.zone, required this.isUrgent});

  @override
  Widget build(BuildContext context) {
    final theme = context.themeColors;
    final l10n = AppLocalizations.of(context);
    final localizedZone = L10nHelpers.getPainZoneLabel(context, zone);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.redText.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.redText.withValues(alpha: 0.3),
          width: isUrgent ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isUrgent ? Icons.warning_amber : Icons.info_outline,
                color: theme.redText,
                size: 14,
              ),
              const SizedBox(width: 6),
              Text(
                isUrgent
                    ? l10n.dailyCheckinPainAlertUrgent
                    : l10n.dailyCheckinPainAlertNormal(localizedZone),
                style: TextStyle(
                  color: theme.redText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isUrgent
                ? l10n.dailyCheckinPainAlertUrgentDesc
                : l10n.dailyCheckinPainAlertNormalDesc,
            style: TextStyle(color: theme.grey, fontSize: 11, height: 1.4),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// AI INSIGHT
// ═══════════════════════════════════════════════════════════════
class _AIInsight extends StatelessWidget {
  final _Semaforo semaforo;
  final String? apiReason;
  final String? tipoAjuste;
  const _AIInsight({
    required this.semaforo,
    this.apiReason,
    this.tipoAjuste,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.themeColors;
    final l10n = AppLocalizations.of(context);
    final text = (apiReason != null && apiReason!.trim().isNotEmpty)
        ? apiReason!
        : (semaforo == _Semaforo.green
              ? l10n.dailyCheckinInsightGreen
              : semaforo == _Semaforo.orange
              ? l10n.dailyCheckinInsightYellow
              : l10n.dailyCheckinInsightRed);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.orange.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.orange.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('✨', style: TextStyle(fontSize: 14)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tipoAjuste != null &&
                          tipoAjuste!.trim().isNotEmpty &&
                          tipoAjuste!.trim().toLowerCase() != 'ninguno'
                      ? 'Fitnflai · $tipoAjuste'
                      : 'Fitnflai',
                  style: TextStyle(
                    color: theme.orange,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            text,
            style: TextStyle(color: theme.grey, fontSize: 12, height: 1.5),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// PULSE TIMER CARD (Question 5 child)
// ═══════════════════════════════════════════════════════════════
class _PulseTimerCard extends StatefulWidget {
  final int? initialValue;
  final ValueChanged<int?> onPulseChanged;

  const _PulseTimerCard({
    required this.initialValue,
    required this.onPulseChanged,
  });

  @override
  State<_PulseTimerCard> createState() => _PulseTimerCardState();
}

class _PulseTimerCardState extends State<_PulseTimerCard>
    with SingleTickerProviderStateMixin {
  Timer? _timer;
  int _secondsRemaining = 15;
  bool _isRunning = false;
  late AnimationController _heartController;
  final TextEditingController _pulseController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _heartController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    if (widget.initialValue != null) {
      _pulseController.text = widget.initialValue.toString();
    }
    _pulseController.addListener(_onInputChanged);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _heartController.dispose();
    _pulseController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    final text = _pulseController.text.trim();
    if (text.isEmpty) {
      widget.onPulseChanged(null);
    } else {
      final val = int.tryParse(text);
      widget.onPulseChanged(val);
    }
  }

  void _startTimer() {
    setState(() {
      _isRunning = true;
    });
    _heartController.repeat(reverse: true);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        if (_secondsRemaining > 1) {
          _secondsRemaining--;
        } else {
          _secondsRemaining = 0;
          _isRunning = false;
          _timer?.cancel();
          _heartController.stop();
          _focusNode.requestFocus();
        }
      });
    });
  }

  void _pauseTimer() {
    _timer?.cancel();
    _heartController.stop();
    setState(() {
      _isRunning = false;
    });
  }

  void _resetTimer() {
    _timer?.cancel();
    _heartController.stop();
    setState(() {
      _isRunning = false;
      _secondsRemaining = 15;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.themeColors;
    final l10n = AppLocalizations.of(context);

    final pulseText = _pulseController.text.trim();
    final pulseVal = int.tryParse(pulseText);
    final calculatedBpm = pulseVal != null ? pulseVal * 4 : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.cardDark,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.border),
          ),
          child: Row(
            children: [
              ScaleTransition(
                scale: Tween<double>(begin: 1.0, end: 1.15).animate(
                  CurvedAnimation(
                    parent: _heartController,
                    curve: Curves.easeInOut,
                  ),
                ),
                child: Icon(
                  Icons.favorite,
                  color: _isRunning ? theme.redText : theme.grey,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '00:${_secondsRemaining.toString().padLeft(2, '0')}',
                style: TextStyle(
                  color: theme.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              if (!_isRunning && _secondsRemaining == 15)
                ElevatedButton.icon(
                  onPressed: _startTimer,
                  icon: const Icon(Icons.play_arrow, size: 16),
                  label: const Text('Empezar', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.orange,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                )
              else if (_isRunning)
                ElevatedButton.icon(
                  onPressed: _pauseTimer,
                  icon: const Icon(Icons.pause, size: 16),
                  label: const Text('Pausar', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.orange.withValues(alpha: 0.2),
                    foregroundColor: theme.orange,
                    side: BorderSide(color: theme.orange),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                )
              else ...[
                OutlinedButton(
                  onPressed: _resetTimer,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.grey,
                    side: BorderSide(color: theme.border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('Reiniciar', style: TextStyle(fontSize: 11)),
                ),
                if (_secondsRemaining > 0) ...[
                  const SizedBox(width: 6),
                  ElevatedButton(
                    onPressed: _startTimer,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.orange,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Text(
                      'Reanudar',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _pulseController,
          focusNode: _focusNode,
          keyboardType: TextInputType.number,
          style: TextStyle(
            color: theme.white,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          decoration: InputDecoration(
            hintText: l10n.dailyCheckinPulseHint,
            hintStyle: TextStyle(color: theme.grey),
            suffixText: 'pulsaciones en 15s',
            suffixStyle: TextStyle(
              color: theme.orange,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
            filled: true,
            fillColor: theme.cardDark,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
        ),
        if (calculatedBpm != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.info_outline, color: theme.orange, size: 14),
              const SizedBox(width: 6),
              Text(
                l10n.dailyCheckinPulseCalculated(calculatedBpm.toString()),
                style: TextStyle(
                  color: theme.greyLight,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
