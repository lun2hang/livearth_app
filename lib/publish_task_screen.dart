import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'date_time_picker.dart';
import 'location_picker_screen.dart';
import 'main.dart';
import 'models/task.dart';
import 'services/stripe_payment_service.dart';
import 'theme/app_theme.dart';

enum _InspectionCategory { housing, vehicle, onsite }

class _CategoryPreset {
  final String label;
  final IconData icon;
  final String titleHint;
  final List<int> pricePresets;
  final int defaultPrice;
  final List<String> checklistChips;

  const _CategoryPreset({
    required this.label,
    required this.icon,
    required this.titleHint,
    required this.pricePresets,
    required this.defaultPrice,
    required this.checklistChips,
  });
}

class PublishTaskScreen extends StatefulWidget {
  const PublishTaskScreen({super.key});

  @override
  State<PublishTaskScreen> createState() => _PublishTaskScreenState();
}

class _PublishTaskScreenState extends State<PublishTaskScreen> {
  static const double _minBudgetUsd = 25.0;
  static const List<int> _durationOptions = [30, 45, 60];

  static const Map<_InspectionCategory, _CategoryPreset> _presets = {
    _InspectionCategory.housing: _CategoryPreset(
      label: 'Apartment',
      icon: Icons.apartment_rounded,
      titleHint: 'e.g. 2BR Apt Walkthrough — Check noise & natural light',
      pricePresets: [39, 59, 79],
      defaultPrice: 59,
      checklistChips: [
        'Water pressure',
        'Street & hallway noise',
        'Natural light & mold',
        'Cell signal',
        'Neighborhood walk',
      ],
    ),
    _InspectionCategory.vehicle: _CategoryPreset(
      label: 'Used Car',
      icon: Icons.directions_car_rounded,
      titleHint: 'e.g. 2021 Honda Civic — Cold start, VIN & body check',
      pricePresets: [49, 79, 119],
      defaultPrice: 79,
      checklistChips: [
        'Cold start sound',
        'VIN & odometer',
        'Paint & body dents',
        'Underbody & tires',
        'Interior & A/C',
      ],
    ),
    _InspectionCategory.onsite: _CategoryPreset(
      label: 'On-Site',
      icon: Icons.where_to_vote_rounded,
      titleHint: 'e.g. Verify storefront, office, or local inventory',
      pricePresets: [29, 49, 69],
      defaultPrice: 49,
      checklistChips: [
        'Storefront & signage',
        'Foot traffic & safety',
        'Inventory count',
        'Exterior & parking',
      ],
    ),
  };

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();
  final TextEditingController _budgetController = TextEditingController();
  final TextEditingController _unitNoteController = TextEditingController();

  _InspectionCategory _category = _InspectionCategory.housing;
  // 0: Schedule (default), 1: ASAP (Within 2h)
  int _scheduleMode = 0;
  int _durationMinutes = 30;
  // false: Public / Exterior Only, true: Meet Agent / Host / Dealer
  bool _requiresHostAccess = true;

  // Inline validation error messages
  String? _titleError;
  String? _locationError;
  String? _budgetError;

  File? _coverImage;
  bool _isPublishing = false;
  SelectedLocation? _selectedLocation;
  late DateTime _startTime;

  _CategoryPreset get _currentPreset => _presets[_category]!;

  @override
  void initState() {
    super.initState();
    _startTime = _defaultStartTime();
    _budgetController.text = _currentPreset.defaultPrice.toString();
    _budgetController.addListener(() {
      if (mounted) {
        final val = double.tryParse(_budgetController.text.trim()) ?? 0.0;
        setState(() {
          if (_budgetError != null && val >= _minBudgetUsd) {
            _budgetError = null;
          }
        });
      }
    });
    _titleController.addListener(() {
      if (mounted && _titleError != null && _titleController.text.trim().isNotEmpty) {
        setState(() => _titleError = null);
      }
    });
  }

