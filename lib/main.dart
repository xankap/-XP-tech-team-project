// =============================================================================
// DIGITAL GAS METER (DGM) - Flutter Application  [DEBUGGED]
// =============================================================================
// Fix log:
//   FIX-01  main() now calls runApp(DGMApp()) and includes SystemChrome setup.
//   FIX-02  DGMApp class restored — MaterialApp entry point was missing.
//   FIX-03  _AppState/_AppStateData moved BEFORE MainShell (definition order).
//   FIX-04  MapScreen StatefulWidget body cleaned — all fields/methods that
//           belonged to _MapScreenState moved back into the State class.
//           createState() re-added to MapScreen.
//   FIX-05  BluetoothService._connect() dead-code stub removed entirely.
//   FIX-06  All .withOpacity() calls replaced with .withValues(alpha:) to
//           silence Flutter deprecation warnings uniformly.
//   FIX-07  NotificationService.evaluate() BuildContext parameter removed —
//           it was unused after switching from banners to push notifications.
//   FIX-08  _requestPermissions() hoisted from inside initState to a proper
//           instance method on _DashboardScreenState.
//   FIX-09  DashboardScreen.build() call-site for evaluate() updated to match
//           new signature (no context arg).
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'theme/app_theme.dart';
import 'widgets/glass/glass_panel.dart';
import 'screens/auth_flow.dart';
import 'screens/retailer_registration_screen.dart';
import 'services/auth_api.dart';
import 'services/session_controller.dart';
import 'services/session_store.dart';
import 'services/xp_api.dart';
import 'widgets/business_gas_card.dart';
import 'widgets/map/web_map_viewer.dart';
import 'widgets/responsive_layout.dart';
import 'widgets/retailer_quick_card.dart';
import 'widgets/station_logo_avatar.dart';
import 'widgets/xp_assistant_widget.dart';
import 'widgets/xp_logo.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

// ---------------------------------------------------------------------------
// pubspec.yaml dependencies:
//
//    flutter_bluetooth_serial: ^0.4.0
//    google_maps_flutter: ^2.6.1
//    flutter_local_notifications: ^17.2.2
//    permission_handler: ^11.3.1
//    geolocator: ^12.0.0
//    shared_preferences: ^2.2.3
//    http: ^1.2.1
//    intl: ^0.19.0
//    provider: ^6.1.2
// ---------------------------------------------------------------------------

// ─── Global notification plugin instance ────────────────────────────────────
final FlutterLocalNotificationsPlugin notificationsPlugin =
    FlutterLocalNotificationsPlugin();

// ════════════════════════════════════════════════════════════════════════════
// ENTRY POINT  [FIX-01] main() now initialises notifications AND calls runApp
// ════════════════════════════════════════════════════════════════════════════

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock to portrait on mobile surfaces; keep web/desktop free to rotate/resize
  if (!kIsWeb) {
    await SystemChrome.setPreferredOrientations(
        [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
  }

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: AppTheme.corporateBlue,
    statusBarIconBrightness: Brightness.light,
  ));

  // Initialise local notifications
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
  const ios = DarwinInitializationSettings(
    requestAlertPermission: true,
    requestBadgePermission: true,
    requestSoundPermission: true,
  );
  await notificationsPlugin.initialize(
    settings: const InitializationSettings(android: android, iOS: ios),
  );

  // Signed-in check is LOCAL ONLY (secure storage / localStorage), so the app
  // opens straight to home with no network. Validation happens later, in the
  // background, inside AuthBootstrapFlow.
  final session = SessionController(store: SessionStore.platformDefault());
  SessionController.instance = session;
  await session.restore();

  runApp(DGMApp(session: session)); // [FIX-01] was missing entirely
}

// ════════════════════════════════════════════════════════════════════════════
// APP ROOT  [FIX-02] DGMApp class was missing — restored
// ════════════════════════════════════════════════════════════════════════════

class DGMApp extends StatefulWidget {
  final SessionController session;
  const DGMApp({super.key, required this.session});

  @override
  State<DGMApp> createState() => _DGMAppState();
}

class _DGMAppState extends State<DGMApp> {
  ThemeMode _themeMode = ThemeMode.system;

  void _setThemeMode(ThemeMode mode) {
    setState(() => _themeMode = mode);
  }

  @override
  Widget build(BuildContext context) {
    return _AppState(
      child: MaterialApp(
        title: 'XP GAS · Digital Gas Meter',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: _themeMode,
        builder: (context, child) => XpAssistantOverlay(
          child: child ?? const SizedBox.shrink(),
        ),
        home: AuthBootstrapFlow(
          session: widget.session,
          homeBuilder: (onLogout, user) => _ThemeScope(
            themeMode: _themeMode,
            onThemeModeChanged: _setThemeMode,
            child: MainShell(
                onLogout: onLogout,
                accountLabel: user.displayName,
                session: widget.session),
          ),
        ),
      ),
    );
  }
}

class _ThemeScope extends InheritedWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  const _ThemeScope({
    required this.themeMode,
    required this.onThemeModeChanged,
    required super.child,
  });

  static _ThemeScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ThemeScope>()!;

  @override
  bool updateShouldNotify(covariant _ThemeScope oldWidget) =>
      themeMode != oldWidget.themeMode;
}

// ════════════════════════════════════════════════════════════════════════════

enum LeakStatus { ok, warning, critical, unknown }

class GasReading {
  final double percentage;
  final double weightKg;
  final double batterySoc;
  final LeakStatus leakStatus;
  final DateTime timestamp;

  GasReading({
    required this.percentage,
    required this.weightKg,
    required this.batterySoc,
    required this.leakStatus,
    required this.timestamp,
  });

  /// Parse packet: "GAS:72.5,W:5.8,BAT:88,LEAK:0\r\n"
  factory GasReading.fromSerial(String raw) {
    try {
      final parts = raw.trim().split(',');
      double gas = 0, weight = 0, bat = 0;
      int leak = 0;
      for (final p in parts) {
        if (p.startsWith('GAS:')) gas = double.parse(p.substring(4));
        if (p.startsWith('W:')) weight = double.parse(p.substring(2));
        if (p.startsWith('BAT:')) bat = double.parse(p.substring(4));
        if (p.startsWith('LEAK:')) leak = int.parse(p.substring(5));
      }
      final status = leak == 2
          ? LeakStatus.critical
          : leak == 1
              ? LeakStatus.warning
              : LeakStatus.ok;
      return GasReading(
        percentage: gas.clamp(0, 100),
        weightKg: weight,
        batterySoc: bat.clamp(0, 100),
        leakStatus: status,
        timestamp: DateTime.now(),
      );
    } catch (_) {
      return GasReading.empty();
    }
  }

  factory GasReading.empty() => GasReading(
        percentage: 0,
        weightKg: 0,
        batterySoc: 0,
        leakStatus: LeakStatus.unknown,
        timestamp: DateTime.now(),
      );
}

class CookingSession {
  final DateTime start;
  final DateTime end;
  final double gasUsedKg;

  CookingSession(
      {required this.start, required this.end, required this.gasUsedKg});

  Duration get duration => end.difference(start);

