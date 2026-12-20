// Schedule tab: timetable grouped by day, with lesson times.
// Pull to refresh.
import 'package:flutter/material.dart';
import '../api/myedu_api.dart';
import '../models.dart';

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  final _api = MyEduApi();
  List<ScheduleDay> _days = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final days = await _api.getSchedule();
      if (!mounted) return;
      setState(() {
        _days = days;
        _loading = false;
      });
    } on MyEduApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: _load, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    if (_days.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: const [
            SizedBox(height: 120),
            Center(child: Text('No schedule found.')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        itemCount: _days.length,
        itemBuilder: (context, i) {
          final day = _days[i];
          final title = day.date.isNotEmpty
              ? '${day.day} • ${day.date}'
              : day.day;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              ...day.lessons.map((l) => Card(
                    margin:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: ListTile(
                      leading: const Icon(Icons.class_),
                      title: Text(l.subject),
                      subtitle: Text(
                        [
                          if (l.time.isNotEmpty) l.time,
                          if (l.teacher.isNotEmpty) l.teacher,
                          if (l.room.isNotEmpty) 'Room ${l.room}',
                        ].join(' • '),
                      ),
                      trailing:
                          l.kind.isNotEmpty ? Chip(label: Text(l.kind)) : null,
                    ),
                  )),
            ],
          );
        },
      ),
    );
  }
}
