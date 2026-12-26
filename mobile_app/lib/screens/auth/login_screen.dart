import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/responsive_layout.dart';
import '../admin/admin_dashboard_screen.dart';
import '../home/home_screen.dart';

/// Authentication screen supporting backend JWT Sign In, Registration, and Guest preview.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _identifierController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _cityController = TextEditingController();
  final _areaController = TextEditingController();

  bool _isRegisterMode = false;
  UserRole _selectedRole = UserRole.household;
  String _collectorSubtype = 'independent_collector';
  bool _showMfaField = false;
  final _mfaCodeController = TextEditingController();
  bool _obscurePassword = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  static const List<UserRole> _selfRegisterRoles = [
    UserRole.household,
    UserRole.kabadiwala,
    UserRole.recycler,
  ];

  static const List<MapEntry<String, String>> _collectorSubtypes = [
    MapEntry('independent_collector', 'Independent Collector'),
    MapEntry('door_to_door_collector', 'Door-to-Door Collector'),
    MapEntry('waste_picker', 'Waste Picker'),
    MapEntry('scrap_aggregator', 'Scrap Aggregator'),
    MapEntry('sorting_worker', 'Sorting & Segregation Worker'),
  ];

  @override
  void dispose() {
    _nameController.dispose();
    _identifierController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _cityController.dispose();
    _areaController.dispose();
    _mfaCodeController.dispose();
    super.dispose();
  }

  void _toggleMode(bool registerMode) {
    setState(() {
      _isRegisterMode = registerMode;
      _errorMessage = null;
      if (registerMode) _showMfaField = false;
    });
  }

  Future<void> _submitAuth() async {
    if (_isSubmitting) return;
    setState(() => _errorMessage = null);
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);
    try {
      if (_isRegisterMode) {
        final contact = _identifierController.text.trim();
        final phoneExtra = _phoneController.text.trim();
        final String? email = contact.isNotEmpty
            ? (contact.contains('@') ? contact : null)
            : null;
        final String? phone = phoneExtra.isNotEmpty
            ? phoneExtra
            : (!contact.contains('@') && contact.isNotEmpty ? contact : null);

        await AuthService.instance.register(
          fullName: _nameController.text.trim(),
          email: email,
          phone: phone,
          password: _passwordController.text,
          role: _selectedRole,
          collectorSubtype: _selectedRole == UserRole.kabadiwala
              ? _collectorSubtype
              : null,
          city: _cityController.text.trim().isNotEmpty
              ? _cityController.text.trim()
              : null,
          area: _areaController.text.trim().isNotEmpty
              ? _areaController.text.trim()
              : null,
        );
      } else {
        await AuthService.instance.signIn(
          emailOrPhone: _identifierController.text.trim(),
          password: _passwordController.text,
          mfaCode: _showMfaField && _mfaCodeController.text.trim().isNotEmpty
              ? _mfaCodeController.text.trim()
              : null,
        );
      }

      final signedInUser = AuthService.instance.currentUser;
      if (!mounted) return;
      final Widget targetScreen = signedInUser?.role == UserRole.admin
          ? const AdminDashboardScreen()
          : const HomeScreen();
      Navigator.of(context)
          .pushReplacement(PageTransitions.fadeRoute(targetScreen));
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _openPasswordResetDialog() async {
    final idCtrl = TextEditingController(text: _identifierController.text.trim());
    final tokenCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    bool tokenStep = false;
    bool busy = false;
    String? dialogMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => ResponsiveDialog(
          title: 'Reset Password',
          maxWidth: 420,
          disposeOnUnmount: [idCtrl, tokenCtrl, newPassCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tokenStep
                    ? 'Enter the reset token issued by your administrator and a new password (minimum 15 characters).'
                    : 'Request an expiring password reset token for your registered email or phone.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              if (!tokenStep)
                TextField(
                  controller: idCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Email or Phone',
                  ),
                )
              else ...[
                TextField(
                  controller: tokenCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Reset Token',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newPassCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'New Password (minimum 15 characters)',
                  ),
                ),
              ],
              if (dialogMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  dialogMsg!,
                  style: TextStyle(
                    fontSize: AppTypography.of(ctx).secondary,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => setDlg(() => tokenStep = !tokenStep),
              child: Text(tokenStep ? 'Request Token' : 'I Have a Token'),
            ),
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
                        dialogMsg = null;
                      });
                      try {
                        if (!tokenStep) {
                          final msg = await AuthService.instance
                              .requestPasswordReset(idCtrl.text.trim());
                          setDlg(() {
                            busy = false;
                            dialogMsg = msg;
                            tokenStep = true;
                          });
                        } else {
                          if (newPassCtrl.text.length < 15) {
                            setDlg(() {
                              busy = false;
                              dialogMsg =
                                  'Password must be at least 15 characters.';
                            });
                            return;
                          }
                          await AuthService.instance.confirmPasswordReset(
                            token: tokenCtrl.text.trim(),
                            newPassword: newPassCtrl.text,
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Password updated. You can now sign in.',
                                ),
                              ),
                            );
                          }
                        }
                      } on AuthException catch (e) {
                        setDlg(() {
                          busy = false;
                          dialogMsg = e.message;
                        });
                      }
                    },
              child: Text(tokenStep ? 'Confirm Reset' : 'Request Reset'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _continueAsGuest() async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });
    await AuthService.instance.continueAsGuest();
    if (!mounted) return;
    Navigator.of(context)
        .pushReplacement(PageTransitions.fadeRoute(const HomeScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    final authColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: AppLogo(size: 64, showText: false)),
        const SizedBox(height: AppConstants.spacingMd),
        Text(
          _isRegisterMode ? 'Create Account' : AppStrings.welcomeBack,
          style: textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppConstants.spacingXs),
        Text(
          _isRegisterMode
              ? 'Register with your KabadiSetu ecosystem role'
              : AppStrings.loginSubtitle,
          style: textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppConstants.spacingLg),

        // Sign In / Register Mode Switcher
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: AppColors.surfaceVariant,
            borderRadius: BorderRadius.circular(AppConstants.radiusMd),
          ),
          child: Row(
            children: [
              Expanded(
                child: _ModeTabButton(
                  label: AppStrings.login,
                  selected: !_isRegisterMode,
                  onTap: () => _toggleMode(false),
                ),
              ),
              Expanded(
                child: _ModeTabButton(
                  label: 'Register',
                  selected: _isRegisterMode,
                  onTap: () => _toggleMode(true),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppConstants.spacingMd),

        // Role Selector is strictly for Register mode — Sign In routes from backend RBAC.
        if (_isRegisterMode) ...[
          Text(
            'Select Account Role',
            style: textTheme.labelMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppConstants.spacingSm),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _selfRegisterRoles.map((role) {
              final selected = _selectedRole == role;
              return ChoiceChip(
                label: Text(role.displayLabel),
                selected: selected,
                onSelected: (_) {
                  setState(() => _selectedRole = role);
                },
                selectedColor: AppColors.primary.withValues(alpha: 0.14),
                labelStyle: textTheme.labelMedium?.copyWith(
                  color: selected ? AppColors.primary : AppColors.textPrimary,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              );
            }).toList(),
          ),
          if (_selectedRole == UserRole.kabadiwala) ...[
            const SizedBox(height: AppConstants.spacingSm),
            DropdownButtonFormField<String>(
              initialValue: _collectorSubtype,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Collector Type (optional)',
              ),
              items: _collectorSubtypes
                  .map(
                    (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _collectorSubtype = v);
              },
            ),
          ],
          const SizedBox(height: AppConstants.spacingMd),
        ],

        if (_errorMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(AppConstants.spacingSm),
            decoration: BoxDecoration(
              color: AppColors.errorContainer,
              borderRadius: BorderRadius.circular(AppConstants.radiusSm),
              border: Border.all(color: AppColors.error.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: AppColors.error,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _errorMessage!,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppConstants.spacingMd),
        ],

        Form(
          key: _formKey,
          child: Column(
            children: [
              if (_isRegisterMode) ...[
                TextFormField(
                  controller: _nameController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Full Name',
                    hintText: 'e.g. Aarav Sharma',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                  validator: (val) {
                    if (!_isRegisterMode) return null;
                    if (val == null || val.trim().length < 2) {
                      return 'Enter at least 2 characters for full name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppConstants.spacingMd),
              ],
              TextFormField(
                controller: _identifierController,
                textInputAction: TextInputAction.next,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: _isRegisterMode
                      ? 'Email Address (optional if phone given)'
                      : AppStrings.emailOrPhone,
                  hintText: _isRegisterMode
                      ? 'email@example.com'
                      : 'email@example.com or +919876543210',
                  prefixIcon: const Icon(Icons.alternate_email_rounded),
                ),
                validator: (val) {
                  final trimmed = (val ?? '').trim();
                  if (!_isRegisterMode) {
                    if (trimmed.length < 3) {
                      return 'Please enter your email or phone number';
                    }
                    return null;
                  }
                  final phoneVal = _phoneController.text.trim();
                  if (trimmed.isEmpty && phoneVal.isEmpty) {
                    return 'Enter an email address or a phone number below';
                  }
                  if (trimmed.isNotEmpty &&
                      (!trimmed.contains('@') ||
                          !trimmed.split('@').last.contains('.'))) {
                    return 'Enter a valid email address';
                  }
                  return null;
                },
              ),
              if (_isRegisterMode) ...[
                const SizedBox(height: AppConstants.spacingMd),
                TextFormField(
                  controller: _phoneController,
                  textInputAction: TextInputAction.next,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone Number (optional if email given)',
                    hintText: '+919876543210',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  validator: (val) {
                    if (!_isRegisterMode) return null;
                    final phoneTrimmed = (val ?? '').trim();
                    final emailTrimmed = _identifierController.text.trim();
                    if (phoneTrimmed.isEmpty) {
                      return emailTrimmed.isEmpty
                          ? 'Enter a valid phone number or email address above'
                          : null;
                    }
                    final digits = phoneTrimmed.replaceAll(RegExp(r'\D'), '');
                    if (digits.length < 8 || digits.length > 15) {
                      return 'Phone number must contain 8 to 15 digits';
                    }
                    return null;
                  },
                ),
              ],
              const SizedBox(height: AppConstants.spacingMd),
              TextFormField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                textInputAction: _isRegisterMode
                    ? TextInputAction.next
                    : TextInputAction.done,
                onFieldSubmitted: (_) {
                  if (!_isRegisterMode) _submitAuth();
                },
                decoration: InputDecoration(
                  labelText: _isRegisterMode
                      ? 'Password (minimum 15 characters)'
                      : AppStrings.password,
                  helperText: _isRegisterMode
                      ? 'Create a strong password (15–128 characters)'
                      : null,
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () {
                      setState(() => _obscurePassword = !_obscurePassword);
                    },
                  ),
                ),
                validator: (val) {
                  if (val == null || val.isEmpty) {
                    return 'Please enter your password';
                  }
                  if (_isRegisterMode && val.length < 15) {
                    return 'Password must be at least 15 characters';
                  }
                  if (_isRegisterMode && val.length > 128) {
                    return 'Password cannot exceed 128 characters';
                  }
                  return null;
                },
              ),
              if (!_isRegisterMode) ...[
                const SizedBox(height: 4),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runAlignment: WrapAlignment.center,
                  spacing: 4,
                  runSpacing: 0,
                  children: [
                    TextButton(
                      onPressed: () =>
                          setState(() => _showMfaField = !_showMfaField),
                      child: Text(
                        _showMfaField
                            ? 'Hide Admin MFA Code'
                            : 'Admin MFA Code',
                        style: TextStyle(
                          fontSize: AppTypography.of(context).buttonText,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _openPasswordResetDialog,
                      child: Text(
                        'Forgot Password?',
                        style: TextStyle(
                          fontSize: AppTypography.of(context).buttonText,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_showMfaField)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextFormField(
                      controller: _mfaCodeController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: const InputDecoration(
                        labelText: '6-digit Authenticator Code',
                        prefixIcon: Icon(Icons.security_rounded),
                        counterText: '',
                      ),
                    ),
                  ),
              ],
              if (_isRegisterMode) ...[
                const SizedBox(height: AppConstants.spacingMd),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _cityController,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'City (optional)',
                          hintText: 'Pune',
                        ),
                      ),
                    ),
                    const SizedBox(width: AppConstants.spacingSm),
                    Expanded(
                      child: TextFormField(
                        controller: _areaController,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submitAuth(),
                        decoration: const InputDecoration(
                          labelText: 'Area (optional)',
                          hintText: 'Kothrud',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: AppConstants.spacingLg),
        ElevatedButton(
          onPressed: _isSubmitting ? null : _submitAuth,
          child: _isSubmitting
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(_isRegisterMode ? 'Create Account' : AppStrings.login),
        ),
        const SizedBox(height: AppConstants.spacingSm),

        Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'OR',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textTertiary,
                ),
              ),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: AppConstants.spacingSm),

        OutlinedButton(
          onPressed: _isSubmitting ? null : _continueAsGuest,
          child: Text(AppStrings.exploreAsGuest),
        ),
        const SizedBox(height: AppConstants.spacingXs),
        Text(
          'Guest mode allows read-only preview. Sign in or register for saved listings, pickups, and ScrapDNA tracking.',
          style: textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
          textAlign: TextAlign.center,
        ),
      ],
    );

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth > ScreenSize.tabletMax;
            if (!isDesktop) {
              return Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppConstants.spacingLg,
                    vertical: AppConstants.spacingMd,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: authColumn,
                  ),
                ),
              );
            }
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1060),
                  child: ResponsiveSplitView(
                    primaryFlex: 5,
                    secondaryFlex: 5,
                    splitMinWidth: 960,
                    gap: 32,
                    primary: Container(
                      padding: const EdgeInsets.all(36),
                      decoration: BoxDecoration(
                        gradient: AppColors.primaryGradient,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.18),
                            blurRadius: 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const AppLogo(size: 54, showText: false),
                          const SizedBox(height: 24),
                          Text(
                            'KabadiSetu Circular Supply Chain',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: AppTypography.of(context).mainHeading,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Connect households, informal scrap collectors, and verified recyclers with AI waste identification, collective pooling, and ScrapDNA QR custody traceability.',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: AppTypography.of(context).body,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 28),
                          const _LoginFeatureHighlight(
                            icon: Icons.account_balance_wallet_outlined,
                            title: 'Worker-First Business Hub',
                            subtitle: 'Real inventory lots, ledgers & daily cashbook.',
                          ),
                          const SizedBox(height: 14),
                          const _LoginFeatureHighlight(
                            icon: Icons.workspaces_outline,
                            title: 'Collective Scrap Pooling',
                            subtitle: 'Combine compatible scrap with fair share attribution.',
                          ),
                          const SizedBox(height: 14),
                          const _LoginFeatureHighlight(
                            icon: Icons.qr_code_2_rounded,
                            title: 'ScrapDNA Traceability',
                            subtitle: 'Signed chain-of-custody from household to mill.',
                          ),
                        ],
                      ),
                    ),
                    secondary: Container(
                      padding: const EdgeInsets.all(32),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppColors.borderLight),
                      ),
                      child: authColumn,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      ),
    );
  }
}

class _LoginFeatureHighlight extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _LoginFeatureHighlight({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: Colors.white, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: AppTypography.of(context).body,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: AppTypography.of(context).secondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModeTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? AppColors.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(AppConstants.radiusSm),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppConstants.radiusSm),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppConstants.minTouchTarget),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: selected ? AppColors.primary : AppColors.textSecondary,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
