import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:workmanager/workmanager.dart';

import 'services/withings_service.dart';

const _withingsClientId =
    '43bfa3f3b3bf992fda519ffc4198f0b8ecfc506e849968f0376cff7196387df1';
const _withingsClientSecret =
    '526a7225e13d7bf80ab6af5e87f5805b1c2c1d7f4e884518ba8da8012cb90140';
const _backgroundSyncTaskName = 'foodsensorBackgroundLowStockSync';
const _backgroundWorkUniqueName = 'foodsensor_background_sync';
const _lowStockStateKeyPrefix = 'foodsensor_low_stock_state_';

class FoodItem {
  final String id;
  final int notificationId;
  final String name;
  final String emoji;
  final int thresholdDisplayGrams;
  final String referenceAmountLabel;
  final String lowStockMessage;
  final String purchaseUrl;

  const FoodItem({
    required this.id,
    required this.notificationId,
    required this.name,
    required this.emoji,
    required this.thresholdDisplayGrams,
    required this.referenceAmountLabel,
    required this.lowStockMessage,
    required this.purchaseUrl,
  });
}

const double _withingsKgToDisplayGram = 100.0;

const List<FoodItem> _foodItems = [
  FoodItem(
    id: 'banana',
    notificationId: 1001,
    name: 'バナナ',
    emoji: '🍌',
    thresholdDisplayGrams: 650,
    referenceAmountLabel: '一房約750g',
    lowStockMessage: 'バナナラスト一房です',
    purchaseUrl:
        'https://netsuper.rakuten.co.jp/seiyu/search/?keyword=%E3%83%90%E3%83%8A%E3%83%8A',
  ),
  FoodItem(
    id: 'kiwi',
    notificationId: 1002,
    name: 'キウイ',
    emoji: '🥝',
    thresholdDisplayGrams: 110,
    referenceAmountLabel: '一個約110g',
    lowStockMessage: 'キウイの在庫が少ないです',
    purchaseUrl:
        'https://netsuper.rakuten.co.jp/seiyu/search/?keyword=%E3%82%AD%E3%82%A6%E3%82%A4',
  ),
  FoodItem(
    id: 'yakisoba',
    notificationId: 1003,
    name: 'マルちゃん焼きそば',
    emoji: '🍜',
    thresholdDisplayGrams: 200,
    referenceAmountLabel: '一袋約200g',
    lowStockMessage: '今の袋が最後の袋です',
    purchaseUrl:
        'https://netsuper.rakuten.co.jp/seiyu/search/?keyword=%E3%83%9E%E3%83%AB%E3%81%A1%E3%82%83%E3%82%93%E3%80%80%E7%84%BC%E3%81%9D%E3%81%B0',
  ),
  FoodItem(
    id: 'cut_vegetables',
    notificationId: 1004,
    name: 'カット野菜',
    emoji: '🥗',
    thresholdDisplayGrams: 150,
    referenceAmountLabel: '一袋約150g',
    lowStockMessage: 'カット野菜の在庫が少ないです',
    purchaseUrl:
        'https://netsuper.rakuten.co.jp/seiyu/search/?keyword=%E3%82%AB%E3%83%83%E3%83%88%E9%87%8E%E8%8F%9C',
  ),
];

