import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Weather {
  final int celsius;
  final int code;
  final bool daytime;
  final DateTime fetched;

  const Weather(this.celsius, this.code, this.daytime, this.fetched);

  static Weather? parse(Object? data, DateTime fetched) {
    if (data case {
      'temperature_2m': num temperature,
      'weather_code': int code,
      'is_day': int day,
    }) {
      if (temperature.isFinite &&
          code >= 0 &&
          code <= 99 &&
          (day == 0 || day == 1)) {
        return Weather(temperature.round(), code, day == 1, fetched);
      }
    }
    return null;
  }

  bool usableAt(DateTime now) =>
      !now.isBefore(fetched) &&
      now.difference(fetched) < const Duration(hours: 3);
}

class WeatherService {
  static const _key = 'weather_snapshot';
  static const interval = Duration(minutes: 30);

  static Map<String, String> query(double latitude, double longitude) => {
    'latitude': latitude.toStringAsFixed(1),
    'longitude': longitude.toStringAsFixed(1),
    'current': 'temperature_2m,weather_code,is_day',
  };

  static Weather? cached(String? value, DateTime now) {
    if (value == null) return null;
    try {
      final data = jsonDecode(value);
      if (data case {'fetched': String stamp}) {
        final time = DateTime.tryParse(stamp);
        if (time == null) return null;
        final weather = Weather.parse(data, time);
        if (weather != null && weather.usableAt(now)) return weather;
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  Future<Weather?> load() async {
    Weather? previous;
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      previous = cached(prefs.getString(_key), now);
      if (previous != null && now.difference(previous.fetched) < interval) {
        return previous;
      }
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return previous;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return previous;
      }
      final client = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      try {
        final response = await client.get<Map<String, dynamic>>(
          'https://api.open-meteo.com/v1/forecast',
          queryParameters: query(position.latitude, position.longitude),
        );
        final weather = Weather.parse(response.data?['current'], now);
        if (weather == null) return previous;
        // Store only the reading, never the location or the API response envelope.
        await prefs.setString(
          _key,
          jsonEncode({
            'temperature_2m': weather.celsius,
            'weather_code': weather.code,
            'is_day': weather.daytime ? 1 : 0,
            'fetched': now.toUtc().toIso8601String(),
          }),
        );
        return weather;
      } finally {
        client.close();
      }
    } on DioException {
      return previous;
    } on PositionUpdateException {
      return previous;
    } on TimeoutException {
      return previous;
    } on PlatformException {
      return previous;
    } on LocationServiceDisabledException {
      return null;
    } on PermissionDeniedException {
      return null;
    }
  }
}
