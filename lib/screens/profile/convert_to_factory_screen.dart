import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../../data/app_data.dart';
import '../../services/api_client.dart';
import '../../services/auth_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common_widgets.dart';
import '../opportunities/opportunities_screen.dart' show tri;

/// «حوّل حسابي لمصنع»: creates a factory page on the signed-in user's own account
/// (POST /profile/convert-to-factory). The factory is published immediately.
class ConvertToFactoryScreen extends StatefulWidget {
  final Map<String, dynamic> user;
  const ConvertToFactoryScreen({super.key, required this.user});

  static Future<void> open(BuildContext context, Map<String, dynamic> user) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ConvertToFactoryScreen(user: user)));

  @override
  State<ConvertToFactoryScreen> createState() => _ConvertToFactoryScreenState();
}

class _ConvertToFactoryScreenState extends State<ConvertToFactoryScreen> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  int? _countryId;
  int? _cityId;
  int? _gateId;
  int? _categoryId;
  List<Map<String, dynamic>> _cities = [];
  List<Map<String, dynamic>> _subs = [];
  bool _loadingCities = false;
  bool _loadingSubs = false;
  XFile? _logo;
  bool _sending = false;

  static int? _idOf(dynamic v) {
    if (v is Map) return v['id'] is int ? v['id'] as int : int.tryParse('${v['id']}');
    if (v is int) return v;
    return int.tryParse('${v ?? ''}');
  }

  @override
  void initState() {
    super.initState();
    final u = widget.user;
    _name.text = '${u['name'] ?? ''}';
    _desc.text = '${u['description'] ?? ''}';
    final c = _idOf(u['country']) ?? _idOf(u['country_id']);
    if (c != null && AppData.countries.any((x) => x['id'] == c)) {
      _countryId = c;
      _loadCities(preselect: _idOf(u['city']) ?? _idOf(u['city_id']));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _loadCities({int? preselect}) async {
    final country = _countryId;
    if (country == null) return;
    setState(() => _loadingCities = true);
    final all = <Map<String, dynamic>>[];
    try {
      var page = 1, last = 1;
      do {
        final r = await ApiClient.i.get('/countries/$country/cities', query: {'per_page': 200, 'page': page});
        all.addAll(ApiClient.list(r['data']));
        final meta = r['meta'];
        last = meta is Map && meta['last_page'] is int ? meta['last_page'] as int : 1;
        page++;
      } while (page <= last && page <= 20);
    } catch (_) {}
    all.sort((a, b) => AppData.tr(a, 'name').compareTo(AppData.tr(b, 'name')));
    if (!mounted || country != _countryId) return;
    setState(() {
      _cities = all;
      _loadingCities = false;
      if (preselect != null && all.any((c) => c['id'] == preselect)) _cityId = preselect;
    });
  }

  Future<void> _loadSubs() async {
    final gate = _gateId;
    if (gate == null) return;
    setState(() => _loadingSubs = true);
    List<Map<String, dynamic>> subs = [];
    try {
      subs = await AppData.fetchSubcategories(gate);
    } catch (_) {}
    if (!mounted || gate != _gateId) return;
    setState(() {
      _subs = subs;
      _loadingSubs = false;
    });
  }

  Future<void> _pickLogo() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 800);
    if (x != null && mounted) setState(() => _logo = x);
  }

  Future<void> _submit() async {
    if (_sending) return;
    if (_name.text.trim().isEmpty || _countryId == null || _cityId == null || _gateId == null || _categoryId == null) {
      showAppToast(context, '⚠️ ${tri('من فضلك أكمل: اسم المصنع، الدولة، المدينة، القسم الرئيسي والفرعي.', 'Lütfen doldurun: fabrika adı, ülke, şehir, ana bölüm ve alt bölüm.', 'Please fill in: factory name, country, city, main section and sub-section.')}');
      return;
    }
    setState(() => _sending = true);
    try {
      final files = <MapEntry<String, http.MultipartFile>>[];
      if (_logo != null) {
        files.add(MapEntry('logo', http.MultipartFile.fromBytes('logo', await _logo!.readAsBytes(), filename: _logo!.name)));
      }
      final res = await ApiClient.i.postMultipart('/profile/convert-to-factory', fields: {
        'factory_name': _name.text.trim(),
        'country_id': '$_countryId',
        'city_id': '$_cityId',
        'gate_id': '$_gateId',
        'category_id': '$_categoryId',
        if (_desc.text.trim().isNotEmpty) 'description': _desc.text.trim(),
      }, files: files);
      final data = res['data'] is Map ? Map<String, dynamic>.from(res['data'] as Map) : <String, dynamic>{};
      final factoryId = data['factory_id'] is int ? data['factory_id'] as int : int.tryParse('${data['factory_id']}');
      AuthService.i.updateUser({
        'account_type': 'factory',
        'has_factory': true,
        if (factoryId != null) 'factory_id': factoryId,
        if (data['factory_nickname'] != null) 'factory_nickname': data['factory_nickname'],
      });
      if (!mounted) return;
      showAppToast(context, '✅ ${tri('مبروك! حسابك صار مصنع وصفحته منشورة الآن', 'Tebrikler! Hesabınız artık bir fabrika ve sayfası yayında', 'Your account is now a factory and its page is live')}');
      Navigator.of(context).pop();
      if (factoryId != null) context.push('/factory/$factoryId');
    } on ApiException catch (e) {
      if (mounted) showAppToast(context, '⚠️ ${e.message}');
    } catch (_) {
      if (mounted) showAppToast(context, '⚠️ ${tri('تعذّر التحويل، حاول مرة أخرى', 'Dönüştürme başarısız, tekrar deneyin', 'Conversion failed, please try again')}');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.tajawal(fontSize: 13.5),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.gold, width: 1.5)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      );

  Widget _dropdown({
    required String label,
    required int? value,
    required List<Map<String, dynamic>> items,
    required ValueChanged<int?> onChanged,
    bool loading = false,
    bool enabled = true,
  }) =>
      DropdownButtonFormField<int>(
        key: ValueKey('$label-${items.length}-$value'),
        initialValue: items.any((e) => e['id'] == value) ? value : null,
        isExpanded: true,
        decoration: _dec(label).copyWith(
          suffixIcon: loading ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.gold))) : null,
        ),
        items: [
          for (final e in items)
            DropdownMenuItem(value: e['id'] as int, child: Text(AppData.tr(e, 'name'), overflow: TextOverflow.ellipsis, style: GoogleFonts.tajawal(fontSize: 13.5))),
        ],
        onChanged: enabled ? onChanged : null,
      );

  @override
  Widget build(BuildContext context) {
    final gates = AppData.doors;
    return Scaffold(
      backgroundColor: const Color(0xFFF7F7F8),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.dark,
        elevation: 0.5,
        title: Text(tri('تحويل حسابك إلى مصنع', 'Hesabınızı fabrikaya dönüştürün', 'Convert your account to a factory'), style: GoogleFonts.tajawal(fontWeight: FontWeight.w800, fontSize: 17)),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.gold3, borderRadius: BorderRadius.circular(12)),
              child: Text(
                tri('صفحة مصنعك تُنشأ على نفس حسابك (نفس رقم الجوال وتسجيل الدخول) وتُنشر فورًا، ومنشوراتك السابقة تظهر فيها.',
                    'Fabrika sayfanız aynı hesapta (aynı telefon ve giriş) oluşturulur ve hemen yayınlanır; önceki gönderileriniz bu sayfada görünür.',
                    'Your factory page is created on this same account (same phone and login) and published right away; your earlier posts appear on it.'),
                style: GoogleFonts.tajawal(fontSize: 13, height: 1.6, color: AppColors.dark),
              ),
            ),
            const SizedBox(height: 16),
            TextField(controller: _name, maxLength: 255, decoration: _dec('${tri('اسم المصنع', 'Fabrika adı', 'Factory name')} *'), style: GoogleFonts.tajawal(fontSize: 14)),
            const SizedBox(height: 6),
            _dropdown(
              label: '${tri('الدولة', 'Ülke', 'Country')} *',
              value: _countryId,
              items: AppData.countries,
              onChanged: (v) {
                setState(() {
                  _countryId = v;
                  _cityId = null;
                  _cities = [];
                });
                _loadCities();
              },
            ),
            const SizedBox(height: 12),
            _dropdown(
              label: '${tri('المدينة', 'Şehir', 'City')} *',
              value: _cityId,
              items: _cities,
              loading: _loadingCities,
              enabled: _countryId != null && !_loadingCities,
              onChanged: (v) => setState(() => _cityId = v),
            ),
            const SizedBox(height: 12),
            _dropdown(
              label: '${tri('القسم الرئيسي', 'Ana bölüm', 'Main section')} *',
              value: _gateId,
              items: gates,
              onChanged: (v) {
                setState(() {
                  _gateId = v;
                  _categoryId = null;
                  _subs = [];
                });
                _loadSubs();
              },
            ),
            const SizedBox(height: 12),
            _dropdown(
              label: '${tri('القسم الفرعي', 'Alt bölüm', 'Sub-section')} *',
              value: _categoryId,
              items: _subs,
              loading: _loadingSubs,
              enabled: _gateId != null && !_loadingSubs,
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            const SizedBox(height: 12),
            TextField(controller: _desc, maxLines: 4, maxLength: 5000, decoration: _dec(tri('نبذة عن المصنع (اختياري)', 'Fabrika hakkında (isteğe bağlı)', 'About the factory (optional)')), style: GoogleFonts.tajawal(fontSize: 14)),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: _pickLogo,
              icon: Icon(_logo == null ? Icons.image_outlined : Icons.check_circle, color: AppColors.gold),
              label: Text(
                _logo == null ? tri('شعار المصنع (اختياري)', 'Fabrika logosu (isteğe bağlı)', 'Factory logo (optional)') : _logo!.name,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.tajawal(fontWeight: FontWeight.w700, color: AppColors.dark),
              ),
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12), side: const BorderSide(color: Color(0xFFE5E7EB)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            ),
            const SizedBox(height: 4),
            Text(tri('لو ما اخترت شعار نستخدم صورة حسابك الحالية.', 'Seçmezseniz mevcut hesap resminiz kullanılır.', 'If you skip it, your current account picture is used.'), style: GoogleFonts.tajawal(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _sending ? null : _submit,
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.gold, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              child: _sending
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.dark))
                  : Text(tri('حوّل لمصنع وانشر الصفحة', 'Dönüştür ve yayınla', 'Convert and publish'), style: GoogleFonts.tajawal(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.dark)),
            ),
          ],
        ),
      ),
    );
  }
}
