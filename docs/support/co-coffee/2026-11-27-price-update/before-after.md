# CO Coffee: before and after (draft, not imported)

Source: `original-export.csv` (253 items, exported 2026-11-27) against the client's receipt (60 lines, total 6,855.00, reconciled).

## 1. Changed in `import.csv` (16 items, name matched exactly, price only)
| id | Category | Item | Old | New | Change |
|---|---|---|---|---|---|
| 920 | COFFEE | CAPPUCINO | 95 | 120 | +25 |
| 923 | COFFEE | LATTE | 95 | 120 | +25 |
| 913 | COFFEE | bon espresso | 75 | 85 | +10 |
| 912 | COFFEE | caramel macchiato | 115 | 130 | +15 |
| 924 | COFFEE | SPANISH LATTE | 115 | 130 | +15 |
| 925 | COFFEE | MOCHA | 115 | 130 | +15 |
| 926 | COFFEE | FLAT WHITE | 95 | 100 | +5 |
| 927 | COFFEE | CORTO | 80 | 85 | +5 |
| 928 | COFFEE | AMERICAN COFFE | 80 | 85 | +5 |
| 921 | COFFEE | NESCAFE | 80 | 85 | +5 |
| 978 | ICE COFFEE | ICE SALTED CARAMEL | 120 | 130 | +10 |
| 983 | ICE COFFEE | ICE SPANISH LATTE | 120 | 130 | +10 |
| 981 | ICE COFFEE | ICE LATTE | 90 | 110 | +20 |
| 980 | ICE COFFEE | ice machiato caramel | 120 | 130 | +10 |
| 979 | ICE COFFEE | ICE PISTASHIO LATTE | 120 | 130 | +10 |
| 982 | ICE COFFEE | ICE MOCHA | 120 | 130 | +10 |

Depends on question 3 (default size): the Cappuccino, Latte, Spanish Latte and Mocha prices assume the receipt price is the item's normal price and Large is +15. Do not import until that is answered.

## 2. On the receipt, already the same price (5, no change)
918 ESPRESSO 60 (receipt: Espresso S 60) · 917 FRENCH COFFEE 80 · 914 espresso avocado 85 · 986 FRAPPE 110 · 984 ICE AMERICANO 80.

## 3. On the receipt, NOT in the menu (would need a new item; import must not create them)
| Receipt line | Price | Question |
|---|---|---|
| ESPRESSO D | 75 | Is double a variant of ESPRESSO (id 918) or a separate item? |
| MACHIATO D | 80 | Same question for MACHIATO (id 929) |
| NESCAFE BLACK | 70 | New item? |
| ICE CAPPUCCINO | 120 | New item? |
| FRAPPCHINO | 140 | New item? (menu has FRAPPE only) |
| ICE MATCHA | 100 | New item? |
| Pistashio Coffee | 140 | New item? |
| Arabic line, name unreadable | 150 | Which item? |

## 4. Held, needs a decision
| id | Item | Now | Receipt | Why held |
|---|---|---|---|---|
| 929 | MACHIATO | 65 | Machiato S 70 / D 80 | Cannot tell if the menu item is the S size |

## 5. Not on the receipt, left alone
All other 231 items (soft drinks, boba, cocktails, juices, hot drinks, shakes, offers, food, extras). Includes COFFEE items not on the receipt: Mahawig 55 (unavailable), V60 130, TURKISH CAFFE S 50. Untouched rows with a discount: 1083 and 1084 (180 with 160).

## 6. Checks run (real output, `build.py`)
```
rows 253 253 changed 16 unchanged-on-receipt 5
discount rows touched: []
```
Every id unchanged and only the `price` column differs in the 16 changed rows. `original-export.csv` is byte-identical to the downloaded file.
