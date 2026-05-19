import 'package:flutter/material.dart';

import 'services/withings_service.dart';

const _withingsClientId =
    '43bfa3f3b3bf992fda519ffc4198f0b8ecfc506e849968f0376cff7196387df1';
const _withingsClientSecret =
    '526a7225e13d7bf80ab6af5e87f5805b1c2c1d7f4e884518ba8da8012cb90140';
const _defaultThresholdKg = 1.0;

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF005B4F),
        brightness: Brightness.light,
      ),
      scaffoldBackgroundColor: const Color(0xFFF5F1E8),
      useMaterial3: true,
    );

    return MaterialApp(
      title: 'FoodSensor Demo',
      theme: theme,
      debugShowCheckedModeBanner: false,
      home: const WithingsDemoPage(),
    );
  }
}

class WithingsDemoPage extends StatefulWidget {
  const WithingsDemoPage({super.key});

  @override
  State<WithingsDemoPage> createState() => _WithingsDemoPageState();
}

class _WithingsDemoPageState extends State<WithingsDemoPage> {
  late final WithingsService _withingsService;

  WithingsToken? _token;
  WithingsWeightMeasurement? _latestMeasurement;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _withingsService = WithingsService(
      clientId: _withingsClientId,
      clientSecret: _withingsClientSecret,
    );
  }

  @override
  void dispose() {
    _withingsService.dispose();
    super.dispose();
  }

  Future<void> _signInAndFetch() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final token = await _withingsService.authenticate();
      final measurement = await _withingsService.fetchLatestWeight(
        accessToken: token.accessToken,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _token = token;
        _latestMeasurement = measurement;
      });
    } on WithingsApiException catch (error) {
      setState(() {
        _errorMessage = error.message;
      });
    } catch (error) {
      setState(() {
        _errorMessage = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _refreshWeight() async {
    final token = _token;
    if (token == null) {
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final measurement = await _withingsService.fetchLatestWeight(
        accessToken: token.accessToken,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _latestMeasurement = measurement;
      });
    } on WithingsApiException catch (error) {
      setState(() {
        _errorMessage = error.message;
      });
    } catch (error) {
      setState(() {
        _errorMessage = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final measurement = _latestMeasurement;
    final isLowStock =
        measurement != null &&
        _withingsService.isBelowThreshold(
          latestWeightKg: measurement.valueKg,
          thresholdKg: _defaultThresholdKg,
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('FoodSensor Demo'),
        backgroundColor: Colors.transparent,
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFDDEFE3), Color(0xFFF5F1E8)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(
                    'Withings weight demo',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Withings OAuth でログインし、最新の重量を取得して閾値 1.0kg 以下かを判定します。',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 24),
                  Card(
                    elevation: 0,
                    color: Colors.white.withValues(alpha: 0.9),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '接続ステータス',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 16),
                          _StatusRow(
                            label: 'OAuth',
                            value: _token == null ? '未接続' : '接続済み',
                          ),
                          const SizedBox(height: 8),
                          _StatusRow(
                            label: 'Threshold',
                            value:
                                '${_defaultThresholdKg.toStringAsFixed(1)} kg',
                          ),
                          const SizedBox(height: 8),
                          _StatusRow(
                            label: 'Latest weight',
                            value: measurement == null
                                ? '未取得'
                                : '${measurement.valueKg.toStringAsFixed(3)} kg',
                          ),
                          if (measurement != null) ...[
                            const SizedBox(height: 8),
                            _StatusRow(
                              label: 'Measured at',
                              value: measurement.measuredAt
                                  .toLocal()
                                  .toString(),
                            ),
                            const SizedBox(height: 16),
                            Chip(
                              label: Text(
                                isLowStock ? '残量わずか: 通知対象' : '在庫あり: 通知不要',
                              ),
                              backgroundColor: isLowStock
                                  ? const Color(0xFFFFD9C7)
                                  : const Color(0xFFD8F1E2),
                            ),
                          ],
                          if (_errorMessage != null) ...[
                            const SizedBox(height: 16),
                            Text(
                              _errorMessage!,
                              style: const TextStyle(color: Color(0xFF8A1C1C)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _isLoading ? null : _signInAndFetch,
                    icon: const Icon(Icons.login),
                    label: Text(_isLoading ? '接続中...' : 'Withings にログイン'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _isLoading || _token == null
                        ? null
                        : _refreshWeight,
                    icon: const Icon(Icons.sync),
                    label: const Text('最新重量を再取得'),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'このデモでは Client ID / Secret をアプリ内に保持しています。本番ではサーバー側へ退避してください。',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: const Color(0xFF4A5B56)),
          ),
        ),
        Expanded(
          child: Text(value, style: Theme.of(context).textTheme.bodyLarge),
        ),
      ],
    );
  }
}
