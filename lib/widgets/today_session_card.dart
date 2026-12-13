import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/app_theme_extension.dart';
import '../config/workout_types.dart';
import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../screens/workout/widgets/workout_adjustment_bottom_sheet.dart';
import '../screens/workout/workout_detail_screen.dart';

class TodaySessionCard extends StatelessWidget {
  final Map<String, dynamic>? data;
  final VoidCallback? onAdjusted;
  final bool showAdjustButton;

  const TodaySessionCard({
    super.key,
    this.data,
    this.onAdjusted,
    this.showAdjustButton = true,
  });

  bool _isToday(String fechaStr) {
    if (fechaStr.isEmpty) return false;
    try {
      final d = DateTime.parse(fechaStr.split('T')[0]);
      final now = DateTime.now();
      return d.year == now.year && d.month == now.month && d.day == now.day;
    } catch (_) {
      return false;
    }
  }

  bool _isPast(String fechaStr) {
    if (fechaStr.isEmpty) return false;
    try {
      final d = DateTime.parse(fechaStr.split('T')[0]);
      final now = DateTime.now();
      return d.isBefore(DateTime(now.year, now.month, now.day));
    } catch (_) {
      return false;
    }
  }

  Color _estadoColor(String estado, AppThemeExtension theme) {
    final e = estado.toLowerCase();
    if (e == 'completado' || e == 'completo' || e == 'done') {
      return theme.greenText;
    }
    if (e == 'pendiente' || e == 'pending') return theme.redText;
    if (e == 'en_progreso' || e == 'en progreso') return theme.primary;
    return theme.grey;
  }

