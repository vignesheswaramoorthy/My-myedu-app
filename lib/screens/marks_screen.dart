// Marks tab: the Session table exactly like the MyEdu portal —
// Subject | Module 1 | Module 2 | Control | Total. Pull to refresh.
import 'package:flutter/material.dart';
import '../api/myedu_api.dart';
import '../models.dart';

class MarksScreen extends StatefulWidget {
  const MarksScreen({super.key});

  @override
  State<MarksScreen> createState() => _MarksScreenState();
}

class _MarksScreenState extends State<MarksScreen> {
  final _api = MyEduApi();
  List<SessionRow> _rows = [];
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
      final rows = await _api.getSession();
      if (!mounted) return;
      setState(() {
        _rows = rows;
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

  static String _num(num v) => v % 1 == 0 ? v.toInt().toString() : v.toString();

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
    if (_rows.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: const [
            SizedBox(height: 120),
            Center(child: Text('No marks yet.')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        scrollDirection: Axis.horizontal,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: DataTable(
            columns: const [
              DataColumn(label: Text('Subject')),
              DataColumn(label: Text('Mod 1'), numeric: true),
              DataColumn(label: Text('Mod 2'), numeric: true),
              DataColumn(label: Text('Control'), numeric: true),
              DataColumn(label: Text('Total'), numeric: true),
            ],
            rows: _rows
                .map((r) => DataRow(cells: [
                      DataCell(Text(r.subject)),
                      DataCell(Text(_num(r.module1))),
                      DataCell(Text(_num(r.module2))),
                      DataCell(Text(_num(r.control))),
                      DataCell(Text(
                        _num(r.total),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      )),
                    ]))
                .toList(),
          ),
        ),
      ),
    );
  }
}
