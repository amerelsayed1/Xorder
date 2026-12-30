import '../../core/money/money.dart';
import '../../core/money/quantity.dart';
import 'combo.dart';

/// A sellable product as the till caches it.
///
/// Field names deliberately mirror `docs/pos/05-data-contracts.md` so the DTO
/// layer is a rename-free mapping. `sku` and `barcode` are nullable because the
/// backend does not have those columns yet — see POS-BE-004, still `PROPOSED`.
class Product {
  const Product({
    required this.id,
    required this.categoryId,
    required this.nameEn,
    required this.price,
    this.nameAr,
    this.discountedPrice,
    this.sku,
    this.barcode,
    this.isAvailable = true,
    this.sortOrder = 0,
    this.modifierGroupIds = const [],
    this.isOpenPrice = false,
    this.taxGroupId,
    this.isStocked = false,
    this.stockUnit,
    this.sizePrices = const {},
    this.sizesNotOffered = const {},
  });

  /// A one-off item somebody typed a price for (§17 open item).
  ///
  /// It is a `Product` because everything downstream — the merge key, the line
  /// total, discounts, voids, the receipt — already works in terms of one, and
  /// giving `TicketLine` a second shape would mean touching all of it to gain
  /// nothing. What it is *not* is a menu item, which is why [isOpenPrice] is a
  /// flag rather than a convention about the id: `menu_item_id` must be written
  /// NULL, and a rule like "negative ids are custom" is one every future reader
  /// has to be told.
  ///
  /// [id] is negative and unique per line so two custom items on one ticket do
  /// not merge into each other — `TicketLine.keyFor` keys on the product id,
  /// and two different one-off charges are two different things.
  factory Product.openPrice({
    required int id,
    required String name,
    required Money price,
  }) => Product(
    id: id,
    // No category: it belongs to no part of the menu, and putting it in one
    // would make it appear on a grid nobody added it to.
    categoryId: 0,
    nameEn: name,
    price: price,
    isOpenPrice: true,
  );

  final int id;
  final int categoryId;
  final String nameEn;
  final String? nameAr;
  final Money price;
  final Money? discountedPrice;
  final String? sku;
  final String? barcode;

  /// `false` renders the tile at 50% opacity showing `OUT`, and blocks adding.
  final bool isAvailable;

  /// Where it sits on the grid. The column has always existed and the read
  /// query has always ordered by it; the model simply never carried it, which
  /// made "move this up" impossible to express.
  final int sortOrder;

  final List<int> modifierGroupIds;

  /// This line has no menu item behind it. See [Product.openPrice].
  final bool isOpenPrice;

  /// Which rate this attracts. Null means the business's default.
  ///
  /// Nullable rather than defaulted, because "nobody has said" and "somebody
  /// chose the standard rate" are different facts: the first follows the
  /// business if it changes its default, and the second does not.
  final int? taxGroupId;

  /// Counted when it is bought and sold — the bottled water a business
  /// also sells. Most of a menu is not: nobody counts assembled dishes.
  final bool isStocked;

  /// What it is counted in, when [isStocked]. Null reads as each.
  final QuantityUnit? stockUnit;

  /// This item's own price for a size of a shared library size group, by
  /// modifier id: the CHARGED figure, replacing that size's `priceDelta` on
  /// this item only (POS-BE-037). The group itself stays shared and keeps the
  /// library price for every other item. Empty for nearly every item.
  final Map<int, Money> sizePrices;

  /// Sizes of a shared library size group this item is not sold in. Hidden
  /// from its sheet by [Catalog.groupsFor].
  final Set<int> sizesNotOffered;

  /// What the customer actually pays before modifiers.
  Money get effectivePrice => discountedPrice ?? price;

  String displayName(String locale) =>
      locale.startsWith('ar') && (nameAr?.isNotEmpty ?? false)
      ? nameAr!
      : nameEn;

