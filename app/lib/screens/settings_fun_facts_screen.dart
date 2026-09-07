import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

import '../core/fun_facts.dart';

/// Settings → Fun facts — compact curiosity cabinet.
class SettingsFunFactsScreen extends StatefulWidget {
  const SettingsFunFactsScreen({super.key});

  @override
  State<SettingsFunFactsScreen> createState() => _SettingsFunFactsScreenState();
}

class _SettingsFunFactsScreenState extends State<SettingsFunFactsScreen>
    with TickerProviderStateMixin {
  late final AnimationController _enter;
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _enter.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final facts = appFunFacts();
    final featured =
        facts.firstWhere((f) => f.featured, orElse: () => facts.first);
    final rest = facts.where((f) => !f.featured).toList(growable: false);
    final width = MediaQuery.sizeOf(context).width;
    final cols = width >= 900 ? 3 : 2;

    return SettingsPageScaffold(
      title: 'Fun facts',
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
              child: _Stagger(
                controller: _enter,
                start: 0,
                end: 0.32,
                child: _IntroStrip(
                  title: 'Did you know?',
                  subtitle:
                      'A snapshot of this photo app, counted from the repo.',
                  eyebrow: 'CURIOSITY CABINET',
                  snapshot:
                      'v$funFactsSnapshotVersionLabel · $funFactsGeneratedOnLabel',
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: _Stagger(
                controller: _enter,
                start: 0.08,
                end: 0.42,
                child: _DaysAliveRibbon(
                  fact: featured,
                  daysUnit: 'days',
                  pulse: _pulse,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 36),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: width >= 900 ? 1.55 : 1.42,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  if (index >= rest.length) return null;
                  return _Stagger(
                    controller: _enter,
                    start: 0.18 + index * 0.028,
                    end: 0.52 + index * 0.028,
                    child: _FactChip(
                      fact: rest[index],
                      index: index,
                    ),
                  );
                },
                childCount: rest.length,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stagger extends StatelessWidget {
  const _Stagger({
    required this.controller,
    required this.start,
    required this.end,
    required this.child,
  });

  final AnimationController controller;
  final double start;
  final double end;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(
      parent: controller,
      curve: Interval(
        start.clamp(0.0, 1.0),
        end.clamp(0.0, 1.0),
        curve: Curves.easeOutCubic,
      ),
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

class _IntroStrip extends StatelessWidget {
  const _IntroStrip({
    required this.title,
    required this.subtitle,
    required this.eyebrow,
    required this.snapshot,
  });

  final String title;
  final String subtitle;
  final String eyebrow;
  final String snapshot;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      elevation: 0,
      shadowColor: const Color(0x102C2460),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.94),
              const Color(0xFFF3F0FF).withValues(alpha: 0.96),
              const Color(0xFFEAF6FF).withValues(alpha: 0.94),
            ],
          ),
          border: Border.all(color: const Color(0xFFE4DFF2)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AmlTheme.violet.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      eyebrow,
                      style: TextStyle(
                        fontSize: 9.5,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w800,
                        color: AmlTheme.violet.withValues(alpha: 0.9),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    snapshot,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF8A82A8),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      height: 1.05,
                      color: const Color(0xFF2A2448),
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: Color(0xFF726A8E),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DaysAliveRibbon extends StatelessWidget {
  const _DaysAliveRibbon({
    required this.fact,
    required this.daysUnit,
    required this.pulse,
  });

  final FunFact fact;
  final String daysUnit;
  final AnimationController pulse;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: pulse,
      builder: (context, child) {
        final glow = 0.22 + pulse.value * 0.1;
        return Material(
          color: Colors.transparent,
          elevation: 0,
          shadowColor: AmlTheme.violet.withValues(alpha: glow),
          borderRadius: BorderRadius.circular(22),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                begin: Alignment(-1, -0.8),
                end: Alignment(1.1, 1),
                colors: [
                  Color(0xFF5B4FE0),
                  Color(0xFF7C6FF0),
                  Color(0xFF4FA8E0),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: AmlTheme.violet.withValues(alpha: glow),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: child,
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.22),
                ),
              ),
              child: Text(fact.emoji, style: const TextStyle(fontSize: 22)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fact.label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 0.9,
                      fontWeight: FontWeight.w700,
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    fact.quip,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.3,
                      color: Colors.white.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  fact.value,
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    letterSpacing: -1.4,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  daysUnit,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FactChip extends StatefulWidget {
  const _FactChip({
    required this.fact,
    required this.index,
  });

  final FunFact fact;
  final int index;

  @override
  State<_FactChip> createState() => _FactChipState();
}

class _FactChipState extends State<_FactChip> {
  var _pressed = false;

  @override
  Widget build(BuildContext context) {
    final fact = widget.fact;
    final index = widget.index;
    final tint = AmlTheme.pastels[index.abs() % AmlTheme.pastels.length];
    final accent = [
      AmlTheme.violet,
      AmlTheme.mint,
      AmlTheme.pink,
      AmlTheme.sky,
      AmlTheme.amber,
    ][index.abs() % 5];
    final tilt = ((index % 5) - 2) * 0.004;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: Transform.rotate(
          angle: tilt,
          child: Material(
            color: Colors.white.withValues(alpha: 0.94),
            elevation: 0,
            shadowColor: const Color(0x0C2C2460),
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE8E3F4)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: tint,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            fact.emoji,
                            style: const TextStyle(fontSize: 15),
                          ),
                        ),
                        const Spacer(),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.7),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      fact.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.7,
                        height: 1.05,
                        color: Color(0xFF2A2448),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      fact.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF5E567A),
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      fact.quip,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        height: 1.25,
                        color: Color(0xFF9A93B5),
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
