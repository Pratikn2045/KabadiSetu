import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../constants/app_colors.dart';
import '../constants/app_constants.dart';
import 'app_typography.dart';

/// App-wide theme configuration for KabadiSetu adhering to Material 3
/// with viewport-adaptive desktop & mobile typography tokens.
class AppTheme {
  AppTheme._();

  static final Map<String, ThemeData> _tierCache = <String, ThemeData>{};

  static ThemeData get lightTheme => themeForWidth(390.0);

  static ThemeData themeForContext(BuildContext context) {
    return themeForWidth(MediaQuery.sizeOf(context).width);
  }

  static ThemeData themeForWidth(double width) {
    final String tierKey;
    if (width < 600.0) {
      tierKey = 'mobile';
    } else if (width <= 1024.0) {
      tierKey = 'tablet';
    } else if (width < 1200.0) {
      tierKey = 'desktop';
    } else {
      tierKey = 'wideDesktop';
    }
    return _tierCache.putIfAbsent(tierKey, () => _buildThemeForWidth(width));
  }

  static ThemeData _buildThemeForWidth(double width) {
    final typo = AppTypography.fromWidth(width);
    final isWideDesktop = width >= 1200.0;
    final colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.primary,
      onPrimary: AppColors.textWhite,
      primaryContainer: AppColors.secondaryLight,
      onPrimaryContainer: AppColors.primaryDark,
      secondary: AppColors.secondary,
      onSecondary: AppColors.textWhite,
      secondaryContainer: AppColors.accentLight,
      onSecondaryContainer: AppColors.primaryDark,
      tertiary: AppColors.accent,
      onTertiary: AppColors.textPrimary,
      error: AppColors.error,
      onError: AppColors.textWhite,
      errorContainer: AppColors.errorContainer,
      onErrorContainer: AppColors.error,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      surfaceContainerHighest: AppColors.surfaceVariant,
      onSurfaceVariant: AppColors.textSecondary,
      outline: AppColors.border,
      outlineVariant: AppColors.borderLight,
      shadow: Colors.black.withValues(alpha: 0.08),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,
      fontFamily: 'Roboto',
      extensions: [typo],

      // App Bar Styling
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
        ),
        titleTextStyle: TextStyle(
          fontSize: isWideDesktop ? 22 : 18.5,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
          letterSpacing: 0.1,
        ),
      ),

      // Card Theme (CardThemeData for Flutter 3.27+)
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppConstants.radiusMd),
          side: const BorderSide(color: AppColors.borderLight, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
      ),

      // Elevated Buttons (48dp accessible touch height, no global infinite width)
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.textWhite,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          minimumSize: const Size(0, AppConstants.minTouchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppConstants.radiusMd),
          ),
          textStyle: TextStyle(
            fontSize: typo.buttonText,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
      ),

      // Outlined Buttons
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          minimumSize: const Size(0, AppConstants.minTouchTarget),
          side: const BorderSide(color: AppColors.primary, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppConstants.radiusMd),
          ),
          textStyle: TextStyle(
            fontSize: typo.buttonText,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
      ),

      // Text Buttons
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primary,
          minimumSize: const Size(0, AppConstants.minTouchTarget),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          textStyle: TextStyle(
            fontSize: typo.buttonText,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppConstants.radiusSm),
          ),
        ),
      ),

      // DataTable defaults for readable desktop tables
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(
          AppColors.surfaceVariant.withValues(alpha: 0.72),
        ),
        headingTextStyle: TextStyle(
          fontSize: typo.tableHeader,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
        dataTextStyle: TextStyle(
          fontSize: typo.tableBody,
          fontWeight: FontWeight.w400,
          color: AppColors.textPrimary,
          height: 1.45,
        ),
        headingRowHeight: isWideDesktop ? 56 : 50,
        dataRowMinHeight: isWideDesktop ? 58 : 52,
        dataRowMaxHeight: double.infinity,
      ),

      // Chip, TabBar, Navigation & ListTile typography
      chipTheme: ChipThemeData(
        labelStyle: TextStyle(
          fontSize: typo.statusChip,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelStyle: TextStyle(
          fontSize: typo.navLabel,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: TextStyle(
          fontSize: typo.navLabel,
          fontWeight: FontWeight.w500,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            fontSize: typo.navLabel,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        selectedLabelTextStyle: TextStyle(
          fontSize: typo.navLabel,
          fontWeight: FontWeight.w700,
          color: AppColors.primaryDark,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontSize: typo.navLabel,
          fontWeight: FontWeight.w500,
          color: AppColors.textSecondary,
        ),
      ),
      listTileTheme: ListTileThemeData(
        titleTextStyle: TextStyle(
          fontSize: typo.body,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
          height: 1.35,
        ),
        subtitleTextStyle: TextStyle(
          fontSize: typo.secondary,
          color: AppColors.textSecondary,
          height: 1.4,
        ),
      ),

      // Dialog & BottomSheet defaults
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontSize: typo.cardHeading + 1,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
        contentTextStyle: TextStyle(
          fontSize: typo.body,
          color: AppColors.textPrimary,
          height: 1.45,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppConstants.radiusLg),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),

      // Input Decoration Theme
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: isWideDesktop ? 18 : 16,
        ),
        hintStyle: TextStyle(
          color: AppColors.textTertiary,
          fontSize: typo.secondary,
        ),
        labelStyle: TextStyle(
          color: AppColors.textSecondary,
          fontSize: typo.formLabel,
          fontWeight: FontWeight.w500,
        ),
        floatingLabelStyle: TextStyle(
          color: AppColors.primary,
          fontSize: typo.formLabel,
          fontWeight: FontWeight.w600,
        ),
        helperStyle: TextStyle(
          color: AppColors.textSecondary,
          fontSize: typo.caption,
        ),
        errorStyle: TextStyle(
          color: AppColors.error,
          fontSize: typo.caption,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppConstants.radiusMd),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppConstants.radiusMd),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppConstants.radiusMd),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppConstants.radiusMd),
          borderSide: const BorderSide(color: AppColors.error),
        ),
      ),

      // Centralized Typography Scale (V1.1 Readable Desktop & Mobile System)
      textTheme: TextTheme(
        displayLarge: TextStyle(
          fontSize: typo.mainHeading,
          fontWeight: FontWeight.bold,
          color: AppColors.textPrimary,
          letterSpacing: -0.5,
          height: 1.2,
        ),
        displayMedium: TextStyle(
          fontSize: typo.mainHeading,
          fontWeight: FontWeight.bold,
          color: AppColors.textPrimary,
          letterSpacing: -0.4,
          height: 1.22,
        ),
        headlineMedium: TextStyle(
          fontSize: typo.sectionHeading,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
          letterSpacing: -0.2,
          height: 1.28,
        ),
        headlineSmall: TextStyle(
          fontSize: typo.sectionHeading,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
          height: 1.3,
        ),
        titleLarge: TextStyle(
          fontSize: typo.cardHeading,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
          height: 1.35,
        ),
        titleMedium: TextStyle(
          fontSize: typo.cardHeading,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
          height: 1.35,
        ),
        titleSmall: TextStyle(
          fontSize: typo.body,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
          height: 1.35,
        ),
        bodyLarge: TextStyle(
          fontSize: typo.inputText,
          fontWeight: FontWeight.w400,
          color: AppColors.textPrimary,
          height: 1.5,
        ),
        bodyMedium: TextStyle(
          fontSize: typo.body,
          fontWeight: FontWeight.w400,
          color: AppColors.textPrimary,
          height: 1.48,
        ),
        bodySmall: TextStyle(
          fontSize: typo.secondary,
          fontWeight: FontWeight.w400,
          color: AppColors.textSecondary,
          height: 1.42,
        ),
        labelLarge: TextStyle(
          fontSize: typo.buttonText,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
        labelMedium: TextStyle(
          fontSize: typo.statusChip,
          fontWeight: FontWeight.w600,
          color: AppColors.textSecondary,
          letterSpacing: 0.1,
        ),
      ),
    );
  }
}
