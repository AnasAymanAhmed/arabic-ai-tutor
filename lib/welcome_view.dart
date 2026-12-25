import 'package:flutter/material.dart';

class WelcomeView extends StatelessWidget {
  const WelcomeView({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.85, end: 1.0),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutBack,
        builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [Color(0xFF4285F4), Color(0xFF9B72CB)]),
              ),
              child: const Icon(Icons.auto_awesome, size: 42, color: Colors.white),
            ),
            const SizedBox(height: 16),
            const Text('أهلاً بك يا بطل أولى ثانوي',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text('اختر النموذج من الأعلى وابدأ المذاكرة',
                style: TextStyle(color: Colors.grey.shade400)),
          ],
        ),
      ),
    );
  }
}
