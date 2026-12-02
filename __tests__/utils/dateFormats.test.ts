import AsyncStorage from "@react-native-async-storage/async-storage";
import {
  DATE_FORMATS,
  DEFAULT_DATE_FORMAT,
  formatDateAs,
  resolveDateFormat,
} from "../../constants/dateFormats";
import { DateTimeService } from "../../services/DateTimeService";

// Local noon (no "Z"), so the calendar day is the same in every timezone.
// A string rather than a Date: jest.setup.js mocks Date while modules load.
const SEP_5 = "2026-09-05T12:00:00";

describe("date formats", () => {
  it("defaults to the month-name format", () => {
    expect(DEFAULT_DATE_FORMAT).toBe("MMM D, YYYY");
    expect(DATE_FORMATS[0].value).toBe(DEFAULT_DATE_FORMAT);
  });

  it.each([
    ["MMM D, YYYY", "Sep 5, 2026"],
    ["MM/DD/YYYY", "09/05/2026"],
    ["YYYY/MM/DD", "2026/09/05"],
    ["DD/MM/YYYY", "05/09/2026"],
  ])("formats %s as %s", (format, expected) => {
    expect(formatDateAs(SEP_5, format)).toBe(expected);
  });

  it("formats Date objects", () => {
    expect(formatDateAs(new Date(2026, 8, 5, 12), "YYYY/MM/DD")).toBe("2026/09/05");
  });

  it("falls back to the default when nothing or something unknown is saved", () => {
    expect(resolveDateFormat(null)).toBe(DEFAULT_DATE_FORMAT);
    expect(resolveDateFormat(undefined)).toBe(DEFAULT_DATE_FORMAT);
    expect(resolveDateFormat("not-a-format")).toBe(DEFAULT_DATE_FORMAT);
    expect(formatDateAs(SEP_5, null)).toBe("Sep 5, 2026");
  });

  it("keeps an explicitly saved format", () => {
    expect(resolveDateFormat("MM/DD/YYYY")).toBe("MM/DD/YYYY");
  });
});

describe("DateTimeService.formatDate", () => {
  const getItem = AsyncStorage.getItem as jest.Mock;
  afterEach(() => getItem.mockReset());

  it("uses the default when the user never chose a format", async () => {
    getItem.mockResolvedValue(null);
    await expect(DateTimeService.formatDate(SEP_5)).resolves.toBe("Sep 5, 2026");
  });

  it("uses the saved format", async () => {
    getItem.mockResolvedValue("MM/DD/YYYY");
    await expect(DateTimeService.formatDate(SEP_5)).resolves.toBe("09/05/2026");
  });

  it("formats YYYY/MM/DD as year first", async () => {
    getItem.mockResolvedValue("YYYY/MM/DD");
    await expect(DateTimeService.formatDate(SEP_5)).resolves.toBe("2026/09/05");
  });
});
