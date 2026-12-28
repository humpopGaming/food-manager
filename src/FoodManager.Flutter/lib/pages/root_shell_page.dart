import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/meal_plan.dart';
import '../models/recipe.dart';
import '../models/shopping_list.dart';
import '../services/app_services.dart';
import '../services/entitlement_service.dart';
import '../services/guided_tour_service.dart';
import '../services/invite_service.dart' show RedeemException, redeemFailureMessage;
import '../services/recipe_to_list_service.dart';
import '../services/seed_dictionary.dart';
import 'lists_home_page.dart';
import 'meal_planner_page.dart';
import 'paywall_page.dart';
import 'recipe_account_gate.dart';
import 'recipe_detail_page.dart' show openInAppBrowser, openRecipeDetail;
import 'recipe_to_list_sheet.dart';
import 'recipes_page.dart';
import 'settings_page.dart';
import 'sign_in_page.dart';
import 'shopping_list_page.dart';

/// App-level 4-tab shell (spec 014, T-SL-17): List / Meal Planner / Recipes /
/// Settings, matching Stitch's Shopping List mockup's persistent bottom bar.
/// The app previously had no persistent bottom navigation at all — just a
/// single `Navigator` stack rooted directly at [ListsHomePage] (see
/// `main.dart`'s prior doc comment, itself describing a removal of an
/// earlier 3-tab bar). This reintroduces a bottom bar as this shell's own
/// `IndexedStack`, one layer above that same single-`Navigator` stack.
///
/// Nav-model decision (2026-09-15, STITCH-HANDOVER.md §2.1/§2.6): Stitch's
/// real Shopping List screen has no back arrow and a bottom-nav tab
/// literally labeled "My Lists" — the user resolved the resulting
/// per-list-vs-unified-view question by keeping this app's real multi-list
/// architecture, but moving the "back to Lists Home" affordance from an
/// app-bar back arrow onto that same bottom-nav tab. So tab 0 ("My Lists")
/// is no longer just `ListsHomePage` pushing `ShoppingListPage` onto the app
/// `Navigator` (which would cover this shell, bar included, full-screen);
/// instead this shell itself tracks which list (if any) is open and swaps
/// tab 0's own content between the two pages, keeping the bottom nav bar
/// visible the whole time. Tapping "My Lists" while a list is already open
/// (or the Android back gesture) returns to Lists Home. Every OTHER tab's
/// root page still pushes its own sub-pages onto the app's one `Navigator`
/// as before (nothing about Fridge/Recipes/Settings changes here).
///
/// Fridge and Recipes (T-SL-17 follow-up) are placeholder tabs — see
/// [MealPlannerPage]/[RecipesPage]'s own headers; Settings is the same
/// [SettingsPage] also reachable via each list's List Options sheet, now
/// also a top-level destination (both entry points push/show the same
/// widget, no conflict).
class RootShellPage extends StatefulWidget {
  const RootShellPage({required this.services, super.key});

  final AppServices services;

  @override
  State<RootShellPage> createState() => _RootShellPageState();
}

class _RootShellPageState extends State<RootShellPage> {
  int _selectedIndex = 0;
  ShoppingList? _selectedList;
  final GlobalKey<ListsHomePageState> _listsHomeKey = GlobalKey<ListsHomePageState>();
  bool _joinSheetOpen = false;

