import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/local_storage.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../widgets/maps/location_picker_sheet.dart';
import '../../widgets/responsive_layout.dart';
import '../auth/login_screen.dart';
import '../disputes/dispute_centre_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../onboarding/role_onboarding_screen.dart';
import '../recyclers/recyclers_screen.dart';
import '../worker_welfare/worker_hub_screen.dart';

/// Profile and account management screen backed by real user session state.
class ProfileScreen extends StatefulWidget {
  final bool embeddedInShell;

  const ProfileScreen({super.key, this.embeddedInShell = false});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _isUpdating = false;

  static const List<MapEntry<String, String>> _languageOptions = [
    MapEntry('en', 'English'),
    MapEntry('hi', 'Hindi (हिन्दी)'),
    MapEntry('mr', 'Marathi (मराठी)'),
  ];

  static const List<MapEntry<String, String>> _collectorSubtypes = [
    MapEntry('independent_collector', 'Independent Collector'),
    MapEntry('door_to_door_collector', 'Door-to-Door Collector'),
    MapEntry('waste_picker', 'Waste Picker'),
    MapEntry('scrap_aggregator', 'Scrap Aggregator'),
    MapEntry('sorting_worker', 'Sorting & Segregation Worker'),
  ];

  Future<void> _openEditProfileDialog(UserModel user) async {
    final nameController = TextEditingController(text: user.name);
    final phoneController = TextEditingController(text: user.phone ?? '');
    final cityController = TextEditingController(text: user.city ?? '');
    final areaController = TextEditingController(text: user.area ?? '');
    final pickupAddressCtrl = TextEditingController(
      text: user.pickupAddress ?? '',
    );
    final pickupPrefsCtrl = TextEditingController(
      text: user.pickupPreferences ?? '',
    );
    String preferredLanguage = user.preferredLanguage;
    bool notificationsEnabled = user.notificationsEnabled;
    String collectorSubtype = user.collectorSubtype ?? 'independent_collector';

    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlg) => ResponsiveDialog(
            title: 'Edit Role Profile & Preferences',
            content: Column(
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
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue:
                      _languageOptions.any((e) => e.key == preferredLanguage)
                          ? preferredLanguage
                          : 'en',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Preferred Language',
                  ),
                  items: _languageOptions
                      .map(
                        (e) =>
                            DropdownMenuItem(value: e.key, child: Text(e.value)),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => preferredLanguage = v);
                  },
                ),
                if (user.role == UserRole.household) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: pickupAddressCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Default Doorstep Pickup Address',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: pickupPrefsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Pickup Time & Gate Preferences',
                    ),
                  ),
                ],
                if (user.role == UserRole.kabadiwala) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue:
                        _collectorSubtypes.any((e) => e.key == collectorSubtype)
                            ? collectorSubtype
                            : 'independent_collector',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Collector Work Category',
                    ),
                    items: _collectorSubtypes
                        .map(
                          (e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(e.value),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlg(() => collectorSubtype = v);
                    },
                  ),
                ],
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Pickup & Auction Notifications'),
                  value: notificationsEnabled,
                  onChanged: (v) => setDlg(() => notificationsEnabled = v),
                ),
              ],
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
        ),
      );

      if (saved != true || !mounted) return;
      setState(() => _isUpdating = true);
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
        preferredLanguage: preferredLanguage,
        notificationsEnabled: notificationsEnabled,
        pickupAddress: user.role == UserRole.household
            ? pickupAddressCtrl.text.trim()
            : null,
        pickupPreferences: user.role == UserRole.household
            ? pickupPrefsCtrl.text.trim()
            : null,
        collectorSubtype: user.role == UserRole.kabadiwala
            ? collectorSubtype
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
      nameController.dispose();
      phoneController.dispose();
      cityController.dispose();
      areaController.dispose();
      pickupAddressCtrl.dispose();
      pickupPrefsCtrl.dispose();
      if (mounted) {
        setState(() => _isUpdating = false);
      }
    }
  }

  Future<void> _openChangePasswordDialog() async {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? err;
    bool busy = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Change Passphrase'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: currentCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Current Password / Passphrase',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'New Passphrase (15-128 chars)',
                      helperText: 'Memorable multi-word passphrases encouraged',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: confirmCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Confirm New Passphrase',
                    ),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      err!,
                      style: TextStyle(
                        color: AppColors.error,
                        fontSize: AppTypography.of(ctx).secondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (newCtrl.text.length < 15) {
                        setDlg(() => err = 'New passphrase must be at least 15 characters.');
                        return;
                      }
                      if (newCtrl.text != confirmCtrl.text) {
                        setDlg(() => err = 'Passphrases do not match.');
                        return;
                      }
                      setDlg(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        await AuthService.instance.changePassword(
                          currentPassword: currentCtrl.text,
                          newPassword: newCtrl.text,
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Passphrase updated cleanly.'),
                            ),
                          );
                        }
                      } on AuthException catch (e) {
                        setDlg(() {
                          busy = false;
                          err = e.message;
                        });
                      }
                    },
              child: Text(busy ? 'Saving...' : 'Update Passphrase'),
            ),
          ],
        ),
      ),
    );
    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
  }

  Future<void> _openAdminMfaDialog() async {
    try {
      final setup = await AuthService.instance.setupAdminMfa();
      if (!mounted) return;
      final secret = (setup['secret'] ?? '').toString();
      final codeCtrl = TextEditingController();
      String? err;
      bool busy = false;
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlg) => ResponsiveDialog(
            title: 'Configure Admin TOTP MFA',
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Add this secret key in your authenticator app (Google Authenticator, 1Password, or Bitwarden), then enter the 6-digit code to activate MFA:',
                  style: TextStyle(fontSize: AppTypography.of(ctx).secondary),
                ),
                const SizedBox(height: 10),
                SelectableText(
                  secret,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                    fontSize: AppTypography.of(ctx).body,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: codeCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: const InputDecoration(
                    labelText: '6-digit Verification Code',
                    counterText: '',
                  ),
                ),
                if (err != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    err!,
                    style: TextStyle(
                      color: AppColors.error,
                      fontSize: AppTypography.of(ctx).secondary,
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
              ElevatedButton(
                onPressed: busy
                    ? null
                    : () async {
                        setDlg(() {
                          busy = true;
                          err = null;
                        });
                        try {
                          await AuthService.instance.verifyAdminMfa(codeCtrl.text);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (mounted) {
                            setState(() {});
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Admin MFA activated.')),
                            );
                          }
                        } on AuthException catch (e) {
                          setDlg(() {
                            busy = false;
                            err = e.message;
                          });
                        }
                      },
                child: Text(busy ? 'Verifying...' : 'Activate MFA'),
              ),
            ],
          ),
        ),
      );
      codeCtrl.dispose();
    } on AuthException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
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
    final suppressInnerAppBar =
        widget.embeddedInShell && ScreenSize.of(context) != ScreenSize.mobile;

    final bodyContent = SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingLg,
          0,
          widget.embeddedInShell
              ? AppConstants.floatingOverlayBottomClearance
              : AppConstants.spacingLg,
        ),
        child: ResponsivePageContainer(
          desktopMaxWidth: AppConstants.desktopMaxWidth,
          child: ResponsiveSplitView(
            primaryFlex: 4,
            secondaryFlex: 5,
            splitMinWidth: 900,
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
                          _isUpdating
                              ? 'Updating...'
                              : 'Edit Profile & Preferences',
                        ),
                      ),
                      const SizedBox(height: AppConstants.spacingSm),
                      OutlinedButton.icon(
                        onPressed: _openChangePasswordDialog,
                        icon: const Icon(Icons.password_rounded),
                        label: const Text('Change Passphrase'),
                      ),
                      if (user.role == UserRole.household ||
                          user.role == UserRole.kabadiwala ||
                          user.role == UserRole.recycler) ...[
                        const SizedBox(height: AppConstants.spacingSm),
                        OutlinedButton.icon(
                          onPressed: () => LocationPickerSheet.show(
                            context,
                            manageSavedLocationsOnly: true,
                            initialCity: user.city,
                            initialArea: user.area,
                            title: user.role == UserRole.recycler
                                ? 'Manage Facility Locations'
                                : (user.role == UserRole.kabadiwala
                                      ? 'Manage Base & Work Locations'
                                      : 'Manage Saved Pickup Locations'),
                          ),
                          icon: const Icon(Icons.map_outlined),
                          label: Text(
                            user.role == UserRole.recycler
                                ? 'Saved Facility Locations'
                                : (user.role == UserRole.kabadiwala
                                      ? 'Saved Base Locations'
                                      : 'Saved Pickup Locations'),
                          ),
                        ),
                      ],
                      if (user.role == UserRole.kabadiwala) ...[
                        const SizedBox(height: AppConstants.spacingSm),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            PageTransitions.slideFadeRoute(
                              const WorkerHubScreen(),
                            ),
                          ),
                          icon: const Icon(Icons.health_and_safety_outlined),
                          label: const Text('Worker Profile & Training'),
                        ),
                      ],
                      if (user.role == UserRole.recycler) ...[
                        const SizedBox(height: AppConstants.spacingSm),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            PageTransitions.slideFadeRoute(
                              const RecyclersScreen(),
                            ),
                          ),
                          icon: const Icon(Icons.factory_outlined),
                          label: const Text(
                            'Manage Facility & Verification Evidence',
                          ),
                        ),
                      ],
                      if (user.role == UserRole.admin) ...[
                        const SizedBox(height: AppConstants.spacingSm),
                        OutlinedButton.icon(
                          onPressed: _openAdminMfaDialog,
                          icon: const Icon(Icons.security_rounded),
                          label: Text(
                            user.mfaEnabled
                                ? 'Reconfigure Admin MFA (Enabled)'
                                : 'Enable Admin MFA (Recommended)',
                          ),
                        ),
                      ],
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
                    if (!isGuest) ...[
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          PageTransitions.slideFadeRoute(
                            const DisputeCentreScreen(),
                          ),
                        ),
                        icon: const Icon(Icons.report_problem_outlined),
                        label: const Text('Complaint & Dispute Centre'),
                      ),
                      const SizedBox(height: AppConstants.spacingSm),
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          PageTransitions.slideFadeRoute(
                            const RoleOnboardingScreen(),
                          ),
                        ),
                        icon: const Icon(Icons.checklist_rtl_rounded),
                        label: const Text('Role Onboarding Walkthrough'),
                      ),
                      const SizedBox(height: AppConstants.spacingSm),
                    ],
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
      );

    if (suppressInnerAppBar) {
      return Theme(
        data: AppTheme.themeForContext(context),
        child: Material(
          color: AppColors.background,
          child: bodyContent,
        ),
      );
    }

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('My Profile'),
          automaticallyImplyLeading: false,
        ),
        body: bodyContent,
      ),
    );
  }
}
