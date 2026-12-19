import 'dart:convert';
import 'dart:io';

import '../../features/settings/data/settings_repository.dart';
import '../constants/app_constants.dart';
import 'finance_service.dart';

typedef RatesFetcher = Future<Map<String, double>> Function();

/// Exchange rates expressed as INR per one major unit of foreign currency.
class CurrencyRates {
  const CurrencyRates({
    required this.inrPerUnit,
    this.fetchedAt,
    this.stale = false,
  });

  final Map<String, double> inrPerUnit;
  final DateTime? fetchedAt;
  final bool stale;
}

/// Live-rate fetcher with an on-device cache and offline fallback.
///
/// NAMU stays fully usable offline: fetching is best-effort (HTTPS via
/// `dart:io`, no API key), successful rates are cached in local settings,
/// and bundled approximate fallback rates are used before the first
/// successful fetch. Transactions snapshot the rate at entry time, so later
/// rate changes never rewrite history.
class CurrencyService {
  // ignore: prefer_initializing_formals -- public parameter name stays `fetcher`.
  CurrencyService(this._settings, {RatesFetcher? fetcher}) : _fetcher = fetcher;

  final SettingsRepository _settings;
  final RatesFetcher? _fetcher;

  /// Approximate fallback rates (INR per major unit), used only until the
  /// first successful live fetch.
  static const Map<String, double> fallbackRates = {
    'USD': 83.0,
    'EUR': 90.0,
    'GBP': 105.0,
    'AED': 22.6,
    'JPY': 0.55,
    'AUD': 54.0,
    'CAD': 61.0,
    'SGD': 62.0,
  };

  static const String _endpoint = 'https://open.er-api.com/v6/latest/INR';

  Future<CurrencyRates> currentRates({bool refresh = false}) async {
    final cached = await _loadCached();
    if (!refresh && cached != null) return cached;
    try {
      final fetched = await (_fetcher ?? _fetchLive)();
      final cleaned = _clean(fetched);
      if (cleaned.isEmpty) throw const FormatException('No rates returned.');
      final now = DateTime.now();
      await _settings.set(
        AppConstants.settingCurrencyRates,
        jsonEncode({
          'rates': cleaned,
          'fetchedAt': now.toUtc().toIso8601String(),
        }),
      );
      return CurrencyRates(inrPerUnit: cleaned, fetchedAt: now);
    } catch (_) {
      if (cached != null) return cached;
      return const CurrencyRates(inrPerUnit: fallbackRates, stale: true);
    }
  }

  Future<CurrencyRates?> _loadCached() async {
    try {
      final raw = await _settings.get(AppConstants.settingCurrencyRates);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final ratesRaw = decoded['rates'];
      if (ratesRaw is! Map) return null;
      final rates = <String, double>{};
      for (final entry in ratesRaw.entries) {
        final value = (entry.value as num?)?.toDouble();
        if (value != null && value > 0) {
          rates[entry.key.toString().toUpperCase()] = value;
        }
      }
      if (rates.isEmpty) return null;
      return CurrencyRates(
        inrPerUnit: rates,
        fetchedAt: DateTime.tryParse(decoded['fetchedAt'] as String? ?? ''),
        stale: true,
      );
    } catch (_) {
      return null;
    }
  }

  static Map<String, double> _clean(Map<String, double> input) {
    final out = <String, double>{};
    for (final code in FinanceService.supportedCurrencies) {
      if (code == 'INR') continue;
      final value = input[code];
      if (value != null && value > 0 && value.isFinite) out[code] = value;
    }
    return out;
  }

  Future<Map<String, double>> _fetchLive() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(Uri.parse(_endpoint));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw FormatException('Rates request failed (${response.statusCode}).');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map) throw const FormatException('Invalid rates reply.');
      return parseErApiResponse(decoded);
    } finally {
      client.close(force: true);
    }
  }

  /// Parses an er-api `latest/INR` reply into INR-per-unit rates.
  static Map<String, double> parseErApiResponse(Map<dynamic, dynamic> json) {
    final rates = json['rates'];
    if (rates is! Map) return const {};
    final out = <String, double>{};
    for (final code in FinanceService.supportedCurrencies) {
      if (code == 'INR') continue;
      final perInr = (rates[code] as num?)?.toDouble();
      if (perInr != null && perInr > 0) {
        out[code] = 1 / perInr;
      }
    }
    return out;
  }

  /// Rate snapshot integer for storage: INR paise per foreign minor unit
  /// scaled by 1e6 (see [FinanceService.convertToInrPaise]).
  static int rateMicroFor(String code, Map<String, double> inrPerUnit) {
    final upper = code.toUpperCase();
    if (upper == 'INR') return 1000000;
    final rate = inrPerUnit[upper];
    if (rate == null || rate <= 0 || !rate.isFinite) {
      throw ArgumentError('Exchange rate unavailable for $upper.');
    }
    final exponent = FinanceService.minorUnitExponent(upper);
    var minorPerMajor = 1;
    for (var i = 0; i < exponent; i++) {
      minorPerMajor *= 10;
    }
    final paisePerMinor = rate * 100 / minorPerMajor;
    return (paisePerMinor * 1000000).round();
  }
}
