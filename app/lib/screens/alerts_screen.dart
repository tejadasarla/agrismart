import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../i18n.dart';
import '../services/alerts.dart';
import '../theme.dart';
import '../widgets/common.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec'
];

/// Tabs: all, weather, crops (leaf checks and soil), schemes, prices.
const _tabs = {
  'all': <String>{},
  'weather': {'weather'},
  'crops': {'crop', 'soil'},
  'schemes': {'scheme'},
  'prices': {'price'},
};

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  late Future<List<AppAlert>> _alerts = Alerts.load();
  Set<String> _read = {};
  String _tab = 'all';

  @override
  void initState() {
    super.initState();
    _loadRead();
  }

  Future<void> _loadRead() async {
    final read = await Alerts.readIds();
    if (mounted) setState(() => _read = read);
  }

  Future<void> _refresh() async {
    final next = Alerts.load();
    setState(() {
      _alerts = next;
    });
    try {
      await next;
    } catch (_) {}
    await _loadRead();
  }

  Future<void> _markAll(List<AppAlert> alerts) async {
    await Alerts.markRead(alerts);
    await _loadRead();
  }

  Future<void> _open(AppAlert a) async {
    await Alerts.markRead([a]);
    await _loadRead();
    final link = a.link;
    if (link == null || !mounted) return;
    // Tab pages are switched to; the rest open on top.
    final isTab =
        ['/home', '/fields', '/scan', '/schemes', '/me'].any(link.startsWith);
    if (isTab) {
      context.go(link);
    } else {
      context.push(link);
    }
  }

  String _time(DateTime t) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (!t.isBefore(today)) {
      return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }
    if (!t.isBefore(today.subtract(const Duration(days: 1)))) {
      return L.t('yesterday');
    }
    return '${t.day} ${_months[t.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AppAlert>>(
      future: _alerts,
      builder: (context, snap) {
        final all = snap.data ?? Alerts.last;
        final unread = all.where((a) => !_read.contains(a.id)).length;
        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(L.t('alerts')),
                Text(
                  '${L.alt('alerts')} · ${L.f('newCount', {'n': unread})}',
                  style: const TextStyle(
                    fontFamily: AppFonts.body,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: unread == 0 ? null : () => _markAll(all),
                child: Text(L.t('markAllRead')),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: _refresh,
            child: _body(snap, all),
          ),
        );
      },
    );
  }

  Widget _body(AsyncSnapshot<List<AppAlert>> snap, List<AppAlert> all) {
    if (snap.hasError && all.isEmpty) {
      return ListView(
          padding: const EdgeInsets.all(20),
          children: [ErrorBox('${snap.error}')]);
    }
    if (snap.connectionState != ConnectionState.done && all.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    final types = _tabs[_tab]!;
    final shown =
        types.isEmpty ? all : all.where((a) => types.contains(a.type)).toList();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final todays = shown.where((a) => !a.time.isBefore(today)).toList();
    final earlier = shown.where((a) => a.time.isBefore(today)).toList();

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final t in _tabs.keys) ...[
              ChoiceChip(
                label: Text(L.t('tab_$t')),
                selected: _tab == t,
                onSelected: (_) => setState(() => _tab = t),
              ),
              const SizedBox(width: 8),
            ],
          ]),
        ),
        if (snap.connectionState != ConnectionState.done)
          const LinearProgressIndicator(minHeight: 2),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Column(children: [
              const Icon(Icons.notifications_none,
                  size: 40, color: AppColors.muted),
              const SizedBox(height: 8),
              Text(L.t('noAlerts'),
                  style: const TextStyle(color: AppColors.muted)),
            ]),
          ),
        if (todays.isNotEmpty) ...[
          _group(L.t('todayCaps')),
          for (final a in todays)
            _AlertTile(
                alert: a,
                read: _read.contains(a.id),
                time: _time(a.time),
                onTap: () => _open(a)),
        ],
        if (earlier.isNotEmpty) ...[
          _group(L.t('earlierCaps')),
          for (final a in earlier)
            _AlertTile(
                alert: a,
                read: _read.contains(a.id),
                time: _time(a.time),
                onTap: () => _open(a)),
        ],
      ],
    );
  }

  Widget _group(String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Text(
          text,
          style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: AppColors.muted),
        ),
      );
}

class _AlertTile extends StatelessWidget {
  final AppAlert alert;
  final bool read;
  final String time;
  final VoidCallback onTap;
  const _AlertTile(
      {required this.alert,
      required this.read,
      required this.time,
      required this.onTap});

  (IconData, Color, Color) get _look => switch (alert.type) {
        'weather' => (
            Icons.cloud_outlined,
            AppColors.rain,
            const Color(0xFFE1ECF4)
          ),
        'scheme' => (
            Icons.event_note_outlined,
            AppColors.warn,
            AppColors.warnSoft
          ),
        'price' => (Icons.currency_rupee, AppColors.good, AppColors.goodSoft),
        'soil' => (Icons.science_outlined, AppColors.bad, AppColors.badSoft),
        _ => (Icons.eco_outlined, AppColors.good, AppColors.goodSoft),
      };

  @override
  Widget build(BuildContext context) {
    final (icon, fg, bg) = _look;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        // Read ones sit back a little; unread stay bright white.
        color: read ? const Color(0xFFF7F7F3) : AppColors.card,
        padding: const EdgeInsets.all(12),
        onTap: onTap,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
                color: bg, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: fg, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Text(
                    alert.title,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: read ? FontWeight.w600 : FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 8),
                Text(time,
                    style:
                        const TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
              if (alert.body.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(alert.body,
                    style: const TextStyle(
                        fontSize: 13.5, color: AppColors.muted, height: 1.35)),
              ],
            ]),
          ),
          if (!read)
            Container(
              margin: const EdgeInsets.only(left: 8, top: 6),
              width: 9,
              height: 9,
              decoration: const BoxDecoration(
                  color: AppColors.turmeric, shape: BoxShape.circle),
            ),
        ]),
      ),
    );
  }
}
