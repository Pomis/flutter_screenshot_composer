// Habit Jar: a small habit tracker. Its store screenshots are built from
// these widgets in `screenshot_composer/`.
import 'package:flutter/material.dart';

void main() => runApp(HabitApp(store: HabitStore.sample()));

class Habit {
  Habit({
    required this.name,
    required this.icon,
    required this.color,
    required this.days,
    required this.goal,
  });

  final String name;
  final IconData icon;
  final Color color;
  final String goal;

  /// The last 35 days, oldest first. The last one is today.
  final List<bool> days;

  bool get doneToday => days.last;

  int get streak {
    var count = 0;
    for (final done in days.reversed) {
      if (!done) break;
      count++;
    }
    return count;
  }
}

/// What the app keeps. The real app saves it; the screenshots seed it.
class HabitStore extends ChangeNotifier {
  HabitStore(this.habits);

  factory HabitStore.sample() => HabitStore([
    Habit(
      name: 'Read 20 pages',
      icon: Icons.menu_book_rounded,
      color: const Color(0xFFFFB454),
      goal: 'Every day',
      days: _pattern('1111011111111101111111111111111111'),
    ),
    Habit(
      name: 'Walk 8,000 steps',
      icon: Icons.directions_walk_rounded,
      color: const Color(0xFF5BD6A0),
      goal: 'Every day',
      days: _pattern('1101111011111110111101111111011110'),
    ),
    Habit(
      name: 'Drink water',
      icon: Icons.water_drop_rounded,
      color: const Color(0xFF5BB8F5),
      goal: '8 glasses',
      days: _pattern('1111111111110111111111111111111111'),
    ),
    Habit(
      name: 'Stretch',
      icon: Icons.self_improvement_rounded,
      color: const Color(0xFFC58BF2),
      goal: '3 times a week',
      days: _pattern('1010100101010010101001010100101010'),
    ),
  ]);

  static List<bool> _pattern(String days) => [
    for (final day in days.padLeft(35, '0').split('')) day == '1',
  ];

  final List<Habit> habits;

  int get doneToday => habits.where((habit) => habit.doneToday).length;

  void toggleToday(Habit habit) {
    habit.days[habit.days.length - 1] = !habit.doneToday;
    notifyListeners();
  }
}

final habitTheme = ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF6E6AF0),
    brightness: Brightness.dark,
  ),
  scaffoldBackgroundColor: const Color(0xFF0F1015),
);

class HabitApp extends StatelessWidget {
  const HabitApp({super.key, required this.store});

  final HabitStore store;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Habit Jar',
    theme: habitTheme,
    home: HomeScreen(store: store),
  );
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.store});

  final HabitStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Scaffold(
      body: CustomScrollView(
        slivers: [
          const SliverAppBar.large(title: Text('Today')),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            sliver: SliverList.list(
              children: [
                SummaryCard(done: store.doneToday, total: store.habits.length),
                const SizedBox(height: 20),
                for (final habit in store.habits) ...[
                  HabitCard(
                    habit: habit,
                    onToggle: () => store.toggleToday(habit),
                    onOpen: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => HabitScreen(store: store, habit: habit),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class SummaryCard extends StatelessWidget {
  const SummaryCard({super.key, required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 64,
            child: CircularProgressIndicator(
              value: total == 0 ? 0 : done / total,
              strokeWidth: 8,
              strokeCap: StrokeCap.round,
              backgroundColor: scheme.onPrimaryContainer.withValues(
                alpha: 0.15,
              ),
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$done of $total done',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  done == total ? 'A full jar today.' : 'Keep the jar filling.',
                  style: TextStyle(
                    color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class HabitCard extends StatelessWidget {
  const HabitCard({
    super.key,
    required this.habit,
    required this.onToggle,
    required this.onOpen,
  });

  final Habit habit;
  final VoidCallback onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: const Color(0xFF1A1C24),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: habit.color.withValues(alpha: 0.18),
                child: Icon(habit.icon, color: habit.color),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(habit.name, style: text.titleMedium),
                    const SizedBox(height: 8),
                    WeekDots(days: habit.days, color: habit.color),
                  ],
                ),
              ),
              IconButton.filledTonal(
                onPressed: onToggle,
                isSelected: habit.doneToday,
                selectedIcon: const Icon(Icons.check_rounded),
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The last seven days as dots.
class WeekDots extends StatelessWidget {
  const WeekDots({super.key, required this.days, required this.color});

  final List<bool> days;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final done in days.skip(days.length - 7))
        Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(right: 6),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? color : color.withValues(alpha: 0.18),
          ),
        ),
    ],
  );
}

class HabitScreen extends StatelessWidget {
  const HabitScreen({super.key, required this.store, required this.habit});

  final HabitStore store;
  final Habit habit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text(habit.name)),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              '${habit.streak}',
              style: text.displayLarge?.copyWith(
                color: habit.color,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text('days in a row', style: text.titleMedium),
            const SizedBox(height: 28),
            Text('Last five weeks', style: text.labelLarge),
            const SizedBox(height: 12),
            DayGrid(days: habit.days, color: habit.color),
            const SizedBox(height: 28),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.flag_rounded),
              title: const Text('Goal'),
              trailing: Text(habit.goal, style: text.bodyLarge),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => store.toggleToday(habit),
              icon: Icon(
                habit.doneToday ? Icons.check_rounded : Icons.add_rounded,
              ),
              label: Text(habit.doneToday ? 'Done today' : 'Mark today'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Five weeks of days, one square each.
class DayGrid extends StatelessWidget {
  const DayGrid({super.key, required this.days, required this.color});

  final List<bool> days;
  final Color color;

  @override
  Widget build(BuildContext context) => GridView.count(
    crossAxisCount: 7,
    shrinkWrap: true,
    mainAxisSpacing: 8,
    crossAxisSpacing: 8,
    physics: const NeverScrollableScrollPhysics(),
    children: [
      for (final done in days)
        DecoratedBox(
          decoration: BoxDecoration(
            color: done ? color : color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
        ),
    ],
  );
}
