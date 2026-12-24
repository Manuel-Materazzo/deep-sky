import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Declarative widget types available for pinning to the Android Home screen
/// (`F-13`, `P-09`, `V-02`, `ADR-0015`, `ADR-0016`).
///
/// New widgets (e.g., Mood, Photo of the Day, Time Capsule, Pet) only need a
/// new enum value and catalog entry below — no additional Settings buttons.
enum HomeWidgetType { countdown, drawing }

/// Declarative entry describing a Home screen widget and its supported styles.
@immutable
class HomeWidgetCatalogEntry {
  const HomeWidgetCatalogEntry({
    required this.type,
    required this.icon,
    required this.title,
    required this.description,
    required this.variants,
  });

  final HomeWidgetType type;
  final IconData icon;
  final String title;
  final String description;
  final List<CountdownWidgetVariant> variants;
}

List<HomeWidgetCatalogEntry> buildHomeWidgetCatalog(DeepSkyStrings s) =>
    <HomeWidgetCatalogEntry>[
      HomeWidgetCatalogEntry(
        type: HomeWidgetType.countdown,
        icon: Icons.event_rounded,
        title: s.widgetCatalogCountdownTitle,
        description: s.widgetCatalogCountdownDesc,
        variants: const <CountdownWidgetVariant>[
          CountdownWidgetVariant.card,
          CountdownWidgetVariant.cardless,
        ],
      ),
      HomeWidgetCatalogEntry(
        type: HomeWidgetType.drawing,
        icon: Icons.brush_rounded,
        title: s.widgetCatalogDrawingTitle,
        description: s.widgetCatalogDrawingDesc,
        variants: const <CountdownWidgetVariant>[
          CountdownWidgetVariant.card,
          CountdownWidgetVariant.cardless,
        ],
      ),
    ];

/// Opens the scalable Home Widget Gallery bottom sheet where the user selects
/// a widget type and equal-weight style variant, then pins with a single CTA
/// (`F-13`, `P-09`, `V-02`, `V-07`).
Future<void> showHomeWidgetGallerySheet({
  required BuildContext context,
  required DeepSkyController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) =>
        _HomeWidgetGallerySheet(controller: controller),
  );
}

class _HomeWidgetGallerySheet extends StatefulWidget {
  const _HomeWidgetGallerySheet({required this.controller});

  final DeepSkyController controller;

  @override
  State<_HomeWidgetGallerySheet> createState() =>
      _HomeWidgetGallerySheetState();
}

class _HomeWidgetGallerySheetState extends State<_HomeWidgetGallerySheet> {
  HomeWidgetType _selectedType = HomeWidgetType.countdown;
  CountdownWidgetVariant _selectedVariant = CountdownWidgetVariant.card;
  bool _pinning = false;