NotificationDetails _buildLowStockNotificationDetails() {
  const androidDetails = AndroidNotificationDetails(
    'foodsensor_low_stock',
    'FoodSensor Low Stock',
    channelDescription: 'Notifies when food stock is below threshold',
    importance: Importance.max,
    priority: Priority.high,
    visibility: NotificationVisibility.public,
    channelShowBadge: true,
  );
  const iosDetails = DarwinNotificationDetails();
  return const NotificationDetails(android: androidDetails, iOS: iosDetails);
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task != _backgroundSyncTaskName) {
      return true;
    }

    final prefs = await SharedPreferences.getInstance();
    final notifications = FlutterLocalNotificationsPlugin();
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    );
    await notifications.initialize(settings: settings);

    final withingsService = WithingsService(
      clientId: _withingsClientId,
      clientSecret: _withingsClientSecret,
    );

    try {
      for (final item in _foodItems) {
        try {
          final accessToken = prefs.getString(
            'withings_access_token_${item.id}',
          );
          final refreshToken = prefs.getString(
            'withings_refresh_token_${item.id}',
          );
          final scope = prefs.getString('withings_scope_${item.id}');
          final tokenType = prefs.getString('withings_token_type_${item.id}');
          final userId = prefs.getString('withings_user_id_${item.id}');
          final expiresAtStr = prefs.getString(
            'withings_expires_at_${item.id}',
          );

          if (accessToken == null ||
              refreshToken == null ||
              expiresAtStr == null) {
            continue;
          }

          final expiresAt = DateTime.parse(expiresAtStr);
          final now = DateTime.now().toUtc();

          WithingsToken token;
          if (expiresAt.isBefore(now)) {
            final newToken = await withingsService.refreshToken(refreshToken);
            await prefs.setString(
              'withings_access_token_${item.id}',
              newToken.accessToken,
            );
            await prefs.setString(
              'withings_refresh_token_${item.id}',
              newToken.refreshToken,
            );
            await prefs.setString('withings_scope_${item.id}', newToken.scope);
            await prefs.setString(
              'withings_token_type_${item.id}',
              newToken.tokenType,
            );
            if (newToken.userId != null) {
              await prefs.setString(
                'withings_user_id_${item.id}',
                newToken.userId!,
              );
            }
            await prefs.setString(
              'withings_expires_at_${item.id}',
              newToken.expiresAt.toIso8601String(),
            );
            token = newToken;
          } else {
            final remainingSeconds = expiresAt.difference(now).inSeconds;
            token = WithingsToken(
              accessToken: accessToken,
              refreshToken: refreshToken,
              expiresInSeconds: remainingSeconds,
              scope: scope ?? 'user.metrics',
              tokenType: tokenType ?? 'Bearer',
              userId: userId,
            );
          }

          final measurement = await withingsService.fetchLatestWeight(
            accessToken: token.accessToken,
          );
          final currentDisplayGrams =
              measurement.valueKg * _withingsKgToDisplayGram;
          final isLowStock = currentDisplayGrams <= item.thresholdDisplayGrams;
          final lowStockStateKey = '$_lowStockStateKeyPrefix${item.id}';
          final wasLowStock = prefs.getBool(lowStockStateKey) ?? false;

          if (isLowStock && !wasLowStock) {
            await notifications.show(
              id: item.notificationId,
              title: '${item.name} の在庫警告',
              body: item.lowStockMessage,
              notificationDetails: _buildLowStockNotificationDetails(),
            );
          } else if (!isLowStock && wasLowStock) {
            await notifications.cancel(id: item.notificationId);
          }

          await prefs.setBool(lowStockStateKey, isLowStock);
        } catch (_) {
          // Continue checking other items even if one item fails.
        }
      }
    } finally {
      withingsService.dispose();
    }

    return true;
  });
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Workmanager().initialize(callbackDispatcher);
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
      title: 'FoodSensor',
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

