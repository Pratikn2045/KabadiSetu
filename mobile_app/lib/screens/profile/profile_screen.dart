import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/local_storage.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../widgets/responsive_layout.dart';
import '../auth/login_screen.dart';
import '../onboarding/onboarding_screen.dart';

/// Profile and account management screen backed by real user session state.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _isUpdating = false;

  Future<void> _openEditProfileDialog(UserModel user) async {
    final nameController = TextEditingController(text: user.name);
    final phoneController = TextEditingController(text: user.phone ?? '');
    final cityController = TextEditingController(text: user.city ?? '');
    final areaController = TextEditingController(text: user.area ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Profile'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(labelText: 'Full Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneController,
                decoration: const InputDecoration(labelText: 'Phone Number'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: cityController,
                decoration: const InputDecoration(labelText: 'City'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: areaController,
                decoration: const InputDecoration(labelText: 'Area / Locality'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved != true || !mounted) return;
    setState(() => _isUpdating = true);
    try {
      await AuthService.instance.updateProfile(
        fullName: nameController.text.trim(),
        phone: phoneController.text.trim().isNotEmpty
            ? phoneController.text.trim()
            : null,
        city: cityController.text.trim().isNotEmpty
            ? cityController.text.trim()
            : null,
        area: areaController.text.trim().isNotEmpty
            ? areaController.text.trim()
            : null,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated.')),
      );
      setState(() {});
    } on AuthException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isUpdating = false);
      }
    }
  }

  Future<void> _signOutAndReturnToLogin() async {
    await AuthService.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      PageTransitions.fadeRoute(const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final user = AuthService.instance.currentUser ?? UserModel.guest();
    final isGuest = user.isGuest;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('My Profile'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: AppConstants.spacingLg),
          child: ResponsivePageContainer(
            desktopMaxWidth: 1040,
            child: ResponsiveSplitView(
              primaryFlex: 4,
              secondaryFlex: 5,
              splitMinWidth: 800,
              gap: 20,
              primary: Container(
                padding: const EdgeInsets.all(AppConstants.spacingLg),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppConstants.radiusLg),
                  border: Border.all(color: AppColors.borderLight),
                ),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 36,
                      backgroundColor: isGuest
                          ? AppColors.warningContainer
                          : AppColors.secondaryLight,
                      child: Icon(
                        isGuest
                            ? Icons.person_outline_rounded
                            : Icons.verified_user_outlined,
                        size: 36,
                        color: isGuest ? AppColors.warning : AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: AppConstants.spacingMd),
                    Text(
                      user.name,
                      style: textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user.emailOrPhone,
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppConstants.spacingSm),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        Chip(
                          label: Text(user.role.roleTitle),
                          backgroundColor: AppColors.secondaryLight,
                          labelStyle: textTheme.labelMedium?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Chip(
                          label: Text(
                            isGuest
                                ? 'Guest Preview (Not Signed In)'
                                : (user.isVerified
                                    ? 'Verified Account'
                                    : 'Active Account'),
                          ),
                          backgroundColor: isGuest
                              ? AppColors.warningContainer
                              : AppColors.successContainer,
                          labelStyle: textTheme.labelMedium?.copyWith(
                            color: isGuest
                                ? AppColors.warning
                                : AppColors.success,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if (!isGuest &&
                        (user.city != null || user.area != null)) ...[
                      const SizedBox(height: AppConstants.spacingSm),
                      Text(
                        [user.area, user.city]
                            .where((part) => part != null && part.isNotEmpty)
                            .join(', '),
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              secondary: Container(
                padding: const EdgeInsets.all(AppConstants.spacingMd),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppConstants.radiusLg),
                  border: Border.all(color: AppColors.borderLight),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Account Controls', style: textTheme.titleMedium),
                    const SizedBox(height: AppConstants.spacingSm),
                    if (isGuest) ...[
                      Text(
                        'You are browsing in Guest Preview mode. Sign in or create an account to persist pickups, ScrapDNA passports, and wallet settlements.',
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppConstants.spacingMd),
                      ElevatedButton.icon(
                        onPressed: _signOutAndReturnToLogin,
                        icon: const Icon(Icons.login_rounded),
                        label: const Text('Sign In / Register'),
                      ),
                    ] else ...[
                      OutlinedButton.icon(
                        onPressed: _isUpdating
                            ? null
                            : () => _openEditProfileDialog(user),
                        icon: const Icon(Icons.edit_outlined),
                        label: Text(
                          _isUpdating ? 'Updating...' : 'Edit Profile Details',
                        ),
                      ),
                      const SizedBox(height: AppConstants.spacingSm),
                      OutlinedButton.icon(
                        onPressed: _signOutAndReturnToLogin,
                        icon: const Icon(Icons.logout_rounded),
                        label: const Text('Sign Out'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.error,
                          side: const BorderSide(color: AppColors.error),
                        ),
                      ),
                    ],
                    const Divider(height: 24),
                    TextButton.icon(
                      onPressed: () async {
                        await LocalStorage.resetOnboarding();
                        if (!context.mounted) return;
                        Navigator.of(context).pushReplacement(
                          PageTransitions.fadeRoute(const OnboardingScreen()),
                        );
                      },
                      icon: const Icon(Icons.replay_rounded),
                      label: const Text('Replay Onboarding Walkthrough'),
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
