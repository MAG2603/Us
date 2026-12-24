import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../app/theme/us_colors.dart';

/// Hasil pemilihan lokasi tempat baru dari peta ala Gojek.
class SavedPlaceResult {
  final String name;
  final double latitude;
  final double longitude;
  final int radiusMeters;
  final IconData icon;

  const SavedPlaceResult({
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.radiusMeters,
    required this.icon,
  });
}

/// Dialog / Layar "Pilih Lokasi pada Peta" ala Gojek / Grab:
/// - Pengguna menggeser peta untuk mengarahkan pin bidik di tengah layar.
/// - Menentukan nama tempat dan ukuran zona notifikasi tanpa input radius teknis yang rumit.
class PlacePickerDialog extends StatefulWidget {
  final String initialName;
  final LatLng initialPosition;
  final int initialRadius;
  final IconData initialIcon;

  const PlacePickerDialog({
    super.key,
    this.initialName = '',
    this.initialPosition = const LatLng(-6.3685, 106.8245),
    this.initialRadius = 100,
    this.initialIcon = Icons.place_rounded,
  });

  static Future<SavedPlaceResult?> show(
    BuildContext context, {
    String initialName = '',
    LatLng? initialPosition,
    int initialRadius = 100,
    IconData initialIcon = Icons.place_rounded,
  }) {
    return Navigator.of(context).push<SavedPlaceResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PlacePickerDialog(
          initialName: initialName,
          initialPosition:
              initialPosition ?? const LatLng(-6.3685, 106.8245),
          initialRadius: initialRadius,
          initialIcon: initialIcon,
        ),
      ),
    );
  }

  @override
  State<PlacePickerDialog> createState() => _PlacePickerDialogState();
}

class _PlacePickerDialogState extends State<PlacePickerDialog> {
  late final MapController _mapController;
  late final TextEditingController _nameController;
  late LatLng _targetPosition;
  late int _selectedRadius;
  late IconData _selectedIcon;
  bool _isMoving = false;

  static const _quickPresets = [
    (name: 'Kost', icon: Icons.cottage_rounded),
    (name: 'Rumah', icon: Icons.home_rounded),
    (name: 'Kampus', icon: Icons.school_rounded),
    (name: 'Kantor', icon: Icons.business_rounded),
    (name: 'Kafe Favorit', icon: Icons.coffee_rounded),
    (name: 'Tempat Kencan', icon: Icons.favorite_rounded),
  ];

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _nameController = TextEditingController(text: widget.initialName);
    _targetPosition = widget.initialPosition;
    _selectedRadius = widget.initialRadius;
    _selectedIcon = widget.initialIcon;