class _WithingsDemoPageState extends State<WithingsDemoPage>
    with WidgetsBindingObserver {
  late final WithingsService _withingsService;
  late final PageController _pageController;
  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  final Map<String, WithingsToken> _tokens = {};
  final Map<String, WithingsWeightMeasurement> _measurements = {};
  final Map<String, bool> _loadingStates = {};
  final Map<String, String> _errorMessages = {};

  // Simulation states
  final Map<String, double> _simulatedWeights = {};
  final Map<String, bool> _useSimulation = {};
  final Map<String, bool> _wasLowStock = {};

  // Auto Sync timer states
  Timer? _autoSyncTimer;
  bool _isAutoSyncEnabled = true;
  DateTime? _lastAutoSyncTime;

  double _pageValue = 0.0;
  int _currentPageIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _withingsService = WithingsService(
      clientId: _withingsClientId,
      clientSecret: _withingsClientSecret,
    );
    unawaited(_initializeNotifications());
    _pageController = PageController(viewportFraction: 0.82);
    _pageController.addListener(() {
      if (mounted) {
        setState(() {
          _pageValue = _pageController.page ?? 0.0;
        });
      }
    });
    _loadAllTokensAndFetch().then((_) {
      if (_isAutoSyncEnabled) {
        _startAutoSyncTimer();
        unawaited(_registerBackgroundSync());
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoSyncTimer?.cancel();
    _pageController.dispose();
    _withingsService.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) {
      return;
    }
    if (state == AppLifecycleState.resumed && _isAutoSyncEnabled) {
      unawaited(_performAutoSync());
    }
  }

  void _startAutoSyncTimer() {
    _autoSyncTimer?.cancel();
    // For demo purposes, we automatically sync weights every 30 seconds
    _autoSyncTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (_isAutoSyncEnabled && mounted) {
        _performAutoSync();
      }
    });
  }

  Future<void> _registerBackgroundSync() async {
    await Workmanager().registerPeriodicTask(
      _backgroundWorkUniqueName,
      _backgroundSyncTaskName,
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
      initialDelay: const Duration(minutes: 1),
    );
  }

  Future<void> _cancelBackgroundSync() async {
    await Workmanager().cancelByUniqueName(_backgroundWorkUniqueName);
  }

  Future<void> _initializeNotifications() async {
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const iosSettings = DarwinInitializationSettings();
    const settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _notificationsPlugin.initialize(settings: settings);

    final androidImplementation = _notificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidImplementation?.requestNotificationsPermission();

    final iosImplementation = _notificationsPlugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    await iosImplementation?.requestPermissions(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  double _toDisplayGrams(double withingsKg) =>
      withingsKg * _withingsKgToDisplayGram;

  String _formatDateLine(DateTime dt) {
    final local = dt.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '${local.year}/$month/$day';
  }

  String _formatTimeLine(DateTime dt) {
    final local = dt.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    final second = local.second.toString().padLeft(2, '0');
    return '$hour:$minute:$second';
  }

  Future<void> _notifyLowStockIfNeeded(
    FoodItem item,
    double currentDisplayGrams,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final lowStockStateKey = '$_lowStockStateKeyPrefix${item.id}';
    final isLowStock = currentDisplayGrams <= item.thresholdDisplayGrams;
    final wasLowStock =
        prefs.getBool(lowStockStateKey) ?? (_wasLowStock[item.id] ?? false);
    _wasLowStock[item.id] = isLowStock;
    await prefs.setBool(lowStockStateKey, isLowStock);

    if (!isLowStock) {
      if (wasLowStock) {
        await _notificationsPlugin.cancel(id: item.notificationId);
      }
      return;
    }

    if (wasLowStock) {
      return;
    }

    await _notificationsPlugin.show(
      id: item.notificationId,
      title: '${item.name} の在庫警告',
      body: item.lowStockMessage,
      notificationDetails: _buildLowStockNotificationDetails(),
    );
  }

  Future<void> _performAutoSync() async {
    bool hasUpdates = false;
    for (final item in _foodItems) {
      final token = _tokens[item.id];
      final useSim = _useSimulation[item.id] ?? false;
      // Only refresh from API if connected and NOT using in-app simulator
      if (token != null && !useSim) {
        hasUpdates = true;
        await _refreshWeight(item.id);
      }
    }
    if (mounted && hasUpdates) {
      setState(() {
        _lastAutoSyncTime = DateTime.now();
      });
    }
  }

  Future<void> _loadAllTokensAndFetch() async {
    setState(() {
      for (final item in _foodItems) {
        _loadingStates[item.id] = true;
        _errorMessages[item.id] = '';
      }
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      for (final item in _foodItems) {
        final accessToken = prefs.getString('withings_access_token_${item.id}');
        final refreshToken = prefs.getString(
          'withings_refresh_token_${item.id}',
        );
        final scope = prefs.getString('withings_scope_${item.id}');
        final tokenType = prefs.getString('withings_token_type_${item.id}');
        final userId = prefs.getString('withings_user_id_${item.id}');
        final expiresAtStr = prefs.getString('withings_expires_at_${item.id}');

        if (accessToken != null &&
            refreshToken != null &&
            expiresAtStr != null) {
          final expiresAt = DateTime.parse(expiresAtStr);
          final now = DateTime.now().toUtc();

          WithingsToken token;
          if (expiresAt.isBefore(now)) {
            try {
              final newToken = await _withingsService.refreshToken(
                refreshToken,
              );
              await _saveToken(item.id, newToken);
              token = newToken;
            } catch (e) {
              if (mounted) {
                setState(() {
                  _errorMessages[item.id] = '自動更新失敗: $e';
                });
              }
              continue;
            }
          } else {
            final remainingSeconds = expiresAt.difference(now).inSeconds;
            token = WithingsToken(
              accessToken: accessToken,
              refreshToken: refreshToken,
              expiresInSeconds: remainingSeconds,
              scope: scope ?? 'user.metrics',
              tokenType: tokenType ?? 'Bearer',
              userId: userId,
            );
          }

          try {
            final measurement = await _withingsService.fetchLatestWeight(
              accessToken: token.accessToken,
            );
            await _notifyLowStockIfNeeded(
              item,
              _toDisplayGrams(measurement.valueKg),
            );
            if (mounted) {
              setState(() {
                _tokens[item.id] = token;
                _measurements[item.id] = measurement;
              });
            }
          } catch (e) {
            if (mounted) {
              setState(() {
                _errorMessages[item.id] = 'データ取得失敗: $e';
              });
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error loading tokens: $e');
    } finally {
      if (mounted) {
        setState(() {
          for (final item in _foodItems) {
            _loadingStates[item.id] = false;
          }
        });
      }
    }
  }

  Future<void> _saveToken(String foodId, WithingsToken token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('withings_access_token_$foodId', token.accessToken);
    await prefs.setString('withings_refresh_token_$foodId', token.refreshToken);
    await prefs.setString('withings_scope_$foodId', token.scope);
    await prefs.setString('withings_token_type_$foodId', token.tokenType);
    if (token.userId != null) {
      await prefs.setString('withings_user_id_$foodId', token.userId!);
    } else {
      await prefs.remove('withings_user_id_$foodId');
    }
    await prefs.setString(
      'withings_expires_at_$foodId',
      token.expiresAt.toIso8601String(),
    );
  }

  Future<void> _disconnect(String foodId) async {
    setState(() {
      _loadingStates[foodId] = true;
      _errorMessages[foodId] = '';
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('withings_access_token_$foodId');
      await prefs.remove('withings_refresh_token_$foodId');
      await prefs.remove('withings_scope_$foodId');
      await prefs.remove('withings_token_type_$foodId');
      await prefs.remove('withings_user_id_$foodId');
      await prefs.remove('withings_expires_at_$foodId');

      if (!mounted) return;
      setState(() {
        _tokens.remove(foodId);
        _measurements.remove(foodId);
        _wasLowStock.remove(foodId);
      });
    } catch (error) {
      setState(() {
        _errorMessages[foodId] = '連携の解除に失敗しました: $error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loadingStates[foodId] = false;
        });
      }
    }
  }

  Future<void> _signInAndFetch(String foodId) async {
    setState(() {
      _loadingStates[foodId] = true;
      _errorMessages[foodId] = '';
    });

    try {
      final token = await _withingsService.authenticate();
      await _saveToken(foodId, token);
      final measurement = await _withingsService.fetchLatestWeight(
        accessToken: token.accessToken,
      );
      final item = _foodItems.firstWhere((food) => food.id == foodId);
      await _notifyLowStockIfNeeded(item, _toDisplayGrams(measurement.valueKg));

      if (!mounted) {
        return;
      }

      setState(() {
        _tokens[foodId] = token;
        _measurements[foodId] = measurement;
      });
    } on WithingsApiException catch (error) {
      setState(() {
        _errorMessages[foodId] = error.message;
      });
    } catch (error) {
      setState(() {
        _errorMessages[foodId] = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _loadingStates[foodId] = false;
        });
      }
    }
  }

  Future<void> _refreshWeight(String foodId) async {
    final token = _tokens[foodId];
    if (token == null) {
      return;
    }

    setState(() {
      _loadingStates[foodId] = true;
      _errorMessages[foodId] = '';
    });

    try {
      WithingsToken currentToken = token;
      final prefs = await SharedPreferences.getInstance();
      final expiresAtStr = prefs.getString('withings_expires_at_$foodId');
      if (expiresAtStr != null) {
        final expiresAt = DateTime.parse(expiresAtStr);
        if (expiresAt.isBefore(DateTime.now().toUtc())) {
          // Token is expired. Refresh it.
          final newToken = await _withingsService.refreshToken(
            token.refreshToken,
          );
          await _saveToken(foodId, newToken);
          currentToken = newToken;
          if (mounted) {
            setState(() {
              _tokens[foodId] = newToken;
            });
          }
        }
      }

      final measurement = await _withingsService.fetchLatestWeight(
        accessToken: currentToken.accessToken,
      );
      final item = _foodItems.firstWhere((food) => food.id == foodId);
      await _notifyLowStockIfNeeded(item, _toDisplayGrams(measurement.valueKg));

      if (!mounted) {
        return;
      }

      setState(() {
        _measurements[foodId] = measurement;
      });
    } on WithingsApiException catch (error) {
      setState(() {
        _errorMessages[foodId] = error.message;
      });
    } catch (error) {
      setState(() {
        _errorMessages[foodId] = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _loadingStates[foodId] = false;
        });
      }
    }
  }

  Future<void> _launchUrl(String urlString) async {
    final url = Uri.parse(urlString);
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('ページを開けませんでした: $urlString')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.kitchen_outlined, color: Color(0xFF005B4F)),
            SizedBox(width: 8),
            Text(
              'FoodSensor',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 24),
            ),
          ],
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '冷蔵庫内スマート管理',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: const Color(0xFF2C3E35),
                          ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Withings重量センサーを用いて食材ごとの重量減少を検知し、残量に応じて自動購入ページへ誘導します。',
                      style: TextStyle(color: Color(0xFF5A7065), fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    // Auto Sync Settings Panel
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.6),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.autorenew,
                            size: 18,
                            color: _isAutoSyncEnabled
                                ? const Color(0xFF005B4F)
                                : Colors.grey,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _isAutoSyncEnabled
                                  ? '自動同期中 (30秒間隔) ${_lastAutoSyncTime != null ? "最終: ${_lastAutoSyncTime!.toLocal().toString().substring(11, 19)}" : ""}'
                                  : '自動同期オフ',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF4A5B56),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const Text(
                            '自動更新',
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFF4A5B56),
                            ),
                          ),
                          const SizedBox(width: 4),
                          SizedBox(
                            height: 28,
                            child: Switch.adaptive(
                              value: _isAutoSyncEnabled,
                              activeColor: const Color(0xFF005B4F),
                              onChanged: (val) {
                                setState(() {
                                  _isAutoSyncEnabled = val;
                                  if (val) {
                                    _startAutoSyncTimer();
                                    _performAutoSync();
                                    unawaited(_registerBackgroundSync());
                                  } else {
                                    _autoSyncTimer?.cancel();
                                    unawaited(_cancelBackgroundSync());
                                  }
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _foodItems.length,
                  onPageChanged: (index) {
                    setState(() {
                      _currentPageIndex = index;
                    });
                  },
                  itemBuilder: (context, index) {
                    final item = _foodItems[index];
                    final token = _tokens[item.id];
                    final measurement = _measurements[item.id];
                    final isLoading = _loadingStates[item.id] ?? false;
                    final errorMessage = _errorMessages[item.id] ?? '';

                    final isConnected = token != null;

                    // Simulation logic
                    final useSim = _useSimulation[item.id] ?? false;
                    final hasWeight = measurement != null || useSim;
                    final currentDisplayGrams = useSim
                        ? (_simulatedWeights[item.id] ??
                              (item.thresholdDisplayGrams + 30).toDouble())
                        : _toDisplayGrams(measurement?.valueKg ?? 0.0);

                    final isLowStock =
                        hasWeight &&
                        currentDisplayGrams <= item.thresholdDisplayGrams;

                    // Page transition scale effect
                    double difference = (index - _pageValue).abs();
                    double scale = 1.0 - (difference * 0.08).clamp(0.0, 1.0);
                    double opacity = 1.0 - (difference * 0.25).clamp(0.0, 1.0);

                    return Transform.scale(
                      scale: scale,
                      child: Opacity(
                        opacity: opacity,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Card(
                            elevation: 8,
                            shadowColor: Colors.black.withOpacity(0.12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(28),
                            ),
                            color: Colors.white.withOpacity(0.93),
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Header Row (Emoji + Name)
                                  Row(
                                    children: [
                                      Container(
                                        width: 60,
                                        height: 60,
                                        decoration: const BoxDecoration(
                                          color: Color(0xFFE2F0D9),
                                          shape: BoxShape.circle,
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          item.emoji,
                                          style: const TextStyle(fontSize: 32),
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.name,
                                              style: const TextStyle(
                                                fontSize: 20,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF2C3E35),
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Row(
                                              children: [
                                                Text(
                                                  '警告値: ${item.thresholdDisplayGrams} g',
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    color: Color(0xFF6B8075),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Text(
                                                  item.referenceAmountLabel,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    color: Color(0xFF7C8F86),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const Divider(
                                    height: 24,
                                    thickness: 1,
                                    color: Color(0xFFE2EDE7),
                                  ),

                                  // Middle Status Box
                                  Expanded(
                                    child: SingleChildScrollView(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              const Text(
                                                '接続ステータス',
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF4A5B56),
                                                ),
                                              ),
                                              // Simulation Toggle Checkbox
                                              Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Checkbox(
                                                    value: useSim,
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    onChanged: (val) {
                                                      setState(() {
                                                        _useSimulation[item
                                                                .id] =
                                                            val ?? false;
                                                        if (val == true &&
                                                            !_simulatedWeights
                                                                .containsKey(
                                                                  item.id,
                                                                )) {
                                                          _simulatedWeights[item
                                                                  .id] =
                                                              (item.thresholdDisplayGrams +
                                                                      30)
                                                                  .toDouble();
                                                        }
                                                      });
                                                      if (val == true) {
                                                        unawaited(
                                                          _notifyLowStockIfNeeded(
                                                            item,
                                                            _simulatedWeights[item
                                                                    .id] ??
                                                                item.thresholdDisplayGrams
                                                                    .toDouble(),
                                                          ),
                                                        );
                                                      }
                                                    },
                                                  ),
                                                  const Text(
                                                    '模擬テスト',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: Color(0xFF005B4F),
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          _StatusRow(
                                            label: 'OAuth 接続',
                                            value: isConnected ? '接続済み' : '未接続',
                                            valueColor: isConnected
                                                ? const Color(0xFF2E7D32)
                                                : Colors.grey,
                                          ),
                                          const SizedBox(height: 8),
                                          _StatusRow(
                                            label: '現在重量',
                                            value: !hasWeight
                                                ? '未取得'
                                                : '${currentDisplayGrams.toStringAsFixed(0)} g${useSim ? " (模擬)" : ""}',
                                            valueColor: useSim
                                                ? const Color(0xFF005B4F)
                                                : null,
                                          ),
                                          if (useSim) ...[
                                            const SizedBox(height: 4),
                                            Slider(
                                              value: currentDisplayGrams.clamp(
                                                0.0,
                                                1000.0,
                                              ),
                                              min: 0.0,
                                              max: 1000.0,
                                              divisions: 100,
                                              activeColor: const Color(
                                                0xFF005B4F,
                                              ),
                                              label:
                                                  '${currentDisplayGrams.toStringAsFixed(0)} g',
                                              onChanged: (val) {
                                                setState(() {
                                                  _simulatedWeights[item.id] =
                                                      val;
                                                });
                                                unawaited(
                                                  _notifyLowStockIfNeeded(
                                                    item,
                                                    val,
                                                  ),
                                                );
                                              },
                                            ),
                                          ],
                                          if (measurement != null &&
                                              !useSim) ...[
                                            const SizedBox(height: 8),
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                const SizedBox(
                                                  width: 100,
                                                  child: Text(
                                                    '測定日時',
                                                    style: TextStyle(
                                                      color: Color(0xFF758A81),
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        _formatDateLine(
                                                          measurement
                                                              .measuredAt,
                                                        ),
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 14,
                                                          color: Color(
                                                            0xFF2C3E35,
                                                          ),
                                                        ),
                                                      ),
                                                      Text(
                                                        _formatTimeLine(
                                                          measurement
                                                              .measuredAt,
                                                        ),
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 14,
                                                          color: Color(
                                                            0xFF2C3E35,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                          if (hasWeight) ...[
                                            const SizedBox(height: 12),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 16,
                                                    vertical: 10,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: isLowStock
                                                    ? const Color(0xFFFFEBE1)
                                                    : const Color(0xFFE8F5E9),
                                                borderRadius:
                                                    BorderRadius.circular(16),
                                                border: Border.all(
                                                  color: isLowStock
                                                      ? const Color(0xFFFFCCBC)
                                                      : const Color(0xFFC8E6C9),
                                                ),
                                              ),
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    isLowStock
                                                        ? Icons
                                                              .warning_amber_rounded
                                                        : Icons
                                                              .check_circle_outline,
                                                    color: isLowStock
                                                        ? const Color(
                                                            0xFFE64A19,
                                                          )
                                                        : const Color(
                                                            0xFF2E7D32,
                                                          ),
                                                    size: 20,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    isLowStock
                                                        ? item.lowStockMessage
                                                        : '在庫あり: 順調',
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: isLowStock
                                                          ? const Color(
                                                              0xFFD84315,
                                                            )
                                                          : const Color(
                                                              0xFF2E7D32,
                                                            ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                          if (errorMessage.isNotEmpty) ...[
                                            const SizedBox(height: 12),
                                            Text(
                                              errorMessage,
                                              style: const TextStyle(
                                                color: Color(0xFFC62828),
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),

                                  const SizedBox(height: 16),

                                  // Bottom Buttons
                                  if (isLoading)
                                    const Center(
                                      child: Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        child: CircularProgressIndicator(),
                                      ),
                                    )
                                  else ...[
                                    if (isLowStock) ...[
                                      FilledButton.icon(
                                        onPressed: () =>
                                            _launchUrl(item.purchaseUrl),
                                        icon: const Icon(Icons.shopping_cart),
                                        label: const Text('西友で購入する'),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xFFFF9900,
                                          ),
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 14,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                    if (!isConnected)
                                      FilledButton.icon(
                                        onPressed: () =>
                                            _signInAndFetch(item.id),
                                        icon: const Icon(Icons.login),
                                        label: Text('${item.name} センサーに接続'),
                                        style: FilledButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 14,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                          ),
                                        ),
                                      )
                                    else
                                      Row(
                                        children: [
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              onPressed: () =>
                                                  _refreshWeight(item.id),
                                              icon: const Icon(
                                                Icons.sync,
                                                size: 18,
                                              ),
                                              label: const Text(
                                                '再取得',
                                                style: TextStyle(fontSize: 13),
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      vertical: 12,
                                                    ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: TextButton.icon(
                                              onPressed: () =>
                                                  _disconnect(item.id),
                                              icon: const Icon(
                                                Icons.logout,
                                                size: 18,
                                                color: Color(0xFFC62828),
                                              ),
                                              label: const Text(
                                                '解除',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: Color(0xFFC62828),
                                                ),
                                              ),
                                              style: TextButton.styleFrom(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      vertical: 12,
                                                    ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              // Dots Indicator
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: _foodItems.asMap().entries.map((entry) {
                  final index = entry.key;
                  final isActive = _currentPageIndex == index;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 12,
                    ),
                    height: 8,
                    width: isActive ? 24 : 8,
                    decoration: BoxDecoration(
                      color: isActive
                          ? const Color(0xFF005B4F)
                          : const Color(0xFFB0C5BA),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 100,
          child: Text(
            label,
            style: const TextStyle(color: Color(0xFF758A81), fontSize: 13),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: valueColor ?? const Color(0xFF2C3E35),
            ),
          ),
        ),
      ],
    );
  }
}
