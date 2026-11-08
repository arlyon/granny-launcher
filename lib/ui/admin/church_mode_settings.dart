import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/church_place.dart';
import '../../services/church_mode_service.dart';

/// The switch and the rest of the row deliberately have separate tap targets.
class ChurchModeSettings extends StatefulWidget {
  final ChurchModeService? service;
  const ChurchModeSettings({super.key, this.service});

  @override
  State<ChurchModeSettings> createState() => _ChurchModeSettingsState();
}

class _ChurchModeSettingsState extends State<ChurchModeSettings>
    with WidgetsBindingObserver {
  late final service = widget.service ?? ChurchModeService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(service.initialize());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(service.retry());
  }

  void _open() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFF111111),
      builder: (_) => _ChurchPlacesSheet(service: service),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: service,
    builder: (context, _) => Material(
      color: const Color(0xFF1A1A1A),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: _open,
        leading: const Icon(
          Icons.church_outlined,
          color: Color(0xFFFFFF00),
          size: 32,
        ),
        title: const Text('Church mode', style: TextStyle(fontSize: 18)),
        subtitle: Text(
          service.summary,
          style: TextStyle(
            fontSize: 13,
            color: service.error == null
                ? Colors.white54
                : const Color(0xFFFF7777),
          ),
        ),
        trailing: Semantics(
          label: 'Enable church mode',
          child: Switch(
            key: const Key('church-mode-toggle'),
            value: service.enabled,
            onChanged: service.busy
                ? null
                : (value) => unawaited(service.setEnabled(value)),
          ),
        ),
      ),
    ),
  );
}

class _ChurchPlacesSheet extends StatelessWidget {
  final ChurchModeService service;
  const _ChurchPlacesSheet({required this.service});

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: 0.85,
    child: ListenableBuilder(
      listenable: service,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Text(
            'Church mode',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'Do Not Disturb turns on at any of these places and turns off '
            'after leaving all of them. Changes apply automatically.',
            style: TextStyle(fontSize: 16, color: Colors.white70),
          ),
          const SizedBox(height: 8),
          const Text(
            'Your Android DND settings control allowed callers, alarms and '
            'other exceptions. Location events can take a few minutes.',
            style: TextStyle(fontSize: 14, color: Colors.white54),
          ),
          TextButton.icon(
            onPressed: service.openDndSettings,
            icon: const Icon(Icons.settings_outlined, size: 20),
            label: const Text('Android Do Not Disturb settings'),
          ),
          if (!service.locationGranted || !service.backgroundGranted)
            TextButton.icon(
              onPressed: service.openAppSettings,
              icon: const Icon(Icons.location_on_outlined, size: 20),
              label: const Text('Location access: precise, all the time'),
            ),
          if (service.error != null) ...[
            Text(
              service.error!,
              style: const TextStyle(color: Color(0xFFFF7777), fontSize: 14),
            ),
            TextButton(
              onPressed: service.busy ? null : service.retry,
              child: const Text('Retry monitoring'),
            ),
          ],
          if (service.busy) const LinearProgressIndicator(),
          const SizedBox(height: 16),
          if (service.places.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'No places yet. Add a centre point and a radius.',
                style: TextStyle(fontSize: 16),
              ),
            ),
          for (final place in service.places)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(place.name, style: const TextStyle(fontSize: 18)),
              subtitle: Text(
                '${place.radius.round()} m radius · '
                '${place.latitude.toStringAsFixed(5)}, '
                '${place.longitude.toStringAsFixed(5)}',
                style: const TextStyle(fontSize: 13, color: Colors.white54),
              ),
              trailing: const Icon(Icons.chevron_right, size: 24),
              onTap: () => _edit(context, place),
            ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: service.places.length >= 20
                ? null
                : () => _edit(context, null),
            icon: const Icon(Icons.add_location_alt_outlined, size: 24),
            label: const Text('Add place'),
          ),
        ],
      ),
    ),
  );

  void _edit(BuildContext context, ChurchPlace? place) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFF111111),
      builder: (_) => ChurchPlaceEditor(service: service, place: place),
    );
  }
}

/// Every valid edit is auto-applied. Incomplete/invalid coordinate text is a
/// draft only and never replaces the last valid saved boundary.
class ChurchPlaceEditor extends StatefulWidget {
  final ChurchModeService service;
  final ChurchPlace? place;
  const ChurchPlaceEditor({super.key, required this.service, this.place});

