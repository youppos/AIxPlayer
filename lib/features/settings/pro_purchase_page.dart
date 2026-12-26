import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/pro_features.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_themes.dart';
import '../../core/ui/quick_snackbar.dart';

/// Dedicated overview page showing AIxPlayer Pro advantages, current
/// promotional pricing, and how to obtain an offline license key
/// (official QQ group for Chinese locales, GitHub Issues for all other locales).
class ProPurchasePage extends ConsumerWidget {
  const ProPurchasePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final s = l10n.s;
    final tokens = AppThemeTokens.of(context);
    final surfaceColor = Theme.of(context).colorScheme.surface;
    final accent = Theme.of(context).colorScheme.primary;
    final license = ref.watch(appPreferencesProvider).verifiedProLicense;
    final isChinese = l10n.isChinese;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.proTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
        children: [
          // Hero Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [
                  Colors.amber.withValues(alpha: 0.22),
                  accent.withValues(alpha: 0.12),
                  surfaceColor,
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.amber.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.workspace_premium_rounded,
                        color: Colors.amber,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.proLifetimeMember,
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.proHeroSubtitle,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  license != null
                      ? s.proActivatedStatus(
                          license.localizedTierDisplayName(l10n),
                          license.id,
                        )
                      : s.proPromoBanner,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: license != null ? accent : Colors.amber,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Pro Advantages
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: tokens.hairlineSeparator),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.proBenefitsTitle,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                _BenefitRow(
                  icon: Icons.folder_off_outlined,
                  title: s.proBenefitVaultTitle,
                  subtitle: s.proBenefitVaultSub,
                ),
                const SizedBox(height: 12),
                _BenefitRow(
                  icon: Icons.auto_awesome_outlined,
                  title: s.proBenefitAiTitle,
                  subtitle: s.proBenefitAiSub,
                ),
                const SizedBox(height: 12),
                _BenefitRow(
                  icon: Icons.palette_outlined,
                  title: s.proBenefitThemesTitle,
                  subtitle: s.proBenefitThemesSub,
                ),
                const SizedBox(height: 12),
                _BenefitRow(
                  icon: Icons.bolt_rounded,
                  title: s.proBenefitDownloadsTitle,
                  subtitle: s.proBenefitDownloadsSub,
                ),
                const SizedBox(height: 12),
                _BenefitRow(
                  icon: Icons.cloud_upload_outlined,
                  title: s.proBenefitNasUploadTitle,
                  subtitle: s.proBenefitNasUploadSub,
                ),
                const SizedBox(height: 12),
                _BenefitRow(
                  icon: Icons.analytics_outlined,
                  title: s.proBenefitStatsTitle,
                  subtitle: s.proBenefitStatsSub,
                ),
                const SizedBox(height: 12),
                _BenefitRow(
                  icon: Icons.groups_outlined,
                  title: s.proBenefitPriorityTitle,
                  subtitle: s.proBenefitPrioritySub,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Promotional pricing
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: tokens.hairlineSeparator),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.proPromoSectionTitle,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  s.proPromoSectionSub,
                  style: TextStyle(fontSize: 12, color: tokens.mutedText),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.24),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                s.proPromoTag,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.amber,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              s.proPromoPermanentNote,
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text(
                            '¥4.9',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: Colors.amber,
                              height: 1.1,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.proPromoOriginalPrice,
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.mutedText,
                              decoration: TextDecoration.lineThrough,
                              decorationColor: tokens.mutedText,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Contact channel (QQ group for Chinese, GitHub Issues for all other locales)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isChinese ? Icons.forum_outlined : Icons.code_rounded,
                      size: 18,
                      color: accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.proHowToBuyTitle,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  isChinese ? s.proHowToBuyStepsZh : s.proHowToBuyStepsIntl,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: tokens.mutedText,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: tokens.secondaryFill,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          isChinese
                              ? s.proOfficialQqGroup(kCommunityQqGroup)
                              : s.proOfficialGithubLabel(
                                  kGithubLicenseContactUrl,
                                ),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        key: const Key('pro_purchase_copy_qq_inline'),
                        onPressed: () {
                          final value = isChinese
                              ? kCommunityQqGroup
                              : kGithubLicenseContactUrl;
                          Clipboard.setData(ClipboardData(text: value));
                          showQuickFeedbackSnackBar(
                            ScaffoldMessenger.of(context),
                            message: isChinese
                                ? s.proCopiedQqGroup(kCommunityQqGroup)
                                : s.proCopiedGithubGuide(
                                    kGithubLicenseContactUrl,
                                  ),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: Text(s.commonCopy),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('pro_purchase_copy_qq_button'),
                    onPressed: () {
                      final value = isChinese
                          ? kCommunityQqGroup
                          : kGithubLicenseContactUrl;
                      Clipboard.setData(ClipboardData(text: value));
                      showQuickFeedbackSnackBar(
                        ScaffoldMessenger.of(context),
                        message: isChinese
                            ? s.proCopiedQqGroupGuide(kCommunityQqGroup)
                            : s.proCopiedGithubGuide(kGithubLicenseContactUrl),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: Text(
                      isChinese ? s.proCopyQqBuyBtn : s.proCopyGithubBtn,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('pro_purchase_enter_code_button'),
                    onPressed: () => showProActivationDialog(context),
                    icon: const Icon(Icons.vpn_key_outlined, size: 18),
                    label: Text(s.proEnterExistingKeyBtn),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BenefitRow extends StatelessWidget {
  const _BenefitRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final tokens = AppThemeTokens.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 18, color: accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: tokens.mutedText),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
