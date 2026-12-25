import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/waste_image_picker_service.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_card.dart';

/// Displays the selected/captured waste image with format & size metadata and
/// actions to Analyze Material, Retake / Choose Another Image, or Remove Image.
class ImagePreviewCard extends StatelessWidget {
  final PickedWasteImage image;
  final bool isBusy;
  final VoidCallback onScanMaterial;
  final VoidCallback onRetakeCamera;
  final VoidCallback onChooseAnother;
  final VoidCallback onRemoveImage;

  const ImagePreviewCard({
    super.key,
    required this.image,
    required this.isBusy,
    required this.onScanMaterial,
    required this.onRetakeCamera,
    required this.onChooseAnother,
    required this.onRemoveImage,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(
                minHeight: 220,
                maxHeight: 340,
              ),
              color: AppColors.surfaceVariant,
              child: Image.memory(
                image.bytes,
                fit: BoxFit.contain,
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Metadata row: filename + format/size chip
          Row(
            children: [
              const Icon(
                Icons.image_outlined,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  image.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.secondaryLight,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${image.format} • ${image.formattedSize}',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).statusChip,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Primary CTA: Analyze Material
          AppButton(
            text: 'Analyze Material',
            icon: Icons.auto_awesome_rounded,
            isLoading: isBusy,
            onPressed: isBusy ? null : onScanMaterial,
          ),
          const SizedBox(height: 10),

          // Responsive secondary actions (stacked on narrow mobile viewports)
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 340) {
                return Column(
                  children: [
                    AppButton(
                      text: 'Retake Photo',
                      icon: Icons.camera_alt_outlined,
                      type: AppButtonType.outlined,
                      height: 46,
                      onPressed: isBusy ? null : onRetakeCamera,
                    ),
                    const SizedBox(height: 8),
                    AppButton(
                      text: 'Choose Another',
                      icon: Icons.photo_library_outlined,
                      type: AppButtonType.outlined,
                      height: 46,
                      onPressed: isBusy ? null : onChooseAnother,
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(
                    child: AppButton(
                      text: 'Retake',
                      icon: Icons.camera_alt_outlined,
                      type: AppButtonType.outlined,
                      height: 46,
                      onPressed: isBusy ? null : onRetakeCamera,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppButton(
                      text: 'Choose Another',
                      icon: Icons.photo_library_outlined,
                      type: AppButtonType.outlined,
                      height: 46,
                      onPressed: isBusy ? null : onChooseAnother,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),

          // Remove Image action
          Center(
            child: AppButton(
              text: 'Remove Image',
              icon: Icons.delete_outline_rounded,
              type: AppButtonType.text,
              onPressed: isBusy ? null : onRemoveImage,
            ),
          ),
        ],
      ),
    );
  }
}
