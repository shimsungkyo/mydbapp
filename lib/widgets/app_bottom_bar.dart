import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/connection_provider.dart';
import '../screens/dashboard_screen.dart';
import '../screens/sql_execution_screen.dart';
import 'ad_banner_bar.dart';
import 'exit_dialog.dart';

enum AppNavItem { connections, tables, sql, exit }

/// Bottom area with banner ad + navigation bar:
/// ConnectionList, TableList, SQL, Exit.
class AppBottomBar extends StatelessWidget {
  final AppNavItem current;

  const AppBottomBar({super.key, required this.current});

  int get _selectedIndex {
    switch (current) {
      case AppNavItem.connections:
        return 0;
      case AppNavItem.tables:
        return 1;
      case AppNavItem.sql:
        return 2;
      case AppNavItem.exit:
        return 3;
    }
  }

  static bool _isDashboardRoute(Route<dynamic> route) =>
      route.settings.name == DashboardScreen.routeName || route.isFirst;

  Future<void> _onSelected(BuildContext context, int index) async {
    final item = AppNavItem.values[index];
    if (item == current && item != AppNavItem.exit) return;

    final connectionProvider = Provider.of<ConnectionProvider>(
      context,
      listen: false,
    );

    switch (item) {
      case AppNavItem.connections:
        if (!connectionProvider.isConnected) {
          Navigator.of(context).popUntil((route) => route.isFirst);
          return;
        }
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Connection List'),
            content: const Text(
              'Disconnect from the current database and go to ConnectionList?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Disconnect'),
              ),
            ],
          ),
        );
        if (ok != true || !context.mounted) return;
        final navigator = Navigator.of(context);
        await connectionProvider.disconnect();
        navigator.popUntil((route) => route.isFirst);
        break;

      case AppNavItem.tables:
        if (!connectionProvider.isConnected) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please connect to a database first.'),
            ),
          );
          return;
        }
        Navigator.of(context).popUntil(_isDashboardRoute);
        break;

      case AppNavItem.sql:
        if (!connectionProvider.isConnected) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please connect to a database first.'),
            ),
          );
          return;
        }
        final navigator = Navigator.of(context);
        navigator.popUntil(_isDashboardRoute);
        navigator.push(
          MaterialPageRoute(
            settings: const RouteSettings(name: SqlExecutionScreen.routeName),
            builder: (_) => const SqlExecutionScreen(),
          ),
        );
        break;

      case AppNavItem.exit:
        final shouldExit = await ExitDialog.show(context);
        if (!shouldExit || !context.mounted) return;
        if (connectionProvider.isConnected) {
          try {
            await connectionProvider.disconnect();
          } catch (_) {}
        }
        SystemNavigator.pop();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const AdBannerBar(useSafeArea: false),
        NavigationBarTheme(
          data: NavigationBarThemeData(
            labelTextStyle: WidgetStateProperty.all(
              const TextStyle(fontSize: 11),
            ),
          ),
          child: NavigationBar(
            height: 60,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            selectedIndex: _selectedIndex,
            onDestinationSelected: (index) => _onSelected(context, index),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.storage_outlined, size: 20),
                selectedIcon: Icon(Icons.storage, size: 20),
                label: 'ConnectionList',
              ),
              NavigationDestination(
                icon: Icon(Icons.table_chart_outlined, size: 20),
                selectedIcon: Icon(Icons.table_chart, size: 20),
                label: 'TableList',
              ),
              NavigationDestination(
                icon: Icon(Icons.terminal_outlined, size: 20),
                selectedIcon: Icon(Icons.terminal, size: 20),
                label: 'SQL',
              ),
              NavigationDestination(
                icon: Icon(Icons.exit_to_app, size: 20),
                label: 'Exit',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
