import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, compute, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:exif/exif.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../data/api/api_client.dart';
import '../../../../data/api/api_models.dart';
import '../../../../data/api/session.dart';
import '../../../../theme.dart';
import '../../../../widgets/animated.dart';
import '../../../../widgets/api_builder.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/format.dart';
import '../../../../widgets/skeleton.dart';
import '../../meal_time.dart';
import '../../photo_upload.dart';
import 'photo_result_screen.dart';

/// A food (Package 1) or packaged product (Package 2), per serving, ready to log.
class _Item {
  const _Item({
    required this.name,
    required this.serving,
    required this.kcal,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.labels,
    this.foodId,
    this.barcode,
  });

  factory _Item.food(Food f) => _Item(
    name: f.name,
    serving: f.serving,
    kcal: f.caloriesKcal,
    protein: f.proteinG,
    carbs: f.carbsG,
    fat: f.fatG,
    labels: f.labels,
    foodId: f.id,
  );

  factory _Item.product(Product p) => _Item(
    name: '${p.brand} ${p.productName}${p.variant == null ? '' : ' · ${p.variant}'}',
    serving: '${fmtNum(p.servingSize)} ${p.servingUnit}',
    kcal: p.caloriesKcal,
    protein: p.proteinG,
    carbs: p.carbsG,
    fat: p.fatG,
    labels: p.labels,
    barcode: p.barcode,
  );

  final String name;
  final String serving;
  final double kcal;
  final double protein;
  final double carbs;
  final double fat;
  final List<String> labels;
  final String? foodId;
  final String? barcode;
}

class ScanMealScreen extends StatefulWidget {
  const ScanMealScreen({super.key, this.mealTime, this.pickImage, this.preparePhoto, this.recoverLostPhoto});

  /// breakfast, lunch, dinner or snack; preselected in the add sheet.
  final String? mealTime;

  /// Picks a photo; tests replace it. Defaults to [ImagePicker] shrunk to at most 1024 px.
  final Future<XFile?> Function(ImageSource source)? pickImage;

  /// Rotates, strips and shrinks the photo before upload; tests replace it.
  /// Defaults to [preparePhotoForUpload] in a background isolate.
  final Future<Uint8List> Function(Uint8List photo)? preparePhoto;

  /// A photo Android lost when it closed the app while the camera was open; tests replace it.
  /// Defaults to [ImagePicker.retrieveLostData] on Android.
  final Future<XFile?> Function()? recoverLostPhoto;

  @override
  State<ScanMealScreen> createState() => _ScanMealScreenState();
}

class _ScanMealScreenState extends State<ScanMealScreen> {
  int _mode = 0; // 0 Photo, 1 Barcode, 2 Search
  final _search = TextEditingController();
  final _barcode = TextEditingController();
  Timer? _debounce;
  String _query = '';
  bool _lookingUp = false;
  String? _barcodeError;

  // Photo mode: the last photo is kept so "Try again" re-sends it without picking again.
  Uint8List? _photo;
  ImageSource? _photoSource;
  DateTime? _photoTakenAt;
  bool _analyzing = false;
  String? _photoError;