    // Otomatis pusatkan ke lokasi GPS nyata pengguna saat dialog pertama dibuka
    Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 8),
      ),
    ).then((pos) {
      if (mounted) {
        final realPos = LatLng(pos.latitude, pos.longitude);
        setState(() => _targetPosition = realPos);
        _mapController.move(realPos, 16.5);
      }
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _mapController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // 1. KANVAS PETA INTERAKTIF
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _targetPosition,
              initialZoom: 16.0,
              onPositionChanged: (camera, hasGesture) {
                if (hasGesture) {
                  setState(() {
                    _targetPosition = camera.center;
                    _isMoving = true;
                  });
                }
              },
              onMapEvent: (event) {
                if (event is MapEventMoveEnd) {
                  setState(() {
                    _isMoving = false;
                  });
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.uscompanion.us_app',
                maxZoom: 19,
              ),
              // Lingkaran estimasi radius visual tempat yang sedang dipilih
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: _targetPosition,
                    radius: _selectedRadius.toDouble() / 2.5,
                    useRadiusInMeter: false,
                    color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                    borderColor: const Color(0xFF2563EB).withValues(alpha: 0.45),
                    borderStrokeWidth: 1.5,
                  ),
                ],
              ),
            ],
          ),

          // 2. PIN BIDIK DI TENGAH LAYAR ALA GOJEK (Center Pin)
          Center(
            child: IgnorePointer(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 42),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Tooltip lokasi mengambang
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _selectedIcon,
                            color: Colors.white,
                            size: 14,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _isMoving
                                ? 'Mengarahkan titik...'
                                : (_nameController.text.trim().isNotEmpty
                                    ? _nameController.text.trim()
                                    : 'Lepas untuk pilih lokasi ini'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    // Pin Merah / Biru utama yang terangkat saat peta digeser
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      transform: Matrix4.translationValues(
                        0,
                        _isMoving ? -10 : 0,
                        0,
                      ),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF2563EB), Color(0xFFEC4899)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF2563EB).withValues(alpha: 0.4),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Icon(
                            _selectedIcon,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                    // Bayangan titik tanah di bawah pin
                    Container(
                      width: 10,
                      height: 5,
                      margin: const EdgeInsets.only(top: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 3. HEADER ATAS (Tombol Tutup & Keterangan)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Container(
                margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.08),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_rounded),
                      color: UsColors.textPrimary,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pilih Titik Lokasi pada Peta',
                            style: TextStyle(
                              color: Color(0xFF0F172A),
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Geser peta hingga pin pas di lokasi tempat Anda',
                            style: TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 4. TOMBOL PUSATKAN LOKASI SAYA (Floating di kanan atas tepat di bawah header, bebas halangan card)
          Positioned(
            right: 18,
            top: 88,
            child: GestureDetector(
              onTap: () async {
                try {
                  final pos = await Geolocator.getCurrentPosition(
                    locationSettings: const LocationSettings(
                      accuracy: LocationAccuracy.high,
                      timeLimit: Duration(seconds: 8),
                    ),
                  );
                  final target = LatLng(pos.latitude, pos.longitude);
                  _mapController.move(target, 16.5);
                  setState(() => _targetPosition = target);
                } catch (_) {
                  _mapController.move(_targetPosition, 16.0);
                }
              },
              child: Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.15),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.my_location_rounded,
                  color: Color(0xFF2563EB),
                  size: 22,
                ),
              ),
            ),
          ),

          // 5. BOTTOM SHEET CARD ALA GOJEK UNTUK MENYIMPAN TEMPAT
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 24,
                    offset: const Offset(0, -6),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Handle Bar
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Input Nama Tempat
                    TextField(
                      controller: _nameController,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Nama Tempat',
                        hintText: 'Contoh: Rumah, Kampus, Kantor, Kafe',
                        prefixIcon: Icon(
                          _selectedIcon,
                          color: const Color(0xFF2563EB),
                          size: 22,
                        ),
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(
                            color: Color(0xFF2563EB),
                            width: 1.8,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Quick Preset Chips (Rumah, Kampus, Kantor, dll)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _quickPresets.map((preset) {
                          final isSelected =
                              _nameController.text.trim() == preset.name;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    preset.icon,
                                    size: 14,
                                    color: isSelected
                                        ? Colors.white
                                        : const Color(0xFF64748B),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(preset.name),
                                ],
                              ),
                              selected: isSelected,
                              onSelected: (_) {
                                setState(() {
                                  _nameController.text = preset.name;
                                  _selectedIcon = preset.icon;
                                  if (preset.name == 'Kost' || preset.name == 'Rumah') {
                                    _selectedRadius = 75;
                                  } else if (preset.name == 'Kampus') {
                                    _selectedRadius = 250;
                                  }
                                });
                              },
                              selectedColor: const Color(0xFF2563EB),
                              labelStyle: TextStyle(
                                color: isSelected
                                    ? Colors.white
                                    : const Color(0xFF475569),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              backgroundColor: const Color(0xFFF1F5F9),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                              side: BorderSide.none,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Koordinat & Ukuran Notifikasi
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.near_me_outlined,
                            size: 18,
                            color: Color(0xFF64748B),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Titik: ${_targetPosition.latitude.toStringAsFixed(4)}, ${_targetPosition.longitude.toStringAsFixed(4)}',
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          // Pilihan zona radius
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                if (_selectedRadius == 50) {
                                  _selectedRadius = 75;
                                } else if (_selectedRadius == 75) {
                                  _selectedRadius = 100;
                                } else if (_selectedRadius == 100) {
                                  _selectedRadius = 150;
                                } else if (_selectedRadius == 150) {
                                  _selectedRadius = 250;
                                } else {
                                  _selectedRadius = 50;
                                }
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFBFDBFE),
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                'Zona: $_selectedRadius m ▾',
                                style: const TextStyle(
                                  color: Color(0xFF2563EB),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Tombol Simpan
                    Material(
                      color: const Color(0xFF2563EB),
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          final name = _nameController.text.trim().isNotEmpty
                              ? _nameController.text.trim()
                              : 'Tempat Tersimpan';
                          Navigator.of(context).pop(
                            SavedPlaceResult(
                              name: name,
                              latitude: _targetPosition.latitude,
                              longitude: _targetPosition.longitude,
                              radiusMeters: _selectedRadius,
                              icon: _selectedIcon,
                            ),
                          );
                        },
                        child: Container(
                          height: 50,
                          alignment: Alignment.center,
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.check_circle_outline_rounded,
                                color: Colors.white,
                                size: 19,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Simpan Lokasi Ini',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