  /// Editing needs to change one field and keep the rest.
  ///
  /// `discountedPrice` is deliberately awkward: it is nullable AND clearable,
  /// so a plain `Money?` argument could not tell "leave it" from "remove it".
  /// [clearDiscount] is how a form says the second one.
  Product copyWith({
    int? id,
    int? categoryId,
    String? nameEn,
    String? nameAr,
    Money? price,
    Money? discountedPrice,
    bool clearDiscount = false,
    String? sku,
    String? barcode,
    bool? isAvailable,
    int? sortOrder,
    List<int>? modifierGroupIds,
    int? taxGroupId,
    bool clearTaxGroup = false,
    bool? isStocked,
    QuantityUnit? stockUnit,
  }) => Product(
    id: id ?? this.id,
    categoryId: categoryId ?? this.categoryId,
    nameEn: nameEn ?? this.nameEn,
    nameAr: nameAr ?? this.nameAr,
    price: price ?? this.price,
    discountedPrice: clearDiscount
        ? null
        : (discountedPrice ?? this.discountedPrice),
    sku: sku ?? this.sku,
    barcode: barcode ?? this.barcode,
    isAvailable: isAvailable ?? this.isAvailable,
    sortOrder: sortOrder ?? this.sortOrder,
    modifierGroupIds: modifierGroupIds ?? this.modifierGroupIds,
    // Carried, never edited: a copy of an open-price line is still not a menu
    // item, and an edit that quietly made it one would write a `menu_item_id`
    // pointing at nothing.
    isOpenPrice: isOpenPrice,
    taxGroupId: clearTaxGroup ? null : (taxGroupId ?? this.taxGroupId),
    isStocked: isStocked ?? this.isStocked,
    stockUnit: stockUnit ?? this.stockUnit,
    // Seeded from the platform, never edited on the till: carried as they are.
    sizePrices: sizePrices,
    sizesNotOffered: sizesNotOffered,
  );
}

class Category {
  const Category({
    required this.id,
    required this.nameEn,
    this.nameAr,
    this.slug,
    this.sortOrder = 0,
    this.isActive = true,
  });

  final int id;
  final String nameEn;
  final String? nameAr;

  /// Drives the 4×36px colour bar on each product tile.
  final String? slug;
  final int sortOrder;

  /// Archived categories keep their products and their history.
  ///
  /// `pos_products.category_id` is `ON DELETE RESTRICT`, so a category that
  /// ever held anything cannot be deleted — which is the right answer, because
  /// deleting one would orphan every sale that named it. The read query
  /// already filters on this; the model never carried it.
  final bool isActive;

  String displayName(String locale) =>
      locale.startsWith('ar') && (nameAr?.isNotEmpty ?? false)
      ? nameAr!
      : nameEn;

  Category copyWith({
    int? id,
    String? nameEn,
    String? nameAr,
    String? slug,
    int? sortOrder,
    bool? isActive,
  }) => Category(
    id: id ?? this.id,
    nameEn: nameEn ?? this.nameEn,
    nameAr: nameAr ?? this.nameAr,
    slug: slug ?? this.slug,
    sortOrder: sortOrder ?? this.sortOrder,
    isActive: isActive ?? this.isActive,
  );
}

/// Why an item or a category cannot be saved.
///
/// **A code, not a sentence**, for the same reason as `OptionGroupProblem`:
/// these travelled as English inside `CatalogInvalid`, and the back office is
/// used in Arabic. Enum-keyed so the switch that words them
/// (`AdminText.catalogProblem`) is exhaustive — a reason added here without
/// both languages fails to compile.
enum CatalogProblem {
  /// The English name is blank. It is the one the kitchen ticket prints.
  itemNameMissing,

  /// The offer price is above the normal price. The database checks both are
  /// non-negative and cannot see this; the editor refuses it instead.
  offerAbovePrice,

  categoryNameMissing,

  /// Another item already carries this SKU. SKUs are unique per business
  /// (`pos_products_sku_unique`); said as a refusal so the editor can show it
  /// rather than the database's exception reaching the dialog.
  skuTaken,

  /// The category is not one of this business's, or it is archived and the
  /// item would be created in it or moved into it. The foreign key only proves
  /// the row exists, not whose it is; an item in an archived category is off
  /// every cashier's screen while the owner believes it is on sale (XORD-014).
  categoryUnavailable,

  /// A category that holds an item — live or archived — or a combo cannot be
  /// deleted: `pos_products.category_id` and `pos_combos.category_id` are
  /// `ON DELETE RESTRICT`, because every sale names its items. It can be turned
  /// off instead.
  categoryHasItems,
}

/// A modifier group — the server's `option_group`.
class ModifierGroup {
  const ModifierGroup({
    required this.id,
    required this.nameEn,
    required this.modifiers,
    this.nameAr,
    this.isRequired = false,
    this.maxSelect = 1,
    this.isVariant = false,
    this.minSelect = 0,
    this.freeOptions = 0,
    this.displayNameEn,
    this.displayNameAr,
  });