  String get formattedDuration {
    final m = duration.inMinutes;
    return m < 60 ? '${m}min' : '${m ~/ 60}h ${m % 60}min';
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 3. BLUETOOTH SERVICE
//    [FIX-05] Removed the unused _connect() stub that duplicated connect()
// ════════════════════════════════════════════════════════════════════════════

enum BtState { disconnected, scanning, connecting, connected, error }

// ─────────────────────────────────────────────────────────────────────────────
// Lightweight model for a discovered / paired device shown in the sheet
// ─────────────────────────────────────────────────────────────────────────────
class BtDeviceInfo {
  final BluetoothDevice device;
  final bool alreadyPaired; // true = found in system bond list
  BtDeviceInfo({required this.device, required this.alreadyPaired});

  String get displayName {
    final name = device.name;
    return name != null && name.isNotEmpty ? name : device.address;
  }

  String get address => device.address;
}

class BluetoothService extends ChangeNotifier {
  BtState _state = BtState.disconnected;
  GasReading _latest = GasReading.empty();
  String? _connectedDevice;
  String? _connectedAddress; // Kept for the existing business/cylinder UI.
  String? _scanError; // Exposes errors to the existing Bluetooth sheet.
  BluetoothConnection? _connection;
  StreamSubscription? _sub;

  final List<BtDeviceInfo> _discovered = [];

  BtState get state => _state;
  GasReading get latest => _latest;
  String? get connectedDevice => _connectedDevice;
  String? get connectedAddress => _connectedAddress;
  String? get scanError => _scanError;
  bool get isScanning => _state == BtState.scanning;
  List<BtDeviceInfo> get discovered => List.unmodifiable(_discovered);

  Future<void> startScan() async {
    if (_state == BtState.connected) return;

    _state = BtState.scanning;
    _scanError = null;
    _discovered.clear();
    notifyListeners();

    try {
      List<BluetoothDevice> bondedDevices =
          await FlutterBluetoothSerial.instance.getBondedDevices();
      for (var d in bondedDevices) {
        _discovered.add(BtDeviceInfo(device: d, alreadyPaired: true));
      }
      notifyListeners();
    } catch (e) {
      _scanError = e.toString().replaceFirst('Exception: ', '');
    }

    _state = BtState.disconnected;
    notifyListeners();
  }

  Future<void> connectToDevice(BtDeviceInfo info) async {
    _state = BtState.connecting;
    notifyListeners();

    try {
      _connection = await BluetoothConnection.toAddress(info.address);

      _connectedDevice = info.displayName;
      _connectedAddress = info.address;
      _scanError = null;
      _state = BtState.connected;
      notifyListeners();

      final buf = StringBuffer();

      _sub = _connection!.input!.listen((Uint8List data) {
        buf.write(ascii.decode(data));
        if (buf.toString().contains('\n')) {
          _latest = GasReading.fromSerial(buf.toString());
          buf.clear();
          notifyListeners();
        }
      });
      _sub!.onDone(() {
        disconnect();
      });
    } catch (e) {
      _scanError =
          'Could not connect to ${info.displayName}: ${e.toString().replaceFirst('Exception: ', '')}';
      _connectedDevice = null;
      _connectedAddress = null;
      _connection = null;
      _state = BtState.error;
      notifyListeners();
    }
  }

  Future<void> connect(String deviceName) async {
    final match = _discovered.where(
        (d) => d.displayName.toLowerCase().contains(deviceName.toLowerCase()));
    if (match.isNotEmpty) {
      await connectToDevice(match.first);
    } else {
      await startScan();
      final retry = _discovered.where((d) =>
          d.displayName.toLowerCase().contains(deviceName.toLowerCase()));
      if (retry.isNotEmpty) await connectToDevice(retry.first);
    }
  }

  Future<void> sendCommand(String command) async {
    if (_state != BtState.connected ||
        _connection == null ||
        !_connection!.isConnected) {
      throw StateError('Connect to a gas meter before sending commands.');
    }
    _connection!.output.add(Uint8List.fromList(ascii.encode('$command\n')));
    await _connection!.output.allSent;
  }

  Future<void> disconnect() async {
    await _sub?.cancel();
    _sub = null;
    await _connection?.close();
    _connection = null;

    _connectedDevice = null;
    _connectedAddress = null;
    _state = BtState.disconnected;
    _latest = GasReading.empty();
    notifyListeners();
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 4. NOTIFICATION SERVICE
//    [FIX-07] Removed unused BuildContext parameter from evaluate()
// ════════════════════════════════════════════════════════════════════════════

class NotificationService {
  static bool _lowGasFired = false;
  static bool _leakFired = false;

  // [FIX-07] No BuildContext needed — push notifications work off-widget
  static void evaluate(GasReading reading) {
    if (reading.leakStatus == LeakStatus.critical && !_leakFired) {
      _leakFired = true;
      _push(1, '⚠️ Gas Leak Detected!',
          'Shut off your cylinder immediately and ventilate.');
    } else if (reading.leakStatus != LeakStatus.critical) {
      _leakFired = false;
    }

    if (reading.percentage <= 20 && !_lowGasFired) {
      _lowGasFired = true;
      _push(2, 'Low Gas Warning',
          '${reading.percentage.toStringAsFixed(0)}% remaining — time to refill.');
    } else if (reading.percentage > 20) {
      _lowGasFired = false;
    }
  }

  static Future<void> _push(int id, String title, String body) async {
    await notificationsPlugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'dgm_channel',
          'Gas Meter Alerts',
          channelDescription: 'Critical alerts for your gas meter',
          importance: Importance.max,
          priority: Priority.high,
          color: AppTheme.corporateBlue,
          icon: '@mipmap/ic_launcher',
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 5. USAGE HISTORY SERVICE
// ════════════════════════════════════════════════════════════════════════════

class HistoryService extends ChangeNotifier {
  static const _storageKey = 'xp_gas_usage_sessions_v1';
  final List<CookingSession> _sessions = [];
  final List<double> _dailyUsage = List<double>.filled(7, 0);
  double? _lastWeight;
  DateTime? _sessionStart;
  bool _loaded = false;

  List<CookingSession> get sessions => List.unmodifiable(_sessions);
  List<double> get dailyUsage => List.unmodifiable(_dailyUsage);
  bool get isLoaded => _loaded;

  HistoryService() {
    load();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _sessions
          ..clear()
          ..addAll(decoded.map((item) {
            final m = item as Map<String, dynamic>;
            return CookingSession(
              start: DateTime.parse(m['start'] as String),
              end: DateTime.parse(m['end'] as String),
              gasUsedKg: (m['gasUsedKg'] as num).toDouble(),
            );
          }));
      } catch (_) {
        // Ignore a corrupt local history payload; never seed fake sessions.
      }
    }
    _rebuildDailyUsage();
    _loaded = true;
    notifyListeners();
  }

  void _rebuildDailyUsage() {
    for (var i = 0; i < 7; i++) {
      _dailyUsage[i] = 0;
    }
    final now = DateTime.now();
    for (final session in _sessions) {
      final age = DateTime(now.year, now.month, now.day)
          .difference(
              DateTime(session.end.year, session.end.month, session.end.day))
          .inDays;
      if (age >= 0 && age < 7) _dailyUsage[6 - age] += session.gasUsedKg;
    }
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _storageKey,
        jsonEncode(_sessions
            .map((s) => {
                  'start': s.start.toIso8601String(),
                  'end': s.end.toIso8601String(),
                  'gasUsedKg': s.gasUsedKg,
                })
            .toList()));
  }

  void recordReading(GasReading r) {
    if (r.weightKg <= 0) return;
    _lastWeight ??= r.weightKg;
    if (_sessionStart == null && r.weightKg < (_lastWeight! - 0.01)) {
      _sessionStart = DateTime.now();
    }
    if (_sessionStart != null && r.weightKg >= (_lastWeight! - 0.005)) {
      final used = _lastWeight! - r.weightKg;
      if (used > 0.01) {
        _sessions.insert(
            0,
            CookingSession(
                start: _sessionStart!, end: DateTime.now(), gasUsedKg: used));
        _rebuildDailyUsage();
        _persist();
        notifyListeners();
      }
      _sessionStart = null;
    }
    _lastWeight = r.weightKg;
  }
}

class GasCylinder {
  final String id;
  String name;
  String location;
  String meterAddress;
  double cylinderSizeKg;
  GasCylinder(
      {required this.id,
      required this.name,
      required this.location,
      required this.meterAddress,
      this.cylinderSizeKg = 0});
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'location': location,
        'meterAddress': meterAddress,
        'cylinderSizeKg': cylinderSizeKg
      };
  factory GasCylinder.fromJson(Map<String, dynamic> j) => GasCylinder(
      id: j['id'] as String,
      name: j['name'] as String,
      location: j['location'] as String,
      meterAddress: j['meterAddress'] as String,
      cylinderSizeKg: (j['cylinderSizeKg'] as num? ?? 0).toDouble());
}

// ════════════════════════════════════════════════════════════════════════════
// 6. APP STATE  [FIX-03] Moved before MainShell so it compiles in order
// ════════════════════════════════════════════════════════════════════════════

class _AppState extends StatefulWidget {
  final Widget child;
  const _AppState({required this.child});

  @override
  State<_AppState> createState() => _AppStateData();

  static _AppStateData of(BuildContext ctx) =>
      ctx.findAncestorStateOfType<_AppStateData>()!;
}

class _AppStateData extends State<_AppState> {
  final btService = BluetoothService();
  final historyService = HistoryService();
  bool demoBusinessAccess = false;
  final List<GasCylinder> cylinders = [];
  String? activeCylinderId;
  static const _cylindersKey = 'xp_business_cylinders_v1';

  Future<void> loadCylinders() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cylindersKey);
    if (raw != null) {
      try {
        cylinders
          ..clear()
          ..addAll((jsonDecode(raw) as List<dynamic>).map((e) =>
              GasCylinder.fromJson(Map<String, dynamic>.from(e as Map))));
        activeCylinderId ??= cylinders.isEmpty ? null : cylinders.first.id;
        if (mounted) setState(() {});
      } catch (_) {}
    }
  }

