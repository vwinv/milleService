import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/services/utilities.dart';

class _OnboardingSlide {
  final String image;
  final String line1;
  final String line2;
  final String line3;
  final int highlightIndex;
  final String body;

  const _OnboardingSlide({
    required this.image,
    required this.line1,
    required this.line2,
    required this.line3,
    required this.highlightIndex,
    required this.body,
  });
}

const _slides = [
  _OnboardingSlide(
    image: 'onboarding_pro.png',
    line1: 'onboarding_1_l1',
    line2: 'onboarding_1_l2',
    line3: 'onboarding_1_l3',
    highlightIndex: 1,
    body: 'onboarding_1_body',
  ),
  _OnboardingSlide(
    image: 'onboarding_verified.png',
    line1: 'onboarding_2_l1',
    line2: 'onboarding_2_l2',
    line3: 'onboarding_2_l3',
    highlightIndex: 1,
    body: 'onboarding_2_body',
  ),
  _OnboardingSlide(
    image: 'onboarding_track.png',
    line1: 'onboarding_3_l1',
    line2: 'onboarding_3_l2',
    line3: 'onboarding_3_l3',
    highlightIndex: 2,
    body: 'onboarding_3_body',
  ),
];

class Welcome extends StatefulWidget {
  const Welcome({super.key});

  @override
  State<Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<Welcome> {
  static const _navy = Color(0xFF020B51);
  static const _background = Color(0xFFEEF2FE);
  static const _muted = Color(0xFF8B8EA3);
  static const _marker = Color(0xFFF6C431);

  final _pageController = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goNext() {
    if (_index >= _slides.length - 1) {
      AppNavigation.continueAfterOnboarding(context);
      return;
    }
    _pageController.nextPage(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _index == _slides.length - 1;

    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            PageView.builder(
              controller: _pageController,
              itemCount: _slides.length,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (context, index) => _OnboardingPage(
                slide: _slides[index],
                index: index,
                navy: _navy,
                muted: _muted,
                marker: _marker,
                onNext: _goNext,
              ),
            ),
            if (!isLast)
              Positioned(
                top: 8,
                right: 16,
                child: _HeaderChip(
                  navy: _navy,
                  onTap: () => AppNavigation.continueAfterOnboarding(context),
                  child: Text(
                    'onboarding_skip'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HeaderChip extends StatelessWidget {
  final Widget child;
  final Color navy;
  final VoidCallback? onTap;

  const _HeaderChip({
    required this.child,
    required this.navy,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: child,
        ),
      ),
    );
  }
}

class _OnboardingPage extends StatelessWidget {
  final _OnboardingSlide slide;
  final int index;
  final Color navy;
  final Color muted;
  final Color marker;
  final VoidCallback onNext;

  const _OnboardingPage({
    required this.slide,
    required this.index,
    required this.navy,
    required this.muted,
    required this.marker,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final isLast = index == _slides.length - 1;
    final titleStyle = TextStyle(
      color: navy,
      fontSize: 26,
      height: 1.15,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.3,
    );
    final lines = [slide.line1, slide.line2, slide.line3];

    return LayoutBuilder(
      builder: (context, constraints) {
        final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
        final whiteHeight = constraints.maxHeight * 0.5;
        return Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, hero) {
                  return OverflowBox(
                    alignment: Alignment.topCenter,
                    minWidth: hero.maxWidth,
                    maxWidth: hero.maxWidth,
                    minHeight: hero.maxHeight,
                    maxHeight: hero.maxHeight + 28,
                    child: SizedBox(
                      width: hero.maxWidth,
                      height: hero.maxHeight + 28,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 60, 8, 0),
                        child: Image.asset(
                          '${Utilities().imagePath}${slide.image}',
                          fit: BoxFit.contain,
                          alignment: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            SizedBox(
              height: whiteHeight,
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(28, 22, 28, 12 + bottomInset),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            for (var i = 0; i < lines.length; i++)
                              _TitleLine(
                                text: lines[i].tr(),
                                style: titleStyle,
                                highlight: i == slide.highlightIndex,
                                marker: marker,
                              ),
                            const SizedBox(height: 12),
                            Text(
                              slide.body.tr(),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: muted,
                                fontSize: 14.5,
                                height: 1.4,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(_slides.length, (i) {
                        final active = i == index;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: active ? 22 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: active ? navy : const Color(0xFFE3E6EF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: isLast ? double.infinity : 220,
                      height: 54,
                      child: FilledButton(
                        key: ValueKey('onboarding_primary_$index'),
                        onPressed: onNext,
                        style: FilledButton.styleFrom(
                          backgroundColor: navy,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: Text(
                          isLast ? 'welcome_start'.tr() : 'onboarding_next'.tr(),
                        ),
                      ),
                    ),
                    if (isLast)
                      TextButton(
                        onPressed: () => AppNavigation.goLogin(context),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        child: Text(
                          'onboarding_has_account'.tr(),
                          style: TextStyle(
                            color: navy,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TitleLine extends StatelessWidget {
  final String text;
  final TextStyle style;
  final bool highlight;
  final Color marker;

  const _TitleLine({
    required this.text,
    required this.style,
    required this.highlight,
    required this.marker,
  });

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      textAlign: TextAlign.center,
      softWrap: false,
      style: style,
    );
    if (!highlight) return label;
    return Center(
      child: UnconstrainedBox(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -2,
              right: -2,
              top: 13,
              height: 11,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: marker,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            label,
          ],
        ),
      ),
    );
  }
}
