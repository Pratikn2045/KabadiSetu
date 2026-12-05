import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../widgets/app_card.dart';

/// Recyclers and Scrap Collector Directory screen placeholder for Phase 2B.
class RecyclersScreen extends StatelessWidget {
  const RecyclersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Verified Recyclers'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  color: const Color(0xFFE3F2FD),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFF1976D2), width: 2),
                ),
                child: const Icon(
                  Icons.storefront_rounded,
                  size: 64,
                  color: Color(0xFF1976D2),
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Scrap Vendor Marketplace',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Connects households with certified local kabadiwalas for on-demand doorstep scrap collection.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 28),
              AppCard(
                backgroundColor: Colors.white,
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, color: Color(0xFF1976D2)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Assigned Owner: Arya Nivangune (@Aryanivangune3334)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade800,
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

