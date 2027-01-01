import 'package:flutter/material.dart';

import 'account/account_screen.dart';
import 'api/cache.dart';
import 'api/geocaching_client.dart';
import 'map/map_focus.dart';
import 'map/map_reference.dart';
import 'map/map_screen.dart';
import 'map/map_view_store.dart';
import 'search/place_search.dart';
import 'search/search_history_store.dart';
import 'search/search_screen.dart';

/// The app after login: search, map and account in one bottom bar.
///
/// The map stays mounted in an [IndexedStack], so switching tabs never loses
/// its position or pins. The other tabs are built the first time they open.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.client,
    required this.onSessionExpired,
    required this.onLogout,
    this.positionStream,
    this.mapLayer,
    this.initialView,
    this.viewStore,
    this.placeSearch,
    this.searchHistoryStore,
    this.themeMode = ThemeMode.system,
    required this.onThemeModeChanged,
  });

  final GeocachingClient client;
  final VoidCallback onSessionExpired;
  final VoidCallback onLogout;
  final PositionStream? positionStream;
  final Widget? mapLayer;
  final MapView? initialView;
  final MapViewStore? viewStore;
  final PlaceSearch? placeSearch;
  final SearchHistoryStore? searchHistoryStore;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _mapTab = 1;
  static const _accountTab = 2;

  int _tab = _mapTab;
  final _visited = {_mapTab};
  final _reference = MapReference();
  final _account = GlobalKey<AccountScreenState>();
  late final MapFocusController _focus;

  @override
  void initState() {
    super.initState();
    _focus = MapFocusController();
    final view = widget.initialView;
    if (view != null) {
      _reference.centre = (lat: view.lat, lon: view.lon);
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _selectTab(int index) {
    if (index == _tab) {
      if (index == _accountTab) _account.currentState?.closeList();
      return;
    }
    // A popup left open on the hidden map would block Android back.
    if (_tab == _mapTab) _focus.close();
    setState(() {
      _tab = index;
      _visited.add(index);
    });
  }

  void _showOnMap(Cache cache) => _openMap(() => _focus.show(cache));

  void _showPlaceOnMap(Place place) =>
      _openMap(() => _focus.showPlace(lat: place.lat, lon: place.lon));

  void _showCoordinateOnMap({required double lat, required double lon}) =>
      _openMap(() => _focus.showCoordinate(lat: lat, lon: lon));

  void _openMap(VoidCallback focus) {
    setState(() {
      _tab = _mapTab;
      _visited.add(_mapTab);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) focus();
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Back on another tab returns to the map; on the map itself the map
      // screen closes an open card first.
      canPop: _tab == _mapTab,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // An open account list closes first; the hub then goes to the map.
        if (_tab == _accountTab &&
            (_account.currentState?.closeList() ?? false)) {
          return;
        }
        _selectTab(_mapTab);
      },
      child: Scaffold(
        body: IndexedStack(
          index: _tab,
          children: [
            _visited.contains(0)
                ? SearchScreen(
                    client: widget.client,
                    mapReference: _reference,
                    onShowOnMap: _showOnMap,
                    onShowPlace: _showPlaceOnMap,
                    onShowCoordinate: _showCoordinateOnMap,
                    onSessionExpired: widget.onSessionExpired,
                    placeSearch: widget.placeSearch,
                    historyStore: widget.searchHistoryStore,
                  )
                : const SizedBox.shrink(),
            MapScreen(
              client: widget.client,
              onSessionExpired: widget.onSessionExpired,
              positionStream: widget.positionStream,
              visible: _tab == _mapTab,
              mapLayer: widget.mapLayer,
              initialView: widget.initialView,
              viewStore: widget.viewStore,
              mapReference: _reference,
              focus: _focus,
            ),
            _visited.contains(_accountTab)
                ? AccountScreen(
                    key: _account,
                    client: widget.client,
                    mapReference: _reference,
                    onShowOnMap: _showOnMap,
                    onSessionExpired: widget.onSessionExpired,
                    onLogout: widget.onLogout,
                    themeMode: widget.themeMode,
                    onThemeModeChanged: widget.onThemeModeChanged,
                  )
                : const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          height: 72,
          selectedIndex: _tab,
          onDestinationSelected: _selectTab,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
            NavigationDestination(
              icon: Icon(Icons.map_outlined),
              selectedIcon: Icon(Icons.map),
              label: 'Map',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Account',
            ),
          ],
        ),
      ),
    );
  }
}