  Future<void> _pinSelected() async {
    if (_pinning) {
      return;
    }
    setState(() => _pinning = true);
    try {
      switch (_selectedType) {
        case HomeWidgetType.countdown:
          await widget.controller.requestPinCountdownWidget(
            variant: _selectedVariant,
          );
        case HomeWidgetType.drawing:
          await widget.controller.requestPinDrawingWidget(
            variant: _selectedVariant,
          );
      }
      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) {
        setState(() => _pinning = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final DeepSkyStrings s = DeepSkyStrings(widget.controller.languageCode);
    final DeepSkyTokens tokens = DeepSkyTheme.tokensOf(context);
    final List<HomeWidgetCatalogEntry> catalog = buildHomeWidgetCatalog(s);
    final HomeWidgetCatalogEntry selectedEntry = catalog.firstWhere(
      (HomeWidgetCatalogEntry e) => e.type == _selectedType,
      orElse: () => catalog.first,
    );
    if (!selectedEntry.variants.contains(_selectedVariant)) {
      _selectedVariant = selectedEntry.variants.first;
    }

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      child: Padding(
        key: const Key('home-widget-gallery-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              s.widgetGalleryTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              s.widgetGallerySubtitle,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: tokens.mutedInk),
            ),
            const SizedBox(height: 16),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      s.widgetGalleryTypeLabel,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: tokens.mutedInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...catalog.map((HomeWidgetCatalogEntry entry) {
                      final bool selected = entry.type == _selectedType;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _SelectableCatalogTile(
                          tileKey: Key(
                            'widget-gallery-type-${entry.type.name}',
                          ),
                          icon: entry.icon,
                          title: entry.title,
                          description: entry.description,
                          selected: selected,
                          tokens: tokens,
                          onTap: _pinning
                              ? null
                              : () {
                                  setState(() {
                                    _selectedType = entry.type;
                                    if (!entry.variants.contains(
                                      _selectedVariant,
                                    )) {
                                      _selectedVariant = entry.variants.first;
                                    }
                                  });
                                },
                        ),
                      );
                    }),
                    const SizedBox(height: 12),
                    Text(
                      s.widgetGalleryStyleLabel,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: tokens.mutedInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (BuildContext context, BoxConstraints constraints) {
                        final bool stackVertically =
                            MediaQuery.textScalerOf(context).scale(14) > 22 ||
                            constraints.maxWidth < 280;
                        final List<Widget> styleCards = selectedEntry.variants
                            .map((CountdownWidgetVariant variant) {
                              final bool selected = variant == _selectedVariant;
                              final bool isCard =
                                  variant == CountdownWidgetVariant.card;
                              return _SelectableStyleCard(
                                cardKey: Key(
                                  'widget-gallery-style-${variant.storageValue}',
                                ),
                                widgetType: _selectedType,
                                variant: variant,
                                title: isCard
                                    ? s.widgetStyleCardLabel
                                    : s.widgetStyleCardlessLabel,
                                description: isCard
                                    ? s.widgetStyleCardDesc
                                    : s.widgetStyleCardlessDesc,
                                selected: selected,
                                tokens: tokens,
                                onTap: _pinning
                                    ? null
                                    : () => setState(
                                        () => _selectedVariant = variant,
                                      ),
                              );
                            })
                            .toList(growable: false);

                        if (stackVertically) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              for (int i = 0; i < styleCards.length; i++)
                                Padding(
                                  padding: EdgeInsets.only(
                                    bottom: i < styleCards.length - 1 ? 8 : 0,
                                  ),
                                  child: styleCards[i],
                                ),
                            ],
                          );
                        }

                        return IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              for (int i = 0; i < styleCards.length; i++)
                                Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      right: i < styleCards.length - 1 ? 10 : 0,
                                    ),
                                    child: styleCards[i],
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('widget-gallery-pin-button'),
              onPressed: _pinning ? null : _pinSelected,
              icon: _pinning
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add_rounded),
              label: Text(s.widgetGalleryAddToHomeCta),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectableCatalogTile extends StatelessWidget {
  const _SelectableCatalogTile({
    required this.tileKey,
    required this.icon,
    required this.title,
    required this.description,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  final Key tileKey;
  final IconData icon;
  final String title;
  final String description;
  final bool selected;
  final DeepSkyTokens tokens;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$title. $description',
      excludeSemantics: true,
      child: Material(
        color: selected
            ? tokens.calmAccent.withValues(alpha: 0.12)
            : tokens.surfaceHigh.withValues(alpha: 0.55),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DeepSkyTheme.radiusLg),
          side: BorderSide(
            color: selected
                ? tokens.calmAccent
                : tokens.cardBorder.withValues(alpha: 0.35),
            width: selected ? 1.5 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: tileKey,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: selected
                          ? tokens.calmAccent.withValues(alpha: 0.2)
                          : tokens.cardSurface,
                      borderRadius: BorderRadius.circular(
                        DeepSkyTheme.radiusMd,
                      ),
                    ),
                    child: Icon(
                      icon,
                      size: 20,
                      color: selected ? tokens.calmAccent : tokens.accentText,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          title,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          description,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.mutedInk),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 22,
                    color: selected ? tokens.calmAccent : tokens.mutedInk,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectableStyleCard extends StatelessWidget {
  const _SelectableStyleCard({
    required this.cardKey,
    required this.widgetType,
    required this.variant,
    required this.title,
    required this.description,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  final Key cardKey;
  final HomeWidgetType widgetType;
  final CountdownWidgetVariant variant;
  final String title;
  final String description;
  final bool selected;
  final DeepSkyTokens tokens;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$title. $description',
      excludeSemantics: true,
      child: Material(
        color: selected
            ? tokens.calmAccent.withValues(alpha: 0.12)
            : tokens.surfaceHigh.withValues(alpha: 0.55),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DeepSkyTheme.radiusLg),
          side: BorderSide(
            color: selected
                ? tokens.calmAccent
                : tokens.cardBorder.withValues(alpha: 0.35),
            width: selected ? 1.5 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: cardKey,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _MiniWidgetStylePreview(
                  widgetType: widgetType,
                  variant: variant,
                  tokens: tokens,
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: selected ? tokens.calmAccent : tokens.mutedInk,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.mutedInk),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniWidgetStylePreview extends StatelessWidget {
  const _MiniWidgetStylePreview({
    required this.widgetType,
    required this.variant,
    required this.tokens,
  });

  final HomeWidgetType widgetType;
  final CountdownWidgetVariant variant;
  final DeepSkyTokens tokens;

  @override
  Widget build(BuildContext context) {
    final bool isCard = variant == CountdownWidgetVariant.card;
    return Container(
      height: 62,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DeepSkyTheme.radiusMd),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF2B1B3E), Color(0xFF190F24)],
        ),
        border: Border.all(color: tokens.cardBorder.withValues(alpha: 0.25)),
      ),
      padding: const EdgeInsets.all(8),
      child: Center(
        child: isCard
            ? Container(
                width: double.infinity,
                height: double.infinity,
                decoration: BoxDecoration(
                  color: const Color(0xD9251B31),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0x55FFAFD3)),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: _buildPreviewContent(isCard: true),
              )
            : _buildPreviewContent(isCard: false),
      ),
    );
  }

  Widget _buildPreviewContent({required bool isCard}) {
    if (widgetType == HomeWidgetType.drawing) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(
            Icons.gesture_rounded,
            size: isCard ? 20 : 24,
            color: const Color(0xFFFFAFD3),
          ),
          const SizedBox(width: 6),
          Container(
            width: 34,
            height: 6,
            decoration: BoxDecoration(
              color: const Color(0xB3FFF1F2),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ],
      );
    }

    if (!isCard) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          _miniDot(const Color(0x66FFF1F2)),
          const SizedBox(width: 6),
          const Icon(
            Icons.favorite_rounded,
            size: 14,
            color: Color(0xFFF472B6),
          ),
          const SizedBox(width: 6),
          _miniDot(const Color(0x66FFAFD3)),
        ],
      );
    }

    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 48,
                height: 6,
                decoration: BoxDecoration(
                  color: const Color(0xE6FFF1F2),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 5),
              Container(
                width: 32,
                height: 5,
                decoration: BoxDecoration(
                  color: const Color(0x88DAC0C9),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ],
          ),
        ),
        Container(
          width: 24,
          height: 16,
          decoration: BoxDecoration(
            color: const Color(0x38FFAFD3),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ],
    );
  }

  Widget _miniDot(Color color) => Container(
    width: 16,
    height: 16,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color,
      border: Border.all(color: const Color(0x88FBCFE8)),
    ),
  );
}
