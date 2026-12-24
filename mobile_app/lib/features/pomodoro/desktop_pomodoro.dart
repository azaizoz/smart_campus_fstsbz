part of 'pomodoro_screen.dart';

/// Desktop layouts (window >= 1100px, desktop platforms only) for
/// the Focus and Musique pages. Same provider, same palette, same
/// actions as the mobile pages — only the arrangement changes:
/// Focus = timer | stats + tasks | playlist, Musique = table |
/// queue, with the fixed player bar from [DesktopPlayerShell]
/// pinned under both. Below 1100px (and always on Android) the
/// original mobile layout is used untouched.
extension _DesktopPomodoro on _PomodoroScreenState {
  // ---------------------------------------------------------- top bar
  Widget _desktopTopBar(bool isAr, bool isDark, String title) {
    final items = <(IconData, String)>[
      (Icons.timer_outlined, isAr ? 'ركّز' : 'Focus'),
      (Icons.music_note_outlined, isAr ? 'الموسيقى' : 'Musique'),
      (Icons.bar_chart, isAr ? 'تقدّمي' : 'Stats'),
    ];
    return Container(
      decoration: BoxDecoration(
        color: _colTeal,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 18, 12),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                tooltip: isAr ? 'رجوع' : 'Retour',
              ),
              Text(title,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 3; i++)
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _setPage(i),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 9),
                          decoration: BoxDecoration(
                            color: _page == i ? _colLime : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(items[i].$1,
                                  size: 19,
                                  color: _page == i ? _colInk : Colors.white),
                              const SizedBox(width: 7),
                              Text(items[i].$2,
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: _page == i
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                      color:
                                          _page == i ? _colInk : Colors.white)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _desktopCard(bool isDark, Widget child,
      {EdgeInsetsGeometry padding = const EdgeInsets.all(18)}) {
    return Container(
      padding: padding,
      decoration: _cardDeco(isDark, radius: 22),
      child: child,
    );
  }

  Widget _desktopSectionTitle(bool isDark, IconData icon, String label,
      {Widget? trailing}) {
    return Row(
      children: [
        Icon(icon, color: _colTeal, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: _text(isDark),
                  fontWeight: FontWeight.bold,
                  fontSize: 16)),
        ),
        if (trailing != null) trailing,
      ],
    );
  }

  // ------------------------------------------------------------- Focus
  Widget _desktopFocusPage(bool isAr, bool isDark, PomodoroState state) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 5, child: _desktopTimerColumn(isAr, isDark, state)),
          const SizedBox(width: 16),
          Expanded(
              flex: 4, child: _desktopStatsTasksColumn(isAr, isDark, state)),
          const SizedBox(width: 16),
          Expanded(flex: 4, child: _desktopPlaylistColumn(isAr, isDark, state)),
        ],
      ),
    );
  }

  Widget _desktopTimerColumn(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final matieres = _prof ? const <Matiere>[] : ref.watch(matieresProvider);
    final isFocus = state.phase == PomodoroPhase.focus;
    final ringColor = switch (state.phase) {
      PomodoroPhase.focus => _colTeal,
      PomodoroPhase.shortBreak => _colLime,
      PomodoroPhase.longBreak => _colYellow,
    };
    final phaseLabel = switch (state.phase) {
      PomodoroPhase.focus => 'Focus · ركّز',
      PomodoroPhase.shortBreak => 'Pause · راحة',
      PomodoroPhase.longBreak => isAr ? 'Pause طويلة' : 'Longue pause',
    };
    final remainingFraction = state.totalSeconds <= 0
        ? 0.0
        : (state.remainingSeconds / state.totalSeconds).clamp(0.0, 1.0);
    final startLabel = state.running
        ? (isAr ? 'وقّف' : 'Pause')
        : isFocus
            ? (state.remainingSeconds < state.totalSeconds
                ? (isAr ? 'كمّل' : 'Reprendre')
                : (isAr ? 'ابدا' : 'Commencer'))
            : (isAr ? 'ابدا الراحة' : 'Commencer la pause');
    const presets = [(15, 5), (25, 5), (45, 10), (60, 15)];

    Widget presetChip(String label, bool selected, VoidCallback onTap) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: selected ? _colLime : _card(isDark),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: selected ? _colLime : _border(isDark)),
            ),
            child: Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: selected ? _colInk : _text(isDark))),
          ),
        ),
      );
    }

    return _desktopCard(
      isDark,
      ListView(
        children: [
          _desktopSectionTitle(
              isDark,
              Icons.timer_outlined,
              _prof
                  ? (isAr ? 'شنوة باش تعمل؟' : 'Quelle activité ?')
                  : (isAr ? 'شنوة باش تراجع؟' : 'Que vas-tu réviser ?')),
          const SizedBox(height: 12),
          if (_prof)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final activity in [
                  isAr ? 'تحضير درس' : 'Préparation de cours',
                  isAr ? 'تصحيح' : 'Correction',
                  isAr ? 'بحث' : 'Recherche',
                  isAr ? 'قراءة' : 'Lecture',
                ])
                  InkWell(
                    onTap: () => notifier.setMatiere(
                        state.matiere == activity ? null : activity),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(
                        color: state.matiere == activity
                            ? _colBlueSoft
                            : _card(isDark),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                            color: state.matiere == activity
                                ? _colTeal
                                : _border(isDark)),
                      ),
                      child: Text(activity,
                          style: TextStyle(
                              color: state.matiere == activity
                                  ? _colTeal
                                  : _colMuted,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
              ],
            )
          else
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _pickMatiere(isAr, isDark, state, matieres),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: isDark ? _colDarkSurface : _colCream,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _border(isDark)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: _colYellow,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(Icons.menu_book_outlined,
                          color: _colInk, size: 19),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        state.matiere ??
                            (isAr ? 'اختار مادّة' : 'Choisir une matière'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: _text(isDark),
                            fontWeight: FontWeight.bold,
                            fontSize: 15.5),
                      ),
                    ),
                    Icon(Icons.keyboard_arrow_down, color: _colMuted),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final (focus, pause) in presets) ...[
                presetChip(
                    '$focus / $pause',
                    state.config.focusMinutes == focus &&
                        state.config.breakMinutes == pause,
                    () => notifier
                        .applyConfig(PomodoroConfig.fromMinutes(focus, pause))),
                const SizedBox(width: 8),
              ],
              presetChip(
                  isAr ? 'مخصّص' : 'Perso',
                  !presets.any((p) =>
                      state.config.focusMinutes == p.$1 &&
                      state.config.breakMinutes == p.$2),
                  () => _customPreset(isAr, state)),
            ],
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              // At a 1100px window the content column is ~320px:
              // the ring shrinks instead of overflowing.
              final ringSize =
                  constraints.maxWidth < 296 ? constraints.maxWidth : 296.0;
              return Center(
                child: SizedBox(
                  width: ringSize,
                  height: ringSize,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      RepaintBoundary(
                        child: CustomPaint(
                          size: Size(ringSize, ringSize),
                          painter: _RingPainter(
                            fraction: remainingFraction,
                            color: ringColor,
                            track: isDark ? _colBorderDark : _colTrack,
                          ),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 4),
                            decoration: BoxDecoration(
                              color: isDark ? _colTealDark : _colBlueSoft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(phaseLabel,
                                style: TextStyle(
                                    color: isDark ? _colCream : _colTeal,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13)),
                          ),
                          const SizedBox(height: 6),
                          Text(_fmt(state.remainingSeconds),
                              style: TextStyle(
                                  color: _text(isDark),
                                  fontSize: ringSize < 270 ? 58 : 72,
                                  fontWeight: FontWeight.bold,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ])),
                          if (state.matiere != null)
                            Text(state.matiere!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    TextStyle(color: _colMuted, fontSize: 14)),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 4; i++) ...[
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < state.completedInCycle
                        ? _colTeal
                        : Colors.transparent,
                    border: Border.all(
                        color:
                            i < state.completedInCycle ? _colTeal : _colMuted,
                        width: 1.6),
                  ),
                ),
                if (i < 3) const SizedBox(width: 8),
              ],
              const SizedBox(width: 12),
              Text(
                isAr
                    ? '${state.completedInCycle} من 4 جلسات'
                    : '${state.completedInCycle} sessions sur 4',
                style: TextStyle(color: _colMuted, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: FilledButton.icon(
                  onPressed: () =>
                      state.running ? notifier.pause() : notifier.start(),
                  icon: Icon(state.running ? Icons.pause : Icons.play_arrow),
                  label: Text(startLabel,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16)),
                  style: FilledButton.styleFrom(
                    backgroundColor: _colPink,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  onPressed: () => notifier.reset(),
                  icon: const Icon(Icons.replay, size: 18),
                  label: Text(isAr ? 'عاود' : 'Reset'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _text(isDark),
                    side: BorderSide(color: _border(isDark)),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  onPressed: () => notifier.skip(),
                  icon: const Icon(Icons.skip_next, size: 18),
                  label: Text(isAr ? 'تخطّى' : 'Passer'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _text(isDark),
                    side: BorderSide(color: _border(isDark)),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _desktopSwitchRow(
            isDark,
            icon: Icons.music_note_outlined,
            iconBg: _colPinkSoft,
            iconColor: _colPink,
            title: isAr ? 'الموسيقى مع المؤقّت' : 'Musique avec le timer',
            subtitle: isAr
                ? 'تبدا مع التركيز، تقف في الراحة'
                : 'Démarre avec le focus, pause pendant la pause',
            value: state.musicWithTimer,
            onChanged: notifier.setMusicWithTimer,
          ),
          const SizedBox(height: 10),
          _desktopSwitchRow(
            isDark,
            icon: Icons.notifications_outlined,
            iconBg: _colBlueSoft,
            iconColor: _colTeal,
            title: isAr ? 'صوت في نهاية الجلسة' : 'Son à la fin de la session',
            subtitle: isAr
                ? 'تنبيه كي تكمل الجلسة'
                : 'Une alerte quand la session se termine',
            value: state.chimeEnabled,
            onChanged: notifier.setChimeEnabled,
          ),
          if (_prof) _profDsHint(isAr, isDark),
        ],
      ),
    );
  }

  Widget _desktopSwitchRow(
    bool isDark, {
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? _colDarkSurface : _colCream,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border(isDark)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: iconColor, size: 19),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        color: _text(isDark),
                        fontWeight: FontWeight.bold,
                        fontSize: 14.5)),
                Text(subtitle,
                    style: TextStyle(color: _colMuted, fontSize: 12)),
              ],
            ),
          ),
          Switch(
              value: value, activeTrackColor: _colTeal, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _desktopStatsTasksColumn(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final now = DateTime.now();
    final todaySessions = state.stats.sessionsOn(now);
    final todayMinutes = state.stats.minutesOn(now);
    final week = state.stats.last7DaysMinutes(now);
    final weekMinutes = week.fold(0, (a, b) => a + b);
    final maxWeek = week.fold(0, (a, b) => a > b ? a : b);
    final streak = state.stats.streak(now);
    final top = state.stats.topMatieres(1);
    final doneTasks = state.tasks.where((t) => t.done).length;
    const dayShortAr = [
      'إثنين',
      'ثلاثاء',
      'أربعاء',
      'خميس',
      'جمعة',
      'سبت',
      'أحد'
    ];
    const dayShortFr = ['lun', 'mar', 'mer', 'jeu', 'ven', 'sam', 'dim'];

    Widget statChip(
        IconData icon, Color bg, Color color, String value, String label) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? _colDarkSurface : _colCream,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _border(isDark)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                    color: bg, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: color, size: 18),
              ),
              const SizedBox(height: 8),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: _text(isDark),
                      fontWeight: FontWeight.bold,
                      fontSize: 16)),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _colMuted, fontSize: 12)),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _desktopCard(
          isDark,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _desktopSectionTitle(isDark, Icons.bar_chart,
                  isAr ? 'تقدّمي اليوم' : "Mon focus aujourd'hui",
                  trailing: TextButton(
                    onPressed: () => _setPage(2),
                    child: Text(isAr ? 'الكل' : 'Tout voir'),
                  )),
              const SizedBox(height: 6),
              Text(
                isAr
                    ? '$todaySessions جلسات · ${_fmtMinutes(todayMinutes, true)}'
                    : '$todaySessions sessions · ${_fmtMinutes(todayMinutes, false)}',
                style: TextStyle(
                    color: _text(isDark),
                    fontSize: 24,
                    fontWeight: FontWeight.bold),
              ),
              if (top.isNotEmpty)
                Text(
                  isAr
                      ? 'أكثر مادّة: ${top.first.key} · ${_fmtMinutes(top.first.value, true)}'
                      : 'Matière principale : ${top.first.key} · ${_fmtMinutes(top.first.value, false)}',
                  style: TextStyle(color: _colMuted, fontSize: 13),
                ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < 7; i++) ...[
                    Expanded(
                      child: Column(
                        children: [
                          Container(
                            height:
                                maxWeek == 0 ? 6 : 6 + 54 * (week[i] / maxWeek),
                            decoration: BoxDecoration(
                              color: i == 6
                                  ? _colPink
                                  : (isDark
                                      ? const Color(0xFF4A5568)
                                      : const Color(0xFFB9CBD6)),
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(7),
                                  bottom: Radius.circular(3)),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            isAr
                                ? dayShortAr[now
                                        .subtract(Duration(days: 6 - i))
                                        .weekday -
                                    1]
                                : dayShortFr[now
                                        .subtract(Duration(days: 6 - i))
                                        .weekday -
                                    1],
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: i == 6
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: i == 6 ? _colPink : _colMuted),
                          ),
                        ],
                      ),
                    ),
                    if (i < 6) const SizedBox(width: 8),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  statChip(
                      Icons.local_fire_department,
                      _colYellowSoft,
                      _colAmber,
                      isAr ? '$streak أيام' : '$streak jours',
                      isAr ? 'متتالية' : 'de suite'),
                  const SizedBox(width: 10),
                  statChip(
                      Icons.calendar_month_outlined,
                      _colLimeSoft,
                      _colTeal,
                      _fmtMinutes(weekMinutes, isAr),
                      isAr ? 'هالأسبوع' : 'cette semaine'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _desktopCard(
            isDark,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _desktopSectionTitle(isDark, Icons.checklist_outlined,
                    isAr ? 'مهام الجلسة' : 'Tâches de la session',
                    trailing: state.tasks.isEmpty
                        ? null
                        : Text('$doneTasks/${state.tasks.length}',
                            style: TextStyle(
                                color: _colMuted,
                                fontWeight: FontWeight.bold))),
                if (state.tasks.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: doneTasks / state.tasks.length,
                      minHeight: 8,
                      backgroundColor: isDark ? _colBorderDark : _colTrack,
                      valueColor: AlwaysStoppedAnimation(_colTeal),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _taskController,
                        onSubmitted: (value) {
                          notifier.addTask(value);
                          _taskController.clear();
                        },
                        decoration: InputDecoration(
                          hintText: isAr
                              ? 'زيد مهمّة للجلسة هذي…'
                              : 'Ajouter une tâche…',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 11),
                          hintStyle: const TextStyle(fontSize: 13.5),
                          filled: true,
                          fillColor: isDark ? _colDarkSurface : _colCream,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: _border(isDark)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: _border(isDark)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () {
                        notifier.addTask(_taskController.text);
                        _taskController.clear();
                      },
                      icon: const Icon(Icons.add),
                      tooltip: isAr ? 'زيد' : 'Ajouter',
                      style: IconButton.styleFrom(
                          backgroundColor: _colLime, foregroundColor: _colInk),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: state.tasks.isEmpty
                      ? Center(
                          child: Text(
                            isAr
                                ? 'ما فماش مهام. اكتب أول مهمّة وابدأ الجلسة.'
                                : 'Aucune tâche. Écris la première et lance la session.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: _colMuted, height: 1.45),
                          ),
                        )
                      : ListView.builder(
                          itemCount: state.tasks.length,
                          itemBuilder: (context, i) {
                            final task = state.tasks[i];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: isDark ? _colDarkSurface : _colCream,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: _border(isDark)),
                                ),
                                child: Row(
                                  children: [
                                    Checkbox(
                                      value: task.done,
                                      activeColor: _colTeal,
                                      onChanged: (_) =>
                                          notifier.toggleTask(task.id),
                                    ),
                                    Expanded(
                                      child: InkWell(
                                        onTap: () =>
                                            notifier.toggleTask(task.id),
                                        child: Text(task.title,
                                            style: TextStyle(
                                                color: task.done
                                                    ? _colMuted
                                                    : _text(isDark),
                                                fontSize: 14.5,
                                                decoration: task.done
                                                    ? TextDecoration.lineThrough
                                                    : null)),
                                      ),
                                    ),
                                    IconButton(
                                      icon: Icon(Icons.delete_outline,
                                          color: _colMuted, size: 19),
                                      tooltip: isAr ? 'نحّي' : 'Retirer',
                                      onPressed: () =>
                                          notifier.removeTask(task.id),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                if (doneTasks > 0)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: notifier.clearDoneTasks,
                      icon: const Icon(Icons.cleaning_services_outlined,
                          size: 17),
                      label: Text(
                          isAr ? 'نحّي اللي كملو' : 'Retirer les terminées'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _desktopPlaylistColumn(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final hasQueue = state.queue.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _desktopCard(
            isDark,
            DesktopQueuePanel(
              title: isAr ? 'Playlist التركيز' : 'Playlist Focus',
              subtitle: hasQueue
                  ? (isAr
                      ? 'اسحب ≡ باش تبدّل الترتيب'
                      : 'Glisse ≡ pour réordonner')
                  : (isAr
                      ? 'شغّل أغنية وتولي هي قائمة الانتظار'
                      : 'Lance un morceau, il devient la file'),
              tracks: hasQueue ? state.queue : state.playlist,
              currentIndex:
                  hasQueue ? state.queueIndex : state.currentTrackIndex,
              onPlay: hasQueue ? notifier.playQueueIndex : notifier.playTrack,
              onReorder:
                  hasQueue ? notifier.reorderQueue : notifier.reorderTrack,
            ),
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _setPage(1),
                icon: const Icon(Icons.library_music_outlined, size: 18),
                label: Text(isAr ? 'الموسيقى' : 'Musique'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark ? _colCream : _colTeal,
                  backgroundColor: _card(isDark),
                  side: BorderSide(color: _border(isDark)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => notifier.pickMusicFiles(),
                icon: const Icon(Icons.add, size: 18),
                label: Text(isAr ? 'زيد ملفات' : 'Ajouter'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark ? _colCream : _colTeal,
                  backgroundColor: _card(isDark),
                  side: BorderSide(color: _border(isDark)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _desktopAmbianceChips(isAr, isDark, state),
      ],
    );
  }

  Widget _desktopAmbianceChips(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final sounds = <(String, IconData, String, String)>[
      ('rain', Icons.umbrella_outlined, 'مطر', 'Pluie'),
      ('library', Icons.local_library_outlined, 'مكتبة', 'Bibliothèque'),
      ('sea', Icons.waves_outlined, 'بحر', 'Mer'),
    ];
    return Row(
      children: [
        for (final (kind, icon, labelAr, labelFr) in sounds) ...[
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => notifier.toggleAmbient(kind),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: state.ambientKind == kind && state.ambientPlaying
                      ? _colLime
                      : _card(isDark),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: state.ambientKind == kind
                          ? _colTeal
                          : _border(isDark)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon,
                        size: 17,
                        color: state.ambientKind == kind && state.ambientPlaying
                            ? _colInk
                            : _colTeal),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(isAr ? labelAr : labelFr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: state.ambientKind == kind &&
                                      state.ambientPlaying
                                  ? _colInk
                                  : _text(isDark))),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (kind != 'sea') const SizedBox(width: 8),
        ],
      ],
    );
  }

  // ------------------------------------------------------------ Musique
  Widget _desktopMusicPage(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final tabs = <(String, int?)>[
      (isAr ? 'الموسيقى متاعي' : 'Ma musique', state.playlist.length),
      ('YouTube', _ytVideos.length),
      (isAr ? 'أصوات هادية' : 'Ambiance', null),
    ];
    final hasQueue = state.queue.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (useOfficialYouTubePlayer) ...[
            _stickyTimerCard(isAr, isDark, state),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: isDark ? _colDarkSurface : _colPanelAlt,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _border(isDark)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 3; i++)
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _setMusicTab(i),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 9),
                          decoration: BoxDecoration(
                            color: _musicTab == i
                                ? _card(isDark)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            border: _musicTab == i
                                ? Border.all(color: _colTeal, width: 1.4)
                                : null,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(tabs[i].$1,
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: _musicTab == i
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                      color: _musicTab == i
                                          ? (isDark ? _colCream : _colTeal)
                                          : _colMuted)),
                              if (tabs[i].$2 != null) ...[
                                const SizedBox(width: 7),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: _colTeal,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text('${tabs[i].$2}',
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                isAr
                    ? 'Espace تشغيل/إيقاف · ←/→ تقديم · ↑/↓ الصوت'
                    : 'Espace lecture · ←/→ avance · ↑/↓ volume',
                style: TextStyle(color: _colMuted, fontSize: 12.5),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _desktopCard(
                    isDark,
                    _musicTab == 0
                        ? _desktopLocalTable(isAr, isDark, state)
                        : _musicTab == 1
                            ? _desktopYoutubeTable(isAr, isDark, state)
                            : _desktopAmbiance(isAr, isDark, state),
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  ),
                ),
                const SizedBox(width: 16),
                SizedBox(
                  width: 340,
                  child: _desktopCard(
                    isDark,
                    DesktopQueuePanel(
                      subtitle: hasQueue
                          ? (isAr
                              ? 'اسحب ≡ باش تبدّل الترتيب'
                              : 'Glisse ≡ pour réordonner')
                          : (isAr
                              ? 'شغّل أغنية وتظهر القائمة هنا'
                              : 'Lance un morceau, la file apparaît ici'),
                      tracks: hasQueue ? state.queue : state.playlist,
                      currentIndex:
                          hasQueue ? state.queueIndex : state.currentTrackIndex,
                      onPlay: hasQueue
                          ? notifier.playQueueIndex
                          : notifier.playTrack,
                      onReorder: hasQueue
                          ? notifier.reorderQueue
                          : notifier.reorderTrack,
                    ),
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _desktopTableHeader(
    bool isAr,
    bool isDark, {
    required List<(String, int, String?)> columns,
  }) {
    // (label, flex, sortKey or null)
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: _border(isDark))),
      ),
      child: Row(
        children: [
          const SizedBox(width: 38),
          for (final (label, flex, sortKey) in columns)
            Expanded(
              flex: flex,
              child: sortKey == null
                  ? Text(label,
                      style: TextStyle(
                          color: _colMuted,
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold))
                  : InkWell(
                      onTap: () => _setTableSort(sortKey),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: _tableSort == sortKey
                                        ? _colTeal
                                        : _colMuted,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold)),
                          ),
                          if (_tableSort == sortKey)
                            Icon(
                                _tableSortAsc
                                    ? Icons.arrow_upward
                                    : Icons.arrow_downward,
                                size: 14,
                                color: _colTeal),
                        ],
                      ),
                    ),
            ),
          const SizedBox(width: 44),
        ],
      ),
    );
  }

  Widget _desktopLocalTable(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final query = _search.trim().toLowerCase();
    bool matches(MusicTrack t) =>
        query.isEmpty ||
        t.name.toLowerCase().contains(query) ||
        t.artist.toLowerCase().contains(query) ||
        t.album.toLowerCase().contains(query);
    final rows = <int>[
      for (var i = 0; i < state.playlist.length; i++)
        if (matches(state.playlist[i])) i,
    ];
    int compare(int a, int b) {
      final ta = state.playlist[a];
      final tb = state.playlist[b];
      final result = switch (_tableSort) {
        'title' => ta.name.toLowerCase().compareTo(tb.name.toLowerCase()),
        'artist' => ta.artist.toLowerCase().compareTo(tb.artist.toLowerCase()),
        'album' => ta.album.toLowerCase().compareTo(tb.album.toLowerCase()),
        'duration' => ta.durationMs.compareTo(tb.durationMs),
        _ => a.compareTo(b),
      };
      return _tableSortAsc ? result : -result;
    }

    if (_tableSort != 'playlist') rows.sort(compare);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: _setSearch,
                decoration: InputDecoration(
                  hintText: isAr
                      ? 'لوّج على أغنية ولا فنان…'
                      : 'Chercher un morceau ou un artiste…',
                  prefixIcon: Icon(Icons.search, color: _colMuted, size: 20),
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  hintStyle: const TextStyle(fontSize: 13.5),
                  filled: true,
                  fillColor: isDark ? _colDarkSurface : _colCream,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: BorderSide(color: _border(isDark)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: BorderSide(color: _border(isDark)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: () => notifier.pickMusicFiles(),
              icon: const Icon(Icons.add, size: 17),
              label: Text(isAr ? 'زيد ملفات' : 'Ajouter'),
              style: OutlinedButton.styleFrom(
                foregroundColor: isDark ? _colCream : _colTeal,
                side: BorderSide(color: _border(isDark)),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              onPressed: state.libraryStatus == MusicLibraryStatus.loading
                  ? null
                  : () => state.libraryStatus == MusicLibraryStatus.granted
                      ? notifier.refreshPhoneLibrary()
                      : notifier.requestPhoneLibrary(),
              icon: Icon(
                  state.libraryStatus == MusicLibraryStatus.granted
                      ? Icons.refresh
                      : Icons.folder_open_outlined,
                  size: 20),
              tooltip: state.libraryStatus == MusicLibraryStatus.granted
                  ? (isAr ? 'عاود اقرا المجلّد' : 'Relire le dossier')
                  : (isAr ? 'اختار مجلّد الموسيقى' : 'Choisir le dossier'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final (mode, label) in [
              (MusicSortMode.newest, isAr ? 'الجديد' : 'Récents'),
              (MusicSortMode.az, 'A-Z'),
              (MusicSortMode.manual, isAr ? 'ترتيبي' : 'Mon ordre'),
            ]) ...[
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  notifier.setSortMode(mode);
                  _setTableSort('playlist', resetDirection: true);
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: state.sortMode == mode && _tableSort == 'playlist'
                        ? _colLime
                        : _card(isDark),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _border(isDark)),
                  ),
                  child: Text(label,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color:
                              state.sortMode == mode && _tableSort == 'playlist'
                                  ? _colInk
                                  : _text(isDark))),
                ),
              ),
              const SizedBox(width: 8),
            ],
            const Spacer(),
            Text(
              isAr ? '${rows.length} أغنية' : '${rows.length} morceaux',
              style: TextStyle(color: _colMuted, fontSize: 12.5),
            ),
          ],
        ),
        if (state.libraryStatus != MusicLibraryStatus.granted) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: _colYellowSoft,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: _border(isDark)),
            ),
            child: Row(
              children: [
                Icon(Icons.library_music_outlined, color: _colInk, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isAr
                        ? 'اختار مجلّد الموسيقى متاعك في الـ PC، وأغانيك تظهر وحدها وتخدم offline.'
                        : 'Choisis ton dossier musique sur le PC, tes morceaux apparaissent tout seuls, offline.',
                    style:
                        TextStyle(color: _colInk, fontSize: 13, height: 1.35),
                  ),
                ),
                FilledButton(
                  onPressed: state.libraryStatus == MusicLibraryStatus.loading
                      ? null
                      : () => notifier.requestPhoneLibrary(),
                  style: FilledButton.styleFrom(
                    backgroundColor: _colTeal,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: state.libraryStatus == MusicLibraryStatus.loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : Text(isAr ? 'اختار' : 'Choisir'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 6),
        _desktopTableHeader(isAr, isDark, columns: [
          (isAr ? 'العنوان' : 'Titre', 5, 'title'),
          (isAr ? 'الفنان' : 'Artiste', 3, 'artist'),
          (isAr ? 'الألبوم' : 'Album', 3, 'album'),
          (isAr ? 'المدّة' : 'Durée', 1, 'duration'),
        ]),
        Expanded(
          child: state.playlist.isEmpty
              ? Center(
                  child: Text(
                    isAr
                        ? 'ما فماش أغاني بعد. اختار مجلّد ولا زيد ملفات بيدك.'
                        : 'Aucun morceau pour le moment. Choisis un dossier ou ajoute des fichiers.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _colMuted, height: 1.45),
                  ),
                )
              : rows.isEmpty
                  ? Center(
                      child: Text(
                        isAr
                            ? 'ما لقينا حتى أغنية بالاسم هذا.'
                            : 'Aucun morceau trouvé.',
                        style: TextStyle(color: _colMuted),
                      ),
                    )
                  : ListView.builder(
                      itemExtent: 58,
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final i = rows[index];
                        final track = state.playlist[i];
                        final isCurrent = i == state.currentTrackIndex;
                        final duration = track.durationMs > 0
                            ? track.duration
                            : (isCurrent ? state.musicDuration : Duration.zero);
                        return Material(
                          color: isCurrent
                              ? _colLime.withValues(alpha: isDark ? 0.18 : 0.4)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(13),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(13),
                            onTap: () => notifier.playTrack(i),
                            onDoubleTap: () => notifier.playTrack(i),
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 38,
                                    child: isCurrent && state.musicPlaying
                                        ? Icon(Icons.equalizer,
                                            color: _colPink, size: 19)
                                        : Text('${index + 1}',
                                            style: TextStyle(
                                                color: _colMuted,
                                                fontSize: 13)),
                                  ),
                                  DesktopTrackArtwork(
                                      track: track, size: 40, radius: 10),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    flex: 5,
                                    child: Row(
                                      children: [
                                        Flexible(
                                          child: Text(track.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  color: _text(isDark),
                                                  fontWeight: isCurrent
                                                      ? FontWeight.bold
                                                      : FontWeight.w600,
                                                  fontSize: 14.5)),
                                        ),
                                        if (track.source ==
                                            'youtube-download') ...[
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFF0000),
                                              borderRadius:
                                                  BorderRadius.circular(7),
                                            ),
                                            child: const Text('YouTube',
                                                style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10.5,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                        track.artist.isEmpty
                                            ? '—'
                                            : track.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: _colMuted, fontSize: 13.5)),
                                  ),
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                        track.album.isEmpty ? '—' : track.album,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: _colMuted, fontSize: 13.5)),
                                  ),
                                  Expanded(
                                    flex: 1,
                                    child: Text(
                                        duration == Duration.zero
                                            ? '—'
                                            : _fmtDuration(duration),
                                        style: TextStyle(
                                            color: _colMuted, fontSize: 13.5)),
                                  ),
                                  SizedBox(
                                    width: 44,
                                    child: track.isPhone
                                        ? null
                                        : IconButton(
                                            icon: Icon(Icons.delete_outline,
                                                color: _colMuted, size: 19),
                                            tooltip: isAr ? 'نحّي' : 'Retirer',
                                            onPressed: () =>
                                                notifier.removeTrack(i),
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
      ],
    );
  }

  Widget _desktopYoutubeTable(bool isAr, bool isDark, PomodoroState state) {
    if (useOfficialYouTubePlayer) return _youtubeOfficial(isAr, isDark);
    final pastedId = parseYouTubeVideoId(_ytSearch);
    final searching =
        _ytSearch.trim().isNotEmpty && pastedId == null && !_ytShowResults;
    final videos = searching ? filterYtVideos(_ytVideos, _ytSearch) : _ytVideos;

    Widget ytTableRow(YtVideo video, int index, {required bool draggable}) {
      final isCurrent = state.currentTrack?.isYoutube == true &&
          state.currentTrack!.path == video.id;
      return Container(
        key: ValueKey('desktop-yt-${video.id}'),
        margin: const EdgeInsets.only(bottom: 5),
        decoration: BoxDecoration(
          color: isCurrent
              ? _colLime.withValues(alpha: isDark ? 0.18 : 0.4)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
              color: isCurrent ? const Color(0xFFFF0000) : Colors.transparent),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: () => _playYtVideo(isAr, video),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                SizedBox(
                  width: 38,
                  child: isCurrent && state.musicPlaying
                      ? const Icon(Icons.equalizer,
                          color: Color(0xFFFF0000), size: 19)
                      : Text('${index + 1}',
                          style: TextStyle(color: _colMuted, fontSize: 13)),
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Image.network(
                    video.thumbnail,
                    width: 76,
                    height: 43,
                    cacheWidth: 152,
                    cacheHeight: 86,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stack) => Container(
                      width: 76,
                      height: 43,
                      color: const Color(0xFFFF0000),
                      child: const Icon(Icons.play_arrow, color: Colors.white),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 6,
                  child: Text(video.title(isAr),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: _text(isDark),
                          fontWeight:
                              isCurrent ? FontWeight.bold : FontWeight.w600,
                          fontSize: 14.5)),
                ),
                Expanded(
                  flex: 3,
                  child: Text(video.channel.isEmpty ? 'YouTube' : video.channel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _colMuted, fontSize: 13.5)),
                ),
                IconButton(
                  icon: Icon(
                      isCurrent && state.musicPlaying
                          ? Icons.pause_circle_filled
                          : Icons.play_circle_fill,
                      color: const Color(0xFFFF0000),
                      size: 29),
                  tooltip: isAr ? 'شغّل' : 'Lire',
                  onPressed: () => isCurrent
                      ? ref.read(pomodoroProvider.notifier).toggleMusic()
                      : _playYtVideo(isAr, video),
                ),
                if (isLinuxDesktop)
                  IconButton(
                    icon: Icon(Icons.download_outlined,
                        color: _colTeal, size: 22),
                    tooltip: isAr ? 'نزّل الصوت' : "Télécharger l'audio",
                    onPressed: state.ytDlpDownloading
                        ? null
                        : () => ref
                            .read(pomodoroProvider.notifier)
                            .downloadYouTubeAudio(video.id, mp3: false),
                  ),
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, color: _text(isDark)),
                  tooltip: isAr ? 'عدّل القائمة' : 'Modifier la liste',
                  onSelected: (choice) {
                    if (choice == 'edit') _editYtVideoDialog(isAr, video);
                    if (choice == 'delete') {
                      _deleteYtVideoDialog(isAr, video);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: Row(children: [
                        const Icon(Icons.edit_outlined, size: 19),
                        const SizedBox(width: 10),
                        Text(isAr ? 'عدّل العنوان' : 'Modifier le titre'),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(children: [
                        Icon(Icons.delete_outline, size: 19, color: _colPink),
                        const SizedBox(width: 10),
                        Text(isAr ? 'نحّي من القائمة' : 'Retirer de la liste'),
                      ]),
                    ),
                  ],
                ),
                if (draggable)
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 8),
                      child: Icon(Icons.drag_handle, color: _colMuted),
                    ),
                  )
                else
                  const SizedBox(width: 32),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: _setYtSearch,
                onSubmitted: (_) => _submitYouTubeSearch(isAr),
                decoration: InputDecoration(
                  hintText: isAr
                      ? 'لوّج في YouTube… ولا الصق رابط'
                      : 'Chercher sur YouTube… ou coller un lien',
                  prefixIcon: Icon(Icons.search, color: _colMuted),
                  suffixIcon: _ytSearch.trim().isEmpty
                      ? null
                      : IconButton(
                          icon: Icon(
                              pastedId != null
                                  ? Icons.play_circle_fill
                                  : Icons.search,
                              color: const Color(0xFFFF0000)),
                          tooltip: pastedId != null
                              ? (isAr ? 'شغّل الرابط' : 'Lire le lien')
                              : (isAr ? 'لوّج' : 'Chercher'),
                          onPressed: () => _submitYouTubeSearch(isAr),
                        ),
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  filled: true,
                  fillColor: isDark ? _colDarkSurface : _colCream,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: BorderSide(color: _border(isDark)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: BorderSide(color: _border(isDark)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton.icon(
              onPressed: () => _addYtVideoDialog(isAr),
              icon: const Icon(Icons.add, size: 18),
              label: Text(isAr ? 'زيد فيديو' : 'Ajouter'),
              style: FilledButton.styleFrom(
                backgroundColor: _colLime,
                foregroundColor: _colInk,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert, color: _text(isDark)),
              tooltip: isAr ? 'خيارات القائمة' : 'Options de la liste',
              onSelected: (choice) {
                if (choice == 'restore') _restoreYtDefaultsDialog(isAr);
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'restore',
                  child: Row(children: [
                    const Icon(Icons.restart_alt, size: 19),
                    const SizedBox(width: 10),
                    Text(isAr
                        ? 'رجّع القائمة الأصلية'
                        : "Restaurer la liste d'origine"),
                  ]),
                ),
              ],
            ),
          ],
        ),
        if (isLinuxDesktop &&
            (pastedId != null ||
                state.ytDlpDownloading ||
                state.ytDlpAvailable == false)) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isDark ? _colDarkSurface : _colCream,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: _border(isDark)),
            ),
            child: state.ytDlpAvailable == false
                ? Row(
                    children: [
                      const Icon(Icons.warning_amber_outlined,
                          color: Color(0xFFFF0000), size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isAr
                              ? 'yt-dlp موش موجود، يلزم للتشغيل والتنزيل من YouTube. على Linux ركّبو بـ sudo dnf install yt-dlp، وعلى Windows عاود ركّب Mon Campus.'
                              : "yt-dlp est introuvable, il faut pour lire et télécharger depuis YouTube. Linux : sudo dnf install yt-dlp ; Windows : réinstalle Mon Campus.",
                          style: TextStyle(
                              color: _text(isDark), fontSize: 13, height: 1.35),
                        ),
                      ),
                    ],
                  )
                : state.ytDlpDownloading
                    ? Row(
                        children: [
                          const Icon(Icons.downloading,
                              color: Color(0xFFFF0000), size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  state.ytDlpDownloadTitle ??
                                      (isAr
                                          ? 'قاعد ينزّل…'
                                          : 'Téléchargement…'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: _text(isDark),
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13),
                                ),
                                const SizedBox(height: 6),
                                LinearProgressIndicator(
                                  value: state.ytDlpProgress,
                                  color: const Color(0xFFFF0000),
                                  backgroundColor:
                                      _colMuted.withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(6),
                                  minHeight: 6,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text('${((state.ytDlpProgress ?? 0) * 100).round()}%',
                              style: TextStyle(
                                  color: _text(isDark),
                                  fontWeight: FontWeight.bold)),
                          IconButton(
                            icon: Icon(Icons.close, color: _colPink),
                            tooltip: isAr ? 'وقّف' : 'Annuler',
                            onPressed: () => ref
                                .read(pomodoroProvider.notifier)
                                .cancelYouTubeDownload(),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          const Icon(Icons.link,
                              color: Color(0xFFFF0000), size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              isAr
                                  ? 'رابط YouTube: اسمعو مباشرة ولا نزّل الصوت لقائمتك المحلية.'
                                  : 'Lien YouTube : écoute-le directement ou télécharge son audio dans ta musique locale.',
                              style: TextStyle(
                                  color: _text(isDark),
                                  fontSize: 13,
                                  height: 1.35),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton.icon(
                            onPressed: () => _submitYouTubeSearch(isAr),
                            icon: const Icon(Icons.play_arrow, size: 18),
                            label: Text(isAr ? 'اسمع' : 'Écouter'),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFFF0000),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () => ref
                                .read(pomodoroProvider.notifier)
                                .downloadYouTubeAudio(_ytSearch, mp3: false),
                            icon: const Icon(Icons.download, size: 18),
                            label: const Text('Télécharger M4A'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _colTeal,
                              side: BorderSide(color: _colTeal),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => ref
                                .read(pomodoroProvider.notifier)
                                .downloadYouTubeAudio(_ytSearch, mp3: true),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _colTeal,
                              side: BorderSide(color: _colTeal),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                            child: const Text('MP3'),
                          ),
                        ],
                      ),
          ),
        ],
        const SizedBox(height: 6),
        _desktopTableHeader(isAr, isDark, columns: [
          (isAr ? 'العنوان' : 'Titre', 6, null),
          (isAr ? 'القناة' : 'Chaîne', 3, null),
        ]),
        Expanded(
          child: _ytShowResults
              ? _ytResultsView(isAr, isDark)
              : videos.isEmpty
                  ? Center(
                      child: Text(
                        isAr
                            ? 'قائمتك فارغة. زيد فيديو برابط YouTube.'
                            : 'Ta liste est vide. Ajoute une vidéo avec son lien YouTube.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _colMuted, height: 1.45),
                      ),
                    )
                  : searching
                      ? ListView.builder(
                          itemCount: videos.length,
                          itemBuilder: (context, index) => ytTableRow(
                              videos[index], index,
                              draggable: false),
                        )
                      : ReorderableListView.builder(
                          buildDefaultDragHandles: false,
                          itemCount: videos.length,
                          onReorderItem: (oldIndex, newIndex) => _saveYtVideos(
                              reorderYtVideos(_ytVideos, oldIndex, newIndex)),
                          itemBuilder: (context, index) =>
                              ytTableRow(videos[index], index, draggable: true),
                        ),
        ),
        Text(
          isAr
              ? 'الصوت يخدم في الخلفية، يلزم connexion ديما. اسحب ≡ باش تبدّل ترتيب قائمتك.'
              : 'Audio en arrière-plan, connexion requise. Glisse ≡ pour réordonner ta liste.',
          style: TextStyle(color: _colMuted, fontSize: 12.5),
        ),
      ],
    );
  }

  Widget _desktopAmbiance(bool isAr, bool isDark, PomodoroState state) {
    final notifier = ref.read(pomodoroProvider.notifier);
    final sounds = <(String, IconData, String, String, Color)>[
      ('rain', Icons.umbrella_outlined, 'مطر', 'Pluie', _colBlueSoft),
      (
        'library',
        Icons.local_library_outlined,
        'مكتبة',
        'Bibliothèque',
        _colYellowSoft
      ),
      ('sea', Icons.waves_outlined, 'بحر', 'Mer', _colLimeSoft),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isAr
              ? 'أصوات هادية تتعاود، تنجم تخليهم يخدمو مع الـ timer.'
              : 'Des sons calmes en boucle, à laisser tourner avec le timer.',
          style: TextStyle(color: _colMuted, height: 1.45),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (kind, icon, labelAr, labelFr, bg) in sounds) ...[
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => notifier.toggleAmbient(kind),
                    child: Container(
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: state.ambientKind == kind
                                ? _colTeal
                                : _border(isDark),
                            width: state.ambientKind == kind ? 2 : 1),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(icon, color: _colInk, size: 54),
                          const SizedBox(height: 14),
                          Text(isAr ? labelAr : labelFr,
                              style: TextStyle(
                                  color: _colInk,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 19)),
                          const SizedBox(height: 12),
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: state.ambientKind == kind &&
                                      state.ambientPlaying
                                  ? _colLime
                                  : Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              state.ambientKind == kind && state.ambientPlaying
                                  ? Icons.pause
                                  : Icons.play_arrow,
                              color: _colInk,
                              size: 26,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (kind != 'sea') const SizedBox(width: 14),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Icon(Icons.volume_down_outlined, color: _colMuted),
            Expanded(
              child: Slider(
                value: state.ambientVolume,
                activeColor: _colTeal,
                onChanged: notifier.setAmbientVolume,
              ),
            ),
            Icon(Icons.volume_up_outlined, color: _colMuted),
          ],
        ),
      ],
    );
  }
}
