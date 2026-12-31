// XORD-053: the checkout's Send order button. It is disabled, and only then
// pale, when a press could do nothing: the order is already being sent, or
// nothing can be ordered (canOrder: empty cart, no order type, or a WhatsApp
// menu with no number). A form that is not yet valid keeps the button enabled
// and in full colour; the press shows the field message (XORD-090).
export function sendButtonDisabled({ canOrder, isSubmitting }) {
    return !!isSubmitting || !canOrder
}
