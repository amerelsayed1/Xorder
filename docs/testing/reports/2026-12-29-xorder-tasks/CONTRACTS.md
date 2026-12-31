# Shared UI contracts (agent A) — v2, 2026-12-29

Source: `apps/xorder-cloud/packages/ui/src/theme.css` (loaded by `apps/web` and `apps/landing`; `apps/menu` has its own css, so C copies the numbers, not the classes). Everything marked **new** is in the file now.

## 1. Sizes

| What | Value | Use |
|---|---|---|
| Page gutter | 24 / 20 (up to 1023px) / 16 (up to 640px) | `var(--gutter)` **new**. `SakaiLayout` applies it: a page adds **no** side padding of its own |
| Card padding | 20 | Tailwind `p-5`, or `var(--card-pad)` **new** (16 on phones) |
| Gap between sections | 24 | page root `space-y-6`, or `var(--section-gap)` **new** |
| Gap between fields | 16 | `gap-4` / `space-y-4`, or `var(--field-gap)` **new** |
| Label to its input | 6 | automatic, see section 2 |
| Gap between buttons | 8 | `gap-2` |
| Controls | 44 min | `.input`, `.btn`, `.pill-btn` give it. Do not set 38, 40 or 46 on a page |
| Compact row actions | 36 desktop, 44 up to 1023px | `.btn-sm`, `.icon-btn` |
| Table rows | 56 min | `.data-table` **new** on `<table>`: cells get 56px height and start alignment |
| Icon | 20 | `<Icon>` default size; 16 inside a button next to text |

## 2. Fields

```html
<label class="block">
  <span class="label">{{ t('…') }}</span>
  <input class="input" />            <!-- 6px gap comes from .label + .input -->
  <FormError :errors="errors" field="name" />
</label>
```
- `.input` has **no top margin any more**. Only an `.input` right after a `.label` (or in a wrapper right after a `.label`) gets the 6px. In a row, a filter or a table cell it sits flush, so `margin-top: 0` overrides can be deleted (they do no harm).
- A page with its own label class (`pm-label`, `fa-label`, …) must have its own gap, or use `.label`.
- An icon or button placed over an input inside a wrapper: position it against the full wrapper (`inset-block: 0`), not `top: 6px`.
- Fields side by side: grid with `align-items: end`, so inputs line up when one label wraps. If errors show under them, use `start` and keep labels to one line.

- `select.input` draws its own arrow, 12px from the end edge of the **page** (left in Arabic), also when the select has `dir="ltr"`. Do not set `background` or side padding on a select.
- Room for a button inside a `dir="ltr"` input (password eye): `padding-inline-end` is on the wrong side in Arabic. Set `padding-right` / `padding-left` by page direction, as `LoginView.vue` does.

### Sheets and dialogs
`Modal` and `Dialog` bodies have padding `20px var(--gutter)`. A sticky save bar inside them uses the class `modal-actions` (or `set-form-actions`): the shared css gives it margins that reach both edges. Do not write `margin: … -24px` on a page.

Focus, Tab and Escape are handled by `Modal` and `Dialog`: a page adds nothing, and Escape emits `close`. A window written inside a page uses `useDialogFocus` (`@xorder/ui/composables/useDialogFocus.js`; example in its first lines).

## 3. Page header (**new** classes)

```html
<div class="page-head">
  <div class="page-head-titles">
    <h1 class="page-title">…</h1>
    <p class="page-sub">…</p>
  </div>
  <div class="page-head-actions"> … buttons, primary one last … </div>
</div>
```
Titles at the start, actions at the end, both aligned to the **top**. The actions wrap under the title when there is no room. Replaces the `flex flex-wrap items-start|items-end justify-between` mix.

## 4. Filter row (**new** classes)

```html
<div class="filter-row">
  <label class="filter-field"><span class="label">…</span><select class="input">…</select></label>
  <label class="filter-field"><span class="label">…</span><input class="input" type="search" /></label>
  <button class="btn btn-ghost">…</button>
</div>
```
Everything lines up on the input's **bottom** edge, 44px high, 16px apart. Fields are at least 160px and grow; up to 640px each takes the full width. Labels above every field, or on none of them in that row.

## 5. Direction

- Direction comes from `<html lang dir>`, set by `setLocale()`. Teleported dialogs and toasts are inside `<body>` and inherit it. Never put `dir` on a layout container.
- Use `ms-/me-/ps-/pe-/start-/end-/text-start/text-end` and `inset-inline-*`. Never `ml-/mr-/pl-/pr-/left-/right-/text-left/text-right` (exceptions: floor plan, QR and image geometry).
- Start (right in Arabic): title, label, first column, search icon, checkbox. End (left in Arabic): page actions, close, clear, password eye, select arrow, row actions.
- Arrows that mean back/forward/next flip: add `rtl:rotate-180`. Do not flip refresh, search, check, logos, photos, play.
- An input that holds Latin data keeps `dir="ltr"` (phone, email, URL, SKU, code). In Arabic its text and placeholder sit at the right, always, and no longer jump on focus. Do not add `text-start` or `text-left` to it.

## 6. Mixed text (bidi)

| Content | Write |
|---|---|
| Phone, email, URL, SKU, barcode, ORD-27, version, IP | `<bdi dir="ltr">{{ v }}</bdi>` inside a normal cell |
| Names typed by users | `<bdi>{{ name }}</bdi>` when another text is on the same line |
| Amount with currency | `formatMinor()` (it isolates the digits), or `<span class="whitespace-nowrap"><bdi>{{ amount }}</bdi> {{ currency }}</span>`. Never inside `dir="ltr"` |
| Date or number range | one `<bdi dir="ltr">` around both ends |

A label or `FormError` inside a `dir="ltr"` wrapper keeps the page's direction by itself.

Put `dir="ltr"` on the inline `<bdi>`, not on the `<td>`, `<p>` or `<div>`: on a block it also moves the text to the wrong side.

## 7. Words

| English | Arabic |
|---|---|
| Log in | تسجيل الدخول |
| Orders | الطلبات |
| Branch | الفرع |
| Table | الطاولة |
| Bill | الحساب |

Look for an existing key in `packages/ui/src/i18n/index.js` before adding one.
