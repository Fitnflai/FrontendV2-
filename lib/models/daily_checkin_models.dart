class DailyCheckinResponse {
  final String status;
  final SemaforoResult? semaforo;
  final AjusteIaResult? ajusteIa;

  const DailyCheckinResponse({
    required this.status,
    this.semaforo,
    this.ajusteIa,
  });

  factory DailyCheckinResponse.fromJson(Map<String, dynamic> json) {
    final semaforoRaw = json['semaforo'];
    final ajusteIaRaw = json['ajuste_ia'];

    // Fallback for legacy flat response shape if ever returned
    final AjusteIaResult? parsedAjuste = ajusteIaRaw is Map<String, dynamic>
        ? AjusteIaResult.fromJson(ajusteIaRaw)
        : (json.containsKey('debe_ajustar')
            ? AjusteIaResult.fromJson(json)
            : null);

    return DailyCheckinResponse(
      status: json['status'] as String? ?? 'success',
      semaforo: semaforoRaw is Map<String, dynamic>
          ? SemaforoResult.fromJson(semaforoRaw)
          : null,
      ajusteIa: parsedAjuste,
    );
  }
}

class SemaforoResult {
  final String color; // "verde" | "naranja" | "rojo"
  final bool emergencia;
  final bool suspenderPlan;
  final bool requiereEvaluacionMedica;
  final List<String> senalesRojas;
  final List<String> senalesNaranjas;
  final int? intensidadPct;
  final int? volumenPct;
  final String? ajusteSesion;
  final List<String> acciones;
  final String? mensajeUsuario;
  final AjusteSuenoResult? ajusteSueno;

  const SemaforoResult({
    required this.color,
    this.emergencia = false,
    this.suspenderPlan = false,
    this.requiereEvaluacionMedica = false,
    this.senalesRojas = const [],
    this.senalesNaranjas = const [],
    this.intensidadPct,
    this.volumenPct,
    this.ajusteSesion,
    this.acciones = const [],
    this.mensajeUsuario,
    this.ajusteSueno,
  });

  factory SemaforoResult.fromJson(Map<String, dynamic> json) {
    final suenoRaw = json['ajuste_sueno'];
    return SemaforoResult(
      color: (json['color'] as String? ?? 'verde').toLowerCase(),
      emergencia: json['emergencia'] as bool? ?? false,
      suspenderPlan: json['suspender_plan'] as bool? ?? false,
      requiereEvaluacionMedica:
          json['requiere_evaluacion_medica'] as bool? ?? false,
      senalesRojas: _parseStringList(json['senales_rojas']),
      senalesNaranjas: _parseStringList(json['senales_naranjas']),
      intensidadPct: (json['intensidad_pct'] as num?)?.toInt(),
      volumenPct: (json['volumen_pct'] as num?)?.toInt(),
      ajusteSesion: json['ajuste_sesion'] as String?,
      acciones: _parseStringList(json['acciones']),
      mensajeUsuario: json['mensaje_usuario'] as String?,
      ajusteSueno: suenoRaw is Map<String, dynamic>
          ? AjusteSuenoResult.fromJson(suenoRaw)
          : null,
    );
  }

  static List<String> _parseStringList(dynamic raw) {
    if (raw is! List) return const [];
    return raw.whereType<String>().where((s) => s.trim().isNotEmpty).toList();
  }
}

class AjusteSuenoResult {
  final double? horasSueno;
  final int? calidadSueno;
  final int? intensidadPct;
  final int? volumenPct;
  final String? sesion;
  final String? mensaje;

  const AjusteSuenoResult({
    this.horasSueno,
    this.calidadSueno,
    this.intensidadPct,
    this.volumenPct,
    this.sesion,
    this.mensaje,
  });

  factory AjusteSuenoResult.fromJson(Map<String, dynamic> json) {
    return AjusteSuenoResult(
      horasSueno: (json['horas_sueno'] as num?)?.toDouble(),
      calidadSueno: (json['calidad_sueno'] as num?)?.toInt(),
      intensidadPct: (json['intensidad_pct'] as num?)?.toInt(),
      volumenPct: (json['volumen_pct'] as num?)?.toInt(),
      sesion: json['sesion'] as String?,
      mensaje: json['mensaje'] as String?,
    );
  }
}

class AjusteIaResult {
  final bool debeAjustar;
  final String? tipoAjuste;
  final String? razon;

  const AjusteIaResult({
    this.debeAjustar = false,
    this.tipoAjuste,
    this.razon,
  });

  factory AjusteIaResult.fromJson(Map<String, dynamic> json) {
    return AjusteIaResult(
      debeAjustar: json['debe_ajustar'] as bool? ?? false,
      tipoAjuste: json['tipo_ajuste'] as String?,
      razon: json['razon'] as String?,
    );
  }
}