  Future<void> saveCylinders() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _cylindersKey, jsonEncode(cylinders.map((c) => c.toJson()).toList()));
  }

  @override
  void initState() {
    super.initState();
    btService.addListener(_onBtUpdate);
    loadCylinders();
  }

  void _onBtUpdate() {
    if (btService.state == BtState.connected) {
      historyService.recordReading(btService.latest);
    }
  }

  @override
  void dispose() {
    btService.removeListener(_onBtUpdate);
    btService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// ════════════════════════════════════════════════════════════════════════════
// 7. MAIN SHELL
// ════════════════════════════════════════════════════════════════════════════

class MainShell extends StatefulWidget {
  final VoidCallback? onLogout;

  /// Signed-in account shown in Settings (available offline).
  final String? accountLabel;
  final SessionController? session;
  const MainShell({super.key, this.onLogout, this.accountLabel, this.session});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  List<Widget> get _screens => [
        DashboardScreen(accountLabel: widget.accountLabel),
        const MapScreen(),
        const HistoryScreen(),
        SettingsScreen(
            onLogout: widget.onLogout,
            accountLabel: widget.accountLabel,
            session: widget.session),
      ];

  void _selectTab(int i) {
    if ((i == 1 || i == 2) && !_AppState.of(context).demoBusinessAccess) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Sign in or enable developer demo access in Settings to use this feature.')));
      return;
    }
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = XpLayout.isDesktop(context);

    if (!isDesktop) {
      return Scaffold(
        body: IndexedStack(index: _index, children: _screens),
        bottomNavigationBar: _buildNav(),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sidebarBg = isDark ? const Color(0xFF0E172B) : Colors.white;
    final borderColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    const navItems = [
      (icon: Icons.speed_rounded, label: 'Dashboard'),
      (icon: Icons.location_on_rounded, label: 'Find Refill'),
      (icon: Icons.bar_chart_rounded, label: 'History'),
      (icon: Icons.settings_rounded, label: 'Settings'),
    ];

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0A1120) : const Color(0xFFF4F7FC),
      body: Row(
        children: [
          Container(
            width: 248,
            decoration: BoxDecoration(
              color: sidebarBg,
              border: Border(right: BorderSide(color: borderColor)),
            ),
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                    child: Row(
                      children: [
                        const XpLogo(
                          width: 32,
                          padding: EdgeInsets.all(6),
                          shadow: false,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'XP GAS',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 17,
                                  letterSpacing: 0.5,
                                  color: isDark ? Colors.white : AppTheme.corporateBlue,
                                ),
                              ),
                              Text(
                                'Web Portal',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark ? Colors.white60 : AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: borderColor),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: navItems.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 4),
                      itemBuilder: (context, idx) {
                        final item = navItems[idx];
                        final selected = _index == idx;
                        return Material(
                          color: selected
                              ? AppTheme.corporateBlue.withValues(alpha: isDark ? 0.25 : 0.10)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _selectTab(idx),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 12),
                              child: Row(
                                children: [
                                  Icon(
                                    item.icon,
                                    size: 21,
                                    color: selected
                                        ? (isDark ? const Color(0xFF60A5FA) : AppTheme.corporateBlue)
                                        : (isDark ? Colors.white70 : AppTheme.textSecondary),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    item.label,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                      color: selected
                                          ? (isDark ? Colors.white : AppTheme.corporateBlue)
                                          : (isDark ? Colors.white70 : AppTheme.textSecondary),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Divider(height: 1, color: borderColor),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.accountLabel != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF16223B)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 14,
                                  backgroundColor: AppTheme.corporateBlue,
                                  child: Text(
                                    widget.accountLabel!.isNotEmpty
                                        ? widget.accountLabel![0].toUpperCase()
                                        : 'U',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    widget.accountLabel!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: isDark ? Colors.white : AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (widget.onLogout != null) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: widget.onLogout,
                            icon: const Icon(Icons.logout_rounded, size: 16),
                            label: const Text('Sign Out'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.statusCritical,
                              side: BorderSide(
                                  color: AppTheme.statusCritical.withValues(alpha: 0.35)),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: IndexedStack(index: _index, children: _screens),
          ),
        ],
      ),
    );
  }

  Widget _buildNav() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: GlassPanel(
          strength: GlassStrength.strong,
          blurSigma: AppTheme.glassBlurLarge,
          borderRadius: BorderRadius.circular(AppTheme.glassRadiusNav),
          elevated: true,
          child: BottomNavigationBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            currentIndex: _index,
            onTap: _selectTab,
            items: const [
              BottomNavigationBarItem(
                  icon: Icon(Icons.speed_rounded), label: 'Dashboard'),
              BottomNavigationBarItem(
                  icon: Icon(Icons.location_on_rounded), label: 'Find Refill'),
              BottomNavigationBarItem(
                  icon: Icon(Icons.bar_chart_rounded), label: 'History'),
              BottomNavigationBarItem(
                  icon: Icon(Icons.settings_rounded), label: 'Settings'),
            ],
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 8. DASHBOARD SCREEN
//    [FIX-08] _requestPermissions hoisted to instance method
//    [FIX-09] evaluate() call updated — no context arg
// ════════════════════════════════════════════════════════════════════════════

class DashboardScreen extends StatefulWidget {
  final String? accountLabel;
  const DashboardScreen({super.key, this.accountLabel});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with TickerProviderStateMixin {
  late AnimationController _pulseCtrl;
  RemoteMeter? _cloudMeter;
  bool _cloudLoading = false;

  @override
  void initState() {
    super.initState();
    _requestPermissions(); // [FIX-08] now calls a proper instance method

    _pulseCtrl =
        AnimationController(vsync: this, duration: const Duration(seconds: 2))
          ..repeat(reverse: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCloudMeter());
  }

  Future<void> _loadCloudMeter() async {
    if (!mounted || _cloudLoading) return;
    final token = SessionController.instance?.accessToken;
    if (token == null || token.isEmpty) return;
    setState(() => _cloudLoading = true);
    try {
      final meters = await XpApi().myMeters();
      if (!mounted) return;
      final withReading = meters.where((m) => m.latestReading != null).toList();
      setState(() {
        _cloudMeter = withReading.isNotEmpty
            ? withReading.first
            : (meters.isNotEmpty ? meters.first : null);
      });
    } catch (_) {
      // Best-effort cloud sync; keep existing state if offline.
    } finally {
      if (mounted) setState(() => _cloudLoading = false);
    }
  }

  GasReading _cloudReadingOf(RemoteMeter m) {
    final r = m.latestReading;
    if (r == null) return GasReading.empty();
    final leak = r.leakLevel == 2
        ? LeakStatus.critical
        : r.leakLevel == 1
            ? LeakStatus.warning
            : r.leakLevel == 0
                ? LeakStatus.ok
                : LeakStatus.unknown;
    return GasReading(
      percentage: (r.percent ?? 0).clamp(0, 100),
      weightKg: r.weightKg ?? 0,
      batterySoc: (r.battery ?? 0).toDouble().clamp(0, 100),
      leakStatus: leak,
      timestamp: r.recordedAt ?? m.lastReadingAt ?? DateTime.now(),
    );
  }

  String _relativeTime(DateTime dt) {
    final diff = DateTime.now().difference(dt.toLocal());
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  Future<void> _requestPermissions() async {
    await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.location,
      Permission.notification,
    ].request();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appState = _AppState.of(context);
    return AnimatedBuilder(
      animation: appState.btService,
      builder: (context, _) {
        final bt = appState.btService;
        final isBtLive = bt.state == BtState.connected;
        final hasCloudReading = !isBtLive && _cloudMeter?.latestReading != null;
        final reading = isBtLive
            ? bt.latest
            : (hasCloudReading ? _cloudReadingOf(_cloudMeter!) : bt.latest);
        final isLive = isBtLive || hasCloudReading;
        final sourceLabel = isBtLive
            ? 'Bluetooth Live'
            : hasCloudReading
                ? 'Cloud Live · ${_relativeTime(reading.timestamp)}'
                : null;
        if (isBtLive) {
          NotificationService.evaluate(reading); // [FIX-09] no context arg
        }
        final isDesktop = XpLayout.isDesktop(context);
        if (!isDesktop) {
          return Scaffold(
            backgroundColor: AppTheme.offWhite,
            body: RefreshIndicator(
              onRefresh: _loadCloudMeter,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  _buildAppBar(bt, reading,
                      isCloudLive: hasCloudReading),
                  SliverToBoxAdapter(
                    child: Column(
                      children: [
                        if (widget.accountLabel != null &&
                            widget.accountLabel!.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Hi, ${widget.accountLabel}',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.corporateBlue,
                                    ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        const RetailerQuickCard(),
                        _buildGaugeCard(reading,
                            isLive: isLive, sourceLabel: sourceLabel),
                        const SizedBox(height: 4),
                        _buildStatusRow(reading, isLive: isLive),
                        const SizedBox(height: 4),
                        _buildMetricsRow(reading, isLive: isLive),
                        const SizedBox(height: 16),
                        if (!isBtLive) _buildConnectPrompt(bt),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // Desktop Dashboard: 2-Column Adaptive Workspace
        final connected = isLive;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Scaffold(
          backgroundColor:
              isDark ? const Color(0xFF0A1120) : const Color(0xFFF4F7FC),
          body: RefreshIndicator(
            onRefresh: _loadCloudMeter,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Desktop Top Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.accountLabel != null &&
                                          widget.accountLabel!.trim().isNotEmpty
                                      ? 'Welcome back, ${widget.accountLabel}'
                                      : 'Digital Gas Meter Dashboard',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.5,
                                    color: isDark
                                        ? Colors.white
                                        : AppTheme.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Live cylinder telemetry, safety monitoring, and refill readiness',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: isDark
                                        ? Colors.white60
                                        : AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: connected
                                  ? AppTheme.statusOK.withValues(alpha: 0.12)
                                  : AppTheme.corporateBlue.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: connected
                                    ? AppTheme.statusOK.withValues(alpha: 0.4)
                                    : AppTheme.corporateBlue
                                        .withValues(alpha: 0.25),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isBtLive
                                      ? Icons.bluetooth_connected_rounded
                                      : hasCloudReading
                                          ? Icons.cloud_done_rounded
                                          : Icons.bluetooth_searching_rounded,
                                  size: 16,
                                  color: connected
                                      ? AppTheme.statusOK
                                      : AppTheme.corporateBlue,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  isBtLive
                                      ? 'Meter Connected'
                                      : hasCloudReading
                                          ? 'Cloud Live'
                                          : 'Meter Offline',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: connected
                                        ? AppTheme.statusOK
                                        : AppTheme.corporateBlue,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 6,
                            child: Column(
                              children: [
                                _buildGaugeCard(reading,
                                    isLive: isLive, sourceLabel: sourceLabel),
                                const SizedBox(height: 12),
                                _buildStatusRow(reading, isLive: isLive),
                                const SizedBox(height: 12),
                                _buildMetricsRow(reading, isLive: isLive),
                              ],
                            ),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            flex: 4,
                            child: Column(
                              children: [
                                const RetailerQuickCard(),
                                if (!isBtLive) ...[
                                  const SizedBox(height: 12),
                                  _buildConnectPrompt(bt),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAppBar(BluetoothService bt, GasReading r,
      {bool isCloudLive = false}) {
    final connected = bt.state == BtState.connected;
    final badgeColor = connected
        ? Colors.green.shade400
        : isCloudLive
            ? AppTheme.skyBlue
            : Colors.white.withValues(alpha: 0.25);
    final badgeIcon = connected
        ? Icons.bluetooth_connected
        : isCloudLive
            ? Icons.cloud_done_rounded
            : Icons.bluetooth_disabled;
    final badgeText = connected
        ? 'Live'
        : isCloudLive
            ? 'Cloud'
            : 'Offline';

    return SliverAppBar(
      expandedHeight: 80,
      pinned: true,
      backgroundColor: AppTheme.corporateBlue,
      flexibleSpace: FlexibleSpaceBar(
        titlePadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        title: Row(
          children: [
            const Icon(Icons.gas_meter_rounded,
                color: Colors.white70, size: 22),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Digital Gas Meter',
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.white),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: badgeColor,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    badgeIcon,
                    size: 13,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    badgeText,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGaugeCard(GasReading r,
      {required bool isLive, String? sourceLabel}) {
    final pct = isLive ? r.percentage : 0.0;
    final color = pct > 40
        ? AppTheme.statusOK
        : pct > 20
            ? AppTheme.statusWarning
            : AppTheme.statusCritical;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('GAS LEVEL', style: Theme.of(context).textTheme.labelSmall),
                if (sourceLabel != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.skyBlue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      sourceLabel,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.skyBlue,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 200,
              width: 200,
              child: _GaugePainter(percentage: pct, color: color),
            ),
            const SizedBox(height: 16),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 300),
              style: TextStyle(
                fontSize: 48,
                fontWeight: FontWeight.w800,
                color: color,
                letterSpacing: -1,
              ),
              child: Text(
                isLive ? '${pct.toStringAsFixed(1)}%' : '--',
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isLive
                  ? pct > 40
                      ? 'Gas level is good'
                      : pct > 20
                          ? 'Gas running low — consider refilling'
                          : 'Critical — refill immediately'
                  : 'Connect to your meter to see live data',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: color),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusRow(GasReading r, {required bool isLive}) {
    final leak = isLive ? r.leakStatus : LeakStatus.unknown;
    final (label, icon, color) = switch (leak) {
      LeakStatus.ok => (
          'No Leak',
          Icons.check_circle_rounded,
          AppTheme.statusOK
        ),
      LeakStatus.warning => (
          'Possible Leak',
          Icons.warning_rounded,
          AppTheme.statusWarning
        ),
      LeakStatus.critical => (
          'Gas Leak!',
          Icons.dangerous_rounded,
          AppTheme.statusCritical
        ),
      LeakStatus.unknown => (
          'Status Unknown',
          Icons.help_outline_rounded,
          AppTheme.statusUnknown
        ),
    };

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: color.withValues(alpha: 0.06), // [FIX-06]
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
            color: color.withValues(alpha: 0.3), width: 1), // [FIX-06]
      ),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Row(
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('SAFETY STATUS',
                      style: Theme.of(context).textTheme.labelSmall),
                  const SizedBox(height: 2),
                  Text(label,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: color)),
                ],
              ),
            ),
            if (leak == LeakStatus.critical)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.statusCritical,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text('VALVE CLOSED',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricsRow(GasReading r, {required bool isLive}) {
    final connected = isLive;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.scale_rounded,
                            size: 16, color: AppTheme.skyBlue),
                        const SizedBox(width: 6),
                        Text('WEIGHT',
                            style: Theme.of(context).textTheme.labelSmall),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      connected
                          ? '${r.weightKg.toStringAsFixed(1)} kg'
                          : '-- kg',
                      style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.corporateBlue),
                    ),
                    const SizedBox(height: 2),
                    Text('Cylinder load',
                        style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.battery_charging_full_rounded,
                            size: 16, color: AppTheme.skyBlue),
                        const SizedBox(width: 6),
                        Text('BATTERY',
                            style: Theme.of(context).textTheme.labelSmall),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      connected ? '${r.batterySoc.toStringAsFixed(0)}%' : '--%',
                      style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.corporateBlue),
                    ),
                    const SizedBox(height: 2),
                    Text('Meter power',
                        style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectPrompt(BluetoothService bt) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(
        margin: EdgeInsets.zero,
        color: AppTheme.corporateBlue,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Meter Not Connected',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700)),
                    SizedBox(height: 4),
                    Text('Tap to pair and link your digital gas meter.',
                        style: TextStyle(color: Colors.white70, fontSize: 13)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppTheme.corporateBlue,
                ),
                onPressed: () => _showConnectSheet(context),
                child: const Text('Connect'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showConnectSheet(BuildContext context) {
    final appState = _AppState.of(context);
    final btService = appState.btService;

    btService.startScan();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          builder: (context, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Connect to Your Meter',
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.corporateBlue),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Select a meter that is already paired in your Android Bluetooth settings:',
                    style: TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: AnimatedBuilder(
                      animation: btService,
                      builder: (context, _) {
                        final devices = btService.discovered;

                        if (devices.isEmpty) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (btService.isScanning) ...[
                                    const CircularProgressIndicator(),
                                    const SizedBox(height: 16),
                                    const Text(
                                        'Loading paired Bluetooth devices...'),
                                  ] else ...[
                                    Icon(
                                      btService.scanError == null
                                          ? Icons.bluetooth_disabled
                                          : Icons.error_outline,
                                      size: 42,
                                      color: btService.scanError == null
                                          ? AppTheme.statusUnknown
                                          : AppTheme.statusWarning,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      btService.scanError ??
                                          'No paired Bluetooth devices found. Pair your HC-05 meter in Android Bluetooth settings first.',
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 12),
                                    OutlinedButton.icon(
                                      onPressed: btService.isScanning
                                          ? null
                                          : btService.startScan,
                                      icon: const Icon(Icons.refresh),
                                      label:
                                          const Text('Refresh paired devices'),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        }

                        return ListView.builder(
                          controller: scrollController,
                          itemCount: devices.length,
                          itemBuilder: (context, index) {
                            final info = devices[index];
                            return Card(
                              elevation: 1,
                              margin: const EdgeInsets.symmetric(vertical: 6),
                              child: ListTile(
                                leading: Icon(
                                  info.alreadyPaired
                                      ? Icons.bluetooth_connected
                                      : Icons.bluetooth_searching,
                                  color: AppTheme.skyBlue,
                                ),
                                title: Text(
                                  info.displayName,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                  info.alreadyPaired
                                      ? 'Paired (Ready)'
                                      : 'Nearby Device',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: info.alreadyPaired
                                          ? Colors.green
                                          : Colors.grey),
                                ),
                                trailing: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                    minimumSize: const Size(60, 32),
                                  ),
                                  onPressed: () async {
                                    await btService.connectToDevice(info);
                                    if (context.mounted) Navigator.pop(context);
                                  },
                                  child: const Text('Connect',
                                      style: TextStyle(fontSize: 12)),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

// ─── Gauge Painter ──────────────────────────────────────────────────────────
class _GaugePainter extends StatelessWidget {
  final double percentage;
  final Color color;
  const _GaugePainter({required this.percentage, required this.color});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _GaugeCircularPainter(percentage: percentage, color: color),
    );
  }
}

class _GaugeCircularPainter extends CustomPainter {
  final double percentage;
  final Color color;
  _GaugeCircularPainter({required this.percentage, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = min(size.width / 2, size.height / 2) - 12;

    const startAngle = 0.75 * pi;
    const sweepAngle = 1.5 * pi;

    final bgPaint = Paint()
      ..color = Colors.grey.shade200
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(Rect.fromCircle(center: center, radius: radius), startAngle,
        sweepAngle, false, bgPaint);

    final fgPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    final currentSweep = sweepAngle * (percentage / 100);
    canvas.drawArc(Rect.fromCircle(center: center, radius: radius), startAngle,
        currentSweep, false, fgPaint);
  }

  @override
  bool shouldRepaint(covariant _GaugeCircularPainter oldDelegate) {
    return oldDelegate.percentage != percentage || oldDelegate.color != color;
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 9. MAP SCREEN
// ════════════════════════════════════════════════════════════════════════════

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  GoogleMapController? _mapCtrl;
  LatLng _currentPos = const LatLng(4.8156, 7.0498); // Port Harcourt default
  bool _locLoading = true;

  final Set<Marker> _markers = <Marker>{};
  List<PartnerStation> _stations = const [];
  bool _loadingPartners = false;
  String? _partnerError;
  String _selectedFilter = 'all'; // 'all', 'open', 'lowest_price'

  final XpApi _api = XpApi();

  Future<void> _openUrl(Uri uri, String fallbackMessage) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(fallbackMessage)));
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(fallbackMessage)));
    }
  }

  void _showRefillCalculator(PartnerStation s) {
    final price = s.pricePerKg ?? 1400.0;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        double selectedKg = 12.5;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final total = selectedKg * price;
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (s.logoUrl != null && s.logoUrl!.isNotEmpty) ...[
                        StationLogoAvatar(logoUrl: s.logoUrl),
                        const SizedBox(width: 10),
                      ] else ...[
                        const Icon(Icons.local_gas_station_rounded,
                            color: AppTheme.corporateBlue, size: 28),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.displayName,
                                style: const TextStyle(
                                    fontSize: 17, fontWeight: FontWeight.bold)),
                            Text(
                              s.pricePerKg == null
                                  ? 'Price not set by station'
                                  : '₦${price.toStringAsFixed(2)} per kg',
                              style: const TextStyle(
                                  fontSize: 13,
                                  color: AppTheme.corporateBlue,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: (s.isAvailable
                                  ? AppTheme.statusOK
                                  : Colors.grey)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          s.isAvailable ? 'In Stock' : 'Closed',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: s.isAvailable
                                ? AppTheme.statusOK
                                : Colors.grey.shade700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  const Text('Select Cylinder Size to Fill',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [3.0, 5.0, 6.0, 10.0, 12.5, 25.0, 50.0].map((kg) {
                      final isSelected = (selectedKg == kg);
                      return ChoiceChip(
                        label: Text('${kg % 1 == 0 ? kg.toInt() : kg} kg'),
                        selected: isSelected,
                        selectedColor: AppTheme.corporateBlue,
                        labelStyle: TextStyle(
                          color: isSelected ? Colors.white : AppTheme.textPrimary,
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                        onSelected: (_) =>
                            setSheetState(() => selectedKg = kg),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Estimated Refill Cost',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary)),
                            const SizedBox(height: 2),
                            Text(
                              '₦${total.toStringAsFixed(0)}',
                              style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.corporateBlue),
                            ),
                          ],
                        ),
                        Text(
                          '${selectedKg % 1 == 0 ? selectedKg.toInt() : selectedKg} kg × ₦${price.toStringAsFixed(0)}',
                          style: const TextStyle(
                              fontSize: 12, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            final tel = s.telUrl;
                            if (tel != null) {
                              _openUrl(tel, 'Could not open phone dialer.');
                            }
                          },
                          icon: const Icon(Icons.call_rounded, size: 18),
                          label: const Text('Call Station'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            _openUrl(s.directionsUrl, 'Could not open Maps.');
                          },
                          icon: const Icon(Icons.directions_rounded, size: 18),
                          label: const Text('Directions'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.corporateBlue,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildRefillChip(String size, String price, PartnerStation s) {
    return InkWell(
      onTap: () => _showRefillCalculator(s),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Text(
          '$size: $price',
          style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF334155)),
        ),
      ),
    );
  }

  Widget _buildStationCard(PartnerStation s) {
    final open = s.isAvailable;
    final stockColor = open ? AppTheme.statusOK : Colors.grey.shade700;
    final address = (s.address == null || s.address!.trim().isEmpty)
        ? 'Address not provided'
        : s.address!.trim();
    return SizedBox(
      width: 310,
      child: Card(
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (s.logoUrl != null && s.logoUrl!.isNotEmpty) ...[
                    StationLogoAvatar(logoUrl: s.logoUrl),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(s.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15)),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.corporateBlue.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(s.facilityBadge,
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.corporateBlue)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: stockColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                            open
                                ? Icons.check_circle_rounded
                                : Icons.remove_circle_rounded,
                            size: 13,
                            color: stockColor),
                        const SizedBox(width: 4),
                        Text(open ? 'In Stock · Open' : 'Out of Stock · Closed',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: stockColor)),
                      ],
                    ),
                  ),
                  if (s.distanceLabel.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.directions_walk_rounded,
                        size: 13, color: AppTheme.textSecondary),
                    const SizedBox(width: 2),
                    Flexible(
                      child: Text(s.distanceLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, color: AppTheme.textSecondary)),
                    ),
                  ],
                ],
              ),
              if (s.formattedHours != null) ...[
                const SizedBox(height: 5),
                Row(
                  children: [
                    const Icon(Icons.access_time_rounded,
                        size: 13, color: AppTheme.textSecondary),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        s.formattedHours!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                            fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    s.pricePerKg == null
                        ? 'Price on request'
                        : '₦${s.pricePerKg!.toStringAsFixed(0)} / kg',
                    style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.corporateBlue),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _showRefillCalculator(s),
                    child: const Padding(
                      padding:
                          EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.calculate_outlined,
                              size: 14, color: AppTheme.corporateBlue),
                          SizedBox(width: 4),
                          Text(
                            'Refill Calculator',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.corporateBlue,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (s.pricePerKg != null) ...[
                const SizedBox(height: 4),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildRefillChip('6kg', s.formatRefillPrice(6), s),
                      const SizedBox(width: 6),
                      _buildRefillChip('12.5kg', s.formatRefillPrice(12.5), s),
                      const SizedBox(width: 6),
                      _buildRefillChip('25kg', s.formatRefillPrice(25), s),
                      const SizedBox(width: 6),
                      _buildRefillChip('50kg', s.formatRefillPrice(50), s),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(address,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12, color: AppTheme.textSecondary)),
              if (s.about != null && s.about!.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(s.about!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                        fontStyle: FontStyle.italic)),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        final tel = s.telUrl;
                        if (tel == null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text(
                                      'This station has no phone number yet.')));
                        } else {
                          _openUrl(tel, 'Could not open the phone dialer.');
                        }
                      },
                      icon: const Icon(Icons.call_rounded, size: 16),
                      label: const Text('Call Station',
                          style: TextStyle(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.corporateBlue,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () =>
                          _openUrl(s.directionsUrl, 'Could not open Maps.'),
                      icon: const Icon(Icons.directions_rounded, size: 16),
                      label: const Text('Directions',
                          style: TextStyle(fontSize: 12)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.corporateBlue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  DateTime? _lastPartnerLoad;

  Future<void> _loadPartnerStations() => _fetchStations(
        () => _api.nearbyStations(
            _currentPos.latitude, _currentPos.longitude,
            radiusKm: 50,
            sortBy: _selectedFilter == 'lowest_price' ? 'price' : 'distance',
            inStock: _selectedFilter == 'open' ? true : null),
        emptyMessage: 'No XP Tech partner stations within 50 km yet.',
      );

  /// Reloads stations for the visible map region (GasGrid bbox contract)
  /// after the user pans or zooms. Skipped while locating, while a load
  /// is running, or within a few seconds of the last load so the initial
  /// camera settle does not double-fetch.
  Future<void> _loadPartnerStationsInView() async {
    final ctrl = _mapCtrl;
    if (ctrl == null || _locLoading || _loadingPartners) return;
    final last = _lastPartnerLoad;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 5)) {
      return;
    }
    try {
      final bounds = await ctrl.getVisibleRegion();
      if (bounds.northeast.longitude < bounds.southwest.longitude ||
          bounds.northeast.latitude < bounds.southwest.latitude) {
        return; // Degenerate region (e.g. antimeridian) — keep current pins.
      }
      await _fetchStations(
        () => _api.nearbyStationsByBbox(
          west: bounds.southwest.longitude,
          south: bounds.southwest.latitude,
          east: bounds.northeast.longitude,
          north: bounds.northeast.latitude,
          sortBy: _selectedFilter == 'lowest_price' ? 'price' : 'distance',
          inStock: _selectedFilter == 'open' ? true : null,
        ),
        emptyMessage: 'No approved XP Tech partner stations in this area yet.',
      );
    } catch (_) {
      // Map not ready — the radius pins already on screen stay put.
    }
  }

  Future<void> _quickPinStation() async {
    final session = SessionController.instance;
    if (session == null || !session.isSignedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Sign in to pin or update your gas station location.')),
      );
      Navigator.of(context)
          .push(
            MaterialPageRoute(
                builder: (_) => const RetailerRegistrationScreen()),
          )
          .then((_) => _loadPartnerStations());
      return;
    }

    try {
      final profile = await _api.getMyRetailer();
      if (!mounted) return;
      if (profile == null) {
        Navigator.of(context)
            .push(
              MaterialPageRoute(
                  builder: (_) => const RetailerRegistrationScreen()),
            )
            .then((_) => _loadPartnerStations());
        return;
      }

      final priceCtrl = TextEditingController(
        text: profile.pricePerKg != null
            ? profile.pricePerKg!.toStringAsFixed(0)
            : '',
      );

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.pin_drop_rounded, color: AppTheme.corporateBlue),
              SizedBox(width: 8),
              Expanded(
                child: Text('Pin Station Location',
                    style: TextStyle(fontSize: 18)),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pin "${profile.name}" to your current GPS position:\n'
                '${_currentPos.latitude.toStringAsFixed(5)}, ${_currentPos.longitude.toStringAsFixed(5)}',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: priceCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Gas Price per kg (₦)',
                  prefixText: '₦ ',
                  suffixText: ' / kg',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Nearby customers will immediately see your station and updated price on the refill map.',
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Pin Station Now'),
              style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.corporateBlue),
            ),
          ],
        ),
      );

      final priceVal =
          double.tryParse(priceCtrl.text.replaceAll(',', '').trim());
      priceCtrl.dispose();

      if (confirmed != true) return;

      setState(() => _loadingPartners = true);
      await _api.pinLocation(
        latitude: _currentPos.latitude,
        longitude: _currentPos.longitude,
        pricePerKg: priceVal,
        isAvailable: true,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Station location and price pinned! Visible to nearby customers.'),
        ),
      );
      await _loadPartnerStations();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingPartners = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to pin location: $e')),
      );
    }
  }

  Widget _buildFilterChip(String value, String label, IconData icon) {
    final isSelected = _selectedFilter == value;
    return Material(
      color: Colors.transparent,
      elevation: isSelected ? 3 : 1,
      borderRadius: BorderRadius.circular(20),
      child: FilterChip(
        avatar: Icon(
          icon,
          size: 14,
          color: isSelected ? Colors.white : AppTheme.corporateBlue,
        ),
        label: Text(label),
        selected: isSelected,
        selectedColor: AppTheme.corporateBlue,
        backgroundColor: Colors.white,
        showCheckmark: false,
        labelStyle: TextStyle(
          color: isSelected ? Colors.white : AppTheme.textPrimary,
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
        ),
        onSelected: (_) {
          setState(() => _selectedFilter = value);
          _loadPartnerStations();
        },
      ),
    );
  }

  Future<void> _fetchStations(
    Future<List<PartnerStation>> Function() query, {
    required String emptyMessage,
  }) async {
    if (_loadingPartners) return;
    setState(() {
      _loadingPartners = true;
      _partnerError = null;
    });
    try {
      final stations = await query();
      final markers = stations
          .map((s) => Marker(
                markerId: MarkerId('xp_${s.id}'),
                position: LatLng(s.latitude, s.longitude),
                icon: BitmapDescriptor.defaultMarkerWithHue(s.isAvailable
                    ? BitmapDescriptor.hueGreen
                    : BitmapDescriptor.hueAzure),
                infoWindow: InfoWindow(
                  title: s.name,
                  snippet: [
                    s.isAvailable ? 'In Stock' : 'Out of Stock',
                    if (s.pricePerKg != null)
                      '₦${s.pricePerKg!.toStringAsFixed(0)}/kg',
                    s.distanceLabel,
                  ].where((e) => e.isNotEmpty).join(' · '),
                  onTap: () {
                    if (!mounted) return;
                    setState(() => _stations = [
                          s,
                          ..._stations.where((station) => station.id != s.id)
                        ]);
                  },
                ),
              ))
          .toSet();
      if (!mounted) return;
      setState(() {
        _markers
          ..clear()
          ..addAll(markers);
        _stations = stations;
        _loadingPartners = false;
        _lastPartnerLoad = DateTime.now();
        if (stations.isEmpty) _partnerError = emptyMessage;
      });
    } catch (e) {
      if (mounted)
        setState(() {
          _loadingPartners = false;
          _partnerError = e.toString();
        });
    }
  }

  @override
  void initState() {
    super.initState();
    _determinePosition();
  }

  Future<void> _determinePosition() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() => _locLoading = false);
        await _loadPartnerStations(); // fall back to default city
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          setState(() => _locLoading = false);
          await _loadPartnerStations(); // fall back to default city
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        setState(() => _locLoading = false);
        await _loadPartnerStations(); // fall back to default city
        return;
      }

      Position position = await Geolocator.getCurrentPosition();
      setState(() {
        _currentPos = LatLng(position.latitude, position.longitude);
        _locLoading = false;
      });

      _mapCtrl?.animateCamera(CameraUpdate.newLatLngZoom(_currentPos, 14));
      await _loadPartnerStations();
    } catch (_) {
      if (mounted) setState(() => _locLoading = false);
      await _loadPartnerStations();
    }
  }

  Widget _buildMapWidget() {
    if (kIsWeb) {
      return buildWebMapViewer(
        center: _currentPos,
        stations: _stations,
        onStationSelected: (id) {
          final match = _stations.where((s) => s.id == id).toList();
          if (match.isNotEmpty) {
            setState(() {
              _stations = [
                match.first,
                ..._stations.where((s) => s.id != id),
              ];
            });
          }
        },
        onBoundsChanged: (south, west, north, east) {
          _api
              .nearbyStationsByBbox(
                west: west,
                south: south,
                east: east,
                north: north,
                sortBy: _selectedFilter == 'lowest_price'
                    ? 'price'
                    : 'distance',
                inStock: _selectedFilter == 'open' ? true : null,
              )
              .then((stations) {
                if (mounted && stations.isNotEmpty) {
                  setState(() {
                    _stations = stations;
                    _partnerError = null;
                  });
                }
              })
              .catchError((_) {});
        },
        onLocateUser: () => _determinePosition(),
      );
    }
    return GoogleMap(
      initialCameraPosition: CameraPosition(target: _currentPos, zoom: 14),
      markers: _markers,
      myLocationEnabled: true,
      myLocationButtonEnabled: true,
      onMapCreated: (ctrl) {
        _mapCtrl = ctrl;
      },
      onCameraIdle: _loadPartnerStationsInView,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = XpLayout.isDesktop(context);
    final appBar = AppBar(
      title: const Text('Find Gas Refill Stations'),
      actions: [
        IconButton(
          key: const Key('map-pin-station-button'),
          tooltip: 'Pin Station Location & Price',
          icon: const Icon(Icons.pin_drop_rounded),
          onPressed: _quickPinStation,
        ),
        IconButton(
          key: const Key('map-register-plant-button'),
          tooltip: 'Register your Gas Plant',
          icon: const Icon(Icons.add_business_rounded),
          onPressed: () => Navigator.of(context)
              .push(
                MaterialPageRoute(
                    builder: (_) => const RetailerRegistrationScreen()),
              )
              .then((_) => _loadPartnerStations()),
        ),
      ],
    );

    if (isDesktop) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final panelBg = isDark ? const Color(0xFF0E172B) : Colors.white;
      final borderColor =
          isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
      return Scaffold(
        appBar: appBar,
        body: Row(
          children: [
            Container(
              width: 400,
              decoration: BoxDecoration(
                color: panelBg,
                border: Border(right: BorderSide(color: borderColor)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildFilterChip('all', 'All Stations',
                              Icons.local_gas_station_rounded),
                          const SizedBox(width: 8),
                          _buildFilterChip('open', 'In Stock',
                              Icons.check_circle_outline_rounded),
                          const SizedBox(width: 8),
                          _buildFilterChip('lowest_price', 'Lowest Price',
                              Icons.sell_outlined),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      _locLoading
                          ? 'Locating nearby stations...'
                          : '${_stations.length} gas stations found nearby',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.white60
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Divider(height: 1, color: borderColor),
                  if (_partnerError != null)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Card(
                        elevation: 1,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              const Icon(Icons.info_outline_rounded,
                                  size: 18, color: AppTheme.corporateBlue),
                              const SizedBox(width: 8),
                              Expanded(
                                  child: Text(_partnerError!,
                                      style: const TextStyle(fontSize: 12))),
                              TextButton(
                                onPressed: _loadPartnerStations,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: _stations.isEmpty && !_locLoading
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'No stations in this area yet.\nUse "Pin Station" or pan the map.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(14),
                            itemCount: _stations.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, i) =>
                                _buildStationCard(_stations[i]),
                          ),
                  ),
                ],
              ),
            ),
            Expanded(child: _buildMapWidget()),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: appBar,
      body: Stack(
        children: [
          _buildMapWidget(),
          // Filter Chips bar
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip('all', 'All Stations', Icons.local_gas_station_rounded),
                  const SizedBox(width: 8),
                  _buildFilterChip('open', 'In Stock (Open)', Icons.check_circle_outline_rounded),
                  const SizedBox(width: 8),
                  _buildFilterChip('lowest_price', 'Lowest Price', Icons.sell_outlined),
                ],
              ),
            ),
          ),
          if (_stations.isNotEmpty && !_locLoading)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SizedBox(
                height: 248,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  itemCount: _stations.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, i) => _buildStationCard(_stations[i]),
                ),
              ),
            ),
          if (_partnerError != null)
            Positioned(
              left: 16,
              right: 16,
              top: 16,
              child: Card(
                elevation: 3,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.info_outline_rounded, size: 20, color: AppTheme.corporateBlue),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_partnerError!)),
                          TextButton(
                            onPressed: _loadPartnerStations,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                      const Divider(height: 16),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          key: const Key('map-partner-card-register-button'),
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const RetailerRegistrationScreen()),
                          ).then((_) => _loadPartnerStations()),
                          icon: const Icon(Icons.add_business_rounded, size: 16),
                          label: const Text('Own a gas plant or refill station? Register it here'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_loadingPartners)
            const Positioned(
                top: 16,
                right: 16,
                child: Card(
                    child: Padding(
                        padding: EdgeInsets.all(8),
                        child: SizedBox(
                            width: 20,
                            height: 20,
                            child:
                                CircularProgressIndicator(strokeWidth: 2))))),
          if (_locLoading)
            Container(
              color: Theme.of(context)
                  .colorScheme
                  .surface
                  .withValues(alpha: 0.7), // [FIX-06]
              child: const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('Locating nearby refill stations...',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 10. HISTORY SCREEN
// ════════════════════════════════════════════════════════════════════════════
bool appBusinessSyncAvailable(BuildContext context) =>
    _AppState.of(context).demoBusinessAccess &&
    const String.fromEnvironment('XP_API_BASE_URL').isNotEmpty;

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final historyService = _AppState.of(context).historyService;

    return AnimatedBuilder(
      animation: historyService,
      builder: (context, _) {
        final sessions = historyService.sessions;
        final usage = historyService.dailyUsage;

        return Scaffold(
          appBar: AppBar(title: const Text('Usage History & Analytics')),
          body: RefreshIndicator(
            onRefresh: () async {
              await historyService.load();
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1020),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                const SizedBox(height: 16),
                const BusinessGasCard(),
                if (sessions.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.history_rounded,
                          size: 42, color: AppTheme.statusUnknown),
                      SizedBox(height: 8),
                      Text('No history recorded yet.',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      SizedBox(height: 4),
                      Text(
                          'Cooking sessions will appear here after real meter readings are recorded.',
                          textAlign: TextAlign.center),
                    ])),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Weekly Consumption (kg)',
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: SizedBox(
                        height: 160,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: List.generate(usage.length, (i) {
                            final val = usage[i];
                            final maxVal =
                                usage.isEmpty ? 1.0 : usage.reduce(max);
                            final heightFactor = maxVal == 0
                                ? 0.0
                                : (val / maxVal).clamp(0.0, 1.0);
                            const days = [
                              'Mon',
                              'Tue',
                              'Wed',
                              'Thu',
                              'Fri',
                              'Sat',
                              'Sun'
                            ];
                            return Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text('${val.toStringAsFixed(1)}kg',
                                        style: const TextStyle(
                                            fontSize: 10, color: AppTheme.skyBlue)),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    width: 24,
                                    height:
                                        (100 * heightFactor).clamp(10.0, 100.0),
                                    decoration: BoxDecoration(
                                      color: AppTheme.skyBlue,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(days[i % days.length],
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall),
                                ],
                              ),
                            );
                          }),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Recent Cooking Sessions',
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                  const SizedBox(height: 8),
                  sessions.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(
                            child: Text('No cooking sessions recorded yet.'),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: sessions.length,
                          itemBuilder: (context, index) {
                            final session = sessions[index];
                            return _SessionTile(session: session);
                          },
                        ),
                  if (appBusinessSyncAvailable(context))
                    Padding(
                        padding: const EdgeInsets.all(16),
                        child: OutlinedButton.icon(
                            onPressed: () async {
                              final bt = _AppState.of(context).btService;
                              if (bt.state != BtState.connected) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text(
                                              'Connect to your meter first, then sync the live reading.')));
                                }
                                return;
                              }
                              try {
                                final reading = bt.latest;
                                final appState = _AppState.of(context);
                                final active = appState.cylinders.where(
                                    (c) => c.id == appState.activeCylinderId);
                                await XpApi().postGasReading(
                                  percentLeft: reading.percentage,
                                  kgLeft: reading.weightKg > 0
                                      ? reading.weightKg
                                      : null,
                                  cylinderLabel:
                                      active.isEmpty ? null : active.first.name,
                                );
                                if (context.mounted)
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text(
                                              'Live reading synced to XP Tech.')));
                              } on XpApiException catch (e) {
                                if (context.mounted)
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(e.message)));
                              } catch (_) {
                                if (context.mounted)
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text(
                                              'Sync failed. Check your connection and API configuration.')));
                              }
                            },
                            icon: const Icon(Icons.cloud_upload_outlined),
                            label: const Text('Sync live reading to XP Tech'))),
                  const SizedBox(height: 32),
                ],
              ],
            ),
              ),
            ),
            ),
          ),
        );
      },
    );
  }
}

