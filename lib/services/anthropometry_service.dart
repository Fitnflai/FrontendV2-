import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'cached_http.dart';

class AnthropometryRecord {
  final String idRegistro;
  final String idUsuario;
  final double pesoKg;
  final double? cinturaCm;
  final int? semanaNumero;
  final String? fechaRegistro;

  const AnthropometryRecord({
    required this.idRegistro,
    required this.idUsuario,
    required this.pesoKg,
    this.cinturaCm,
    this.semanaNumero,
    this.fechaRegistro,
  });

  factory AnthropometryRecord.fromJson(Map<String, dynamic> json) {
    return AnthropometryRecord(
      idRegistro: (json['id_registro'] ?? '').toString(),
      idUsuario: (json['id_usuario'] ?? '').toString(),
      pesoKg: (json['peso_kg'] as num?)?.toDouble() ?? 0.0,
      cinturaCm: (json['cintura_cm'] as num?)?.toDouble(),
      semanaNumero: (json['semana_numero'] as num?)?.toInt(),
      fechaRegistro: json['fecha_registro'] as String?,
    );
  }
}

class AnthropometryService {
  static const String _baseUrl = 'https://apifitnflai.com';
  static const String _endpoint = '$_baseUrl/reportes/registro-antropometria';
  static const String _lastWeekPrefKey = 'last_anthropometry_week';

  /// Returns Monday's date (YYYY-MM-DD) for the given [date]'s ISO week.
  static String weekKeyFor(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    final monday = normalized.subtract(Duration(days: normalized.weekday - 1));
    final y = monday.year.toString();
    final m = monday.month.toString().padLeft(2, '0');
    final d = monday.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static Future<void> markCurrentWeekDoneLocally() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastWeekPrefKey, weekKeyFor(DateTime.now()));
  }

  static Future<bool> isCurrentWeekDoneLocally() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_lastWeekPrefKey);
    return saved == weekKeyFor(DateTime.now());
  }

  static bool hasRecordInCurrentWeek(List<AnthropometryRecord> records) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final weekStart = today.subtract(Duration(days: today.weekday - 1));
    final weekEnd = weekStart.add(const Duration(days: 7));

    for (final r in records) {
      final rawDate = r.fechaRegistro;
      if (rawDate == null || rawDate.isEmpty) continue;
      final parsed = DateTime.tryParse(rawDate);
      if (parsed == null) continue;
      final d = DateTime(parsed.year, parsed.month, parsed.day);
      if (!d.isBefore(weekStart) && d.isBefore(weekEnd)) {
        return true;
      }
    }
    return false;
  }

  static Future<List<AnthropometryRecord>> fetchHistory(String token) async {
    final response = await CachedHttp.get(
      Uri.parse(_endpoint),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(AnthropometryRecord.fromJson)
            .toList();
      }
      return [];
    }
    throw Exception('Error ${response.statusCode}: ${response.body}');
  }

  static Future<AnthropometryRecord> createRecord({
    required String token,
    required double pesoKg,
    double? cinturaCm,
    int? semanaNumero,
    String? fechaRegistro,
  }) async {
    final response = await CachedHttp.post(
      Uri.parse(_endpoint),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'peso_kg': pesoKg,
        'cintura_cm': cinturaCm,
        'semana_numero': semanaNumero,
        'fecha_registro': fechaRegistro,
      }),
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      await markCurrentWeekDoneLocally();
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return AnthropometryRecord.fromJson(decoded);
      }
      return AnthropometryRecord(
        idRegistro: '',
        idUsuario: '',
        pesoKg: pesoKg,
        cinturaCm: cinturaCm,
        semanaNumero: semanaNumero,
        fechaRegistro: fechaRegistro,
      );
    }
    throw Exception('Error ${response.statusCode}: ${response.body}');
  }
}
