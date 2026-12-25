import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:app/core/theme/app_colors.dart';
import 'package:app/data/datasources/api_remote_datasource.dart';
import 'package:app/models/road_condition_model.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:async';

class HazardReportSheet extends StatefulWidget {
  final double? initialLat;
  final double? initialLng;
  final ApiRemoteDataSource? apiDataSource;

  const HazardReportSheet({
    Key? key,
    this.initialLat,
    this.initialLng,
    this.apiDataSource,
  }) : super(key: key);

  static Future<RoadConditionReportModel?> show(
    BuildContext context, {
    double? initialLat,
    double? initialLng,
    ApiRemoteDataSource? apiDataSource,
  }) {
    return showModalBottomSheet<RoadConditionReportModel>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: HazardReportSheet(
          initialLat: initialLat,
          initialLng: initialLng,
          apiDataSource: apiDataSource,
        ),
      ),
    );
  }

  @override
  State<HazardReportSheet> createState() => _HazardReportSheetState();
}

class _HazardReportSheetState extends State<HazardReportSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _latController;
  late final TextEditingController _lngController;
  late final TextEditingController _descController;
  late final ApiRemoteDataSource _api;

  final TextEditingController _locationController = TextEditingController();

Timer? _locationSearchTimer;
List<Map<String, dynamic>> _locationResults = [];
bool _isSearchingLocation = false;
String? _selectedLocationName;

  String _selectedHazard = 'POTHOLE';
  final String _selectedSeverity = 'MEDIUM';
  bool _isLocating = false;
  bool _isSubmitting = false;
  String? _errorMessage;
  RoadConditionReportModel? _submittedReport;

  // Selected photo representation (in bytes)
  Uint8List? _photoBytes;
  String? _photoName;
  final ImagePicker _imagePicker = ImagePicker();

  Future<void> _pickPhoto(ImageSource source) async {
  try {
    final XFile? image = await _imagePicker.pickImage(
      source: source,
      imageQuality: 75,
      maxWidth: 1600,
    );

    if (image == null) return;

    final bytes = await image.readAsBytes();

    if (!mounted) return;

    setState(() {
      _photoBytes = bytes;
      _photoName = image.name;
      _errorMessage = null;
    });
  } catch (e) {
    if (!mounted) return;
    setState(() {
      _errorMessage = 'Unable to select photo: $e';
    });
  }
}

  static const Map<String, String> _hazardTypes = {
    'POTHOLE': 'Pothole',
    'WATERLOGGING': 'Waterlogging / Flooding',
    'UNEVEN_SURFACE': 'Uneven Surface / Rutting',
    'CONSTRUCTION_DIVERSION': 'Construction Diversion',
    'SHARP_BEND': 'Dangerous Sharp Curve',
    'LANDSLIDE_DEBRIS': 'Landslide Debris / Rockfall',
    'ACCIDENT_OBSTRUCTION': 'Accident Obstruction',
    'ACCIDENT_PRONE_AREA': 'Accident-Prone Area',
    'OTHER': 'Other Hazard',
  };

  @override
  void initState() {
    super.initState();
    _latController = TextEditingController(
      text: widget.initialLat != null ? widget.initialLat!.toStringAsFixed(6) : '',
    );
    _lngController = TextEditingController(
      text: widget.initialLng != null ? widget.initialLng!.toStringAsFixed(6) : '',
    );
    _descController = TextEditingController();
    _api = widget.apiDataSource ?? ApiRemoteDataSource();
  }

  @override
  void dispose() {
    _latController.dispose();
    _lngController.dispose();
    _descController.dispose();
    _locationController.dispose();
    _locationSearchTimer?.cancel();
    super.dispose();
  }


Future<void> _searchLocations(String query) async {
  _locationSearchTimer?.cancel();

  // Clear previously selected coordinates when the search changes.
  _latController.clear();
  _lngController.clear();

  setState(() {
    _selectedLocationName = null;
    _locationResults = [];
  });

  if (query.trim().length < 2) return;

  _locationSearchTimer = Timer(const Duration(milliseconds: 500), () async {
    if (!mounted) return;

    setState(() => _isSearchingLocation = true);

    try {
      final results = await _api.searchLocations(query.trim());

      if (!mounted) return;

      setState(() {
        _locationResults = results;
        _isSearchingLocation = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _locationResults = [];
        _isSearchingLocation = false;
      });
    }
  });
}

