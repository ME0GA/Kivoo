import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pool_shell.dart';

/// The Shop screen's offer body, built from the kit's own parts: one wide
/// carved panel carrying the featured offer, and two cell panels stacked
/// beside it. Nothing here is drawn that the Shop design does not show.
///
/// Every number below is in the part's reference pixels and is multiplied by
/// [k], the kit scale, exactly as the rest of the shell does.

const Color kShopGold = Color(0xFFE8C87A);
const Color kShopGoldDim = Color(0x99E8C87A);
const Color kShopMuted = Color(0xFF9C917F);
const Color kShopPlate = Color(0xFF211D1A);
const Color kShopWell = Color(0xFF17130F);

class PoolShopOffersView extends StatelessWidget {
  const PoolShopOffersView({
    super.key,
    required this.k,
    required this.featuredTitle,
    required this.featuredPrice,
    this.featuredWasPrice,
    required this.countdown,
    this.onBuyFeatured,
    required this.coinsTitle,
    required this.coinsPrice,
    this.onBuyCoins,
    required this.gemsTitle,
    required this.gemsPrice,
    this.onBuyGems,
  });

  final double k;

  /// The featured offer: its own product name, its price and the struck
  /// price it replaces, when the store sends one.
  final String featuredTitle;
  final String featuredPrice;
  final String? featuredWasPrice;

  /// Time left on the offer, already formatted (mm:ss or hh:mm:ss).
  final String countdown;

  final VoidCallback? onBuyFeatured;
  final String coinsTitle;
  final String coinsPrice;
  final VoidCallback? onBuyCoins;
  final String gemsTitle;
  final String gemsPrice;
  final VoidCallback? onBuyGems;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          flex: 276,
          child: Column(
            children: <Widget>[
              Expanded(
                child: _offerCard(
                  title: coinsTitle,
                  price: coinsPrice,
                  art: 'assets/shop/offer_coins.png',
                  onTap: onBuyCoins,
                ),
              ),
              SizedBox(height: 5 * k),
              Expanded(
                child: _offerCard(
                  title: gemsTitle,
                  price: gemsPrice,
                  art: 'assets/shop/offer_gems.png',
                  onTap: onBuyGems,
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: 5 * k),
        Expanded(flex: 509, child: _featured()),
      ],
    );
  }

  Widget _featured() {
    return PoolKitPanel(
      panel: PoolPanel.wide,
      k: k,
      padding: EdgeInsets.fromLTRB(14 * k, 9 * k, 14 * k, 11 * k),
      child: Stack(
        children: <Widget>[
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Center(
                child: FractionallySizedBox(
                  widthFactor: 0.52,
                  child: Container(
                    decoration: BoxDecoration(
                      color: kShopPlate,
                      borderRadius: BorderRadius.circular(7 * k),
                      border: Border.all(
                        color: kShopGoldDim,
                        width: math.max(0.9 * k, 0.6),
                      ),
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: 7 * k,
                      vertical: 5 * k,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          featuredTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: kShopGold,
                            fontSize: math.max(18 * k, 10),
                            fontWeight: FontWeight.w800,
                            height: 1.1,
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(vertical: 2 * k),
                          child: SizedBox(
                            height: 92 * k,
                            child: Image.asset(
                              'assets/shop/starter_bundle.png',
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                        if (featuredWasPrice != null)
                          Text(
                            featuredWasPrice!,
                            maxLines: 1,
                            style: TextStyle(
                              color: kShopMuted,
                              fontSize: math.max(13 * k, 8),
                              height: 1.1,
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        Text.rich(
                          TextSpan(
                            children: <InlineSpan>[
                              TextSpan(
                                text: featuredPrice,
                                style: TextStyle(
                                  fontFamily: 'ClubhouseSerif',
                                  color: kShopGold,
                                  fontSize: math.max(30 * k, 14),
                                  height: 1.05,
                                ),
                              ),
                              TextSpan(
                                text: ' جنيه',
                                style: TextStyle(
                                  color: kShopGold,
                                  fontSize: math.max(14 * k, 8),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (countdown.isNotEmpty) ...<Widget>[
                SizedBox(height: 2 * k),
                _countdownPill(),
                SizedBox(height: 2 * k),
              ] else
                SizedBox(height: 4 * k),
              FractionallySizedBox(
                widthFactor: 0.52,
                child: PoolKitButton(
                  label: 'شراء',
                  kind: PoolKitButtonKind.primary,
                  onTap: onBuyFeatured,
                ),
              ),
            ],
          ),
          Positioned(
            top: 0,
            left: 0,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 7 * k, vertical: 3 * k),
              decoration: BoxDecoration(
                color: kShopWell,
                borderRadius: BorderRadius.circular(4 * k),
                border: Border.all(color: kShopGoldDim, width: math.max(0.9 * k, 0.6)),
              ),
              child: Text(
                'أفضل عرض',
                style: TextStyle(
                  color: kShopGold,
                  fontSize: math.max(10 * k, 7),
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _countdownPill() {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8 * k, vertical: 2 * k),
      decoration: BoxDecoration(
        color: kShopWell,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: kShopGoldDim, width: math.max(0.9 * k, 0.6)),
      ),
      child: Text(
        countdown,
        style: TextStyle(
          fontFamily: 'ClubhouseSerif',
          color: kShopGold,
          fontSize: math.max(11 * k, 8),
          letterSpacing: 1.2 * k,
          height: 1.15,
        ),
      ),
    );
  }

  Widget _offerCard({
    required String title,
    required String price,
    required String art,
    VoidCallback? onTap,
  }) {
    // The row plate's carving is a fixed share of its own size, so the content
    // is inset by a share of the card rather than a flat number of pixels.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        return PoolKitRowPlate(
          k: k,
          padding: EdgeInsets.fromLTRB(
            c.maxWidth * 0.13,
            c.maxHeight * 0.12,
            c.maxWidth * 0.13,
            c.maxHeight * 0.12,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kShopGold,
                        fontSize: math.max(14 * k, 8),
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          TextSpan(
                            text: price,
                            style: TextStyle(
                              fontFamily: 'ClubhouseSerif',
                              color: kShopGold,
                              fontSize: math.max(14 * k, 8),
                              height: 1.1,
                            ),
                          ),
                          TextSpan(
                            text: ' جنيه',
                            style: TextStyle(
                              color: kShopGold,
                              fontSize: math.max(13 * k, 8),
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    FractionallySizedBox(
                      widthFactor: 0.56,
                      alignment: AlignmentDirectional.centerStart,
                      child: PoolKitButton(
                        label: 'شراء',
                        kind: PoolKitButtonKind.secondary,
                        onTap: onTap,
                        height: c.maxHeight * 0.24,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: c.maxWidth * 0.05),
              SizedBox(
                width: c.maxWidth * 0.26,
                child: Center(
                  child: Image.asset(art, fit: BoxFit.contain),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
