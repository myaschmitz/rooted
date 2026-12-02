import dayjs from "dayjs";
import type { Event } from "../types/Plant";

export const sortNewestFirst = (events: Event[]): Event[] =>
  [...events].sort((a, b) => dayjs(b.date).valueOf() - dayjs(a.date).valueOf());
