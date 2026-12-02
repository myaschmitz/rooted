import dayjs from "dayjs";

/** The date format used until someone picks another one in Settings. */
export const DEFAULT_DATE_FORMAT = "MMM D, YYYY";

/** Formats offered in Settings → Date format. Values are dayjs format strings. */
export const DATE_FORMATS = [
  { label: "Month name (default)", value: DEFAULT_DATE_FORMAT },
  { label: "MM/DD/YYYY", value: "MM/DD/YYYY" },
  { label: "YYYY/MM/DD", value: "YYYY/MM/DD" },
  { label: "DD/MM/YYYY", value: "DD/MM/YYYY" },
] as const;

export type DateFormatValue = (typeof DATE_FORMATS)[number]["value"];

/** The saved preference if it is one we offer, otherwise the default. */
export const resolveDateFormat = (saved: string | null | undefined): DateFormatValue =>
  DATE_FORMATS.find((f) => f.value === saved)?.value ?? DEFAULT_DATE_FORMAT;

/** Format a date (Date or ISO string) with a saved date-format preference. */
export const formatDateAs = (date: Date | string, format: string | null | undefined): string =>
  dayjs(date).format(resolveDateFormat(format));