  @override
  State<ChurchPlaceEditor> createState() => _ChurchPlaceEditorState();
}

class _ChurchPlaceEditorState extends State<ChurchPlaceEditor> {
  late final _name = TextEditingController(
    text: widget.place?.name ?? 'Church',
  );
  late final _latitude = TextEditingController(
    text: widget.place?.latitude.toString() ?? '',
  );
  late final _longitude = TextEditingController(
    text: widget.place?.longitude.toString() ?? '',
  );
  late double _radius = widget.place?.radius ?? 500;
  ChurchPlace? _place;
  Timer? _debounce;
  bool _locating = false;
  bool _deleted = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _place = widget.place;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    final candidate = _deleted ? null : _candidate();
    if (candidate != null &&
        (candidate.geofenceId != _place?.geofenceId ||
            candidate.name != _place?.name)) {
      // Notify after the widget tree is unlocked, but capture text before disposing it.
      scheduleMicrotask(() => unawaited(widget.service.putPlace(candidate)));
    }
    _name.dispose();
    _latitude.dispose();
    _longitude.dispose();
    super.dispose();
  }

  ChurchPlace? _candidate() {
    final lat = double.tryParse(_latitude.text);
    final lon = double.tryParse(_longitude.text);
    if (lat == null ||
        lon == null ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat < -90 ||
        lat > 90 ||
        lon < -180 ||
        lon > 180 ||
        _name.text.trim().isEmpty) {
      return null;
    }
    return _place?.copyWith(
          name: _name.text,
          latitude: lat,
          longitude: lon,
          radius: _radius,
        ) ??
        ChurchPlace(
          name: _name.text,
          latitude: lat,
          longitude: lon,
          radius: _radius,
        );
  }

  void _changed() {
    _debounce?.cancel();
    setState(
      () => _error = _candidate() == null
          ? 'Enter a name, latitude (−90 to 90) and longitude (−180 to 180). '
                'The last valid location is kept until then.'
          : null,
    );
    _debounce = Timer(const Duration(milliseconds: 400), _apply);
  }

  void _apply() {
    if (_deleted) return;
    final candidate = _candidate();
    if (candidate == null) return;
    if (candidate.geofenceId == _place?.geofenceId &&
        candidate.name == _place?.name) {
      return;
    }
    setState(() => _place = candidate);
    unawaited(widget.service.putPlace(candidate));
  }

  Future<void> _useCurrentLocation() async {
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      final position = await widget.service.currentLocation();
      if (!mounted) return;
      _latitude.text = position.latitude.toString();
      _longitude.text = position.longitude.toString();
      _changed();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.place == null ? 'Add place' : 'Edit place',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Name'),
            onChanged: (_) => _changed(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _latitude,
            decoration: const InputDecoration(labelText: 'Latitude'),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            onChanged: (_) => _changed(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _longitude,
            decoration: const InputDecoration(labelText: 'Longitude'),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            onChanged: (_) => _changed(),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: _locating ? null : _useCurrentLocation,
            icon: const Icon(Icons.my_location, size: 24),
            label: Text(
              _locating ? 'Finding location…' : 'Use current location',
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Radius: ${_radius.round()} m',
            style: const TextStyle(fontSize: 18),
          ),
          Slider(
            value: _radius,
            min: 150,
            max: 5000,
            divisions: 97,
            label: '${_radius.round()} m',
            onChanged: (value) {
              _radius = value;
              _changed();
            },
          ),
          const Text(
            'A generous radius is more reliable than building-level precision.',
            style: TextStyle(fontSize: 14, color: Colors.white54),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: const TextStyle(color: Color(0xFFFF7777), fontSize: 14),
              ),
            ),
          ListenableBuilder(
            listenable: widget.service,
            builder: (context, _) => widget.service.error == null
                ? const SizedBox.shrink()
                : Text(
                    widget.service.error!,
                    style: const TextStyle(
                      color: Color(0xFFFF7777),
                      fontSize: 14,
                    ),
                  ),
          ),
          if (_place != null) ...[
            const SizedBox(height: 20),
            TextButton.icon(
              onPressed: () {
                _deleted = true;
                _debounce?.cancel();
                unawaited(widget.service.removePlace(_place!.id));
                Navigator.of(context).pop();
              },
              icon: const Icon(Icons.delete_outline, size: 24),
              label: const Text('Remove place'),
            ),
          ],
        ],
      ),
    ),
  );
}
