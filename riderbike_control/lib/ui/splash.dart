// RiderBike Control — écran d'ouverture : le logo animé de RiderBike (le cycliste pédale,
// les roues tournent), comme à l'ouverture de RiderBike, puis fondu vers l'appli.
//
// assets/logo_anime.webp : 24 images (0,8 s en boucle) rendues depuis le logo animé de
// RiderBike (src/ui/brand.ts, `heroLogo`), logo de l'utilisateur.

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Montre l'écran d'ouverture par-dessus [child] pendant [hold], puis le fait disparaître.
/// [child] est construit tout de suite (Bluetooth et réglages démarrent pendant le logo).
class SplashGate extends StatefulWidget {
  const SplashGate({super.key, required this.child, this.hold = const Duration(milliseconds: 1700)});

  final Widget child;
  final Duration hold;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> with TickerProviderStateMixin {
  static const bg = Color(0xFF0B0B0E);
  late final AnimationController _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..forward();
  late final AnimationController _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();
  late final AnimationController _out = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.hold, () {
      if (!mounted) return;
      _out.forward().whenComplete(() {
        if (!mounted) return;
        _glow.stop();
        setState(() => _gone = true);
      });
    });
  }

  @override
  void dispose() {
    _in.dispose();
    _glow.dispose();
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (!_gone)
          FadeTransition(
            opacity: ReverseAnimation(_out),
            child: _splash(context),
          ),
      ],
    );
  }

  Widget _splash(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final logoW = math.min(420.0, w * 0.72);
    final appear = CurvedAnimation(parent: _in, curve: const Cubic(0.2, 0.8, 0.3, 1));
    return Material(
      color: bg,
      child: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, 0.16),
            radius: 0.9,
            colors: [Color(0x1AFFA477), Color(0x00FFA477)],
          ),
        ),
        child: Center(
          child: AnimatedBuilder(
            animation: Listenable.merge([appear, _glow]),
            builder: (context, child) {
              // Halo qui respire (0,18 → 0,32), comme `rb-glow` de RiderBike.
              final g = 0.18 + 0.14 * (0.5 - 0.5 * math.cos(_glow.value * 2 * math.pi));
              return Opacity(
                opacity: appear.value,
                child: Transform.scale(
                  scale: 0.94 + 0.06 * appear.value,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: logoW * 1.25,
                        height: logoW * 0.7,
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            colors: [Color.fromRGBO(255, 164, 119, g * 0.6), const Color.fromRGBO(255, 164, 119, 0)],
                          ),
                        ),
                      ),
                      child!,
                    ],
                  ),
                ),
              );
            },
            child: Image.asset(
              'assets/logo_anime.webp',
              width: logoW,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              semanticLabel: 'RiderBike',
            ),
          ),
        ),
      ),
    );
  }
}
