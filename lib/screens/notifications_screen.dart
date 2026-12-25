import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../providers/app_provider.dart';
import '../services/task_reminder_service.dart';
import '../theme/app_theme.dart';
import 'calendar_screen.dart';
import 'organize_matrix_screen.dart';
import 'priority_matrix_screen.dart';
import 'studies_screen.dart';
import 'todo_screen.dart';

class NotificationsScreen extends StatefulWidget {
  final int initialTabIndex;

  const NotificationsScreen({super.key, this.initialTabIndex = 0});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late int _selectedTab;
  String _selectedFilter = 'ALL'; // 'ALL', 'REMINDERS', 'UPDATES'
  List<ScheduledReminderRecord> _reminders = [];
  bool _loadingReminders = true;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTabIndex.clamp(0, 1);
    _refreshStatusAndReminders();
  }

  Future<void> _refreshStatusAndReminders() async {
    setState(() => _loadingReminders = true);
    try {
      // Pull any newly fired local reminders & background FCM messages into the
      // in-app Notifications tab immediately.
      await Provider.of<AppProvider>(context, listen: false)
          .drainQueuedBackgroundNotifications();
      final reminders = await TaskReminderService().getPendingReminders();
      if (!mounted) return;
      setState(() {
        _reminders = reminders;
        _loadingReminders = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingReminders = false);
    }
  }

  void _openReminderTarget(ScheduledReminderRecord r) {
    final target = TaskReminderService.normalizeModule(r.routeTarget);
    if (target == ReminderModule.studies) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => StudiesScreen(highlightStudyItemId: r.entityId),
        ),
      );
    } else if (target == ReminderModule.calendar) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CalendarScreen(
            initialDate: r.deadline,
            highlightEventId: r.entityId,
          ),
        ),
      );
    } else if (target == ReminderModule.priorityMatrix) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PriorityMatrixScreen(highlightTaskId: r.entityId),
        ),
      );
    } else if (target == ReminderModule.organizeMatrix) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const OrganizeMatrixScreen()),
      );
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => TodoScreen(highlightTaskId: r.entityId),
        ),
      );
    }
  }

  Color _moduleColor(String module) {
    switch (module) {
      case ReminderModule.studies:
        return const Color(0xFFDCA432);
      case ReminderModule.priorityMatrix:
        return const Color(0xFFD25B67);
      case ReminderModule.calendar:
        return const Color(0xFF9369BE);
      case ReminderModule.organizeMatrix:
        return const Color(0xFF10B981);
      default:
        return const Color(0xFF0D5CE5);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AppProvider>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppTheme.darkBg : AppTheme.background;
    final textPrimary = isDark ? AppTheme.darkTextPrimary : AppTheme.textPrimary;
    final textSecondary =
        isDark ? AppTheme.darkTextSecondary : AppTheme.textSecondary;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: textPrimary,
          ),
          onPressed: () {
            if (Navigator.canPop(context)) Navigator.pop(context);
          },
        ),
        title: Text(
          'Notifications & Reminders',
          style: TextStyle(
            color: textPrimary,
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          if (_selectedTab == 0 && provider.notifications.isNotEmpty)
            TextButton(
              onPressed: () => _confirmClearAll(context, provider),
              child: const Text(
                'Clear',
                style: TextStyle(
                  color: Colors.redAccent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (_selectedTab == 1)
            IconButton(
              tooltip: 'Sync & Refresh Reminders',
              icon: Icon(Icons.refresh_rounded, color: textPrimary),
              onPressed: () async {
                await Provider.of<AppProvider>(context, listen: false)
                    .reconcileAllReminders();
                await _refreshStatusAndReminders();
              },
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.darkCardBg : const Color(0xFFF1EDE6),
                borderRadius: BorderRadius.circular(14),
                border: isDark
                    ? Border.all(color: AppTheme.darkCardBorder)
                    : null,
              ),
              child: Row(
                children: [
                  _buildTabButton(
                    index: 0,
                    label: 'Notifications (${provider.notifications.length})',
                    icon: Icons.notifications_outlined,
                    isDark: isDark,
                  ),
                  _buildTabButton(
                    index: 1,
                    label: 'Reminders (${_reminders.length})',
                    icon: Icons.alarm_rounded,
                    isDark: isDark,
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _selectedTab == 0
                ? _buildNotificationsTab(
                    context,
                    provider,
                    isDark,
                    textPrimary,
                    textSecondary,
                  )
                : _buildRemindersTab(
                    context,
                    isDark,
                    textPrimary,
                    textSecondary,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabButton({
    required int index,
    required String label,
    required IconData icon,
    required bool isDark,
  }) {
    final isSelected = _selectedTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() => _selectedTab = index);
          if (index == 1) _refreshStatusAndReminders();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? AppTheme.darkPrimary : AppTheme.primaryAccent)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected
                    ? Colors.white
                    : (isDark
                        ? AppTheme.darkTextSecondary
                        : AppTheme.textSecondary),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isSelected
                        ? Colors.white
                        : (isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.textSecondary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNotificationsTab(
    BuildContext context,
    AppProvider provider,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    final all = provider.notifications;
    final filtered = all.where((n) {
      if (_selectedFilter == 'ALL') return true;
      final cat = n.category.toUpperCase();
      final hdr = n.header.toUpperCase();
      if (_selectedFilter == 'REMINDERS') {
        return cat.contains('REMINDER') ||
            hdr.contains('REMINDER') ||
            hdr.contains('APPROACHING') ||
            n.title.toLowerCase().contains('reminder');
      }
      return !(cat.contains('REMINDER') ||
          hdr.contains('REMINDER') ||
          n.title.toLowerCase().contains('reminder'));
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Row(
            children: [
              _buildFilterChip('ALL', 'All', isDark),
              const SizedBox(width: 8),
              _buildFilterChip('REMINDERS', 'Reminders', isDark),
              const SizedBox(width: 8),
              _buildFilterChip('UPDATES', 'Updates', isDark),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppTheme.darkCardBg
                                : AppTheme.pastelCalendar.withOpacity(0.5),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.notifications_none_rounded,
                            size: 32,
                            color: isDark
                                ? AppTheme.darkIconGlow
                                : AppTheme.pastelCalendarIcon,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'No notifications yet',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Push alerts, study reminders, and task deadline notifications will appear here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    return _buildNotificationCard(
                      filtered[index],
                      isDark,
                      textPrimary,
                      textSecondary,
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFilterChip(String value, String label, bool isDark) {
    final active = _selectedFilter == value;
    return GestureDetector(
      onTap: () => setState(() => _selectedFilter = value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? (isDark
                  ? AppTheme.darkIconGlow.withOpacity(0.2)
                  : const Color(0xFFEEF2FF))
              : (isDark ? AppTheme.darkCardBg : Colors.white),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active
                ? (isDark ? AppTheme.darkIconGlow : const Color(0xFF0D5CE5))
                : (isDark ? AppTheme.darkCardBorder : const Color(0xFFE2E8F0)),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active
                ? (isDark ? AppTheme.darkIconGlow : const Color(0xFF0D5CE5))
                : (isDark ? AppTheme.darkTextSecondary : AppTheme.textSecondary),
          ),
        ),
      ),
    );
  }

  Widget _buildNotificationCard(
    AppNotification item,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    final accent = Color(item.colorHex);
    final formattedTime =
        DateFormat('MMM d, h:mm a').format(item.timestamp.toLocal());

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkCardBg : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? AppTheme.darkCardBorder : const Color(0xFFE8E2D9),
        ),
        boxShadow: isDark ? AppTheme.darkCardShadow : AppTheme.cardShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: accent),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              item.header.toUpperCase(),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: accent,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                          Text(
                            formattedTime,
                            style: TextStyle(
                              fontSize: 11,
                              color: textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        item.title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                      ),
                      if (item.message.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          item.message,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRemindersTab(
    BuildContext context,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    return RefreshIndicator(
      onRefresh: () async {
        await Provider.of<AppProvider>(context, listen: false)
            .reconcileAllReminders();
        await _refreshStatusAndReminders();
      },
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
        children: [
          Text(
            'UPCOMING SCHEDULED REMINDERS',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          if (_loadingReminders)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_reminders.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.darkCardBg : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark ? AppTheme.darkCardBorder : const Color(0xFFE8E2D9),
                ),
              ),
              child: Column(
                children: [
                  Icon(Icons.alarm_off_rounded, size: 32, color: textSecondary),
                  const SizedBox(height: 10),
                  Text(
                    'No upcoming reminders scheduled',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Add a future deadline or custom reminder in To-Do, Studies, Priority Matrix, or Calendar.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: textSecondary),
                  ),
                ],
              ),
            )
          else
            ..._reminders.map(
              (r) => _buildReminderCard(r, isDark, textPrimary, textSecondary),
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildReminderCard(
    ScheduledReminderRecord r,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    final modColor = _moduleColor(r.module);
    final isCustom = r.offsetLabel.toLowerCase().contains('custom');
    final badgeLabel = isCustom
        ? 'Custom'
        : (r.offsetLabel.contains('1 hour') ? '1h before' : '30m before');

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openReminderTarget(r),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? AppTheme.darkCardBg : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? AppTheme.darkCardBorder : const Color(0xFFE8E2D9),
          ),
          boxShadow: isDark ? AppTheme.darkCardShadow : AppTheme.cardShadow,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: modColor.withOpacity(0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                isCustom
                    ? Icons.notifications_active_rounded
                    : (r.offsetLabel.contains('1 hour')
                        ? Icons.schedule_rounded
                        : Icons.alarm_rounded),
                color: modColor,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: modColor.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          ReminderModule.displayName(r.module).toUpperCase(),
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: modColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        r.verifiedOnAndroid
                            ? Icons.verified_rounded
                            : Icons.sync_problem_rounded,
                        size: 13,
                        color: r.verifiedOnAndroid
                            ? const Color(0xFF10B981)
                            : Colors.orange,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        r.verifiedOnAndroid ? 'Armed' : 'Not armed',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: r.verifiedOnAndroid
                              ? const Color(0xFF10B981)
                              : Colors.orange,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    r.title,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Alert: ${DateFormat('EEE, MMM d • h:mm a').format(r.triggerAt.toLocal())}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: modColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Due: ${DateFormat('EEE, MMM d • h:mm a').format(r.deadline.toLocal())}',
                    style: TextStyle(fontSize: 11.5, color: textSecondary),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: modColor.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                badgeLabel,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: modColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmClearAll(BuildContext context, AppProvider provider) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Notifications?'),
        content: const Text(
          'This clears your in-app notification history. Your upcoming scheduled reminders remain active.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              provider.clearAllNotifications();
              Navigator.pop(ctx);
            },
            child: const Text(
              'Clear All',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
  }
}