  final int id;

  /// The library name — what the back office calls it.
  final String nameEn;
  final String? nameAr;

  /// The heading on the sheet, when it should read differently from the
  /// library name. A business with three size groups calls them "Burger
  /// sizes", "Pizza sizes" and "Drink sizes" to tell them apart, and a cashier
  /// should see "Size" on all three. Null means use the name.
  final String? displayNameEn;
  final String? displayNameAr;

  final List<Modifier> modifiers;

  /// A required group blocks "Add to ticket" until satisfied.
  final bool isRequired;

  /// `1` means single-select: picking replaces the previous choice.
  final int maxSelect;

  /// A variant group *prices* the item (size) rather than adding to it.
  final bool isVariant;

  /// How many must be chosen. [isRequired] is the same statement in coarser
  /// words, and a required group has a minimum of at least one.
  final int minSelect;

  /// How many are included before the option prices start applying.
  ///
  /// "Two toppings included, then 5.00 each" is how half the market prices a
  /// pizza, and it was inexpressible: the schema had a price per option and no
  /// way to say the first two are free.
  final int freeOptions;

  bool get isSingleSelect => maxSelect <= 1;

  /// The smallest number this group will accept.
  int get effectiveMinimum => isRequired && minSelect < 1 ? 1 : minSelect;

  /// What [chosen] costs, once the free allowance is taken off.
  ///
  /// **The cheapest options are the free ones.** A customer who picks two
  /// toppings with one included should be charged for the dearer, not the
  /// nearer-to-hand — anything else makes the price depend on tap order, which
  /// is the sort of thing a customer notices and a cashier cannot explain.
  List<Modifier> chargeable(List<Modifier> chosen) {
    if (freeOptions <= 0 || chosen.length <= freeOptions) {
      return freeOptions <= 0 ? chosen : const [];
    }
    final sorted = [...chosen]
      ..sort((a, b) => a.priceDelta.minor.compareTo(b.priceDelta.minor));
    return sorted.sublist(freeOptions);
  }

  /// The heading on the sheet: the display name in [locale], then the name in
  /// it, then the same two in English.
  ///
  /// The display name wins inside a language, never across one. An Arabic
  /// till showing an English "Size" because only the English heading was
  /// filled in would be reading the wrong column to the cashier.
  String displayName(String locale) {
    if (locale.startsWith('ar')) {
      for (final candidate in [displayNameAr, nameAr]) {
        if (candidate != null && candidate.isNotEmpty) return candidate;
      }
    }
    final english = displayNameEn;
    return english != null && english.isNotEmpty ? english : nameEn;
  }
}

class Modifier {
  const Modifier({
    required this.id,
    required this.groupId,
    required this.nameEn,
    required this.priceDelta,
    this.nameAr,
    this.isAvailable = true,
    this.isDefault = false,
    this.isVariant = false,
  });

  /// An option known only by what it is called (XORD-181): a platform table's
  /// sent lines carry their options' names and no ids. Free, because the line's
  /// price already includes it. [free] is a zero in the line's currency.
  const Modifier.named({
    required String nameEn,
    required Money free,
    String? nameAr,
  }) : this(
         id: 0,
         groupId: 0,
         nameEn: nameEn,
         nameAr: nameAr,
         priceDelta: free,
       );

  final int id;
  final int groupId;
  final String nameEn;
  final String? nameAr;

  /// Whether [id] is an option on the menu. False for [Modifier.named], whose
  /// id must not be matched on, stored or sent.
  bool get isOnMenu => id > 0;

  /// What choosing this costs. For an extra it is **added** to the item and may
  /// be zero (a "Remove onions" style option) or negative. For a size — see
  /// [isVariant] — it is the item's whole price.
  final Money priceDelta;
  final bool isAvailable;

  /// Ticked when the sheet opens. "Regular size" already chosen is the
  /// difference between three taps and one.
  final bool isDefault;

  /// A size: one of a variant group's options, whose price **replaces** the
  /// item's rather than adding to it.
  ///
  /// Carried on the option and not only on its group, because a ticket line
  /// holds options and no groups, and pricing it must not need the catalogue.
  /// The platform sends a size's full price in `price_delta_minor` for exactly
  /// this reason — its menu, its dashboard and its order pricing all treat a
  /// size as the price, and a till that added it charged a Medium Burger 85 +
  /// 85.
  final bool isVariant;

