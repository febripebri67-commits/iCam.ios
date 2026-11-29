
import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:gal/gal.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ICamApp());
}

class ICamApp extends StatelessWidget {
  const ICamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: const CameraScreen(),
    );
  }
}

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  CameraController? camera;
  List<CameraDescription> cameras = [];

  bool loading = true;
  bool flash = false;
  bool recording = false;
  bool grid = false;
  bool front = false;
  bool busy = false;

  int mode = 0;
  int timerSeconds = 0;

  double zoom = 1;
  double minZoom = 1;
  double maxZoom = 5;
  double minExposure = 0;
  double maxExposure = 0;
  double exposure = 0;

  double startingZoom = 1;
  Timer? countdown;
  int remaining = 0;

  @override
  void initState() {
    super.initState();
    initializeCamera();
  }

  Future<void> initializeCamera() async {
    try {
      cameras = await availableCameras();

      if (cameras.isEmpty) {
        throw Exception('Kamera tidak ditemukan');
      }

      final selected = cameras.firstWhere(
        (c) => c.lensDirection ==
            (front
                ? CameraLensDirection.front
                : CameraLensDirection.back),
        orElse: () => cameras.first,
      );

      final c = CameraController(
        selected,
        ResolutionPreset.high,
        enableAudio: true,
      );

      await c.initialize();
      await c.setFlashMode(FlashMode.off);

      final min = await c.getMinZoomLevel();
      final max = await c.getMaxZoomLevel();
      final minExp = await c.getMinExposureOffset();
      final maxExp = await c.getMaxExposureOffset();

      if (!mounted) {
        await c.dispose();
        return;
      }

      camera = c;

      setState(() {
        minZoom = min;
        maxZoom = max;
        zoom = min;
        minExposure = minExp;
        maxExposure = maxExp;
        exposure = 0.clamp(minExp, maxExp).toDouble();
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        message('Kamera gagal dibuka: $e');
      }
    }
  }

  void message(String text) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF292929),
      ),
    );
  }

  Future<void> setZoom(double value) async {
    final c = camera;
    if (c == null) return;

    setState(() => zoom = value.clamp(minZoom, maxZoom));

    try {
      await c.setZoomLevel(zoom);
    } catch (_) {}
  }

  void scaleStart(ScaleStartDetails d) {
    startingZoom = zoom;
  }

  void scaleUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount >= 2) {
      setZoom(startingZoom * d.scale);
    }
  }

  Future<void> toggleFlash() async {
    final c = camera;
    if (c == null || front || recording) return;

    try {
      final next = !flash;
      await c.setFlashMode(
        next ? FlashMode.torch : FlashMode.off,
      );
      if (mounted) setState(() => flash = next);
    } catch (_) {
      message('Flash tidak tersedia');
    }
  }

  Future<void> switchCamera() async {
    if (cameras.length < 2 || recording) return;

    final old = camera;
    camera = null;

    if (old != null) await old.dispose();

    front = !front;

    setState(() {
      loading = true;
      flash = false;
    });

    await initializeCamera();
  }

  Future<void> takePhoto() async {
    final c = camera;

    if (c == null ||
        !c.value.isInitialized ||
        c.value.isTakingPicture ||
        recording ||
        busy) return;

    if (timerSeconds > 0) {
      setState(() => remaining = timerSeconds);

      for (int i = timerSeconds; i > 0; i--) {
        if (!mounted) return;
        setState(() => remaining = i);
        await Future.delayed(const Duration(seconds: 1));
      }
    }

    if (!mounted) return;

    try {
      setState(() => busy = true);

      final photo = await c.takePicture();

      await Gal.putImage(
        photo.path,
        album: 'iCam.io',
      );

      message('Foto tersimpan di album iCam.io');
    } catch (e) {
      message('Gagal mengambil foto: $e');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          remaining = 0;
        });
      }
    }
  }

  Future<void> toggleRecording() async {
    final c = camera;
    if (c == null || busy) return;

    try {
      if (!recording) {
        await c.startVideoRecording();

        if (mounted) {
          setState(() => recording = true);
        }
      } else {
        setState(() => busy = true);

        final video = await c.stopVideoRecording();

        await Gal.putVideo(
          video.path,
          album: 'iCam.io',
        );

        if (mounted) {
          setState(() {
            recording = false;
            busy = false;
          });
        }

        message('Video tersimpan di album iCam.io');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          recording = false;
          busy = false;
        });
      }
      message('Gagal merekam: $e');
    }
  }

  Future<void> setExposure(double value) async {
    final c = camera;
    if (c == null) return;

    setState(() => exposure = value);

    try {
      await c.setExposureOffset(value);
    } catch (_) {}
  }

  void chooseTimer() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => GlassPanel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Timer Foto',
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              children: [0, 3, 10].map((seconds) {
                return ChoiceChip(
                  label: Text(
                    seconds == 0 ? 'OFF' : '${seconds}s',
                  ),
                  selected: timerSeconds == seconds,
                  onSelected: (_) {
                    setState(() => timerSeconds = seconds);
                    Navigator.pop(context);
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    countdown?.cancel();
    camera?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            // CAMERA
            Positioned.fill(
              child: loading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Colors.white,
                      ),
                    )
                  : camera != null &&
                          camera!.value.isInitialized
                      ? GestureDetector(
                          onScaleStart: scaleStart,
                          onScaleUpdate: scaleUpdate,
                          child: SizedBox.expand(
                            child: FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox(
                                width: camera!.value.previewSize!.height,
                                height: camera!.value.previewSize!.width,
                                child: CameraPreview(camera!),
                              ),
                            ),
                          ),
                        )
                      : const Center(
                          child: Text(
                            'Kamera tidak tersedia',
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
            ),

            // GRID
            if (grid)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: GridPainter(),
                  ),
                ),
              ),

            // TOP BAR
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  GlassButton(
                    icon: Icons.settings,
                    onTap: () => message('Pengaturan lanjutan segera hadir'),
                  ),
                  const Text(
                    'iCam.io',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5,
                    ),
                  ),
                  GlassButton(
                    icon: flash ? Icons.flash_on : Icons.flash_off,
                    active: flash,
                    onTap: toggleFlash,
                  ),
                ],
              ),
            ),

            // TIMER COUNTDOWN
            if (remaining > 0)
              Center(
                child: Text(
                  '$remaining',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 100,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),

            // ZOOM
            Positioned(
              bottom: 230,
              left: 28,
              right: 28,
              child: GlassPanel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Column(
                  children: [
                    Text(
                      '${zoom.toStringAsFixed(1)}x',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Slider(
                      value: zoom.clamp(minZoom, maxZoom),
                      min: minZoom,
                      max: maxZoom > minZoom
                          ? maxZoom
                          : minZoom + 0.01,
                      activeColor: Colors.white,
                      inactiveColor: Colors.white24,
                      onChanged: setZoom,
                    ),
                  ],
                ),
              ),
            ),

            // EXPOSURE
            Positioned(
              bottom: 195,
              left: 35,
              right: 35,
              child: Row(
                children: [
                  const Icon(
                    Icons.exposure,
                    color: Colors.white,
                    size: 18,
                  ),
                  Expanded(
                    child: Slider(
                      value: exposure.clamp(
                        minExposure,
                        maxExposure > minExposure
                            ? maxExposure
                            : minExposure + 0.01,
                      ),
                      min: minExposure,
                      max: maxExposure > minExposure
                          ? maxExposure
                          : minExposure + 0.01,
                      activeColor: Colors.white,
                      inactiveColor: Colors.white24,
                      onChanged: setExposure,
                    ),
                  ),
                ],
              ),
            ),

            // BOTTOM CONTROLS
            Positioned(
              bottom: 18,
              left: 0,
              right: 0,
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      modeButton('PHOTO', 0),
                      const SizedBox(width: 24),
                      modeButton('VIDEO', 1),
                    ],
                  ),

                  const SizedBox(height: 17),

                  Row(
                    mainAxisAlignment:
                        MainAxisAlignment.spaceEvenly,
                    children: [
                      GlassButton(
                        icon: Icons.grid_on,
                        active: grid,
                        onTap: () => setState(() => grid = !grid),
                      ),

                      GestureDetector(
                        onTap: mode == 0
                            ? takePhoto
                            : toggleRecording,
                        child: Container(
                          width: 82,
                          height: 82,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white,
                              width: 5,
                            ),
                          ),
                          padding: const EdgeInsets.all(5),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            decoration: BoxDecoration(
                              color: recording
                                  ? Colors.red
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(
                                recording ? 13 : 50,
                              ),
                            ),
                            child: busy
                                ? const Center(
                                    child: CircularProgressIndicator(
                                      color: Colors.black,
                                      strokeWidth: 2,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),

                      GlassButton(
                        icon: Icons.flip_camera_ios,
                        onTap: switchCamera,
                      ),
                    ],
                  ),

                  const SizedBox(height: 15),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      GlassButton(
                        icon: Icons.timer_outlined,
                        onTap: chooseTimer,
                      ),
                      const SizedBox(width: 20),
                      Text(
                        timerSeconds == 0
                            ? 'TIMER OFF'
                            : 'TIMER ${timerSeconds}s',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          letterSpacing: 2,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget modeButton(String label, int value) {
    final selected = mode == value;

    return GestureDetector(
      onTap: () {
        if (recording || busy) return;
        setState(() => mode = value);
      },
      child: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.amber : Colors.white60,
          fontSize: 13,
          fontWeight: FontWeight.bold,
          letterSpacing: 2,
        ),
      ),
    );
  }
}

// LIQUID GLASS BUTTON
class GlassButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  const GlassButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(50),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: active
                  ? Colors.white.withOpacity(0.8)
                  : Colors.white.withOpacity(0.16),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withOpacity(0.4),
                width: 1,
              ),
            ),
            child: Icon(
              icon,
              color: active ? Colors.black : Colors.white,
              size: 23,
            ),
          ),
        ),
      ),
    );
  }
}

// LIQUID GLASS PANEL
class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;

  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(25),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.15),
            borderRadius: BorderRadius.circular(25),
            border: Border.all(
              color: Colors.white.withOpacity(0.3),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

// CAMERA GRID
class GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.5)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;

    for (int i = 1; i <= 2; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;

      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        paint,
      );

      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant GridPainter oldDelegate) {
    return false;
  }
}

