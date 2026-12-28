// A short message at the bottom of the screen, shown by components/Toasts.jsx. One at a time.
// { text, action: { label, run }, error }
export const TOAST_EVENT = "courseload:toast";
export const TOAST_MS = 8000;
export const showToast = (toast) => window.dispatchEvent(new CustomEvent(TOAST_EVENT, { detail: toast }));