  @override
  void initState() {
    super.initState();
    // Invite links (open-testing feedback): a join link — or the first launch after installing
    // from one — opens the join sheet with the code already filled in. `main.dart` starts the
    // service (it talks to platform plugins); this only listens.
    widget.services.inviteLinkService.pendingCode.addListener(_offerInviteLink);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_offerInviteLink()));
    widget.services.guidedTour.current.addListener(_followTour);
  }

  @override
  void dispose() {
    widget.services.inviteLinkService.pendingCode.removeListener(_offerInviteLink);
    widget.services.guidedTour.current.removeListener(_followTour);
    super.dispose();
  }

  /// The guided tour shows parts of My Lists and of an open list: move to the screen each step
  /// needs, opening the first list when no list is open. With no lists at all, a list step simply
  /// shows its card without a spotlight.
  Future<void> _followTour() async {
    if (!mounted) return;
    // Whatever the previous step opened (an edit sheet, Manage Categories) closes on every move,
    // and when the tour ends. The screen for the new step then opens what that step shows.
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    final TourStep? step = widget.services.guidedTour.current.value;
    if (step == null) return;
    switch (step.screen) {
      case TourScreen.listsHome:
        if (_selectedIndex != 0 || _selectedList != null) {
          setState(() {
            _selectedIndex = 0;
            _selectedList = null;
          });
        }
      case TourScreen.list:
        if (_selectedIndex != 0) setState(() => _selectedIndex = 0);
        if (_selectedList != null) return;
        final List<ShoppingList> lists = await widget.services.listRepository.getAllOrdered();
        if (!mounted || lists.isEmpty || widget.services.guidedTour.current.value != step) return;
        // A personal list if there is one: the tour adds an example item, which a household
        // sharing the list would see.
        setState(() =>
            _selectedList = lists.firstWhere((ShoppingList l) => l.householdId == null, orElse: () => lists.first));
      case TourScreen.any:
        break;
    }
  }

  /// Shows the join sheet for a pending invite-link code, on the My Lists tab, then refreshes
  /// Lists Home so a joined list appears. One sheet at a time; a later link waits its turn.
  Future<void> _offerInviteLink() async {
    if (!mounted || _joinSheetOpen) return;
    final String? code = widget.services.inviteLinkService.consume();
    if (code == null) return;
    _joinSheetOpen = true;
    setState(() {
      _selectedIndex = 0;
      _selectedList = null;
    });
    try {
      await showFmBottomSheet<void>(
        context,
        builder: (_) => FmJoinSharedListSheet(
          initialCode: code,
          onSubmit: (String c) async {
            try {
              await widget.services.inviteService.redeemInvite(c);
            } catch (error, stack) {
              if (error is! RedeemException && error is! SocketException && error is! TimeoutException) {
                widget.services.errorReportingService.report(error, stack, 'invite.join_from_link');
              }
              rethrow;
            }
            // Here, not when the sheet closes: it can be closed before a slow join finishes.
            unawaited(_listsHomeKey.currentState?.refresh());
          },
          errorMessage: (Object error) => error is RedeemException
              ? redeemFailureMessage(error.reason)
              : 'Could not join. Check your connection and try again.',
        ),
      );
    } finally {
      _joinSheetOpen = false;
    }
    // A link that arrived while the sheet was open.
    if (mounted) unawaited(_offerInviteLink());
  }

  void _openList(ShoppingList list) {
    setState(() => _selectedList = list);
  }

  /// Tapping "My Lists" while a list is open, or the Android back gesture,
  /// both return to Lists Home the same way.
  void _returnToListsHome() {
    setState(() => _selectedList = null);
  }

  void _onListLeft() {
    setState(() => _selectedList = null);
    unawaited(_listsHomeKey.currentState?.refresh());
  }

  void _onListDeleted(ShoppingList deleted) {
    setState(() => _selectedList = null);
    final ListsHomePageState? listsHome = _listsHomeKey.currentState;
    listsHome?.showUndoForDeletedList(deleted);
    unawaited(listsHome?.refresh());
  }

  /// Passed to tab 0's content (`ListsHomePage`/`ShoppingListPage`) so their
  /// "Settings" entry points (drawer item, List Options sheet row) switch
  /// this shell's own selected tab instead of pushing `SettingsPage` onto
  /// the app `Navigator` — a push would cover the whole shell full-screen,
  /// bar included, hiding the bottom nav bar the Stitch design keeps
  /// persistent everywhere (bug found 2026-09-17).
  void _openSettingsTab() {
    setState(() => _selectedIndex = 3);
  }

  Future<void> _openPaywall() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => PaywallPage(entitlement: widget.services.entitlementService)),
    );
  }

  /// Curated grocery names for ingredient suggestions in the recipe form. Loaded the first time the
  /// form asks; an empty or missing dictionary just means no suggestions.
  Future<List<String>> _seedItemNames() async {
    final SeedDictionary dictionary = await SeedDictionary.load();
    return dictionary.entries.map((SeedEntry e) => e.name).toList();
  }

  /// Puts the ingredients of planned meals on a Shopping List, amounts added up (#75).
  Future<void> _addPlanToList(BuildContext context, List<PlanEntry> entries) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final List<PlannedMeal> meals = <PlannedMeal>[
      for (final PlanEntry e in entries)
        if (widget.services.mealPlanner.recipeById(e.recipeId) != null)
          (recipe: widget.services.mealPlanner.recipeById(e.recipeId)!, servings: e.servings),
    ];
    if (meals.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Those recipes are no longer in your recipes, so there is nothing to add.')),
      );
      return;
    }
    final RecipeToListDone? done = await showPlanToListSheet(
      context,
      service: widget.services.recipeToList,
      meals: meals,
    );
    if (done != null) messenger.showSnackBar(SnackBar(content: Text(listResultMessage(done))));
  }

  @override
  Widget build(BuildContext context) {
    final Widget tab0 = _selectedList == null
        ? ListsHomePage(
            key: _listsHomeKey,
            services: widget.services,
            onOpenList: _openList,
            onOpenSettings: _openSettingsTab,
          )
        : ShoppingListPage(
            services: widget.services,
            list: _selectedList!,
            onDeleted: _onListDeleted,
            onLeft: _onListLeft,
            onOpenSettings: _openSettingsTab,
          );

    final RecipeAccountGate recipeGate = RecipeAccountGate(
      isSignedIn: () => widget.services.authService.account.value != null,
      signIn: (BuildContext context) async {
        final bool? signedIn = await Navigator.of(context).push<bool>(
          MaterialPageRoute<bool>(builder: (_) => SignInPage(authService: widget.services.authService)),
        );
        return signedIn == true;
      },
    );

    final List<Widget> tabs = <Widget>[
      tab0,
      MealPlannerPage(
        entitlement: widget.services.entitlementService,
        controller: widget.services.mealPlanner,
        myRecipes: widget.services.myRecipes,
        gate: recipeGate,
        onError: widget.services.errorReportingService.report,
        onAddToList: _addPlanToList,
        defaultPeople: widget.services.settingsService.getCookForCount,
        openRecipe: (BuildContext context, Recipe recipe) => unawaited(openRecipeDetail(
          context,
          recipe: recipe,
          settings: widget.services.settingsService,
          openUrl: openInAppBrowser,
          myRecipes: widget.services.myRecipes,
          directions: widget.services.directions,
          onError: widget.services.errorReportingService.report,
          gate: recipeGate,
          ingredientNames: _seedItemNames,
          recipeToList: widget.services.recipeToList,
        )),
      ),
      RecipesPage(
        entitlement: widget.services.entitlementService,
        myRecipes: widget.services.myRecipes,
        directions: widget.services.directions,
        settings: widget.services.settingsService,
        onError: widget.services.errorReportingService.report,
        gate: recipeGate,
        ingredientNames: _seedItemNames,
        importer: widget.services.recipeImporter,
        recipeToList: widget.services.recipeToList,
        categories: widget.services.recipeCategories,
      ),
      SettingsPage(
        services: widget.services,
        onListJoined: () => unawaited(_listsHomeKey.currentState?.refresh()),
      ),
    ];

    return PopScope(
      // Only intercept the system back gesture while a list is open on tab
      // 0 — every other state (Lists Home itself, any other tab) keeps
      // Android's normal back behavior (exiting the app at this root
      // screen), same as before this shell tracked list selection.
      canPop: !(_selectedIndex == 0 && _selectedList != null),
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) {
          _returnToListsHome();
        }
      },
      // The bottom nav bar (and everything else this shell itself draws, as
      // opposed to each tab's own content) must render in the app's Stitch
      // theme (`FmAppTheme`, light or dark per the device/Settings
      // preference — dark-mode follow-up, 2026-09-18), not the legacy
      // `buildAppTheme()` (still used only by the not-yet-redesigned Alexa
      // flow, which hardcodes `AppColors.*` directly and doesn't read the
      // ambient `Theme` regardless). Every individual "done" tab page
      // already wraps itself in `FmAppTheme.of(...)` (T-SL-12), but this
      // shell's own `Scaffold`/`NavigationBar` was never wrapped — regression
      // found 2026-09-17: the bar rendered with a dark `AppColors.surfaceCard`
      // fill and the ambient dark `ColorScheme`'s white icon/label colors on
      // every single screen, visible everywhere, not just RootShellPage's own
      // content. See STITCH-HANDOVER.md §2.6/§19 for the fix.
      child: Theme(
        data: FmAppTheme.of(Theme.of(context).brightness),
        child: Builder(
          builder: (BuildContext context) {
            final FmColorScheme colors = context.fmColors;
            return Scaffold(
              body: IndexedStack(index: _selectedIndex, children: tabs),
              bottomNavigationBar: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // Free users see the house ad directly above the nav bar (#74); the app is
                  // otherwise unchanged once Feature.adFree is held.
                  ValueListenableBuilder<bool>(
                    valueListenable: widget.services.entitlementService.isPremiumListenable,
                    builder: (BuildContext context, bool _, Widget? child) =>
                        // Meal Planner and Recipes (tabs 1 and 2) show the paywall itself to a free
                        // user, so an ad for the paywall under it would only repeat it.
                        widget.services.entitlementService.has(Feature.adFree) ||
                                _selectedIndex == 1 ||
                                _selectedIndex == 2
                            ? const SizedBox.shrink()
                            : FmAdSlot(ads: widget.services.adsService, onUpgrade: _openPaywall),
                  ),
                  NavigationBarTheme(
                    data: NavigationBarThemeData(
                      labelTextStyle: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
                        final bool selected = states.contains(WidgetState.selected);
                        return TextStyle(
                          fontSize: 11,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          color: selected ? colors.primary : colors.onSurfaceVariant,
                        );
                      }),
                      iconTheme: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
                        final bool selected = states.contains(WidgetState.selected);
                        return IconThemeData(color: selected ? colors.primary : colors.onSurfaceVariant);
                      }),
                    ),
                    child: NavigationBar(
                      backgroundColor: colors.surfaceContainerLowest.withValues(alpha: 0.95),
                      surfaceTintColor: Colors.transparent,
                      // STITCH-HANDOVER.md §2.6/my-lists.html's real nav markup:
                      // a pill behind the icon only, `tertiaryFixed` (pale sage),
                      // not the darker `secondaryContainer` guess round 3 shipped.
                      indicatorColor: colors.tertiaryFixed,
                      selectedIndex: _selectedIndex,
                      onDestinationSelected: (int index) {
                        // A trial that ended while the app was open ends as soon as the user moves.
                        widget.services.entitlementService.refresh();
                        if (index == 0 && _selectedIndex == 0 && _selectedList != null) {
                          _returnToListsHome();
                          return;
                        }
                        // A list can be added behind this tab's back (joining an invite code in Settings),
                        // so coming back to My Lists reloads it.
                        if (index == 0 && _selectedIndex != 0) unawaited(_listsHomeKey.currentState?.refresh());
                        setState(() => _selectedIndex = index);
                      },
                      destinations: <NavigationDestination>[
                        const NavigationDestination(icon: Icon(Icons.list_alt), label: 'My Lists'),
                        const NavigationDestination(icon: Icon(Icons.calendar_month_outlined), label: 'Meal Planner'),
                        const NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: 'Recipes'),
                        NavigationDestination(
                          key: widget.services.guidedTour.keyFor(TourTarget.settingsTab),
                          icon: const Icon(Icons.settings_outlined),
                          label: 'Settings',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
