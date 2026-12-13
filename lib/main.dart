import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BasharDownloaderApp());
}

class BasharDownloaderApp extends StatelessWidget {
  const BasharDownloaderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BASHAR',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0284C7),
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B1120),
      ),
      home: const HomeScreen(),
    );
  }
}

class SocialPlatform {
  final String id;
  final String name;
  final String hint;
  final Color color;
  final IconData icon;

  const SocialPlatform({
    required this.id,
    required this.name,
    required this.hint,
    required this.color,
    required this.icon,
  });
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const MethodChannel _platformChannel = MethodChannel('com.bashar.downloader/native');
  final TextEditingController _urlController = TextEditingController();

  final List<SocialPlatform> _platforms = const [
    SocialPlatform(
      id: 'tiktok',
      name: 'تيك توك',
      hint: 'https://vm.tiktok.com/...',
      color: Color(0xFF00F2FE),
      icon: Icons.music_note_rounded,
    ),
    SocialPlatform(
      id: 'instagram',
      name: 'إنستغرام',
      hint: 'https://www.instagram.com/reel/...',
      color: Color(0xFFE1306C),
      icon: Icons.camera_alt_rounded,
    ),
    SocialPlatform(
      id: 'facebook',
      name: 'فيسبوك',
      hint: 'https://www.facebook.com/watch/...',
      color: Color(0xFF1877F2),
      icon: Icons.facebook_rounded,
    ),
    SocialPlatform(
      id: 'twitter',
      name: 'إكس (تويتر)',
      hint: 'https://x.com/.../status/...',
      color: Color(0xFF94A3B8),
      icon: Icons.tag_rounded,
    ),
    SocialPlatform(
      id: 'youtube',
      name: 'يوتيوب',
      hint: 'https://youtube.com/shorts/...',
      color: Color(0xFFFF0000),
      icon: Icons.play_circle_fill_rounded,
    ),
    SocialPlatform(
      id: 'snapchat',
      name: 'سناب شات',
      hint: 'https://story.snapchat.com/...',
      color: Color(0xFFFFFC00),
      icon: Icons.bolt_rounded,
    ),
  ];

  int _selectedPlatformIndex = 0;
  bool _isLoading = false;
  double _progress = 0.0;
  String _statusMessage = '';
  bool _isSuccess = false;

  @override
  void initState() {
    super.initState();
    _initNativeShareHandler();
  }

