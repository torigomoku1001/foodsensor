import 'dart:convert';
import 'dart:math';

import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;

class WithingsService {
  WithingsService({
    required this.clientId,
    required this.clientSecret,
    this.redirectUri = 'foodsensor://callback',
    this.scope = 'user.metrics',
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  final String clientId;
  final String clientSecret;
  final String redirectUri;
  final String scope;
  final http.Client _httpClient;

  static final Uri _authorizeEndpoint = Uri.parse(
    'https://account.withings.com/oauth2_user/authorize2',
  );
  static final Uri _tokenEndpoint = Uri.parse(
    'https://wbsapi.withings.net/v2/oauth2',
  );
  static final Uri _measureEndpoint = Uri.parse(
    'https://wbsapi.withings.net/v2/measure',
  );

  Future<WithingsToken> authenticate({String? state}) async {
    final requestState = state ?? _generateRandomState();
    final authorizationUri = _authorizeEndpoint.replace(
      queryParameters: {
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'scope': scope,
        'state': requestState,
      },
    );

    final callback = await FlutterWebAuth2.authenticate(
      url: authorizationUri.toString(),
      callbackUrlScheme: Uri.parse(redirectUri).scheme,
      options: const FlutterWebAuth2Options(
        preferEphemeral: true,
      ),
    );

    final decodedCallback = Uri.decodeFull(callback);
    final callbackUri = Uri.parse(decodedCallback);
    final code = callbackUri.queryParameters['code'];
    final error = callbackUri.queryParameters['error'];
    final errorDesc = callbackUri.queryParameters['error_description'];

    if (error != null) {
      throw WithingsApiException('OAuth Error: $error. Description: $errorDesc');
    }

    if (code == null || code.isEmpty) {
      throw WithingsApiException('Authorization code is missing. Raw URL: $callback');
    }

    return exchangeCodeForToken(code);
  }

  String _generateRandomState() {
    final random = Random.secure();
    final values = List<int>.generate(16, (i) => random.nextInt(256));
    return base64Url.encode(values);
  }

  Future<WithingsToken> exchangeCodeForToken(String authorizationCode) async {
    final response = await _httpClient.post(
      _tokenEndpoint,
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'action': 'requesttoken',
        'grant_type': 'authorization_code',
        'client_id': clientId,
        'client_secret': clientSecret,
        'code': authorizationCode,
        'redirect_uri': redirectUri,
      },
    );

    return _parseTokenResponse(response.body);
  }

  Future<WithingsToken> refreshToken(String refreshToken) async {
    final response = await _httpClient.post(
      _tokenEndpoint,
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'action': 'requesttoken',
        'grant_type': 'refresh_token',
        'client_id': clientId,
        'client_secret': clientSecret,
        'refresh_token': refreshToken,
      },
    );

    return _parseTokenResponse(response.body);
  }

  Future<WithingsWeightMeasurement> fetchLatestWeight({
    required String accessToken,
  }) async {
    final response = await _httpClient.post(
      _measureEndpoint,
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: {
        'action': 'getmeas',
        'meastypes': '1',
        'category': '1',
        'lastupdate': '0',
      },
    );

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final status = decoded['status'] as int? ?? -1;
    if (status != 0) {
      final error = decoded['error']?.toString() ?? 'unknown';
      throw WithingsApiException(
        'Measure API failed. status=$status error=$error',
      );
    }

    final body = decoded['body'] as Map<String, dynamic>?;
    final groups = (body?['measuregrps'] as List<dynamic>? ?? <dynamic>[])
        .cast<Map<String, dynamic>>();

    if (groups.isEmpty) {
      throw const WithingsApiException('No measurement groups returned.');
    }

    groups.sort((a, b) {
      final aDate = a['date'] as int? ?? 0;
      final bDate = b['date'] as int? ?? 0;
      return bDate.compareTo(aDate);
    });

    for (final group in groups) {
      final date = group['date'] as int?;
      final measures = (group['measures'] as List<dynamic>? ?? <dynamic>[])
          .cast<Map<String, dynamic>>();
      for (final measure in measures) {
        final type = measure['type'] as int?;
        if (type != 1) {
          continue;
        }

        final value = measure['value'] as num?;
        final unit = measure['unit'] as int?;
        if (value == null || unit == null) {
          continue;
        }

        final weightKg = value.toDouble() * pow(10, unit).toDouble();
        return WithingsWeightMeasurement(
          valueKg: weightKg,
          measuredAt: DateTime.fromMillisecondsSinceEpoch(
            (date ?? 0) * 1000,
            isUtc: true,
          ),
          rawValue: value.toDouble(),
          rawUnit: unit,
        );
      }
    }

    throw const WithingsApiException('No weight measurement (type=1) found.');
  }

  bool isBelowThreshold({
    required double latestWeightKg,
    required double thresholdKg,
  }) {
    return latestWeightKg <= thresholdKg;
  }

  WithingsToken _parseTokenResponse(String rawBody) {
    final decoded = jsonDecode(rawBody) as Map<String, dynamic>;
    final status = decoded['status'] as int? ?? -1;

    if (status != 0) {
      final error = decoded['error']?.toString() ?? 'unknown';
      throw WithingsApiException(
        'Token API failed. status=$status error=$error',
      );
    }

    final body = decoded['body'] as Map<String, dynamic>?;
    if (body == null) {
      throw const WithingsApiException('Token body is missing.');
    }

    return WithingsToken(
      accessToken: body['access_token'] as String,
      refreshToken: body['refresh_token'] as String,
      expiresInSeconds: body['expires_in'] as int,
      scope: body['scope']?.toString() ?? this.scope,
      tokenType: body['token_type']?.toString() ?? 'Bearer',
      userId: body['userid']?.toString(),
    );
  }

  void dispose() {
    _httpClient.close();
  }
}

class WithingsToken {
  const WithingsToken({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresInSeconds,
    required this.scope,
    required this.tokenType,
    this.userId,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresInSeconds;
  final String scope;
  final String tokenType;
  final String? userId;

  DateTime get expiresAt =>
      DateTime.now().toUtc().add(Duration(seconds: expiresInSeconds));
}

class WithingsWeightMeasurement {
  const WithingsWeightMeasurement({
    required this.valueKg,
    required this.measuredAt,
    required this.rawValue,
    required this.rawUnit,
  });

  final double valueKg;
  final DateTime measuredAt;
  final double rawValue;
  final int rawUnit;
}

class WithingsApiException implements Exception {
  const WithingsApiException(this.message);

  final String message;

  @override
  String toString() => 'WithingsApiException: $message';
}
