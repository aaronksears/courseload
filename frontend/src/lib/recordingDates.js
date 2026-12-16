import { format, parseISO } from "date-fns";

export const formatShortDate = (iso) => (iso ? format(parseISO(iso), "EEE, MMM d") : "");
export const formatLongDate = (iso) => (iso ? format(parseISO(iso), "EEEE, MMMM d, yyyy") : "");
