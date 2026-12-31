// Where guests see each uploaded image, and the shape of the frame it sits in.
// The crop dialog, its previews, the advised photo size and the safe area all
// read this one table. The numbers were measured in the running guest menu
// (docs/testing/reports/2026-12-29-xorder-tasks/IMAGE_PLACEMENTS.md); when the
// menu's CSS changes, change them here too.
//
//   device  the screen the size was measured on (see SCREENS)
//   w, h    size there, in CSS pixels. For `contain` they are the maximum
//   fit     what the page does with the picture; always centred
//   ratios  the narrowest and widest shape this frame takes between its breakpoints
//   rare    a worst case: previewed and kept in the safe area, but not used to
//           advise a photo size
//   look    which mock-up the preview draws around it
//   border  a border inside the size, so the picture has that much less room

export const SCREENS = {
    phone: { width: 390, height: 844, density: 3 },
    tablet: { width: 768, height: 1024, density: 2 },
    desktop: { width: 1440, height: 900, density: 2 },
    print: { width: 0, height: 0, density: 2 },
}

// The details window has no fixed height: on a phone it follows the window's
// height, on a computer it grows with the item's options. The two `rare` frames
// are the widest and the tallest it was measured at.
const ITEM_FRAMES = [
    { id: 'card', device: 'phone', w: 88, h: 88, radius: 12, look: 'row' },
    { id: 'details', device: 'phone', w: 390, h: 219, ratios: [1.28, 3.12], look: 'details' },
    { id: 'details_short', device: 'phone', w: 560, h: 180, rare: true, look: 'details' },
    { id: 'cart', device: 'phone', w: 62, h: 62, radius: 12, look: 'cart' },
    // Two or three item photos side by side in an offer on the menu popup.
    { id: 'offer', device: 'phone', w: 117.3, h: 180, ratios: [0.59, 1.33], look: 'plain' },
    { id: 'card', device: 'tablet', w: 362.5, h: 241.7, ratios: [1.5, 1.5], look: 'card' },
    { id: 'only_card', device: 'tablet', w: 738, h: 415.1, ratios: [16 / 9, 16 / 9], look: 'card' },
    { id: 'details', device: 'tablet', w: 600, h: 307.2, ratios: [1.85, 2.86], look: 'details' },
    { id: 'card', device: 'desktop', w: 332, h: 207.5, ratios: [1.6, 1.6], look: 'card' },
    { id: 'details', device: 'desktop', w: 423.2, h: 610, ratios: [0.39, 0.7], look: 'details_side' },
    { id: 'details_many', device: 'desktop', w: 390, h: 994, rare: true, look: 'details_side' },
]

const LOGO_FRAMES = [
    { id: 'topbar', device: 'phone', w: 39, h: 39, radius: '50%', border: 2, look: 'topbar' },
    { id: 'info', device: 'phone', w: 54, h: 54, radius: 14, look: 'info' },
    { id: 'topbar', device: 'desktop', w: 46, h: 46, radius: '50%', border: 2, look: 'topbar' },
    { id: 'hero_logo', device: 'desktop', w: 106, h: 106, radius: '50%', border: 5, look: 'hero_logo' },
    { id: 'receipt', device: 'print', w: 200, h: 120, fit: 'contain', look: 'receipt' },
]

// `aspect` is the shape of the file we save. No single shape suits every frame,
// so each frame crops the saved file again, and the previews show that.
// `mode`: crop = pick a part; pad = may also zoom out until the whole picture
// fits, with transparent space around it; whole = never cropped.
export const PLACEMENTS = {
    item: { mode: 'crop', aspect: 4 / 3, frames: ITEM_FRAMES },
    logo: { mode: 'pad', aspect: 1, frames: LOGO_FRAMES },
    qr_logo: {
        mode: 'pad', aspect: 1,
        frames: [{ id: 'qr', device: 'print', w: 68, h: 68, radius: '12%', fit: 'contain', look: 'qr' }],
    },
    cover: {
        mode: 'crop', aspect: 3, hiddenOn: ['phone', 'tablet'],
        frames: [
            { id: 'hero', device: 'desktop', w: 1440, h: 310, ratios: [2.9, 6.2], look: 'hero' },
            { id: 'link', device: 'print', w: 400, h: 400, fit: 'contain', look: 'plain' },
        ],
    },
    popup: {
        mode: 'whole',
        frames: [
            { id: 'popup', device: 'phone', w: 358, h: 506, fit: 'contain', look: 'popup' },
            { id: 'popup', device: 'desktop', w: 480, h: 540, fit: 'contain', look: 'popup' },
        ],
    },
    // Super Admin, landing page, "Industries".
    industry: {
        mode: 'crop', aspect: 4 / 3,
        frames: [
            { id: 'tile', device: 'phone', w: 171, h: 170, ratios: [0.91, 1.51], radius: 22, look: 'tile' },
            { id: 'tile', device: 'desktop', w: 233, h: 170, ratios: [0.94, 1.61], radius: 22, look: 'tile' },
        ],
    },
    // No page shows these to a guest today; the dialog says so.
    category: { mode: 'crop', aspect: 1, frames: [] },
    feature: { mode: 'crop', aspect: 1, frames: [] },
    // An image whose destination is not known: keep all of it, promise nothing.
    other: { mode: 'whole', frames: [] },
}

const BY_FOLDER = { items: 'item', logos: 'logo', covers: 'cover', categories: 'category' }

/** The placement a page asked for, else the usual one for its upload folder. */
export function placementKey(placement, folder) {
    if (PLACEMENTS[placement]) return placement
    return BY_FOLDER[folder] || 'other'
}

export const framesOn = (placement, device) => placement.frames.filter((f) => f.device === device)
export const devicesOf = (placement) => Object.keys(SCREENS).filter((d) => framesOn(placement, d).length)
