import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Shared AppBar for secondary / hub-opened screens.
///
/// Mirrors the main header's status-bar boundary (a subtle top hairline +
/// soft surface gradient), displays the Nexora badge, and uses the same
/// rounded-box back button.
class NexoraAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget title;
  final List<Widget>? actions;
  final Color? backgroundColor;
  final PreferredSizeWidget? bottom;
  final VoidCallback? onBack;
  final bool automaticallyImplyLeading;
  final bool? centerTitle;
  final bool showLogo;

  const NexoraAppBar({
    super.key,
    required this.title,
    this.actions,
    this.backgroundColor,
    this.bottom,
    this.onBack,
    this.automaticallyImplyLeading = true,
    this.centerTitle,
    this.showLogo = true,
  });

  @override
  Size get preferredSize => Size.fromHeight(
        kToolbarHeight + 1.0 + (bottom?.preferredSize.height ?? 0.0),
      );

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;
    final baseBg = backgroundColor ?? AppColors.background;
    final topTint = Color.lerp(baseBg, AppColors.surface, 0.55) ?? baseBg;
    final canPop = automaticallyImplyLeading && Navigator.canPop(context);

    return Material(
      color: AppColors.background,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (topPadding > 0)
            Container(
              height: topPadding,
              color: AppColors.background,
            ),
          Flexible(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [topTint, baseBg],
                ),
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                    width: 0.5,
                  ),
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.06),
                    width: 0.5,
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: kToolbarHeight,
                    child: NavigationToolbar(
                      leading: canPop
                          ? Padding(
                              padding: const EdgeInsets.only(left: 12),
                              child: Center(
                                widthFactor: 1,
                                child: InkWell(
                                  onTap: onBack ?? () => Navigator.maybePop(context),
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: Colors.white.withValues(alpha: 0.08),
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.arrow_back_ios_new_rounded,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : null,
                      middle: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showLogo) ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(7),
                              child: Image.asset(
                                'assets/nexora.png',
                                height: 24,
                                width: 24,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => const SizedBox.shrink(),
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Flexible(
                            child: DefaultTextStyle(
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              child: title,
                            ),
                          ),
                        ],
                      ),
                      trailing: actions != null && actions!.isNotEmpty
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: actions!,
                            )
                          : null,
                      centerMiddle: centerTitle ?? false,
                      middleSpacing: 12,
                    ),
                  ),
                  if (bottom != null) bottom!,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
