import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:video_player/video_player.dart';
import 'widgets/header_video_cache.dart';
import 'main.dart';
import 'login_page.dart';
import 'user_manager.dart';
import 'api_service.dart';
import 'app_config_repository.dart';
import 'app_update_page.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  VideoPlayerController? _videoController;
  bool _isVideoInitialized = false;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();
    _start();
    // safety: if the video still has not started after 8 s (slow or no internet), go on
    Timer(const Duration(seconds: 8), () {
      if (mounted && !_isVideoInitialized) _navigateToNext();
    });
  }

  // ── the admin splash video is kept on the phone, so it plays instantly from the 2nd open ──
  static Future<File> _splashFile(String url) async {
    final Directory d = Directory('${(await getApplicationSupportDirectory()).path}/splash_video');
    if (!await d.exists()) await d.create(recursive: true);
    final String name = '${url.hashCode.toUnsigned(32).toRadixString(16)}.mp4';
    return File('${d.path}/$name');
  }

  static Future<void> _saveSplash(String url) async {
    try {
      final File out = await _splashFile(url);
      if (await out.exists() && await out.length() > 10 * 1024) return;
      final http.Response r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 120));
      if (r.statusCode != 200 || r.bodyBytes.length < 10 * 1024) return;
      final File tmp = File('${out.path}.part');
      await tmp.writeAsBytes(r.bodyBytes, flush: true);
      await tmp.rename(out.path);
      await for (final FileSystemEntity e in out.parent.list()) {
        if (e is File && e.path != out.path) { try { await e.delete(); } catch (_) {} }
      }
    } catch (_) {}
  }

  Future<void> _start() async {
    // 1. saved copy from an earlier open: play it straight away
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      final String? last = p.getString('aj_splash_url');
      if (last != null && last.startsWith('http')) {
        final File f = await _splashFile(last);
        if (await f.exists() && await f.length() > 10 * 1024) {
          _initVideo(last, file: f);
          _refreshSplashUrl(); // a new video in admin is saved for the next open
          return;
        }
      }
    } catch (_) {}
    // 2. first open: stream it from the internet (and save it for next time)
    _loadAdminSplashVideo();
  }

  Future<void> _refreshSplashUrl() async {
    final String? url = await _adminSplashUrl();
    if (url == null || !url.startsWith('http')) return;
    try { (await SharedPreferences.getInstance()).setString('aj_splash_url', url); } catch (_) {}
    _saveSplash(url);
  }

  Future<String?> _adminSplashUrl() async {
    try {
      for (var id in ['splash_video', 'splash', 'splash_screen', 'splashscreen', 'home_video', 'config', 'settings']) {
        final config = await ApiService.getAppConfig(id);
        if (config.isNotEmpty) {
          final foundUrl = config['video_url']?.toString() ?? config['url']?.toString() ?? config['video']?.toString() ??
              config['link']?.toString() ?? config['media_url']?.toString() ?? config['videoUrl']?.toString() ??
              config['path']?.toString() ?? config['splash_url']?.toString() ?? config['splashVideo']?.toString();
          if (foundUrl != null && foundUrl.isNotEmpty) {
            return foundUrl.startsWith('http') || foundUrl.startsWith('assets/')
                ? foundUrl
                : (foundUrl.startsWith('/') ? 'https://admin.adhvaithafoods.in$foundUrl' : 'https://admin.adhvaithafoods.in/$foundUrl');
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _loadAdminSplashVideo() async {
    String videoUrl = 'assets/images/ambhujakshi-all.mp4';
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      final String? last = p.getString('aj_splash_url');
      final String? fresh = await _adminSplashUrl().timeout(const Duration(seconds: 4), onTimeout: () => null);
      final String? use = fresh ?? last;
      if (use != null && use.isNotEmpty) {
        if (use.startsWith('http')) {
          try { await p.setString('aj_splash_url', use); } catch (_) {}
          _saveSplash(use);
        }
        _initVideo(use);
        return;
      }
    } catch (_) {}
    try {
      for (var id in ['splash_video', 'splash', 'splash_screen', 'splashscreen', 'home_video', 'config', 'settings']) {
        final config = await ApiService.getAppConfig(id);
        if (config.isNotEmpty) {
          final foundUrl = config['video_url']?.toString() ?? 
                           config['url']?.toString() ?? 
                           config['video']?.toString() ?? 
                           config['link']?.toString() ?? 
                           config['media_url']?.toString() ?? 
                           config['videoUrl']?.toString() ?? 
                           config['path']?.toString() ?? 
                           config['splash_url']?.toString() ?? 
                           config['splashVideo']?.toString();
          if (foundUrl != null && foundUrl.isNotEmpty) {
            videoUrl = foundUrl.startsWith('http') || foundUrl.startsWith('assets/') 
                ? foundUrl 
                : (foundUrl.startsWith('/') ? 'https://admin.adhvaithafoods.in$foundUrl' : 'https://admin.adhvaithafoods.in/$foundUrl');
            break;
          }
        }
      }
    } catch (e) {
      debugPrint("Error loading splash video config: $e");
    }

    if (videoUrl.startsWith('http')) {
      try { (await SharedPreferences.getInstance()).setString('aj_splash_url', videoUrl); } catch (_) {}
      _saveSplash(videoUrl); // kept on the phone for the next open
    }
    _initVideo(videoUrl);
  }


  void _initVideo(String url, {File? file}) {
    final assetPath = url.startsWith('http') || url.startsWith('assets/') ? url : 'assets/images/$url';
    _videoController = file != null
        ? VideoPlayerController.file(file)
        : url.startsWith('http')
            ? VideoPlayerController.networkUrl(Uri.parse(url))
            : VideoPlayerController.asset(assetPath);

    _videoController?.initialize().then((_) {
      if (!mounted) return;
      setState(() {
        _isVideoInitialized = true;
      });
      _videoController?.setLooping(false); // Play until finish
      _videoController?.play();
      _videoController?.addListener(_videoListener);
    }).catchError((e) {
      if (assetPath != 'assets/images/ambhujakshi-all.mp4') {
        _initVideo('assets/images/ambhujakshi-all.mp4');
      } else {
        Timer(const Duration(seconds: 2), _navigateToNext);
      }
    });

    Timer(Duration(seconds: file != null ? 4 : 7), () {
      if (!_isVideoInitialized && mounted) {
        _navigateToNext();
      }
    });
  }

  void _videoListener() {
    if (_videoController == null || !_videoController!.value.isInitialized) return;
    final position = _videoController!.value.position;
    final duration = _videoController!.value.duration;
    if (position >= duration && duration > Duration.zero) {
      _navigateToNext();
    }
  }

  Future<void> _navigateToNext() async {
    if (_hasNavigated || !mounted) return;
    _hasNavigated = true;
    _videoController?.removeListener(_videoListener);
    try {
      if (_videoController?.value.isPlaying == true) {
        _videoController?.pause();
      }
    } catch (_) {}

    try {
      final config = await AppConfigRepository().getAppStateStream().first;
      if (config['maintenance_mode'] == true) {
        if (mounted) _showMaintenanceOverlay();
        return;
      }

      const currentVersion = "1.0.0";
      final minVersion = config['min_version'] ?? "1.0.0";

      if (_isVersionLower(currentVersion, minVersion)) {
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const AppUpdatePage()),
        );
        return;
      }
    } catch (e) {
      debugPrint("Splash config error: $e");
    }

    // Home header video must be ready before the home page opens (shows instantly there).
    await HeaderVideoPreloader.waitReady(const Duration(milliseconds: 2500));
    if (mounted) {
      try { await precacheImage(const AssetImage('assets/images/header_poster.jpg'), context); } catch (_) {}
    }

    Widget nextScreen;
    if (UserManager().hasSession) {
      nextScreen = const MainScreen();
    } else {
      nextScreen = const LoginPage(); // onboarding removed: go straight to login
    }

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 500),
        transitionsBuilder: (_, a, secondaryAnimation, c) => FadeTransition(opacity: a, child: c),
        pageBuilder: (_, animation, secondaryAnimation) => nextScreen,
      ),
    );
  }

  bool _isVersionLower(String current, String min) {
    List<int> c = current.split('.').map(int.parse).toList();
    List<int> m = min.split('.').map(int.parse).toList();
    for (int i = 0; i < c.length; i++) {
      if (c[i] < m[i]) return true;
      if (c[i] > m[i]) return false;
    }
    return false;
  }

  void _showMaintenanceOverlay() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: const Color(0xFF0F5C45),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.handyman_rounded, color: Color(0xFFD4AF37), size: 60),
              const SizedBox(height: 20),
              Text('ROYAL KITCHEN\nRESTORATION', textAlign: TextAlign.center, style: GoogleFonts.philosopher(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
              const SizedBox(height: 15),
              const Text(
                'We are currently updating our flavors. Our boutique will be back online shortly. Thank you for your patience.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60, fontSize: 13, height: 1.5),
              ),
              const SizedBox(height: 30),
              TextButton(
                onPressed: () => SystemNavigator.pop(),
                child: const Text('CLOSE APP', style: TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _videoController?.removeListener(_videoListener);
    _videoController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8EC),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 0. Logo on cream while the video loads (same as the phone's launch screen)
          if (!_isVideoInitialized)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 60),
                child: Image.asset('assets/images/splash_logo.png', width: 240, fit: BoxFit.contain),
              ),
            ),
          // 1. Background Video Player (Fit to screen / box cover)
          if (_isVideoInitialized && _videoController != null)
            SizedBox.expand(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: _videoController!.value.size.width > 0 ? _videoController!.value.size.width : 1600,
                  height: _videoController!.value.size.height > 0 ? _videoController!.value.size.height : 900,
                  child: VideoPlayer(_videoController!),
                ),
              ),
            ),
          
          // 2. Subtle Skip Button (Top Right, clean & discreet)
          Positioned(
            top: MediaQuery.of(context).padding.top + 16,
            right: 20,
            child: GestureDetector(
              onTap: _navigateToNext,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Text(
                      'Skip',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                    SizedBox(width: 4),
                    Icon(Icons.arrow_forward_ios_rounded, color: Colors.white70, size: 11),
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