  /// Snaps to the next 30-minute mark at least 3 hours from now.
  DateTime _defaultStartTime() {
    final target = DateTime.now().add(const Duration(hours: 3));
    final remainder = target.minute % 30;
    final addMins = remainder == 0 ? 0 : (30 - remainder);
    final snapped = target.add(Duration(minutes: addMins));
    return DateTime(snapped.year, snapped.month, snapped.day, snapped.hour, snapped.minute);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _titleController.dispose();
    _bodyController.dispose();
    _budgetController.dispose();
    _unitNoteController.dispose();
    super.dispose();
  }

  void _selectCategory(_InspectionCategory cat) {
    if (_category == cat) return;
    setState(() {
      _category = cat;
      _budgetController.text = _presets[cat]!.defaultPrice.toString();
      _requiresHostAccess = cat != _InspectionCategory.onsite;
    });
  }

  void _appendChecklistItem(String item) {
    final current = _bodyController.text;
    final bullet = '• $item';
    if (current.contains(bullet)) return;
    final next = current.trim().isEmpty ? bullet : '${current.trimRight()}\n$bullet';
    setState(() {
      _bodyController.text = next;
      _bodyController.selection = TextSelection.fromPosition(
        TextPosition(offset: _bodyController.text.length),
      );
    });
  }

