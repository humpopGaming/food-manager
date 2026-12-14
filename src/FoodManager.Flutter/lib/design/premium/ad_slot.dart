import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../services/ads_service.dart';
import 'house_ad_banner.dart';

/// The tallest the ad strip may be. Open-testing feedback: Google's "large anchored adaptive"
/// banner came out about four times taller than this and felt invasive, so [FmAdSlot] asks for the
/// standard 320x50 banner and never lets one grow past this height.
const double fmAdSlotMaxHeight = 50;

/// The banner size requested for [FmAdSlot].
const AdSize fmBannerAdSize = AdSize.banner;

/// The ad above the bottom navigation bar for free users (#74). Shows a real AdMob banner once
/// consent allows ads and one has loaded; until then, and whenever there is no connection, no fill
/// or an error, it shows Food Manager's own "Go Premium" promotion ([FmHouseAdBanner]), so the slot
/// never shows an error or a blank gap. Must be built under a `Theme(data: FmAppTheme.of(...))`.
class FmAdSlot extends StatefulWidget {
  const FmAdSlot({required this.ads, required this.onUpgrade, super.key});

  final AdsService ads;
  final VoidCallback onUpgrade;

  @override
  State<FmAdSlot> createState() => _FmAdSlotState();
}

class _FmAdSlotState extends State<FmAdSlot> {
  BannerAd? _banner;
  bool _loaded = false;
  int? _width;

  @override
  void initState() {
    super.initState();
    widget.ads.canRequestAds.addListener(_maybeLoad);
    widget.ads.ensureStarted();
  }

  @override
  void dispose() {
    widget.ads.canRequestAds.removeListener(_maybeLoad);
    _banner?.dispose();
    super.dispose();
  }

  Future<void> _maybeLoad() async {
    if (!mounted || _banner != null || !widget.ads.canRequestAds.value) return;
    final int width = MediaQuery.sizeOf(context).width.truncate();
    const AdSize size = fmBannerAdSize;
    if (!mounted || _banner != null) return;
    _width = width;
    final BannerAd banner = BannerAd(
      adUnitId: bannerAdUnitId(),
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (Ad _) {
          if (mounted) setState(() => _loaded = true);
        },
        // Offline, no fill, or any error: drop the banner and fall back to the house promotion.
        onAdFailedToLoad: (Ad ad, LoadAdError _) {
          ad.dispose();
          if (mounted) {
            setState(() {
              _banner = null;
              _loaded = false;
            });
          }
        },
      ),
    );
    setState(() => _banner = banner);
    await banner.load();
  }

  @override
  Widget build(BuildContext context) {
    // The first build, and a rotation, may have no width to ask for yet.
    if (_banner == null && widget.ads.canRequestAds.value && _width == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeLoad());
    }
    final BannerAd? banner = _banner;
    if (banner != null && _loaded) {
      return SizedBox(
        width: double.infinity,
        height: fmAdSlotMaxHeight,
        child: Center(
          child: SizedBox(
            width: banner.size.width.toDouble(),
            height: fmAdSlotMaxHeight,
            child: AdWidget(ad: banner),
          ),
        ),
      );
    }
    return FmHouseAdBanner(onTap: widget.onUpgrade);
  }
}
