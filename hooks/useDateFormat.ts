import { useEffect, useState } from "react";
import { DEFAULT_DATE_FORMAT, DateFormatValue } from "../constants/dateFormats";
import { DateTimeService } from "../services/DateTimeService";

/** The user's saved date format (Settings → Date format), read once on mount. */
export function useDateFormat(): DateFormatValue {
  const [format, setFormat] = useState<DateFormatValue>(DEFAULT_DATE_FORMAT);

  useEffect(() => {
    let active = true;
    DateTimeService.getDateFormat().then((saved) => {
      if (active) setFormat(saved);
    });
    return () => {
      active = false;
    };
  }, []);

  return format;
}