  String displayName(String locale) =>
      locale.startsWith('ar') && (nameAr?.isNotEmpty ?? false)
      ? nameAr!
      : nameEn;
}

/// What one of [product] costs with [chosen]: the size's price when a size is
/// among them, the item's otherwise, and every extra added on top.
///
/// The one place this rule lives, so the sheet's running figure and the
/// ticket's line can never disagree about a Large with cheese.
Money priceWithOptions(Product product, Iterable<Modifier> chosen) {
  var base = product.effectivePrice;
  for (final option in chosen) {
    // The item's own price for this size wins over the size's library price,
    // whichever copy of the option the caller holds (a parked line restored
    // by id carries the library copy).
    if (option.isVariant) base = product.sizePrices[option.id] ?? option.priceDelta;
  }
  return chosen
      .where((option) => !option.isVariant)
      .fold(base, (total, option) => total + option.priceDelta);
}

/// The catalog as one immutable snapshot, so the sale screen never reads a
/// half-applied delta sync.
class Catalog {
  const Catalog({
    required this.categories,
    required this.products,
    required this.modifierGroups,
    required this.syncedAt,
    this.combos = const [],
  });

  final List<Category> categories;
  final List<Product> products;
  final List<ModifierGroup> modifierGroups;

  /// Meals at one price. Empty on a business that sells none, which is most
  /// of them until somebody builds one.
  final List<Combo> combos;

  final DateTime syncedAt;

  static final empty = Catalog(
    categories: const [],
    products: const [],
    modifierGroups: const [],
    syncedAt: DateTime.fromMillisecondsSinceEpoch(0),
  );

  /// The combos on one category's tile grid, alongside its products.
  List<Combo> combosIn(int? categoryId) => categoryId == null
      ? combos.where((c) => c.isAvailable).toList()
      : combos
            .where((c) => c.isAvailable && c.categoryId == categoryId)
            .toList();

  List<Product> inCategory(int? categoryId) => categoryId == null
      ? products
      : products.where((p) => p.categoryId == categoryId).toList();

  ModifierGroup? group(int id) =>
      modifierGroups.where((g) => g.id == id).firstOrNull;

  /// [product]'s groups as its sheet shows them: a size group it prices
  /// itself carries this item's own size prices and leaves out the sizes it
  /// is not sold in. Every other group is the shared one, untouched.
  List<ModifierGroup> groupsFor(Product product) => [
    for (final g in product.modifierGroupIds.map(group).whereType<ModifierGroup>())
      _asSoldBy(g, product),
  ];

  static ModifierGroup _asSoldBy(ModifierGroup g, Product product) {
    if (!g.isVariant ||
        (product.sizePrices.isEmpty && product.sizesNotOffered.isEmpty) ||
        !g.modifiers.any(
          (m) => product.sizePrices.containsKey(m.id) ||
              product.sizesNotOffered.contains(m.id),
        )) {
      return g;
    }
    return ModifierGroup(
      id: g.id,
      nameEn: g.nameEn,
      nameAr: g.nameAr,
      isRequired: g.isRequired,
      maxSelect: g.maxSelect,
      isVariant: g.isVariant,
      minSelect: g.minSelect,
      freeOptions: g.freeOptions,
      displayNameEn: g.displayNameEn,
      displayNameAr: g.displayNameAr,
      modifiers: [
        for (final m in g.modifiers)
          if (!product.sizesNotOffered.contains(m.id))
            product.sizePrices.containsKey(m.id)
                ? Modifier(
                    id: m.id,
                    groupId: m.groupId,
                    nameEn: m.nameEn,
                    nameAr: m.nameAr,
                    priceDelta: product.sizePrices[m.id]!,
                    isAvailable: m.isAvailable,
                    isDefault: m.isDefault,
                    isVariant: m.isVariant,
                  )
                : m,
      ],
    );
  }

  /// Search across name, SKU and barcode — the one lookup the F2 field and the
  /// scanner both go through, so a scan and a typed PLU behave identically.
  List<Product> search(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return products;

    return products.where((p) {
      return p.nameEn.toLowerCase().contains(needle) ||
          (p.nameAr?.contains(query.trim()) ?? false) ||
          (p.sku?.toLowerCase() == needle) ||
          (p.barcode == needle);
    }).toList();
  }

  /// An exact barcode match, which is what a scanner needs — a partial match
  /// would ring up the wrong product.
  Product? byBarcode(String barcode) =>
      products.where((p) => p.barcode == barcode).firstOrNull;
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
