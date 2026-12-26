import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Zero-delay, GPU-lightweight cold-start splash screen matching the native
/// `#0D1224` background and centered squircle `AI+` icon.
///
/// Uses a static pre-rendered glow layer driven purely by `FadeTransition` and
/// `ScaleTransition` (no per-frame `blurRadius` re-rasterization) so startup
/// remains smooth even while native libraries initialize.
class AnimatedSplashScreen extends StatefulWidget {
  const AnimatedSplashScreen({super.key, this.logoSize = 156});

  final double logoSize;

  @override
  State<AnimatedSplashScreen> createState() => _AnimatedSplashScreenState();
}

class _AnimatedSplashScreenState extends State<AnimatedSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _enterCtrl;
  late final AnimationController _pulseCtrl;
  late final AnimationController _shimmerCtrl;
  late final Animation<double> _enterOpacityAnim;
  late final Animation<double> _enterScaleAnim;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _glowOpacityAnim;
  late final Animation<Offset> _shimmerSlideAnim;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..forward();
    final curvedEnter = CurvedAnimation(
      parent: _enterCtrl,
      curve: Curves.easeOutCubic,
    );
    _enterOpacityAnim = Tween<double>(begin: 0.0, end: 1.0).animate(curvedEnter);
    _enterScaleAnim = Tween<double>(begin: 0.92, end: 1.0).animate(curvedEnter);

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    final curvedPulse = CurvedAnimation(
      parent: _pulseCtrl,
      curve: Curves.easeInOut,
    );
    _scaleAnim = Tween<double>(begin: 0.97, end: 1.0).animate(curvedPulse);
    _glowOpacityAnim = Tween<double>(begin: 0.35, end: 0.95).animate(curvedPulse);

    _shimmerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
    _shimmerSlideAnim = Tween<Offset>(
      begin: const Offset(-1.5, 0),
      end: const Offset(1.5, 0),
    ).animate(
      CurvedAnimation(parent: _shimmerCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    _pulseCtrl.dispose();
    _shimmerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.logoSize;
    final radius = BorderRadius.circular(size * 0.24);

    return ColoredBox(
      color: const Color(0xFF0D1224),
      child: Center(
        child: FadeTransition(
          opacity: _enterOpacityAnim,
          child: ScaleTransition(
            scale: _enterScaleAnim,
            child: ScaleTransition(
              scale: _scaleAnim,
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Static pre-baked glow layer animated strictly by opacity.
                FadeTransition(
                  opacity: _glowOpacityAnim,
                  child: RepaintBoundary(
                    child: Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x6642E8FF),
                            blurRadius: 28,
                            spreadRadius: 1,
                            offset: Offset(-6, -4),
                          ),
                          BoxShadow(
                            color: Color(0x70A84DFF),
                            blurRadius: 32,
                            spreadRadius: 2,
                            offset: Offset(6, 5),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Crisp logo + lightweight GPU-translated shimmer sweep.
                ClipRRect(
                  borderRadius: radius,
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.asset(
                          'assets/images/app_logo.png',
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        ),
                        IgnorePointer(
                          child: Transform.rotate(
                            angle: -math.pi / 5,
                            child: SlideTransition(
                              position: _shimmerSlideAnim,
                              child: RepaintBoundary(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        Colors.white.withValues(alpha: 0.0),
                                        const Color(0xFF9BEFFF)
                                            .withValues(alpha: 0.14),
                                        Colors.white.withValues(alpha: 0.34),
                                        const Color(0xFFD99EFF)
                                            .withValues(alpha: 0.14),
                                        Colors.white.withValues(alpha: 0.0),
                                      ],
                                      stops: const [0.0, 0.38, 0.5, 0.62, 1.0],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    ),
    );
  }
}