class _SessionTile extends StatelessWidget {
  final CookingSession session;
  const _SessionTile({required this.session});

  @override
  Widget build(BuildContext context) {
    final timeStr = '${session.start.hour.toString().padLeft(2, '0')}:'
        '${session.start.minute.toString().padLeft(2, '0')}';
    final dateStr =
        '${session.start.day}/${session.start.month}/${session.start.year}';

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                  color: AppTheme.offWhite,
                  borderRadius: BorderRadius.circular(12)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(timeStr,
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.corporateBlue)),
                  Text(dateStr,
                      style: const TextStyle(
                          fontSize: 8, color: AppTheme.skyBlue)),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Cooking Session',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      const Icon(Icons.timer_outlined,
                          size: 12, color: AppTheme.skyBlue),
                      const SizedBox(width: 4),
                      Text(session.formattedDuration,
                          style: Theme.of(context).textTheme.bodyMedium),
                    ],
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${session.gasUsedKg.toStringAsFixed(3)} kg',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppTheme.corporateBlue),
                ),
                const Text('used',
                    style:
                        TextStyle(fontSize: 10, color: AppTheme.statusUnknown)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 11. SETTINGS SCREEN
// ════════════════════════════════════════════════════════════════════════════

class SettingsScreen extends StatefulWidget {
  final VoidCallback? onLogout;
  final String? accountLabel;
  final SessionController? session;
  const SettingsScreen(
      {super.key, this.onLogout, this.accountLabel, this.session});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _sizeController = TextEditingController();
  final _nameController = TextEditingController();
  final _locationController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _sizeController.dispose();
    _nameController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<void> _editUsername([BuildContext? _]) async {
    final session = widget.session;
    if (session == null || session.accessToken == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final controller =
        TextEditingController(text: session.user?.username ?? '');
    final username = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Username'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Username',
              helperText: '3–20 characters: letters, numbers, _ or .',
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (username == null || !mounted) return;
    if (!RegExp(r'^[a-zA-Z0-9._]{3,20}$').hasMatch(username)) {
      messenger.showSnackBar(
        const SnackBar(
            content: Text(
                'Username must be 3–20 characters: letters, numbers, _ or .')),
      );
      return;
    }
    try {
      final profile = await AuthApi()
          .setUsername(accessToken: session.accessToken!, username: username);
      await session.updateProfile(profile);
      if (!mounted) return;
      setState(() {});
      messenger.showSnackBar(const SnackBar(content: Text('Username saved')));
    } on AuthApiException catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (!mounted) return;
      messenger
          .showSnackBar(SnackBar(content: Text('Could not save username: $e')));
    }
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
            'This removes your saved login from this device. You will need an internet connection to log in again.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
            key: const Key('confirm-logout'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log out',
                style: TextStyle(color: AppTheme.statusCritical)),
          ),
        ],
      ),
    );
    if (ok == true) widget.onLogout?.call();
  }

  Future<void> _sendEmptyWeight(BluetoothService bt) async {
    final size = double.tryParse(_sizeController.text.trim());
    if (size == null || size <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a valid cylinder size in kg.')));
      return;
    }
    setState(() => _busy = true);
    try {
      await bt.sendCommand('SET_EMPTY:${size.toStringAsFixed(2)}');
      if (!mounted) return;
      final app = _AppState.of(context);
      final active =
          app.cylinders.where((c) => c.id == app.activeCylinderId).firstOrNull;
      if (active != null) {
        active.cylinderSizeKg = size;
        await app.saveCylinders();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Cylinder size sent to meter.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not send command: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _calibrate(BluetoothService bt) async {
    setState(() => _busy = true);
    try {
      await bt.sendCommand('CALIBRATE_EMPTY');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Empty-cylinder calibration command sent.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not send command: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addCylinder(_AppStateData app) async {
    if (!_AppState.of(context).demoBusinessAccess) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Business access is required to manage multiple cylinders.')));
      return;
    }
    final name = _nameController.text.trim();
    final location = _locationController.text.trim();
    if (name.isEmpty || location.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a cylinder name and location.')));
      return;
    }
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    app.cylinders.add(GasCylinder(
        id: id,
        name: name,
        location: location,
        meterAddress: app.btService.connectedAddress ?? 'Not linked',
        cylinderSizeKg: double.tryParse(_sizeController.text) ?? 0));
    app.activeCylinderId = id;
    await app.saveCylinders();
    _nameController.clear();
    _locationController.clear();
    if (mounted) setState(() {});
  }

  Future<void> _openCloudDiagnosticsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _CloudMetersDiagnosticsSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = _AppState.of(context);
    final bt = app.btService;
    return AnimatedBuilder(
      animation: bt,
      builder: (context, _) {
        final connected = bt.state == BtState.connected;
        return Scaffold(
          appBar: AppBar(title: const Text('Settings & Configuration')),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  children: [
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Hardware Connection',
                        style: Theme.of(context).textTheme.labelSmall)),
                Card(
                    child: ListTile(
                  leading: Icon(
                      connected
                          ? Icons.bluetooth_connected
                          : Icons.bluetooth_disabled,
                      color: connected
                          ? AppTheme.statusOK
                          : AppTheme.statusUnknown),
                  title: Text(
                      connected
                          ? 'Connected to meter'
                          : 'Gas meter not connected',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(connected
                      ? bt.connectedDevice ?? 'Bluetooth link active'
                      : 'Pair and connect to enable calibration'),
                  trailing: IconButton(
                      icon: const Icon(Icons.bluetooth_searching),
                      onPressed: () async {
                        await bt.startScan();
                        if (!context.mounted) return;
                        showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            useSafeArea: true,
                            builder: (_) => _BluetoothSheet(bt: bt));
                      }),
                )),
                const SizedBox(height: 12),
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Cylinder calibration',
                        style: Theme.of(context).textTheme.labelSmall)),
                Card(
                    child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Cylinder size / empty weight (kg)',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 8),
                              TextField(
                                  controller: _sizeController,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                        RegExp(r'[0-9.]'))
                                  ],
                                  decoration: const InputDecoration(
                                      border: OutlineInputBorder(),
                                      hintText: 'e.g. 5.42',
                                      helperText:
                                          'Sends SET_EMPTY:5.42 to the connected meter. Use the value expected by your firmware.')),
                              const SizedBox(height: 10),
                              SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                      onPressed: connected && !_busy
                                          ? () => _sendEmptyWeight(bt)
                                          : null,
                                      icon: const Icon(Icons.send),
                                      label:
                                          const Text('Send cylinder value'))),
                              SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                      onPressed: connected && !_busy
                                          ? () => _calibrate(bt)
                                          : null,
                                      icon: const Icon(Icons.tune),
                                      label: const Text(
                                          'Calibrate empty cylinder'))),
                              if (!connected)
                                const Text(
                                    'Connect to a gas meter to enable calibration controls.',
                                    style: TextStyle(
                                        color: AppTheme.statusWarning)),
                            ]))),
                const SizedBox(height: 12),
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Cloud IoT & Diagnostics',
                        style: Theme.of(context).textTheme.labelSmall)),
                Card(
                    child: ListTile(
                      leading: const Icon(Icons.cloud_done_outlined),
                      title: const Text('Hardware health & IoT key'),
                      subtitle: const Text(
                          'View cloud leak/battery events or generate an X-Device-Key for Wi-Fi meters.'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _busy ? null : _openCloudDiagnosticsSheet,
                    )),
                if (app.demoBusinessAccess) ...[
                  const SizedBox(height: 12),
                  Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text('Business cylinders',
                          style: Theme.of(context).textTheme.labelSmall)),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(children: [
                            if (app.cylinders.isEmpty)
                              const ListTile(
                                  title: Text('No cylinders added yet'),
                                  subtitle: Text(
                                      'Add a cylinder and assign its location and meter.')),
                            if (app.cylinders.isNotEmpty)
                              RadioGroup<String>(
                                groupValue: app.activeCylinderId,
                                onChanged: (v) =>
                                    setState(() => app.activeCylinderId = v),
                                child: Column(
                                  children: app.cylinders
                                      .map((c) => RadioListTile<String>(
                                          value: c.id,
                                          title: Text(c.name),
                                          subtitle: Text(
                                              '${c.location} • ${c.meterAddress}'),
                                          secondary: Text(
                                              '${c.cylinderSizeKg.toStringAsFixed(2)} kg')))
                                      .toList(),
                                ),
                              ),
                            TextField(
                                controller: _nameController,
                                decoration: const InputDecoration(
                                    labelText: 'Cylinder / site name')),
                            TextField(
                                controller: _locationController,
                                decoration: const InputDecoration(
                                    labelText: 'Location / branch')),
                            const SizedBox(height: 8),
                            SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                    onPressed: () => _addCylinder(app),
                                    icon: const Icon(Icons.add),
                                    label: const Text('Add cylinder'))),
                          ]))),
                ],
                const SizedBox(height: 12),
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('Developer testing',
                        style: Theme.of(context).textTheme.labelSmall)),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.brightness_6_rounded,
                        color: AppTheme.skyBlue),
                    title: const Text('Theme mode'),
                    subtitle: Text({
                      ThemeMode.system: 'System',
                      ThemeMode.light: 'Light',
                      ThemeMode.dark: 'Dark',
                    }[_ThemeScope.of(context).themeMode]!),
                    trailing: DropdownButton<ThemeMode>(
                      value: _ThemeScope.of(context).themeMode,
                      underline: const SizedBox.shrink(),
                      onChanged: (mode) {
                        if (mode != null)
                          _ThemeScope.of(context).onThemeModeChanged(mode);
                      },
                      items: const [
                        DropdownMenuItem(
                            value: ThemeMode.system, child: Text('System')),
                        DropdownMenuItem(
                            value: ThemeMode.light, child: Text('Light')),
                        DropdownMenuItem(
                            value: ThemeMode.dark, child: Text('Dark')),
                      ],
                    ),
                  ),
                ),
                if (widget.session != null)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.alternate_email_rounded,
                          color: AppTheme.corporateBlue),
                      title: const Text('Username'),
                      subtitle: Text(
                        (widget.session!.user?.username != null &&
                                widget.session!.user!.username!
                                    .trim()
                                    .isNotEmpty)
                            ? widget.session!.user!.username!
                            : 'Not set — tap to choose one for login and the dashboard',
                      ),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: _editUsername,
                    ),
                  ),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.local_gas_station_rounded,
                        color: AppTheme.corporateBlue),
                    title: const Text('Gas Plant & Retailer Portal'),
                    subtitle: const Text(
                        'Register an LPG plant or manage your station listing on the refill map'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const RetailerRegistrationScreen()),
                      );
                    },
                  ),
                ),
                if (widget.onLogout != null)
                  Card(
                    child: ListTile(
                      key: const Key('logout-tile'),
                      leading: const Icon(Icons.logout_rounded,
                          color: AppTheme.statusCritical),
                      title: const Text('Log out'),
                      subtitle: widget.accountLabel == null
                          ? null
                          : Text('Signed in as ${widget.accountLabel}'),
                      onTap: _confirmLogout,
                    ),
                  ),
                Card(
                    child: SwitchListTile(
                        value: app.demoBusinessAccess,
                        onChanged: (value) => setState(() {
                              app.demoBusinessAccess = value;
                            }),
                        secondary: const Icon(Icons.developer_mode,
                            color: AppTheme.skyBlue),
                        title: const Text('Demo business access'),
                        subtitle: const Text(
                            'Local-only testing bypass. Remove/disable before production; it is not authentication.'))),
                const Card(
                    child: ListTile(
                        leading: Icon(Icons.info_outline_rounded,
                            color: AppTheme.skyBlue),
                        title: Text('XP GAS Digital Gas Meter'),
                        subtitle: Text(
                            'Business backend integration is configurable through XP_API_BASE_URL.'))),
              ]),
            ),
          ),
        );
      },
    );
  }
}

