import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/dispute_onboarding_models.dart';
import '../../services/auth_service.dart';
import '../../services/dispute_onboarding_service.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';

/// Persistent, server-synchronized Role-Specific Onboarding Walkthrough (Mobile + Desktop).
class RoleOnboardingScreen extends StatefulWidget {
  final DisputeOnboardingService? service;

  const RoleOnboardingScreen({super.key, this.service});

  @override
  State<RoleOnboardingScreen> createState() => _RoleOnboardingScreenState();
}

class _RoleOnboardingScreenState extends State<RoleOnboardingScreen> {
  DisputeOnboardingService get _service =>
      widget.service ?? DisputeOnboardingService.instance;

  bool _loading = false;
  bool _saving = false;
  String? _error;
  RoleOnboardingStateModel? _state;
  int _activeIndex = 0;

  @override
  void initState() {
    super.initState();
    if (AuthService.instance.isAuthenticated) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fetched = await _service.fetchOnboardingState();
      if (!mounted) return;
      setState(() {
        _state = fetched;
        _activeIndex = fetched.lastStepIndex;
        _loading = false;
      });
    } on DisputeOnboardingException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _toggleStep(OnboardingStepDefModel step, bool nextVal) async {
    setState(() => _saving = true);
    try {
      final updated = await _service.updateOnboardingState(
        toggleStepKey: step.stepKey,
        stepCompleted: nextVal,
        lastStepIndex: _activeIndex,
      );
      if (!mounted) return;
      setState(() {
        _state = updated;
        _saving = false;
      });
    } on DisputeOnboardingException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _markContinueStep(OnboardingStepDefModel currentStep) async {
    final st = _state;
    if (st == null || _saving) return;
    final nextIdx = _activeIndex + 1 < st.steps.length
        ? _activeIndex + 1
        : _activeIndex;
    setState(() => _saving = true);
    try {
      final updated = await _service.updateOnboardingState(
        toggleStepKey: currentStep.stepKey,
        stepCompleted: true,
        lastStepIndex: nextIdx,
        markCompleted: _activeIndex + 1 >= st.steps.length ? true : null,
      );
      if (!mounted) return;
      setState(() {
        _state = updated;
        _activeIndex = nextIdx;
        _saving = false;
      });
    } on DisputeOnboardingException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _skipOnboarding() async {
    setState(() => _saving = true);
    try {
      await _service.updateOnboardingState(
        lastStepIndex: _activeIndex,
        markSkipped: true,
      );
      if (mounted) Navigator.of(context).pop(false);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _completeAll() async {
    setState(() => _saving = true);
    try {
      final updated = await _service.updateOnboardingState(markCompleted: true);
      if (!mounted) return;
      setState(() {
        _state = updated;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Role walkthrough completed and saved.'),
          backgroundColor: AppColors.primary,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = _state;
    final typo = AppTypography.of(context);
    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(st?.roleTitle ?? 'Role Walkthrough'),
          actions: [
            if (st != null && !st.completed)
              TextButton(
                onPressed: _saving ? null : _skipOnboarding,
                child: const Text('Skip for Now'),
              ),
          ],
        ),
        body: SafeArea(
          child: _loading && st == null
              ? const Center(child: CircularProgressIndicator())
              : _error != null && st == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, style: const TextStyle(color: AppColors.error)),
                        const SizedBox(height: 12),
                        ElevatedButton(onPressed: _load, child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : st == null || st.steps.isEmpty
              ? const SizedBox.shrink()
              : ListView(
                  padding: const EdgeInsets.fromLTRB(
                    0,
                    AppConstants.spacingMd,
                    0,
                    AppConstants.floatingOverlayBottomClearance,
                  ),
                  children: [
                    ResponsivePageContainer(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppCard(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${st.roleTitle} (${st.completedStepsCount}/${st.totalStepsCount} steps)',
                                        style: TextStyle(
                                          fontSize: typo.sectionHeading,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    Chip(
                                      label: Text(
                                        st.completed
                                            ? 'COMPLETED'
                                            : '${st.progressPercentage}%',
                                      ),
                                      backgroundColor: st.completed
                                          ? AppColors.successContainer
                                          : AppColors.secondaryLight,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                LinearProgressIndicator(
                                  value: st.totalStepsCount > 0
                                      ? st.completedStepsCount / st.totalStepsCount
                                      : 0,
                                  minHeight: 8,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                if (st.privacyNotice != null &&
                                    st.privacyNotice!.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: AppColors.surfaceVariant,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      st.privacyNotice!,
                                      style: TextStyle(
                                        fontSize: typo.secondary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (isDesktop)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: _buildChecklistColumn(st),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  flex: 5,
                                  child: _buildActiveStepSpotlight(
                                    context,
                                    st,
                                    st.steps[_activeIndex.clamp(0, st.steps.length - 1)],
                                  ),
                                ),
                              ],
                            )
                          else ...[
                            _buildActiveStepSpotlight(
                              context,
                              st,
                              st.steps[_activeIndex.clamp(0, st.steps.length - 1)],
                            ),
                            const SizedBox(height: 14),
                            _buildChecklistColumn(st),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildActiveStepSpotlight(
    BuildContext context,
    RoleOnboardingStateModel st,
    OnboardingStepDefModel step,
  ) {
    final typo = AppTypography.of(context);
    return AppCard(
      padding: const EdgeInsets.all(18),
      borderSide: const BorderSide(color: AppColors.primary),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Step ${step.order} of ${st.totalStepsCount}',
            style: TextStyle(
              fontSize: typo.secondary,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDark,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            step.title,
            style: TextStyle(
              fontSize: typo.sectionHeading,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            step.description,
            style: TextStyle(fontSize: typo.body, height: 1.45),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                style: AdaptiveButtonStyles.inlinePrimary,
                onPressed: _saving ? null : () => _markContinueStep(step),
                icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                label: Text(
                  _activeIndex + 1 >= st.steps.length
                      ? 'Save & Complete Walkthrough'
                      : 'Complete & Continue',
                ),
              ),
              if (!st.completed)
                OutlinedButton(
                  style: AdaptiveButtonStyles.inlineOutlined,
                  onPressed: _saving ? null : _completeAll,
                  child: const Text('Mark All Complete'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChecklistColumn(RoleOnboardingStateModel st) {
    return Column(
      children: List.generate(st.steps.length, (i) {
        final s = st.steps[i];
        final isSelected = i == _activeIndex;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: AppCard(
            onTap: () => setState(() => _activeIndex = i),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            backgroundColor:
                isSelected ? AppColors.secondaryLight : AppColors.surface,
            child: CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: s.completed,
              onChanged: _saving
                  ? null
                  : (v) {
                      if (v != null) _toggleStep(s, v);
                    },
              title: Text(
                '${s.order}. ${s.title}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                s.actionLabel,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        );
      }),
    );
  }
}
