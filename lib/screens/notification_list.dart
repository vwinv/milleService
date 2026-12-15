import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/router/app_routes.dart';
import 'package:milleservices/services/notificationService.dart';
import 'package:milleservices/services/push_local_notifications.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:provider/provider.dart';

class NotificationListScreen extends StatefulWidget {
  const NotificationListScreen({super.key});

  @override
  State<NotificationListScreen> createState() => _NotificationListScreenState();
}

class _Notif {
  _Notif({
    required this.id,
    required this.title,
    required this.body,
    required this.read,
    this.createdAt,
    this.prestationId,
  });

  final String id;
  final String title;
  final String body;
  bool read;
  final DateTime? createdAt;
  final String? prestationId;
}

class _NotificationListScreenState extends State<NotificationListScreen> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);
  static const _gold = Color(0xFFFFC83A);
  static const _track = Color(0xFFE7E9F2);

  bool _loading = true;
  bool _unreadOnly = false;
  bool _marking = false;
  bool _notificationsEnabled = true;
  List<_Notif> _items = [];

  final Dio _dio = Dio(
    BaseOptions(
      baseUrl: Utilities().baseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
    ),
  );

  int get _unreadCount => _items.where((n) => !n.read).length;

  Future<void> _syncAppBadge() async {
    await updateAppIconBadge(_unreadCount);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadData(initial: true);
    });
  }

  Future<void> _loadData({bool initial = false}) async {
    if (initial && mounted) setState(() => _loading = true);
    try {
      final enabled = await NotificationService.isSystemPermissionGranted();
      if (!mounted) return;
      final token = context.read<UserProvider>().token;
      if (token == null || token.isEmpty) {
        setState(() {
          _notificationsEnabled = enabled;
          _loading = false;
        });
        if (initial) {
          Utilities().showMesage(
            context,
            'error',
            'Connectez-vous pour voir vos notifications.',
          );
        }
        return;
      }
      final res = await _dio.get(
        '/notifications',
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      if (!mounted) return;
      final raw = res.data;
      if (res.statusCode == 200) {
        final list = raw is Map && raw['data'] is List
            ? List<dynamic>.from(raw['data'] as List)
            : (raw is List ? List<dynamic>.from(raw) : <dynamic>[]);
        setState(() {
          _notificationsEnabled = enabled;
          _items = list.map(_parse).whereType<_Notif>().toList();
          _loading = false;
        });
        await _syncAppBadge();
      } else {
        setState(() {
          _notificationsEnabled = enabled;
          _loading = false;
        });
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(
            raw is Map ? raw['message'] : null,
            'notif_load_error'.tr(),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      Utilities().showMesage(context, 'error', 'notif_load_failed'.tr());
    }
  }

  _Notif? _parse(dynamic raw) {
    if (raw is! Map) return null;
    final data = raw['data'];
    String? prestationId;
    if (data is Map && data['prestationId'] != null) {
      final id = data['prestationId'].toString().trim();
      if (id.isNotEmpty) prestationId = id;
    }
    return _Notif(
      id: raw['id']?.toString() ?? '',
      title: raw['title']?.toString() ?? '',
      body: raw['body']?.toString() ?? '',
      read: raw['lu'] == true,
      createdAt: DateTime.tryParse(raw['createdAt']?.toString() ?? ''),
      prestationId: prestationId,
    );
  }

  Future<void> _markAll() async {
    if (_unreadCount == 0 || _marking) return;
    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'Connectez-vous pour mettre à jour vos notifications.',
      );
      return;
    }
    final previous = _items.map((n) => n.read).toList();
    setState(() {
      _marking = true;
      for (final n in _items) {
        n.read = true;
      }
    });
    var ok = false;
    try {
      final res = await _dio.patch(
        '/notifications/mark-read',
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      ok = res.statusCode != null && res.statusCode! < 400;
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _marking = false);
    if (ok) {
      await _syncAppBadge();
      if (mounted) {
        Utilities().showMesage(
          context,
          'success',
          'Notifications marquées comme lues.',
        );
      }
      return;
    }
    setState(() {
      for (var i = 0; i < _items.length && i < previous.length; i++) {
        _items[i].read = previous[i];
      }
    });
    Utilities().showMesage(context, 'error', 'notif_load_failed'.tr());
  }

  Future<void> _markOne(_Notif item) async {
    if (item.read || item.id.isEmpty) return;
    final token = context.read<UserProvider>().token;
    setState(() => item.read = true);
    await _syncAppBadge();
    if (token == null || token.isEmpty) {
      if (mounted) setState(() => item.read = false);
      Utilities().showMesage(
        context,
        'error',
        'Connectez-vous pour mettre à jour vos notifications.',
      );
      return;
    }
    try {
      final res = await _dio.patch(
        '/notifications/${item.id}/read',
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final failed = res.statusCode == null || res.statusCode! >= 400;
      if (failed && mounted) {
        setState(() => item.read = false);
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(
            res.data is Map ? (res.data as Map)['message'] : null,
            'Impossible de marquer la notification comme lue.',
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => item.read = false);
      Utilities().showMesage(
        context,
        'error',
        'Impossible de marquer la notification comme lue.',
      );
    }
  }

  Future<void> _onTap(_Notif item) async {
    await _markOne(item);
    if (!mounted) return;
    final id = item.prestationId;
    if (id == null || id.isEmpty) return;
    final route = context.read<UserProvider>().isPrestataire
        ? AppRoutes.prestatairePrestation(id)
        : AppRoutes.particulierPrestation(id);
    context.push(route);
  }

  void _onBack() {
    if (context.canPop()) {
      context.pop();
      return;
    }
    AppNavigation.goHome(context);
  }

  Future<void> _onToggleNotifications(bool value) async {
    await NotificationService().setNotificationsEnabledWithContext(
      context,
      value,
    );
    if (mounted) setState(() => _notificationsEnabled = value);
  }

  void _openManage() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0E3EE),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'notif_manage'.tr(),
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                StatefulBuilder(
                  builder: (context, setSheetState) {
                    return Row(
                      children: [
                        Expanded(
                          child: Text(
                            'notif_enable'.tr(),
                            style: const TextStyle(
                              color: _navy,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Switch(
                          value: _notificationsEnabled,
                          activeThumbColor: _navy,
                          activeTrackColor: _navy.withValues(alpha: 0.35),
                          onChanged: (value) async {
                            await _onToggleNotifications(value);
                            setSheetState(() {});
                          },
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _unreadOnly
        ? _items.where((n) => !n.read).toList()
        : _items;
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            _header(),
            _filters(),
            Expanded(
              child: RefreshIndicator(
                color: _navy,
                onRefresh: () => _loadData(),
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (visible.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Text(
                          _unreadOnly
                              ? 'notif_unread_empty'.tr()
                              : 'notif_empty'.tr(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: _muted,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else
                      ..._sections(visible),
                    const SizedBox(height: 18),
                    _manageButton(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final canMark = _unreadCount > 0 && !_marking;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 12, 8),
      child: Row(
        children: [
          IconButton(
            onPressed: _onBack,
            icon: const Icon(Icons.chevron_left, color: _navy, size: 30),
          ),
          Expanded(
            child: Text(
              'notif_title'.tr(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _navy,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Tooltip(
            message: 'notif_mark_all'.tr(),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                onTap: canMark ? _markAll : null,
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    Icons.check,
                    color: canMark ? _navy : _navy.withValues(alpha: 0.35),
                    size: 22,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filters() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Container(
        height: 48,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: _track,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            _filterTab(
              label: 'notif_all'.tr(),
              selected: !_unreadOnly,
              onTap: () => setState(() => _unreadOnly = false),
            ),
            _filterTab(
              label: 'notif_unread'.tr(
                namedArgs: {'count': '$_unreadCount'},
              ),
              selected: _unreadOnly,
              onTap: () => setState(() => _unreadOnly = true),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterTab({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        elevation: selected ? 1 : 0,
        shadowColor: const Color(0x14020B51),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: selected ? _navy : const Color(0xFF5C6078),
                fontSize: 15,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(List<_Notif> items) {
    final widgets = <Widget>[];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    String? last;
    for (final item in items) {
      final label = _sectionLabel(item.createdAt, today, yesterday);
      if (label != last) {
        last = label;
        widgets.add(
          Padding(
            padding: EdgeInsets.only(top: widgets.isEmpty ? 10 : 20, bottom: 10),
            child: Text(
              label,
              style: const TextStyle(
                color: _muted,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      } else {
        widgets.add(const SizedBox(height: 12));
      }
      widgets.add(_card(item));
    }
    return widgets;
  }

  String _sectionLabel(DateTime? createdAt, DateTime today, DateTime yesterday) {
    if (createdAt == null) return 'notif_earlier'.tr();
    final local = createdAt.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    if (day == today) return 'notif_today'.tr();
    if (day == yesterday) return 'notif_yesterday'.tr();
    return 'notif_earlier'.tr();
  }

  String _dateLabel(DateTime? createdAt) {
    if (createdAt == null) return '';
    final local = createdAt.toLocal();
    final pattern = local.year == DateTime.now().year ? 'd MMM' : 'd MMM y';
    return DateFormat(pattern, context.locale.toString()).format(local);
  }

  Widget _card(_Notif item) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: () => _onTap(item),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 14, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (!item.read)
                Container(
                  width: 4,
                  height: 36,
                  margin: const EdgeInsetsDirectional.only(end: 10),
                  decoration: BoxDecoration(
                    color: _gold,
                    borderRadius: BorderRadius.circular(4),
                  ),
                )
              else
                const SizedBox(width: 14),
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: _navy,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Image.asset(
                  Utilities().brandLogoOnDark,
                  width: 28,
                  height: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            style: const TextStyle(
                              color: _navy,
                              fontSize: 15,
                              height: 1.25,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (_dateLabel(item.createdAt).isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(
                            _dateLabel(item.createdAt),
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (item.body.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.body,
                        style: const TextStyle(
                          color: Color(0xFF6E7288),
                          fontSize: 14,
                          height: 1.3,
                          fontWeight: FontWeight.w500,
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
    );
  }

  Widget _manageButton() {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: _openManage,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.settings, color: _navy, size: 20),
              const SizedBox(width: 8),
              Text(
                'notif_manage'.tr(),
                style: const TextStyle(
                  color: _navy,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