  /// A result that finished while another tab was open; the Photo tab offers "View result".
  PhotoAnalysis? _pendingAnalysis;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _recoverLostPhoto());
  }

  /// On low-memory Android phones the app can be closed while the camera is open; the photo comes back here.
  Future<void> _recoverLostPhoto() async {
    final recover = widget.recoverLostPhoto ?? _retrieveLostData;
    XFile? file;
    try {
      file = await recover();
    } catch (_) {
      return;
    }
    if (file == null || !mounted) return;
    setState(() => _mode = 0);
    await _usePhoto(file, ImageSource.gallery);
  }

  static Future<XFile?> _retrieveLostData() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    final lost = await ImagePicker().retrieveLostData();
    return lost.isEmpty ? null : lost.file;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _barcode.dispose();
    super.dispose();
  }

  void _onSearchChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _query = v.trim());
    });
  }

  Future<void> _lookUpBarcode() async {
    final code = _barcode.text.trim();
    if (!RegExp(r'^(\d{8}|\d{12,14})$').hasMatch(code)) {
      setState(() => _barcodeError = 'Enter the 8 or 13 digits under the barcode');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _lookingUp = true;
      _barcodeError = null;
    });
    try {
      final product = await SessionScope.of(context).api.product(code);
      if (mounted) await _showAddSheet(_Item.product(product));
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _barcodeError = e.statusCode == 404 ? "We don't have this product yet." : e.message);
      }
    } finally {
      if (mounted) setState(() => _lookingUp = false);
    }
  }

  Future<void> _pickPhoto(ImageSource source) async {
    final pick =
        widget.pickImage ??
        (s) => ImagePicker().pickImage(source: s, maxWidth: 1024, maxHeight: 1024, imageQuality: 85);
    final XFile? file;
    try {
      file = await pick(source);
    } on PlatformException {
      if (mounted) showToast(context, "Can't open the camera or gallery.", icon: Icons.error_outline_rounded);
      return;
    }
    if (file == null || !mounted) return;
    await _usePhoto(file, source);
  }

  /// Back to "Snap your plate", dropping the last photo, error and waiting result.
  void _resetPhoto() => setState(() {
    _photo = null;
    _photoError = null;
    _pendingAnalysis = null;
  });

  /// Reads, prepares and analyses a picked (or recovered) photo.
  Future<void> _usePhoto(XFile file, ImageSource source) async {
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (_) {
      if (mounted) showToast(context, "Can't read this photo. Try another one.", icon: Icons.error_outline_rounded);
      return;
    }
    // Read the date first: preparing the photo removes its EXIF.
    final takenAt = source == ImageSource.gallery ? await _exifDate(bytes) : null;
    if (!mounted) return;
    setState(() {
      _analyzing = true;
      _photoError = null;
      _pendingAnalysis = null;
    });
    final prepare = widget.preparePhoto ?? (b) => compute(preparePhotoForUpload, b);
    Uint8List photo;
    try {
      photo = await prepare(bytes);
    } catch (_) {
      photo = bytes; // the server still accepts a JPEG/PNG as picked
    }
    if (!mounted) return;
    setState(() {
      _photo = photo;
      _photoSource = source;
      _photoTakenAt = takenAt ?? DateTime.now();
    });
    await _analyzePhoto();
  }

  /// When a gallery photo was taken, from its EXIF data; null when it has none.
  static Future<DateTime?> _exifDate(Uint8List bytes) async {
    try {
      final tags = await readExifFromBytes(bytes);
      return parseExifDate(tags['EXIF DateTimeOriginal']?.printable);
    } catch (_) {
      return null;
    }
  }

  Future<void> _analyzePhoto() async {
    final photo = _photo;
    if (photo == null) return;
    final api = SessionScope.of(context).api;
    setState(() {
      _analyzing = true;
      _photoError = null;
    });
    final PhotoAnalysis analysis;
    try {
      analysis = await api.analyzeMealPhoto(photo);
    } catch (e) {
      // Anything else (e.g. a captive-portal page instead of JSON) must also end the spinner.
      if (mounted) {
        setState(() {
          _analyzing = false;
          _photoError = e is ApiException ? e.message : 'Something went wrong while reading the photo. Try again.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _analyzing = false);
    if (_mode != 0) {
      // The user moved to another tab; keep the result instead of opening it over that tab.
      setState(() => _pendingAnalysis = analysis);
      return;
    }
    await _showResult(photo, analysis);
  }

  Future<void> _showResult(Uint8List photo, PhotoAnalysis analysis) async {
    setState(() => _pendingAnalysis = null);
    final result = await Navigator.of(context).push<Object?>(
      slideRoute(PhotoResultScreen(image: photo, analysis: analysis, takenAt: _photoTakenAt ?? DateTime.now())),
    );
    if (!mounted) return;
    if (result == PhotoResultExit.retake && _photoSource != null) {
      await _pickPhoto(_photoSource!);
    } else if (result is String) {
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(toastBar(result));
    }
  }

  Future<void> _showAddSheet(_Item item) async {
    final added = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      builder: (sheetContext) => _AddSheet(item: item, mealTime: widget.mealTime ?? mealTimeAt(DateTime.now())),
    );
    if (added == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    // A photo is still being analysed or waits behind "View result": stay, so that result is not lost.
    if (!_analyzing && _pendingAnalysis == null) Navigator.of(context).pop();
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(toastBar(added));
  }

  Widget _darkPanel({
    required double frameHeight,
    required String title,
    required String body,
    Uint8List? background,
    bool scanning = false,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        color: AppColors.dark,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (background != null) Opacity(opacity: 0.35, child: Image.memory(background, fit: BoxFit.cover)),
            if (scanning) const ScanLine(),
            Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Motion.standard,
                width: 230,
                height: frameHeight,
                alignment: Alignment.center,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.darkSoft,
                  borderRadius: BorderRadius.circular(frameHeight > 150 ? 115 : 16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Text(title, textAlign: TextAlign.center, style: ts(14, FontWeight.w700, const Color(0xFFE5E7EB))),
                    Text(body, textAlign: TextAlign.center, style: ts(12.5, FontWeight.w400, const Color(0xFFB4BAC4))),
                  ],
                ),
              ),
            ),
            const Center(
              child: SizedBox(width: 280, height: 280, child: CustomPaint(painter: _CornersPainter())),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String hint, IconData icon) => InputDecoration(
    hintText: hint,
    hintStyle: ts(15, FontWeight.w400, AppColors.muted),
    prefixIcon: Icon(icon, color: AppColors.muted),
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(vertical: 14),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.borderStrong),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.green, width: 1.5),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              const BackHeader('Scan Meal'),
              Segmented(
                options: const ['Photo', 'Barcode', 'Search'],
                index: _mode,
                onChanged: (i) => setState(() => _mode = i),
              ),
              if (_mode == 0) ...[
                Expanded(
                  child: _analyzing
                      ? _darkPanel(
                          frameHeight: 210,
                          title: 'Analyzing your meal…',
                          body: 'Finding each food, its weight and nutrients.',
                          background: _photo,
                          scanning: true,
                        )
                      : _photoError != null
                      ? _darkPanel(
                          frameHeight: 210,
                          title: "Couldn't read this photo",
                          body: _photoError!,
                          background: _photo,
                        )
                      : _pendingAnalysis != null
                      ? _darkPanel(
                          frameHeight: 210,
                          title: 'Your photo is ready',
                          body: 'Tap View result to check it and save it.',
                          background: _photo,
                        )
                      : _darkPanel(
                          frameHeight: 210,
                          title: 'Snap your plate',
                          body: "We'll find each food, its weight and nutrients.",
                        ),
                ),
                if (!_analyzing)
                  Row(
                    spacing: 10,
                    children: _photoError != null
                        ? [
                            Expanded(
                              child: OutlineChipButton(
                                label: 'Try again',
                                icon: Icons.refresh_rounded,
                                onTap: _analyzePhoto,
                              ),
                            ),
                            Expanded(
                              child: OutlineChipButton(
                                label: 'New photo',
                                icon: Icons.add_a_photo_outlined,
                                onTap: _resetPhoto,
                              ),
                            ),
                          ]
                        : _pendingAnalysis != null
                        ? [
                            Expanded(
                              child: OutlineChipButton(
                                label: 'View result',
                                icon: Icons.checklist_rounded,
                                onTap: () => _showResult(_photo!, _pendingAnalysis!),
                              ),
                            ),
                            Expanded(
                              child: OutlineChipButton(
                                label: 'New photo',
                                icon: Icons.add_a_photo_outlined,
                                onTap: _resetPhoto,
                              ),
                            ),
                          ]
                        : [
                            Expanded(
                              child: OutlineChipButton(
                                label: 'Take photo',
                                icon: Icons.photo_camera_rounded,
                                onTap: () => _pickPhoto(ImageSource.camera),
                              ),
                            ),
                            Expanded(
                              child: OutlineChipButton(
                                label: 'Choose from gallery',
                                icon: Icons.photo_library_rounded,
                                onTap: () => _pickPhoto(ImageSource.gallery),
                              ),
                            ),
                          ],
                  ),
              ] else if (_mode == 1) ...[
                Expanded(
                  child: _darkPanel(
                    frameHeight: 120,
                    title: 'Type the barcode number',
                    body: 'Camera scanning is coming soon. Use the digits printed under the barcode.',
                  ),
                ),
                TextField(
                  controller: _barcode,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.search,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(14)],
                  onSubmitted: (_) => _lookUpBarcode(),
                  style: ts(17, FontWeight.w600).copyWith(letterSpacing: 1.5),
                  decoration: _inputDecoration(
                    'e.g. 8991234567890',
                    Icons.qr_code_2_rounded,
                  ).copyWith(errorText: _barcodeError),
                ),
                _lookingUp
                    ? Container(
                        height: 54,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: AppColors.greenDark, borderRadius: BorderRadius.circular(16)),
                        child: const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                        ),
                      )
                    : PrimaryButton(label: 'Look up product', onTap: _lookUpBarcode),
              ] else
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      TextField(
                        controller: _search,
                        autofocus: true,
                        onChanged: _onSearchChanged,
                        textInputAction: TextInputAction.search,
                        style: ts(15),
                        decoration: _inputDecoration('Search food, e.g. nasi goreng', Icons.search_rounded),
                      ),
                      Text(_query.isEmpty ? 'Popular' : 'Results', style: ts(14, FontWeight.w700, AppColors.muted)),
                      Expanded(
                        child: ApiBuilder<List<Food>>(
                          cacheKey: 'foods:${_query.toLowerCase()}',
                          load: (api) => api.searchFoods(query: _query, popular: _query.isEmpty, limit: 30),
                          loading: Shimmer(
                            child: Column(
                              spacing: 8,
                              children: [
                                for (var i = 0; i < 5; i++)
                                  const SkeletonBox(width: double.infinity, height: 62, radius: 14),
                              ],
                            ),
                          ),
                          builder: (context, foods) => foods.isEmpty
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 24),
                                  child: Text(
                                    'No food found for "$_query". Try another name.',
                                    textAlign: TextAlign.center,
                                    style: ts(14, FontWeight.w400, AppColors.muted),
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: foods.length,
                                  separatorBuilder: (context, i) => const SizedBox(height: 8),
                                  itemBuilder: (context, i) => FadeUp(
                                    delayMs: i < 8 ? i * 40 : 0,
                                    child: AppCard(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                      radius: 14,
                                      label: 'Add ${foods[i].name}',
                                      onTap: () => _showAddSheet(_Item.food(foods[i])),
                                      child: Row(
                                        spacing: 8,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(foods[i].name, style: ts(15, FontWeight.w600)),
                                                Text(
                                                  '${foods[i].serving} · ${fmtNum(foods[i].caloriesKcal)} kcal',
                                                  style: ts(12, FontWeight.w400, AppColors.muted),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (foods[i].labels.contains('Healthy')) const Pill('Healthy', size: 11),
                                          const Icon(Icons.add_circle_rounded, color: AppColors.green, size: 28),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Servings, meal time and the nutrients for that amount; returns the toast text after saving.
class _AddSheet extends StatefulWidget {
  const _AddSheet({required this.item, required this.mealTime});

  final _Item item;
  final String mealTime;

  @override
  State<_AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends State<_AddSheet> {
  late int _meal = mealTimes.indexWhere((t) => t.$1 == widget.mealTime).clamp(0, 3);
  double _servings = 1;
  bool _saving = false;

  Future<void> _add() async {
    setState(() => _saving = true);
    final item = widget.item;
    final meal = mealTimes[_meal];
    final ok = await saveWithFeedback(
      context,
      (api) => api.addMeal(mealTime: meal.$1, foodId: item.foodId, barcode: item.barcode, servings: _servings),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop('Added to ${meal.$2} · ${fmtNum(item.kcal * _servings)} kcal');
    } else {
      setState(() => _saving = false);
    }
  }

  Widget _stepper(IconData icon, String label, VoidCallback? onTap) => PressScale(
    label: label,
    scale: 0.92,
    onTap: onTap,
    child: Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderStrong),
      ),
      child: Icon(icon, color: onTap == null ? AppColors.muted : AppColors.text),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final n = _servings;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.barcode != null ? 'Barcode found' : '1 serving = ${item.serving}',
                        style: ts(13, FontWeight.w400, AppColors.muted),
                      ),
                      Text(item.name, style: ts(20, FontWeight.w700)),
                    ],
                  ),
                ),
                for (final l in item.labels.take(2))
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Pill(
                      l,
                      size: 11,
                      color: l.startsWith('High') && l != 'High protein' ? AppColors.orangeText : AppColors.greenDark,
                      bg: l.startsWith('High') && l != 'High protein' ? AppColors.orangeSoft : AppColors.greenSoft,
                    ),
                  ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(child: _MacroTile(fmtNum(item.kcal * n), 'kcal', AppColors.orangeSoft)),
                Expanded(child: _MacroTile('${fmtNum(item.protein * n)} g', 'Protein', AppColors.greenSoft)),
                Expanded(child: _MacroTile('${fmtNum(item.carbs * n)} g', 'Carbs', AppColors.blueSoft)),
                Expanded(child: _MacroTile('${fmtNum(item.fat * n)} g', 'Fat', AppColors.purpleSoft)),
              ],
            ),
            Row(
              children: [
                Expanded(child: Text('Servings', style: ts(15, FontWeight.w600))),
                _stepper(
                  Icons.remove_rounded,
                  'Fewer servings',
                  n > 0.5 ? () => setState(() => _servings -= 0.5) : null,
                ),
                SizedBox(
                  width: 64,
                  child: Text(fmtNum(n, decimals: 1), textAlign: TextAlign.center, style: ts(20, FontWeight.w800)),
                ),
                _stepper(Icons.add_rounded, 'More servings', n < 10 ? () => setState(() => _servings += 0.5) : null),
              ],
            ),
            Segmented(
              options: [for (final t in mealTimes) t.$2],
              index: _meal,
              onChanged: (i) => setState(() => _meal = i),
            ),
            _saving
                ? Container(
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: AppColors.greenDark, borderRadius: BorderRadius.circular(16)),
                    child: const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                    ),
                  )
                : PrimaryButton(label: 'Add to ${mealTimes[_meal].$2}', height: 52, onTap: _add),
          ],
        ),
      ),
    );
  }
}

class _MacroTile extends StatelessWidget {
  const _MacroTile(this.value, this.label, this.bg);

  final String value;
  final String label;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          Text(value, style: ts(16, FontWeight.w700)),
          Text(label, style: ts(11, FontWeight.w400, AppColors.muted)),
        ],
      ),
    );
  }
}

class _CornersPainter extends CustomPainter {
  const _CornersPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    const l = 40.0;
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(0, l)
      ..lineTo(0, 0)
      ..lineTo(l, 0)
      ..moveTo(w - l, 0)
      ..lineTo(w, 0)
      ..lineTo(w, l)
      ..moveTo(w, h - l)
      ..lineTo(w, h)
      ..lineTo(w - l, h)
      ..moveTo(l, h)
      ..lineTo(0, h)
      ..lineTo(0, h - l);
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_CornersPainter old) => false;
}
