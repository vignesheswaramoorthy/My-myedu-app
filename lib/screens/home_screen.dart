// Home: bottom navigation between Marks, Schedule and Profile.
import 'package:flutter/material.dart';
import '../api/myedu_api.dart';
import '../models.dart';
import '../storage.dart';
import 'marks_screen.dart';
import 'schedule_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onLoggedOut;
  const HomeScreen({super.key, required this.onLoggedOut});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  Future<void> _logout() async {
    await MyEduApi().logout();
    widget.onLoggedOut();
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const MarksScreen(),
      const ScheduleScreen(),
      ProfileTab(onLogout: _logout),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('My MyEdu'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Log out',
            onPressed: _logout,
          ),
        ],
      ),
      body: pages[_tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.grade), label: 'Marks'),
          NavigationDestination(icon: Icon(Icons.calendar_month), label: 'Schedule'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

class ProfileTab extends StatefulWidget {
  final VoidCallback onLogout;
  const ProfileTab({super.key, required this.onLogout});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  final _api = MyEduApi();
  StudentProfile? _profile;
  String? _username;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final username = await SecureStore.readUsername();
    final profile = await _api.getProfile();
    if (!mounted) return;
    setState(() {
      _username = username;
      _profile = profile;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final p = _profile;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(p?.fullName.isNotEmpty == true ? p!.fullName : (_username ?? 'Student')),
            subtitle: Text(
              [
                if (p != null && p.group.isNotEmpty) 'Group: ${p.group}',
                if (p != null && p.course.isNotEmpty) p.course,
                if (p != null && p.faculty.isNotEmpty) p.faculty,
              ].join('\n'),
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Logged in as:',
          style: TextStyle(color: Colors.grey),
        ),
        Text(_username ?? '', style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: widget.onLogout,
          icon: const Icon(Icons.logout),
          label: const Text('Log out'),
        ),
        const SizedBox(height: 16),
        const Text(
          'Your login is stored only on this phone, in secure storage.',
          style: TextStyle(color: Colors.grey, fontSize: 12),
        ),
      ],
    );
  }
}
