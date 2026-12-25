import 'package:flutter/material.dart';

/// Responsive typography tokens for KabadiSetu across Mobile, Tablet,
/// Compact Desktop, and Full Desktop (>= 1200px) viewports.
///
/// Desktop (>= 1200px) targets:
/// - Main headings: 32–36px ([mainHeading] = 34)
/// - Section headings: 24–26px ([sectionHeading] = 25)
/// - Card headings: 19–21px ([cardHeading] = 20)
/// - Body text: 17–18px ([body] = 17.5)
/// - Secondary descriptions: 15–16px ([secondary] = 15.5)
/// - Table headers & body: 15–16px ([tableHeader] / [tableBody] = 15.5)
/// - Form labels: 16px ([formLabel] = 16.0)
/// - Input text: 16–18px ([inputText] = 17.0)
/// - Status chips: 13–14px ([statusChip] = 13.5)
/// - Navigation labels: 15–16px ([navLabel] = 15.5)
/// - Buttons: 15–16px ([buttonText] = 15.5)
@immutable
class AppTypography extends ThemeExtension<AppTypography> {
  final double mainHeading;
  final double sectionHeading;
  final double cardHeading;
  final double kpiValue;
  final double body;
  final double secondary;
  final double tableHeader;
  final double tableBody;
  final double formLabel;
  final double inputText;
  final double statusChip;
  final double navLabel;
  final double buttonText;
  final double caption;

  const AppTypography({
    required this.mainHeading,
    required this.sectionHeading,
    required this.cardHeading,
    required this.kpiValue,
    required this.body,
    required this.secondary,
    required this.tableHeader,
    required this.tableBody,
    required this.formLabel,
    required this.inputText,
    required this.statusChip,
    required this.navLabel,
    required this.buttonText,
    required this.caption,
  });

  static const AppTypography mobile = AppTypography(
    mainHeading: 22.0,
    sectionHeading: 18.5,
    cardHeading: 16.5,
    kpiValue: 19.5,
    body: 14.5,
    secondary: 13.0,
    tableHeader: 13.5,
    tableBody: 13.5,
    formLabel: 14.0,
    inputText: 15.0,
    statusChip: 12.0,
    navLabel: 12.5,
    buttonText: 14.5,
    caption: 12.5,
  );

  static const AppTypography tablet = AppTypography(
    mainHeading: 25.0,
    sectionHeading: 21.5,
    cardHeading: 18.0,
    kpiValue: 21.5,
    body: 15.5,
    secondary: 14.0,
    tableHeader: 14.5,
    tableBody: 14.5,
    formLabel: 15.0,
    inputText: 15.5,
    statusChip: 12.5,
    navLabel: 14.0,
    buttonText: 15.0,
    caption: 13.0,
  );

  static const AppTypography compactDesktop = AppTypography(
    mainHeading: 29.0,
    sectionHeading: 23.0,
    cardHeading: 19.0,
    kpiValue: 23.0,
    body: 16.5,
    secondary: 15.0,
    tableHeader: 15.0,
    tableBody: 15.0,
    formLabel: 15.5,
    inputText: 16.5,
    statusChip: 13.0,
    navLabel: 15.0,
    buttonText: 15.0,
    caption: 14.0,
  );

  static const AppTypography desktop = AppTypography(
    mainHeading: 34.0,
    sectionHeading: 25.0,
    cardHeading: 20.0,
    kpiValue: 26.0,
    body: 17.5,
    secondary: 15.5,
    tableHeader: 15.5,
    tableBody: 15.5,
    formLabel: 16.0,
    inputText: 17.0,
    statusChip: 13.5,
    navLabel: 15.5,
    buttonText: 15.5,
    caption: 14.5,
  );

  /// Resolves the typography scale for the given viewport width in logical px.
  static AppTypography fromWidth(double width) {
    if (width >= 1200.0) return desktop;
    if (width > 1024.0) return compactDesktop;
    if (width > 600.0) return tablet;
    return mobile;
  }

  /// Resolves [AppTypography] from [Theme] when available or falls back to [MediaQuery].
  static AppTypography of(BuildContext context) {
    final ext = Theme.of(context).extension<AppTypography>();
    if (ext != null) return ext;
    return fromWidth(MediaQuery.sizeOf(context).width);
  }

  @override
  AppTypography copyWith({
    double? mainHeading,
    double? sectionHeading,
    double? cardHeading,
    double? kpiValue,
    double? body,
    double? secondary,
    double? tableHeader,
    double? tableBody,
    double? formLabel,
    double? inputText,
    double? statusChip,
    double? navLabel,
    double? buttonText,
    double? caption,
  }) {
    return AppTypography(
      mainHeading: mainHeading ?? this.mainHeading,
      sectionHeading: sectionHeading ?? this.sectionHeading,
      cardHeading: cardHeading ?? this.cardHeading,
      kpiValue: kpiValue ?? this.kpiValue,
      body: body ?? this.body,
      secondary: secondary ?? this.secondary,
      tableHeader: tableHeader ?? this.tableHeader,
      tableBody: tableBody ?? this.tableBody,
      formLabel: formLabel ?? this.formLabel,
      inputText: inputText ?? this.inputText,
      statusChip: statusChip ?? this.statusChip,
      navLabel: navLabel ?? this.navLabel,
      buttonText: buttonText ?? this.buttonText,
      caption: caption ?? this.caption,
    );
  }

  @override
  AppTypography lerp(ThemeExtension<AppTypography>? other, double t) {
    if (other is! AppTypography) return this;
    double l(double a, double b) => a + (b - a) * t;
    return AppTypography(
      mainHeading: l(mainHeading, other.mainHeading),
      sectionHeading: l(sectionHeading, other.sectionHeading),
      cardHeading: l(cardHeading, other.cardHeading),
      kpiValue: l(kpiValue, other.kpiValue),
      body: l(body, other.body),
      secondary: l(secondary, other.secondary),
      tableHeader: l(tableHeader, other.tableHeader),
      tableBody: l(tableBody, other.tableBody),
      formLabel: l(formLabel, other.formLabel),
      inputText: l(inputText, other.inputText),
      statusChip: l(statusChip, other.statusChip),
      navLabel: l(navLabel, other.navLabel),
      buttonText: l(buttonText, other.buttonText),
      caption: l(caption, other.caption),
    );
  }
}