  Future<void> _showImageSourceDialog() async {
    await showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('Choose from Photos'),
              onTap: () {
                Navigator.of(context).pop();
                _pickAndCropImage(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_rounded),
              title: const Text('Take Photo'),
              onTap: () {
                Navigator.of(context).pop();
                _pickAndCropImage(ImageSource.camera);
              },
            ),
            if (_coverImage != null)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444)),
                title: const Text('Remove Photo', style: TextStyle(color: Color(0xFFEF4444))),
                onTap: () {
                  Navigator.of(context).pop();
                  setState(() => _coverImage = null);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndCropImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(source: source);
      if (pickedFile == null) return;

      final croppedFile = await ImageCropper().cropImage(
        sourcePath: pickedFile.path,
        aspectRatio: const CropAspectRatio(ratioX: 16, ratioY: 9),
        maxWidth: 800,
        maxHeight: 450,
        compressFormat: ImageCompressFormat.jpg,
        compressQuality: 80,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: 'Crop Reference Photo',
            toolbarColor: AppTheme.watchBlue,
            toolbarWidgetColor: Colors.white,
            initAspectRatio: CropAspectRatioPreset.ratio16x9,
            lockAspectRatio: true,
          ),
          IOSUiSettings(
            title: 'Crop Reference Photo',
            aspectRatioLockEnabled: true,
            resetAspectRatioEnabled: false,
          ),
        ],
      );

      if (croppedFile == null) return;
      setState(() => _coverImage = File(croppedFile.path));
    } catch (e) {
      debugPrint('Failed to pick reference photo: $e');
    }
  }

  String _formatDateTimeRange(DateTime start, int mins) {
    final end = start.add(Duration(minutes: mins));
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String two(int n) => n.toString().padLeft(2, '0');
    return '${months[start.month - 1]} ${start.day} · ${two(start.hour)}:${two(start.minute)} – ${two(end.hour)}:${two(end.minute)}';
  }

  Future<void> _handlePublish() async {
    if (_isPublishing) return;

    final title = _titleController.text.trim();
    final budget = double.tryParse(_budgetController.text.trim()) ?? 0.0;

    final String? titleErr = title.isEmpty ? 'Please enter a short inspection title.' : null;
    final String? locErr = _selectedLocation == null
        ? 'Please pin the exact inspection address on the map.'
        : null;
    final String? budgetErr = budget < _minBudgetUsd
        ? 'Minimum inspection fee is \$${_minBudgetUsd.toStringAsFixed(0)} USD.'
        : null;

    if (titleErr != null || locErr != null || budgetErr != null) {
      setState(() {
        _titleError = titleErr;
        _locationError = locErr;
        _budgetError = budgetErr;
      });
      if (titleErr != null || locErr != null) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
      final missing = <String>[
        if (titleErr != null) 'Title',
        if (locErr != null) 'Address',
        if (budgetErr != null) 'Fee',
      ];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please complete required fields: ${missing.join(', ')}'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }

    setState(() => _isPublishing = true);

    // Pre-check: ensure buyer has linked a Stripe payment method (no charge until matched)
    final stripeStatus = await MockAPI.fetchStripeStatus();
    if (mounted && stripeStatus != null && !stripeStatus.hasPaymentMethod) {
      setState(() => _isPublishing = false);
      final goBind = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Payment Card Required'),
          content: const Text(
            'Link a payment card before posting. Nothing is charged now — funds are only pre-authorized in Stripe Escrow when an inspector accepts.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Later'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.watchBlue,
                foregroundColor: Colors.white,
              ),
              child: const Text('Add Card'),
            ),
          ],
        ),
      );
      if (goBind != true || !mounted) return;

      setState(() => _isPublishing = true);
      final bindRes = await StripePaymentService.setupPaymentCard();
      if (!mounted) return;
      if (!bindRes.success) {
        setState(() => _isPublishing = false);
        if (!bindRes.canceled && bindRes.message != null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(bindRes.message!)));
        }
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Card saved! Posting inspection request...')),
      );
    }

    const storage = FlutterSecureStorage();
    final userId = await storage.read(key: 'user_id') ?? 'user_current';

    final nowUtc = DateTime.now().toUtc();
    final unitNote = _unitNoteController.text.trim();
    final rawNotes = _bodyController.text.trim();

    final validFrom = _scheduleMode == 0 ? _startTime.toUtc() : nowUtc;
    final validTo = _scheduleMode == 0
        ? _startTime.add(Duration(minutes: _durationMinutes)).toUtc()
        : nowUtc.add(const Duration(hours: 2));

    final newTask = Task(
      id: 0,
      userId: userId,
      title: title,
      description: rawNotes,
      lat: _selectedLocation!.lat,
      lng: _selectedLocation!.lng,
      addressText: _selectedLocation!.addressText,
      placeId: _selectedLocation!.placeId,
      formattedAddress: _selectedLocation!.formattedAddress,
      category: _category.name,
      durationMinutes: _durationMinutes,
      accessType: _requiresHostAccess ? 'meet_host' : 'exterior',
      unitNote: unitNote.isEmpty ? null : unitNote,
      budget: budget,
      status: 'created',
      createdAt: nowUtc.toIso8601String(),
      validFrom: validFrom.toIso8601String(),
      validTo: validTo.toIso8601String(),
    );

    final (ok, errMsg) = await MockAPI.publishTask(newTask, coverFile: _coverImage);

    if (mounted) {
      setState(() => _isPublishing = false);
      if (ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Inspection request posted!')),
        );
        Navigator.pop(context);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errMsg ?? 'Failed to post request. Please try again.'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsedBudget = double.tryParse(_budgetController.text.trim());
    final ctaLabel = (parsedBudget != null && parsedBudget >= _minBudgetUsd)
        ? 'Post Request · \$${parsedBudget.toStringAsFixed(0)} Held on Match'
        : 'Post Inspection Request';

    return Scaffold(
      backgroundColor: AppTheme.canvasBg,
      appBar: AppBar(
        title: const Text(
          'Book a Live Inspection',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        backgroundColor: AppTheme.canvasBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Category Selector
              _buildSectionLabel('INSPECTION TYPE'),
              const SizedBox(height: 8),
              Row(
                children: _InspectionCategory.values.map((cat) {
                  final preset = _presets[cat]!;
                  final selected = _category == cat;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: cat == _InspectionCategory.onsite ? 0 : 8),
                      child: GestureDetector(
                        onTap: () => _selectCategory(cat),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                          decoration: BoxDecoration(
                            color: selected ? AppTheme.watchBlue : AppTheme.cardBg,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: selected ? AppTheme.watchBlue : AppTheme.cardBorder,
                            ),
                            boxShadow: selected ? null : AppTheme.softCardShadow,
                          ),
                          child: Column(
                            children: [
                              Icon(
                                preset.icon,
                                size: 22,
                                color: selected ? Colors.white : AppTheme.inkPrimary,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                preset.label,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: selected ? Colors.white : AppTheme.inkPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),

              // 2. Title & Exact Inspection Address Card
              _buildBentoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Inspection Title',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                        const Text(
                          ' *',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFEF4444),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _titleController,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.inkPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: _currentPreset.titleHint,
                        hintStyle: const TextStyle(
                          color: AppTheme.inkMuted,
                          fontWeight: FontWeight.w500,
                          fontSize: 14,
                        ),
                        filled: true,
                        fillColor: _titleError != null
                            ? const Color(0xFFFEF2F2)
                            : AppTheme.canvasBg,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: _titleError != null
                                ? const Color(0xFFEF4444)
                                : AppTheme.cardBorder,
                            width: _titleError != null ? 1.4 : 1.0,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: _titleError != null
                                ? const Color(0xFFEF4444)
                                : AppTheme.watchBlue,
                            width: 1.6,
                          ),
                        ),
                      ),
                    ),
                    if (_titleError != null) ...[
                      const SizedBox(height: 6),
                      _buildInlineError(_titleError!),
                    ],
                    const SizedBox(height: 16),

                    Row(
                      children: [
                        const Text(
                          'Inspection Address (GPS Proof)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                        const Text(
                          ' *',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFEF4444),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Required GPS Address Picker
                    InkWell(
                      onTap: () async {
                        final result = await Navigator.push<SelectedLocation>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => LocationPickerScreen(
                              initialLat: _selectedLocation?.lat,
                              initialLng: _selectedLocation?.lng,
                            ),
                          ),
                        );
                        if (result != null) {
                          setState(() {
                            _selectedLocation = result;
                            _locationError = null;
                          });
                        }
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: _locationError != null
                              ? const Color(0xFFFEF2F2)
                              : AppTheme.canvasBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _locationError != null
                                ? const Color(0xFFEF4444)
                                : AppTheme.cardBorder,
                            width: _locationError != null ? 1.4 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: (_selectedLocation != null
                                        ? AppTheme.successGreen
                                        : (_locationError != null
                                            ? const Color(0xFFEF4444)
                                            : AppTheme.watchBlue))
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                _selectedLocation != null
                                    ? Icons.verified_rounded
                                    : Icons.location_on_rounded,
                                color: _selectedLocation != null
                                    ? AppTheme.successGreen
                                    : (_locationError != null
                                        ? const Color(0xFFEF4444)
                                        : AppTheme.watchBlue),
                                size: 19,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _selectedLocation?.addressText ?? 'Tap to pin exact address',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: _selectedLocation != null
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      color: _selectedLocation != null
                                          ? AppTheme.inkPrimary
                                          : AppTheme.inkSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _selectedLocation?.formattedAddress ??
                                        'Used to verify your inspector is within 150m live',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded, color: AppTheme.inkMuted),
                          ],
                        ),
                      ),
                    ),
                    if (_locationError != null) ...[
                      const SizedBox(height: 6),
                      _buildInlineError(_locationError!),
                    ],
                    if (_selectedLocation != null) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: _unitNoteController,
                        style: const TextStyle(fontSize: 13, color: AppTheme.inkPrimary),
                        decoration: InputDecoration(
                          hintText: _category == _InspectionCategory.vehicle
                              ? 'Dealership name / parking lot note (optional)'
                              : 'Apt / Unit # or building entrance note (optional)',
                          hintStyle: const TextStyle(color: AppTheme.inkMuted, fontSize: 13),
                          filled: true,
                          fillColor: AppTheme.canvasBg,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 3. Appointment Time & Duration (30 / 45 / 60 min)
              _buildBentoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Appointment & Duration',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: AppTheme.canvasBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildMiniToggle('Schedule', _scheduleMode == 0, () {
                              setState(() => _scheduleMode = 0);
                            }),
                          ),
                          Expanded(
                            child: _buildMiniToggle('ASAP (Within 2h)', _scheduleMode == 1, () {
                              setState(() => _scheduleMode = 1);
                            }),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3 Duration Tiers: 30 / 45 / 60 min
                    Row(
                      children: _durationOptions.map((mins) {
                        final selected = _durationMinutes == mins;
                        final tag = mins == 30 ? 'Standard' : (mins == 45 ? 'Detailed' : 'Full');
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: mins == 60 ? 0 : 8),
                            child: GestureDetector(
                              onTap: () => setState(() => _durationMinutes = mins),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppTheme.watchBlue.withValues(alpha: 0.1)
                                      : AppTheme.canvasBg,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: selected ? AppTheme.watchBlue : Colors.transparent,
                                    width: 1.4,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      '$mins min',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: selected ? AppTheme.watchBlue : AppTheme.inkPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      tag,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: selected
                                            ? AppTheme.watchBlue
                                            : AppTheme.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    if (_scheduleMode == 0) ...[
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: () async {
                          final minDate = DateTime.now().add(const Duration(minutes: 30));
                          final initial = _startTime.isBefore(minDate) ? minDate : _startTime;
                          final picked = await showDateTimePicker(
                            context: context,
                            initialDateTime: initial,
                            minimumDate: minDate,
                          );
                          if (picked != null) {
                            setState(() => _startTime = picked);
                          }
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          decoration: BoxDecoration(
                            color: AppTheme.canvasBg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.schedule_rounded, size: 18, color: AppTheme.watchBlue),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _formatDateTimeRange(_startTime, _durationMinutes),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.inkPrimary,
                                  ),
                                ),
                              ),
                              const Text(
                                'Change',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.watchBlue,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 10),
                      Text(
                        'Available for any nearby inspector to start within the next 2 hours ($_durationMinutes min call).',
                        style: const TextStyle(fontSize: 12, color: AppTheme.inkSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 4. Inspection Fee & Recommended Price Chips
              _buildBentoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Inspection Fee (USD)',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: _currentPreset.pricePresets.map((amount) {
                        final isSelected = _budgetController.text.trim() == amount.toString();
                        final isRec = amount == _currentPreset.defaultPrice;
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              right: amount == _currentPreset.pricePresets.last ? 0 : 8,
                            ),
                            child: GestureDetector(
                              onTap: () => setState(() => _budgetController.text = amount.toString()),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 9),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppTheme.watchBlue
                                      : AppTheme.canvasBg,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      '\$$amount',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: isSelected ? Colors.white : AppTheme.inkPrimary,
                                      ),
                                    ),
                                    if (isRec)
                                      Text(
                                        'Popular',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: isSelected
                                              ? Colors.white.withValues(alpha: 0.9)
                                              : AppTheme.watchBlue,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _budgetController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.inkPrimary,
                      ),
                      decoration: InputDecoration(
                        prefixText: '\$ ',
                        suffixText: 'USD',
                        hintText: 'Custom fee (min \$25)',
                        filled: true,
                        fillColor: _budgetError != null
                            ? const Color(0xFFFEF2F2)
                            : AppTheme.canvasBg,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: _budgetError != null
                                ? const Color(0xFFEF4444)
                                : AppTheme.cardBorder,
                            width: _budgetError != null ? 1.4 : 1.0,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: _budgetError != null
                                ? const Color(0xFFEF4444)
                                : AppTheme.watchBlue,
                            width: 1.6,
                          ),
                        ),
                      ),
                    ),
                    if (_budgetError != null) ...[
                      const SizedBox(height: 6),
                      _buildInlineError(_budgetError!),
                    ],
                    const SizedBox(height: 8),
                    const Row(
                      children: [
                        Icon(Icons.shield_outlined, size: 14, color: AppTheme.successGreen),
                        SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'Pre-authorized only when matched · 24h dispute protection via Stripe Escrow',
                            style: TextStyle(fontSize: 11, color: AppTheme.inkSecondary),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 5. Access Type + 1-Tap Checklist & Notes
              _buildBentoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Site Access',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: AppTheme.canvasBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildMiniToggle('Meet Agent / Seller', _requiresHostAccess, () {
                              setState(() => _requiresHostAccess = true);
                            }),
                          ),
                          Expanded(
                            child: _buildMiniToggle('Exterior Only', !_requiresHostAccess, () {
                              setState(() => _requiresHostAccess = false);
                            }),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 22, color: AppTheme.cardBorder),
                    const Text(
                      'Quick Checklist (Tap to add)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _currentPreset.checklistChips.map((chip) {
                        final added = _bodyController.text.contains('• $chip');
                        return GestureDetector(
                          onTap: () => _appendChecklistItem(chip),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: added
                                  ? AppTheme.watchBlue.withValues(alpha: 0.12)
                                  : AppTheme.canvasBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: added ? AppTheme.watchBlue : AppTheme.cardBorder,
                              ),
                            ),
                            child: Text(
                              added ? '✓ $chip' : '+ $chip',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: added ? AppTheme.watchBlue : AppTheme.inkSecondary,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _bodyController,
                      maxLines: 4,
                      textInputAction: TextInputAction.done,
                      style: const TextStyle(fontSize: 14, color: AppTheme.inkPrimary),
                      decoration: InputDecoration(
                        hintText:
                            'What should your local inspector check on camera? (Add listing link or specific questions)',
                        hintStyle: const TextStyle(color: AppTheme.inkMuted, fontSize: 13),
                        filled: true,
                        fillColor: AppTheme.canvasBg,
                        contentPadding: const EdgeInsets.all(12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 6. Compact Optional Listing Screenshot / Reference Photo
              GestureDetector(
                onTap: _showImageSourceDialog,
                child: _buildBentoCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 68,
                          height: 52,
                          color: AppTheme.canvasBg,
                          child: _coverImage != null
                              ? Image.file(_coverImage!, fit: BoxFit.cover)
                              : const Icon(
                                  Icons.add_photo_alternate_rounded,
                                  color: AppTheme.inkMuted,
                                  size: 24,
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _coverImage != null
                                  ? 'Reference Photo Attached'
                                  : 'Listing Screenshot / Reference Photo',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Optional · e.g. Zillow, Craigslist, or car listing screenshot',
                              style: TextStyle(fontSize: 12, color: AppTheme.inkMuted),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: AppTheme.inkMuted),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: ElevatedButton(
            onPressed: _isPublishing ? null : _handlePublish,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.watchBlue,
              foregroundColor: Colors.white,
              elevation: 0,
              minimumSize: const Size(double.infinity, 52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: _isPublishing
                ? const SizedBox(
                    height: 22,
                    width: 22,
                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                  )
                : Text(
                    ctaLabel,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
        color: AppTheme.inkMuted,
      ),
    );
  }

  Widget _buildBentoCard({required Widget child, EdgeInsets padding = const EdgeInsets.all(16)}) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: AppTheme.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.cardBorder),
        boxShadow: AppTheme.softCardShadow,
      ),
      child: child,
    );
  }

  Widget _buildInlineError(String message) {
    return Row(
      children: [
        const Icon(Icons.error_outline_rounded, size: 14, color: Color(0xFFEF4444)),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFFEF4444),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMiniToggle(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppTheme.watchBlue : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppTheme.inkSecondary,
          ),
        ),
      ),
    );
  }
}