class _BluetoothSheet extends StatelessWidget {
  final BluetoothService bt;
  const _BluetoothSheet({required this.bt});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: bt,
      builder: (context, _) {
        final devices = bt.discovered;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Connect to your meter',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                if (bt.state == BtState.connecting)
                  const LinearProgressIndicator(),
                if (bt.state == BtState.error && bt.scanError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(bt.scanError!,
                        style: const TextStyle(color: AppTheme.statusWarning)),
                  ),
                if (devices.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: bt.isScanning
                          ? const Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                  CircularProgressIndicator(),
                                  SizedBox(height: 12),
                                  Text('Loading paired Bluetooth devices...'),
                                ])
                          : Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(
                                bt.scanError ??
                                    'No paired Bluetooth devices found. Pair the meter in Android Bluetooth settings first.',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: bt.isScanning ? null : bt.startScan,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Refresh'),
                              ),
                            ]),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: devices.length,
                      itemBuilder: (context, index) {
                        final info = devices[index];
                        return ListTile(
                          leading: const Icon(Icons.bluetooth_connected,
                              color: AppTheme.skyBlue),
                          title: Text(info.displayName),
                          subtitle: Text('${info.address} • Paired'),
                          trailing: TextButton(
                            onPressed: bt.state == BtState.connecting
                                ? null
                                : () async {
                                    await bt.connectToDevice(info);
                                    if (context.mounted &&
                                        bt.state == BtState.connected) {
                                      Navigator.of(context).pop();
                                    }
                                  },
                            child: const Text('Connect'),
                          ),
                        );
                      },
                    ),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: bt.isScanning ? null : bt.startScan,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reload paired devices'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

