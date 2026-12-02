import { sortNewestFirst } from "../../utils/eventHistory";
import type { Event } from "../../types/Plant";

const ev = (id: string, event_type: Event["event_type"], date: string) =>
  ({ id, event_type, date, plant_id: "p1" }) as Event;

describe("eventHistory", () => {
  it("sorts newest first", () => {
    const events = sortNewestFirst([
      ev("w1", "water", "2026-11-01T09:00:00Z"),
      ev("f1", "fertigate", "2026-11-05T09:00:00Z"),
      ev("w2", "water", "2026-11-08T09:00:00Z"),
      ev("w3", "water", "2026-11-15T09:00:00Z"),
      ev("l1", "new_leaf", "2026-11-16T09:00:00Z"),
    ]);
    expect(events.map((e) => e.id)).toEqual(["l1", "w3", "w2", "f1", "w1"]);
  });
});