  Future<void> _initNativeShareHandler() async {
    _platformChannel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedText' && call.arguments is String) {
        _extractAndDetectPlatform(call.arguments as String, autoStart: true);
      }
    });

    try {
      final initialText = await _platformChannel.invokeMethod<String>('getInitialSharedText');
      if (initialText != null && initialText.isNotEmpty) {
        _extractAndDetectPlatform(initialText, autoStart: true);
      }
    } catch (_) {}
  }

  void _extractAndDetectPlatform(String text, {bool autoStart = false}) {
    final regex = RegExp(r'(https?:\/\/[^\s]+)');
    final match = regex.firstMatch(text);
    final url = match != null ? match.group(0)! : text.trim();

    if (url.isNotEmpty) {
      int detectedIndex = _selectedPlatformIndex;
      final lower = url.toLowerCase();
      if (lower.contains('tiktok.com')) {
        detectedIndex = 0;
      } else if (lower.contains('instagram.com')) {
        detectedIndex = 1;
      } else if (lower.contains('facebook.com') || lower.contains('fb.watch')) {
        detectedIndex = 2;
      } else if (lower.contains('twitter.com') || lower.contains('x.com')) {
        detectedIndex = 3;
      } else if (lower.contains('youtube.com') || lower.contains('youtu.be')) {
        detectedIndex = 4;
      } else if (lower.contains('snapchat.com')) {
        detectedIndex = 5;
      }

      setState(() {
        _selectedPlatformIndex = detectedIndex;
        _urlController.text = url;
      });

      if (autoStart) {
        _startDownloadProcess();
      }
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && data!.text!.isNotEmpty) {
      _extractAndDetectPlatform(data.text!, autoStart: false);
    }
  }

  Future<void> _requestPermissions() async {
    if (Platform.isAndroid) {
      await [
        Permission.videos,
        Permission.storage,
      ].request();
    }
  }

  Future<String?> _resolveDirectVideoUrl(String inputUrl, String platformId) async {
    // 1. محرك مخصص لتيك توك (أسرع وأضمن لإزالة العلامة المائية بجودة HD)
    if (platformId == 'tiktok' || inputUrl.contains('tiktok.com')) {
      try {
        final res = await http.post(
          Uri.parse('https://www.tikwm.com/api/'),
          body: {'url': inputUrl, 'hd': '1'},
        ).timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          final json = jsonDecode(res.body);
          if (json['code'] == 0 && json['data'] != null) {
            final hdUrl = json['data']['hdplay'];
            final playUrl = json['data']['play'];
            if (hdUrl != null && hdUrl.toString().isNotEmpty) return hdUrl;
            if (playUrl != null && playUrl.toString().isNotEmpty) return playUrl;
          }
        }
      } catch (_) {}
    }

    // 2. واجهات Cobalt متعددة لضمان الاستمرارية لجميع المنصات بدون علامة مائية
    final cobaltEndpoints = [
      'https://api.cobalt.tools/api/json',
      'https://cobalt-api.kwiatekmiki.com/api/json',
    ];

    for (final endpoint in cobaltEndpoints) {
      try {
        final response = await http.post(
          Uri.parse(endpoint),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'url': inputUrl,
            'vQuality': '1080',
            'isNoTTWatermark': true,
            'filenamePattern': 'basic',
          }),
        ).timeout(const Duration(seconds: 20));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          if (data['url'] != null && data['url'].toString().startsWith('http')) {
            return data['url'];
          }
          if (data['picker'] != null && data['picker'] is List && (data['picker'] as List).isNotEmpty) {
            for (final item in data['picker']) {
              if (item['url'] != null) return item['url'];
            }
          }
        }
      } catch (_) {}
    }

    if (inputUrl.endsWith('.mp4') || inputUrl.contains('.mp4?')) {
      return inputUrl;
    }

    return null;
  }

  Future<void> _startDownloadProcess() async {
    final url = _urlController.text.trim();
    if (url.isEmpty || !url.startsWith('http')) {
      _showSnack('يرجى إدخال رابط فيديو صحيح', isError: true);
      return;
    }

    FocusScope.of(context).unfocus();
    final currentPlatform = _platforms[_selectedPlatformIndex];

    setState(() {
      _isLoading = true;
      _progress = 0.0;
      _isSuccess = false;
      _statusMessage = 'جاري استخراج الفيديو من ${currentPlatform.name} بدون علامة مائية...';
    });

    try {
      await _requestPermissions();

      final directUrl = await _resolveDirectVideoUrl(url, currentPlatform.id);
      if (directUrl == null) {
        setState(() {
          _isLoading = false;
          _statusMessage = 'تعذر استخراج الفيديو. تأكد أن الحساب عام وأن الرابط صحيح.';
        });
        return;
      }

      setState(() {
        _statusMessage = 'جاري تنزيل الفيديو إلى المعرض...';
      });

      final tempDir = await getTemporaryDirectory();
      final fileName = 'BASHAR_${currentPlatform.id}_${DateTime.now().millisecondsSinceEpoch}.mp4';
      final tempFilePath = '${tempDir.path}/$fileName';

      final dio = Dio();
      await dio.download(
        directUrl,
        tempFilePath,
        onReceiveProgress: (received, total) {
          if (total != -1) {
            setState(() {
              _progress = received / total;
            });
          }
        },
      );

      // حفظ الفيديو في المعرض (MediaStore Movies/BASHAR) ليظهر فوراً في تطبيق الصور/الاستوديو
      bool savedToGallery = false;
      if (Platform.isAndroid) {
        try {
          final result = await _platformChannel.invokeMethod<bool>('saveVideoToGallery', {
            'filePath': tempFilePath,
            'fileName': fileName,
          });
          savedToGallery = result == true;
        } catch (_) {}
      }

      if (!savedToGallery) {
        final fallbackDir = Directory('/storage/emulated/0/Movies/BASHAR');
        if (!await fallbackDir.exists()) {
          await fallbackDir.create(recursive: true);
        }
        await File(tempFilePath).copy('${fallbackDir.path}/$fileName');
      }

      // حذف الملف المؤقت
      try {
        final f = File(tempFilePath);
        if (await f.exists()) await f.delete();
      } catch (_) {}

      setState(() {
        _isLoading = false;
        _progress = 1.0;
        _isSuccess = true;
        _statusMessage = 'تم حفظ الفيديو في المعرض بنجاح! (ألبوم BASHAR)';
      });
      _showSnack('تم حفظ الفيديو في المعرض بنجاح!');
    } on SocketException {
      setState(() {
        _isLoading = false;
        _statusMessage = 'لا يوجد اتصال بالإنترنت.';
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _statusMessage = 'حدث خطأ أثناء التنزيل، حاول مرة أخرى.';
      });
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        backgroundColor: isError ? Colors.redAccent : const Color(0xFF059669),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _launchExternalUrl(String urlString) async {
    final uri = Uri.parse(urlString);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      _showSnack('تعذر فتح الرابط', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activePlatform = _platforms[_selectedPlatformIndex];

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'BASHAR',
          style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2, fontSize: 22),
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18.0, vertical: 10.0),
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'اختر المنصة للتنزيل:',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white70),
                      ),
                      const SizedBox(height: 12),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _platforms.length,
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: 1.15,
                        ),
                        itemBuilder: (context, index) {
                          final item = _platforms[index];
                          final isSelected = index == _selectedPlatformIndex;
                          return InkWell(
                            onTap: () {
                              setState(() {
                                _selectedPlatformIndex = index;
                                _statusMessage = '';
                                _isSuccess = false;
                              });
                            },
                            borderRadius: BorderRadius.circular(16),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              decoration: BoxDecoration(
                                color: isSelected ? item.color.withOpacity(0.18) : const Color(0xFF1E293B),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isSelected ? item.color : Colors.white10,
                                  width: isSelected ? 2 : 1,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(item.icon, color: item.color, size: 28),
                                  const SizedBox(height: 6),
                                  Text(
                                    item.name,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                      color: isSelected ? Colors.white : Colors.white70,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: activePlatform.color.withOpacity(0.4)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(activePlatform.icon, color: activePlatform.color, size: 20),
                                const SizedBox(width: 8),
                                Text(
                                  'تنزيل من ${activePlatform.name} (بدون علامة مائية)',
                                  style: TextStyle(
                                    color: activePlatform.color,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _urlController,
                              textDirection: TextDirection.ltr,
                              decoration: InputDecoration(
                                hintText: activePlatform.hint,
                                hintTextDirection: TextDirection.ltr,
                                hintStyle: const TextStyle(color: Colors.white30, fontSize: 13),
                                filled: true,
                                fillColor: const Color(0xFF0B1120),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide.none,
                                ),
                                suffixIcon: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_urlController.text.isNotEmpty)
                                      IconButton(
                                        icon: const Icon(Icons.clear_rounded, color: Colors.white54, size: 20),
                                        onPressed: () {
                                          setState(() {
                                            _urlController.clear();
                                          });
                                        },
                                      ),
                                    IconButton(
                                      icon: Icon(Icons.content_paste_rounded, color: activePlatform.color),
                                      tooltip: 'لصق الرابط',
                                      onPressed: _pasteFromClipboard,
                                    ),
                                  ],
                                ),
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: FilledButton.icon(
                                onPressed: _isLoading ? null : _startDownloadProcess,
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF0284C7),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                icon: _isLoading
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                                      )
                                    : const Icon(Icons.download_for_offline_rounded),
                                label: Text(
                                  _isLoading ? 'جاري التنزيل إلى المعرض...' : 'تنزيل الفيديو الآن',
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_isLoading || _statusMessage.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: _isSuccess ? Colors.greenAccent.withOpacity(0.5) : Colors.white10,
                            ),
                          ),
                          child: Column(
                            children: [
                              if (_isLoading && _progress > 0) ...[
                                LinearProgressIndicator(
                                  value: _progress,
                                  borderRadius: BorderRadius.circular(8),
                                  minHeight: 8,
                                  color: const Color(0xFF38BDF8),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '${(_progress * 100).toStringAsFixed(0)}%',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                                const SizedBox(height: 6),
                              ],
                              Text(
                                _statusMessage,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _isSuccess ? Colors.greenAccent : Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const Divider(color: Colors.white12),
              const SizedBox(height: 6),
              const Text(
                'تطوير وبرمجة: BASHAR',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _launchExternalUrl('https://wa.me/967773332124'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF25D366),
                        side: const BorderSide(color: Color(0xFF25D366)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.chat_rounded, size: 20),
                      label: const Text('واتساب', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _launchExternalUrl('https://www.instagram.com/sjn5t?gwpx=OTA0N2N1c250dGU3'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFE1306C),
                        side: const BorderSide(color: Color(0xFFE1306C)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.camera_alt_rounded, size: 20),
                      label: const Text('إنستغرام', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