class _CloudMetersDiagnosticsSheet extends StatefulWidget {
  const _CloudMetersDiagnosticsSheet();

  @override
  State<_CloudMetersDiagnosticsSheet> createState() =>
      _CloudMetersDiagnosticsSheetState();
}

class _CloudMetersDiagnosticsSheetState
    extends State<_CloudMetersDiagnosticsSheet> {
  final _api = XpApi();
  final _macCtrl = TextEditingController();
  final _labelCtrl = TextEditingController(text: 'XP Smart Meter');
  final _sizeCtrl = TextEditingController(text: '12.5');

  bool _loading = true;
  bool _diagLoading = false;
  bool _keyBusy = false;
  bool _cmdBusy = false;
  bool _registerBusy = false;
  String? _error;

  List<RemoteMeter> _meters = const [];
  RemoteMeter? _selected;
  DeviceDiagnostics? _diag;
  DeviceKeyResult? _generatedKey;

  @override
  void initState() {
    super.initState();
    _loadMeters();
  }

  @override
  void dispose() {
    _macCtrl.dispose();
    _labelCtrl.dispose();
    _sizeCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMeters({String? selectId}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final meters = await _api.myMeters();
      if (!mounted) return;
      RemoteMeter? next;
      if (meters.isNotEmpty) {
        next = selectId != null
            ? meters.where((m) => m.id == selectId).firstOrNull ?? meters.first
            : (_selected != null
                ? meters.where((m) => m.id == _selected!.id).firstOrNull ??
                    meters.first
                : meters.first);
      }
      setState(() {
        _meters = meters;
        _selected = next;
        _loading = false;
      });
      if (next != null) {
        await _loadDiagnostics(next);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _loadDiagnostics(RemoteMeter meter) async {
    setState(() {
      _diagLoading = true;
      _diag = null;
    });
    try {
      final d = await _api.getDeviceDiagnostics(meter.id);
      if (!mounted) return;
      setState(() {
        _diag = d;
        _diagLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _diagLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load diagnostics: $e')),
      );
    }
  }

  Future<void> _registerMeter() async {
    final mac = _macCtrl.text.trim();
    if (mac.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a Bluetooth/Wi-Fi MAC address')),
      );
      return;
    }
    setState(() => _registerBusy = true);
    try {
      final size = double.tryParse(_sizeCtrl.text.trim());
      final created = await _api.registerMeter(
        mac,
        label: _labelCtrl.text.trim().isEmpty ? null : _labelCtrl.text.trim(),
        cylinderSizeKg: size,
      );
      if (!mounted) return;
      _macCtrl.clear();
      await _loadMeters(selectId: created.id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Registration failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _registerBusy = false);
    }
  }

  Future<void> _generateKey() async {
    final target = _selected;
    if (target == null || _keyBusy) return;
    if (target.hasDeviceKey) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Rotate Device Key?'),
          content: Text(
              'Rotating the X-Device-Key for ${target.btAddress} will immediately stop the previous key from working.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Rotate Key'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _keyBusy = true);
    try {
      final res = await _api.generateDeviceKey(target.id);
      if (!mounted) return;
      setState(() => _generatedKey = res);
      await _loadMeters(selectId: target.id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Key generation failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _keyBusy = false);
    }
  }

  Future<void> _revokeKey() async {
    final target = _selected;
    if (target == null || _keyBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Revoke Device Key?'),
        content: Text(
            'Revoking the X-Device-Key for ${target.btAddress} will disconnect any Wi-Fi meter using it.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Revoke'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _keyBusy = true);
    try {
      await _api.revokeDeviceKey(target.id);
      if (!mounted) return;
      setState(() => _generatedKey = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Hardware device key revoked')),
      );
      await _loadMeters(selectId: target.id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Revoke failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _keyBusy = false);
    }
  }

  Future<void> _sendCommand(String command) async {
    final target = _selected;
    if (target == null || _cmdBusy) return;
    setState(() => _cmdBusy = true);
    try {
      await _api.sendDeviceCommand(target.id, command);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$command command queued for ${target.btAddress}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Command failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _cmdBusy = false);
    }
  }

  String _arduinoConfigSnippet(RemoteMeter target, DeviceKeyResult keyRes) {
    final mac = keyRes.btAddress.isNotEmpty ? keyRes.btAddress : target.btAddress;
    final path = keyRes.ingestEndpoint.isNotEmpty
        ? keyRes.ingestEndpoint
        : '/api/v1/devices/telemetry';
    return 'const char API_HOST[]   = "api.xptechltd.com";\n'
        'const uint16_t API_PORT = 443;\n'
        'const char API_PATH[]   = "$path";\n'
        'const char API_TOKEN[]  = "${keyRes.deviceKey}";\n'
        'const char DEVICE_MAC[] = "$mac";';
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.cloud_done_outlined,
                      color: AppTheme.corporateBlue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Cloud Meters & IoT Keys',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    tooltip: 'Refresh',
                    onPressed: _loading ? null : () => _loadMeters(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Could not load cloud meters: $_error',
                        style: const TextStyle(color: AppTheme.statusCritical)),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _loadMeters,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                )
              else if (_meters.isEmpty) ...[
                const Text(
                  'No registered cloud meters yet. Register your meter below to generate an X-Device-Key for Wi-Fi telemetry.',
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _macCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Device MAC Address',
                    hintText: 'e.g. 98:D3:31:AA:BB:CC',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _labelCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Meter Label',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _sizeCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Size (kg)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _registerBusy ? null : _registerMeter,
                    icon: const Icon(Icons.add_circle_outline),
                    label: Text(
                        _registerBusy ? 'Registering...' : 'Register Meter'),
                  ),
                ),
              ] else ...[
                if (_meters.length > 1) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _meters.map((m) {
                        final selected = _selected?.id == m.id;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(
                              m.label?.isNotEmpty == true
                                  ? m.label!
                                  : m.btAddress,
                            ),
                            selected: selected,
                            onSelected: (_) {
                              setState(() {
                                _selected = m;
                                _generatedKey = null;
                              });
                              _loadDiagnostics(m);
                            },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_selected != null) ...[
                  Builder(builder: (context) {
                    final target = _selected!;
                    final diag = _diag;
                    final health = diag?.health ?? 'unknown';
                    final healthColor = health == 'critical'
                        ? AppTheme.statusCritical
                        : health == 'warning'
                            ? AppTheme.statusWarning
                            : health == 'ok'
                                ? AppTheme.statusOK
                                : AppTheme.statusUnknown;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.monitor_heart_outlined,
                                color: healthColor),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                target.label?.isNotEmpty == true
                                    ? target.label!
                                    : target.btAddress,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: healthColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                health.toUpperCase(),
                                style: TextStyle(
                                  color: healthColor,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'MAC: ${target.btAddress}'
                          '${target.cylinderSizeKg != null ? ' • ${target.cylinderSizeKg!.toStringAsFixed(1)} kg' : ''}'
                          '${(diag?.firmwareVersion ?? target.firmwareVersion) != null ? ' • FW ${diag?.firmwareVersion ?? target.firmwareVersion}' : ''}'
                          '${(diag?.lastRssi ?? target.lastRssi) != null ? ' • RSSI ${diag?.lastRssi ?? target.lastRssi} dBm' : ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              target.hasDeviceKey
                                  ? Icons.verified_user_outlined
                                  : Icons.key_off_outlined,
                              size: 16,
                              color: target.hasDeviceKey
                                  ? AppTheme.statusOK
                                  : AppTheme.statusUnknown,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              target.hasDeviceKey
                                  ? 'Hardware X-Device-Key active'
                                  : 'No hardware X-Device-Key issued',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: target.hasDeviceKey
                                    ? AppTheme.statusOK
                                    : AppTheme.statusUnknown,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ElevatedButton.icon(
                              onPressed: _keyBusy ? null : _generateKey,
                              icon: const Icon(Icons.vpn_key_outlined, size: 18),
                              label: Text(_keyBusy
                                  ? 'Working...'
                                  : target.hasDeviceKey
                                      ? 'Rotate IoT Key'
                                      : 'Generate IoT Key'),
                            ),
                            if (target.hasDeviceKey)
                              OutlinedButton.icon(
                                onPressed: _keyBusy ? null : _revokeKey,
                                icon: const Icon(Icons.block, size: 18),
                                label: const Text('Revoke Key'),
                              ),
                            OutlinedButton.icon(
                              onPressed:
                                  _cmdBusy ? null : () => _sendCommand('PING'),
                              icon: const Icon(Icons.wifi_tethering, size: 18),
                              label: const Text('Ping'),
                            ),
                          ],
                        ),
                        if (_generatedKey != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              border: Border.all(
                                  color: healthColor.withValues(alpha: 0.4)),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'X-Device-Key (copy into your ESP32 / firmware — shown once):',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 6),
                                SelectableText(
                                  _generatedKey!.deviceKey,
                                  style: const TextStyle(
                                      fontFamily: 'monospace', fontSize: 12),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () {
                                        Clipboard.setData(ClipboardData(
                                            text: _generatedKey!.deviceKey));
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(const SnackBar(
                                                content:
                                                    Text('Device key copied')));
                                      },
                                      icon: const Icon(Icons.copy, size: 16),
                                      label: const Text('Copy Key'),
                                    ),
                                    TextButton.icon(
                                      onPressed: () {
                                        Clipboard.setData(ClipboardData(
                                            text: _arduinoConfigSnippet(
                                                target, _generatedKey!)));
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(const SnackBar(
                                                content: Text(
                                                    'Arduino C++ config copied')));
                                      },
                                      icon: const Icon(Icons.code, size: 16),
                                      label: const Text('Copy C++ Config'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Text('Recent hardware events',
                            style: Theme.of(context).textTheme.labelMedium),
                        const SizedBox(height: 6),
                        if (_diagLoading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: LinearProgressIndicator(),
                          )
                        else if (diag == null || diag.recentEvents.isEmpty)
                          const Text('No cloud diagnostic events recorded yet.')
                        else
                          ...diag.recentEvents.take(6).map((ev) => ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  ev.severity == 'critical'
                                      ? Icons.error_outline
                                      : ev.severity == 'warning'
                                          ? Icons.warning_amber_rounded
                                          : Icons.check_circle_outline,
                                  color: ev.severity == 'critical'
                                      ? AppTheme.statusCritical
                                      : ev.severity == 'warning'
                                          ? AppTheme.statusWarning
                                          : AppTheme.statusOK,
                                  size: 20,
                                ),
                                title: Text(ev.eventType),
                                subtitle: ev.message != null
                                    ? Text(ev.message!)
                                    : null,
                              )),
                      ],
                    );
                  }),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