  @override
  Widget build(BuildContext context) {
    final theme =
        Theme.of(context).extension<AppThemeExtension>() ??
        AppThemeExtension.dark;
    final l10n = AppLocalizations.of(context);

    if (data == null) return const _NoWorkoutCard();

    final tipo = data?['tipo'] as String? ?? '';
    final cfg = WorkoutTypes.fromTipo(tipo);

    if (WorkoutTypes.isRestType(tipo) || cfg.tipo == 'Descanso') {
      return const _RestDayCard();
    }

    final isWorkout = WorkoutTypes.isWorkoutSession(data);
    if (!isWorkout) return const _NoWorkoutCard();

    final titulo = WorkoutTypes.extractTitle(
      data,
      fallback: cfg.tipo.isNotEmpty ? cfg.tipo : 'Entrenamiento',
    );
    final ejercicios = data?['ejercicios_asociados'] as List<dynamic>? ?? [];

    final fecha = data?['fecha_programada'] as String? ?? '';
    final estado = data?['estado'] as String? ?? '';
    final isCompletado =
        estado.toLowerCase() == 'completado' ||
        estado.toLowerCase() == 'completo' ||
        estado.toLowerCase() == 'done';

    final isMissed =
        _isPast(fecha) &&
        estado.toLowerCase() != 'completado' &&
        estado.toLowerCase() != 'completo' &&
        estado.toLowerCase() != 'done';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isCompletado
            ? theme.greenMid.withValues(alpha: 0.08)
            : isMissed
            ? theme.redMid.withValues(alpha: 0.1)
            : cfg.bgColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isCompletado
              ? theme.greenMid
              : isMissed
              ? theme.redMid
              : cfg.bgColor.withValues(alpha: 0.6),
          width: (isCompletado || isMissed) ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: cfg.bgColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: Text(cfg.emoji, style: const TextStyle(fontSize: 22)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (tipo.isNotEmpty)
                      Text(
                        tipo.toUpperCase(),
                        style: TextStyle(
                          color: cfg.bgColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    if (fecha.isNotEmpty)
                      Text(
                        fecha,
                        style: TextStyle(color: theme.grey, fontSize: 11),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isMissed)
                _Tag(
                  l10n.homeSessionMissed,
                  theme.redText,
                  bg: theme.redMid.withValues(alpha: 0.1),
                )
              else if (estado.isNotEmpty && cfg.tipo != 'Descanso')
                _Tag(
                  estado,
                  _estadoColor(estado, theme),
                  bg: _estadoColor(estado, theme).withValues(alpha: 0.15),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            titulo,
            style: TextStyle(
              color: theme.white,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          if (ejercicios.isNotEmpty) ...[
            Divider(color: cfg.bgColor.withValues(alpha: 0.2), height: 16),
            ...ejercicios.take(6).map((e) {
              if (e is! Map) return const SizedBox.shrink();
              final ej = e['ejercicio'] as Map<String, dynamic>?;
              final nombre = ej?['nombre'] as String? ?? '';
              if (nombre.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '· $nombre',
                  style: TextStyle(
                    color: theme.greyLight,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              );
            }),
            if (ejercicios.length > 6)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '+ ${ejercicios.length - 6} más...',
                  style: TextStyle(color: theme.grey, fontSize: 12),
                ),
              ),
            const SizedBox(height: 10),
          ],
          if (tipo.isNotEmpty && !isMissed) ...[
            Row(
              children: [
                _Tag(
                  tipo,
                  cfg.bgColor,
                  bg: cfg.bgColor.withValues(alpha: 0.15),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ] else ...[
            const SizedBox(height: 14),
          ],
          if (!_isToday(fecha) || isCompletado)
            SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton.icon(
                onPressed: data != null
                    ? () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                WorkoutDetailScreen(entrenamiento: data),
                          ),
                        );
                        onAdjusted?.call();
                      }
                    : null,
                icon: const Icon(Icons.info_outline, size: 16),
                label: Text(
                  l10n.homeWorkoutDetailButton,
                  style: const TextStyle(fontSize: 14),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.greyLight,
                  side: BorderSide(color: theme.border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          if (_isToday(fecha) && !isCompletado && cfg.tipo != 'Descanso') ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: data != null
                    ? () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                WorkoutDetailScreen(entrenamiento: data),
                          ),
                        );
                        onAdjusted?.call();
                      }
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: theme.primary,
                  disabledBackgroundColor: theme.cardDark,
                  foregroundColor: theme.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  elevation: 0,
                ),
                child: Text(
                  l10n.homeWorkoutStartButton,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            if (showAdjustButton) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: OutlinedButton(
                  onPressed: () async {
                    final id = data?['id_entrenamiento'] ?? data?['id'];
                    if (id == null) return;
                    final result = await showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (context) =>
                          WorkoutAdjustmentBottomSheet(workoutId: id),
                    );
                    if (result == true) {
                      onAdjusted?.call();
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.greyLight,
                    side: BorderSide(color: theme.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    l10n.homeWorkoutAdjustButton,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _NoWorkoutCard extends StatelessWidget {
  const _NoWorkoutCard();

  @override
  Widget build(BuildContext context) {
    final theme =
        Theme.of(context).extension<AppThemeExtension>() ??
        AppThemeExtension.dark;
    final l10n = AppLocalizations.of(context);
    final user = context.read<AuthProvider>().user;
    final nombre =
        user?.apodo ??
        (user?.nombre != null ? user!.nombre.split(' ').first : null) ??
        'Campeón';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: theme.bg,
              shape: BoxShape.circle,
              border: Border.all(
                color: theme.grey.withValues(alpha: 0.3),
                width: 2,
              ),
            ),
            child: const Center(
              child: Text('📭', style: TextStyle(fontSize: 32)),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.homeNoWorkoutTitle(nombre),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: theme.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.homeNoWorkoutDesc,
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.grey, fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

class _RestDayCard extends StatelessWidget {
  const _RestDayCard();

  @override
  Widget build(BuildContext context) {
    final theme =
        Theme.of(context).extension<AppThemeExtension>() ??
        AppThemeExtension.dark;
    final l10n = AppLocalizations.of(context);
    final user = context.read<AuthProvider>().user;
    final nombre =
        user?.apodo ??
        (user?.nombre != null ? user!.nombre.split(' ').first : null) ??
        'Campeón';

    final tips = [
      ('🚶', l10n.homeRestTipWalkTitle, l10n.homeRestTipWalkDesc),
      ('🧘', l10n.homeRestTipMobilityTitle, l10n.homeRestTipMobilityDesc),
      ('💧', l10n.homeRestTipHydrationTitle, l10n.homeRestTipHydrationDesc),
      ('😴', l10n.homeRestTipSleepTitle, l10n.homeRestTipSleepDesc),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: theme.bg,
              shape: BoxShape.circle,
              border: Border.all(
                color: theme.primary.withValues(alpha: 0.5),
                width: 2,
              ),
            ),
            child: const Center(
              child: Text('😴', style: TextStyle(fontSize: 32)),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.homeRestDayTitle(nombre),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: theme.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.homeRestDayDesc,
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.grey, fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: 20),
          Divider(color: theme.border),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              l10n.homeRestDayActiveSection,
              style: TextStyle(
                color: theme.grey,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          const SizedBox(height: 10),
          ...tips.map(
            (t) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: theme.cardDark,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Center(
                      child: Text(t.$1, style: const TextStyle(fontSize: 18)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.$2,
                          style: TextStyle(
                            color: theme.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          t.$3,
                          style: TextStyle(color: theme.grey, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String label;
  final Color color;
  final Color? bg;
  const _Tag(this.label, this.color, {this.bg});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: bg ?? color.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withValues(alpha: 0.5)),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
    ),
  );
}