void _selectLocation(Map<String, dynamic> location) {
  setState(() {
    _locationController.text = location['display_name'] ?? '';

    _latController.text =
        (location['latitude'] as num).toStringAsFixed(6);

    _lngController.text =
        (location['longitude'] as num).toStringAsFixed(6);

    _selectedLocationName = location['display_name'];
    _locationResults = [];
  });
}

 Future<void> _fetchCurrentLocation() async {
  setState(() {
    _isLocating = true;
    _errorMessage = null;
  });

  try {
    bool serviceEnabled =
        await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      throw Exception('Location services are disabled.');
    }

    LocationPermission permission =
        await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw Exception('Location permission is not available.');
    }

    final pos = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
      timeLimit: const Duration(seconds: 15),
    );

    final address = await _api.reverseGeocode(
      latitude: pos.latitude,
      longitude: pos.longitude,
    );

    if (!mounted) return;

    final locationName =
        address ?? '${pos.latitude}, ${pos.longitude}';

    setState(() {
      _latController.text = pos.latitude.toStringAsFixed(6);
      _lngController.text = pos.longitude.toStringAsFixed(6);

      _locationController.text = locationName;
      _selectedLocationName = locationName;
      _locationResults = [];
    });
  } catch (e) {
    if (mounted) {
      setState(() {
        _errorMessage =
            e.toString().replaceFirst('Exception: ', '');
      });
    }
  } finally {
    if (mounted) {
      setState(() => _isLocating = false);
    }
  }
}

  Future<void> _submit() async {
    if (_latController.text.isEmpty || _lngController.text.isEmpty) {
  setState(() {
    _errorMessage = 'Please select a location or use GPS.';
  });
  return;
}
    if (!_formKey.currentState!.validate()) return;

    final lat = double.tryParse(_latController.text.trim());
    final lng = double.tryParse(_lngController.text.trim());

    if (lat == null || lng == null) {
      setState(() => _errorMessage = 'Please provide valid numerical coordinates.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final report = await _api.submitRoadHazard(
        latitude: lat,
        longitude: lng,
        hazardType: _selectedHazard,
        severity: _selectedSeverity,
        description: _descController.text.trim(),
        locationName: _selectedLocationName,
        photoBytes: _photoBytes,
        photoFilename: _photoName,
      );

      if (mounted) {
        setState(() {
          _submittedReport = report;
          _isSubmitting = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = e.toString().replaceFirst('ApiException: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_submittedReport != null) {
      return _buildSuccessView();
    }

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Row(
                      children: [
                        Icon(Icons.report_problem_rounded, color: AppColors.riskHigh, size: 24),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Report Road Hazard',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Trust & Safety Transparency Notice
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.primary.withOpacity(0.2)),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded, color: AppColors.primary, size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'COMMUNITY REPORT NOTICE: Community submissions are unverified user evidence. Your report will be submitted with status PENDING and will not be displayed as an active safety hazard until verified by an authorized reviewer.',
                        style: TextStyle(fontSize: 11, color: AppColors.textPrimary, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Error banner if any
              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.riskHigh.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.riskHigh.withOpacity(0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline_rounded, color: AppColors.riskHigh, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(fontSize: 12, color: AppColors.riskHigh),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Hazard Category Dropdown
              const Text(
                'Hazard Type *',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                value: _selectedHazard,
                isExpanded: true,
                decoration: InputDecoration(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                items: _hazardTypes.entries.map((entry) {
                  return DropdownMenuItem(
                    value: entry.key,
                    child: Text(entry.value, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedHazard = val);
                },
              ),
              const SizedBox(height: 14),

              // Coordinates Input
              // Location Search
const Text(
  'Select Hazard Location *',
  style: TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  ),
),
const SizedBox(height: 6),

TextFormField(
  controller: _locationController,
  onChanged: _searchLocations,
  decoration: InputDecoration(
    hintText: 'Search road, city, area or landmark...',
    prefixIcon: const Icon(Icons.search),
    suffixIcon: _isSearchingLocation
        ? const Padding(
            padding: EdgeInsets.all(12),
            child: SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        : IconButton(
            icon: const Icon(Icons.my_location_rounded),
            tooltip: 'Use Current Location',
            onPressed: _isLocating ? null : _fetchCurrentLocation,
          ),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
    ),
  ),
),

if (_locationResults.isNotEmpty) ...[
  const SizedBox(height: 6),
  Container(
    constraints: const BoxConstraints(maxHeight: 200),
    decoration: BoxDecoration(
      border: Border.all(color: Colors.grey.shade300),
      borderRadius: BorderRadius.circular(8),
    ),
    child: ListView.builder(
      shrinkWrap: true,
      itemCount: _locationResults.length,
      itemBuilder: (context, index) {
        final location = _locationResults[index];

        return ListTile(
          dense: true,
          leading: const Icon(
            Icons.location_on_outlined,
            color: AppColors.primary,
          ),
          title: Text(
            location['display_name'] ?? '',
            style: const TextStyle(fontSize: 12),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => _selectLocation(location),
        );
      },
    ),
  ),
],

if (_selectedLocationName != null) ...[
  const SizedBox(height: 8),
  Row(
    children: [
      const Icon(Icons.check_circle, color: Colors.green, size: 16),
      const SizedBox(width: 6),
      const Expanded(
        child: Text(
          'Location selected successfully',
          style: TextStyle(color: Colors.green, fontSize: 12),
        ),
      ),
    ],
  ),
],

// Photo Upload Section
const Text(
  'Add Photo (Optional)',
  style: TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  ),
),
const SizedBox(height: 8),

Row(
  children: [
    Expanded(
      child: OutlinedButton.icon(
        onPressed: () => _pickPhoto(ImageSource.camera),
        icon: const Icon(Icons.camera_alt),
        label: const Text('Take Photo'),
      ),
    ),
    const SizedBox(width: 10),
    Expanded(
      child: OutlinedButton.icon(
        onPressed: () => _pickPhoto(ImageSource.gallery),
        icon: const Icon(Icons.photo_library),
        label: const Text('Gallery'),
      ),
    ),
  ],
),

if (_photoBytes != null) ...[
  const SizedBox(height: 12),
  ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: Image.memory(
      _photoBytes!,
      height: 160,
      width: double.infinity,
      fit: BoxFit.cover,
    ),
  ),
  TextButton.icon(
    onPressed: () {
      setState(() {
        _photoBytes = null;
        _photoName = null;
      });
    },
    icon: const Icon(Icons.delete_outline, color: Colors.red),
    label: const Text('Remove Photo'),
  ),
],

const SizedBox(height: 14),

              // Description
              const Text(
                'Description (Optional)',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 6),
              TextFormField(
                key: const Key('hazard_desc_field'),
                controller: _descController,
                maxLength: 500,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: 'Describe the hazard, carriageway lane, and road landmarks...',
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                validator: (val) {
  if (val != null &&
      val.trim().isNotEmpty &&
      val.trim().length < 5) {
    return 'Description must be at least 5 characters';
  }
  return null;
},
              ),
              const SizedBox(height: 14),

              // Submit Button
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  key: const Key('hazard_submit_button'),
                  onPressed: _isSubmitting ? null : _submit,
                  icon: _isSubmitting
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.send_rounded, size: 18),
                  label: Text(_isSubmitting ? 'Submitting Report...' : 'Submit Hazard Report'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSuccessView() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_circle_rounded, color: Colors.green, size: 54),
          const SizedBox(height: 14),
          const Text(
            'Hazard Report Submitted',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.riskMedium.withOpacity(0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              'STATUS: PENDING VERIFICATION',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.riskMedium),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Your observation of ${_hazardTypes[_submittedReport!.hazardType] ?? _submittedReport!.hazardType} has been recorded (ID: ${_submittedReport!.id.substring(0, 8)}...). It will be inspected by an authorized reviewer before inclusion on safety maps.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(context, _submittedReport),
              child: const Text('Close'),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
