import _ from "lodash";

import type {
  Layout,
  NormalSection,
  FoldedDepartureGroupedSection,
  BaseFoldedSection,
  FoldedSection,
  Row,
} from "./normal_section";
import { OvernightSection } from "./overnight_section";
import { NoServiceSection } from "./no_service_section";
import type { TimeWithCrowding } from "./departure_times";
import { adjustMinute } from "Util/timing";

export type Section =
  | (NormalSection & { type: "normal_section" })
  | (NoServiceSection & { type: "no_service_section" })
  | (OvernightSection & { type: "overnight_section" });

export type DepartureSection =
  FoldedSection | OvernightSection | NoServiceSection;

/**
 * A departure time within the above-the-fold rows of a section.
 * The row and time indices identify the exact item to move or remove.
 */
type RouteDepartureItem = {
  // Index of the departure row in the section's above-the-fold rows.
  rowIndex: number;
  // Index of the departure time within the row's times_with_crowding array.
  timeIndex: number;
  // Departure time and its associated crowding information.
  time: TimeWithCrowding;
};

/**
 * All departure items that share a route in a section.
 */
type RouteBasedDepartures = {
  // Above-the-fold departure times sharing a route.
  items: RouteDepartureItem[];
};

export const toDepartureSection = (section: Section): DepartureSection => {
  switch (section.type) {
    case "overnight_section": {
      const overnightSection: OvernightSection = {
        ...section,
        type: "overnight_section",
      };

      return overnightSection;
    }

    case "no_service_section": {
      const noServiceSection: NoServiceSection = {
        ...section,
        type: "no_service_section",
      };

      return noServiceSection;
    }

    case "normal_section": {
      const baseSection: BaseFoldedSection = {
        ...section,
        type: "folded_section",
        rows: {
          aboveFold: section.rows,
          belowFold: [],
        },
      };

      const directionCounts = _.countBy(section.rows, "direction_id");
      const directionPriority =
        (directionCounts[1] || 0) > (directionCounts[0] || 0) ? 0 : 1;

      const useLegacyDestinationGrouping =
        section.mode !== "bus" && section.grouping_type === "destination";

      const foldedSection: FoldedSection = useLegacyDestinationGrouping
        ? {
            ...baseSection,
            grouping_type: "destination",
            direction_trim_priority: directionPriority,
          }
        : {
            ...baseSection,
            grouping_type: "time",
          };

      if (foldedSection.layout.max) {
        const length = sectionLength(foldedSection);

        for (let l = length; l > foldedSection.layout.max; l--) {
          trimSection(foldedSection);
        }
      }

      return foldedSection;
    }
  }
};

/**
 * Perform one iteration of "section trimming", i.e. the process of shifting
 * departures from above-the-fold to below-the-fold while respecting sections'
 * desired layouts, until they all fit in a container without overflow.
 *
 * Operates immutably. If no sections could be trimmed, returns the same array.
 */
export const trimSections = (
  sections: DepartureSection[],
): DepartureSection[] => {
  const trimmed = _.cloneDeep(sections);

  const sortedDescSizedSections = trimmed
    .map((section) => ({ section, length: sectionLength(section) }))
    .sort(({ length: a }, { length: b }) => b - a);

  for (const trimStage of [trimOneTowardsBase, trimOneTowardsMin]) {
    if (trimStage(sortedDescSizedSections)) {
      return trimmed;
    }
  }

  return sections;
};

// Determine how many above-the-fold departure "items" a section contains, for
// the purposes of deciding which sections should be trimmed first.
const sectionLength = (section: DepartureSection): number => {
  if (section.type === "folded_section") {
    return section.rows.aboveFold.reduce(
      (sum, row) =>
        sum +
        (row.type === "departure_row" ? row.times_with_crowding.length : 1),
      0,
    );
  } else {
    return 0;
  }
};

type SizedDepartureSection = {
  length: number;
  section: DepartureSection;
};

// `trimOne` functions destructively trim departures from sections, returning
// `true` if any trimming occurred. Each iteration of section trimming tries
// each function in sequence until one succeeds or they have all been tried.
// They assume the given sections are reverse-sorted by length (largest first).

// Trim one departure from the section with the most, among those with more than
// their `base`. If no `base` is defined, acts as `trimTowardsMin`.
const trimOneTowardsBase = (sections: SizedDepartureSection[]): boolean =>
  trimOneBy(sections, (length, { min, base }) => length > (base || min));

// Trim one departure from the section with the most, among those with more than
// their `min`.
const trimOneTowardsMin = (sections: SizedDepartureSection[]): boolean =>
  trimOneBy(sections, (length, { min }) => length > min);

const trimOneBy = (
  sections: SizedDepartureSection[],
  condition: (length: number, layout: Layout) => boolean,
): boolean => {
  for (const { section, length } of sections) {
    if (
      section.type !== "folded_section" ||
      !condition(length, section.layout)
    ) {
      continue;
    }

    if (section.grouping_type === "destination" && section.mode !== "bus") {
      // legacy destination grouping
      if (trimSectionForDestinationGrouping(section)) {
        return true;
      }
    } else if (trimSection(section)) {
      return true;
    }
  }

  return false;
};

/**
 * Trims an above-the-fold departure from a folded section.
 *
 * @param section The folded section to trim.
 * @returns `true` if trimming occurred, `false` otherwise.
 */
const trimSection = (section: FoldedSection): boolean => {
  if (section.type === "folded_section") {
    switch (section.mode) {
      case "ferry":
        // TODO(dept_grouping): refactor existing "legacy" grouping code below into a function to reuse
        break;
      case "bus": {
        return trimForRouteBasedGrouping(section);
      }
      case "cr":
      case "bl":
      case "gl":
      case "m":
      case "ol":
      case "rl":
      case "sl":
      case undefined:
      // Fall through to legacy trimming behavior
    }
  }

  // Destructively shift the last above-the-fold departure time in a section to
  // below-the-fold, if possible. Returns `true` if the section was trimmed.
  if (section.type === "folded_section") {
    const {
      rows: { aboveFold, belowFold },
    } = section;

    for (let aboveIndex = aboveFold.length - 1; aboveIndex >= 0; aboveIndex--) {
      const row = aboveFold[aboveIndex];

      if (row.type === "departure_row") {
        const trimmedTimeWithCrowding = _.last(row.times_with_crowding);

        if (row.times_with_crowding.length > 1) {
          // More than one departure time; trim the last one.
          row.times_with_crowding.splice(row.times_with_crowding.length - 1);
        } else {
          // Only one departure time; trim this row entirely.
          aboveFold.splice(aboveIndex, 1);
        }

        if (trimmedTimeWithCrowding) {
          belowFold.unshift({
            ...row,
            id: _.uniqueId(`${row.id}_`),
            times_with_crowding: [trimmedTimeWithCrowding],
          });
        }

        return true;
      }
    }
  }

  return false;
};

/**
 * Trims the most appropriate latest departure for section s subject to
 * route-based grouping.
 *
 * Preserves at least the minimum number of departures per route, while
 * prioritizing imminent countdowns and the configured later-departure layout.
 * Returns whether an above-the-fold departure was moved or removed.
 *
 * @param section The folded section to trim.
 * @returns `true` if trimming occurred, `false` otherwise.
 */
const trimForRouteBasedGrouping = (section: FoldedSection): boolean => {
  const destinations = indexDeparturesByRoute(section.rows.aboveFold);
  const now = new Date();

  /**
   * When an item needs to be cut, it is the lowest-priority item among the **first** that applies:
   * - Destinations with >2 items *or* >1 item and a first countdown >2 minutes away.*
   * - Destinations with >1 item.
   * - All destinations.
   */
  const trimStages: ReadonlyArray<
    (destination: RouteBasedDepartures) => boolean
  > = [
    (destination: RouteBasedDepartures) =>
      destination.items.length > 2 ||
      (destination.items.length > 1 &&
        hasLaterFirstCountdown(destination, now)),
    ({ items }: RouteBasedDepartures) => items.length > 1,
    ({ items }: RouteBasedDepartures) => items.length > 0,
  ] as const;

  const eligibleForTrimming =
    trimStages
      .map((stage) => destinations.filter(stage))
      .find((group) => group.length > 0) ?? [];

  const lowestPriority = eligibleForTrimming.reduce<
    { destination: RouteBasedDepartures; item: RouteDepartureItem } | undefined
  >((lowest, destination) => {
    const item = destination.items.at(-1);
    if (!item) {
      // Skip destinations that have no departure to compare.
      return lowest;
    }
    if (!lowest) {
      // The first valid item becomes the initial candidate.
      return { destination, item };
    }

    const epoch = item.time.time_in_epoch;
    const lowestEpoch = lowest.item.time.time_in_epoch;

    const isLater =
      typeof epoch === "number" && typeof lowestEpoch === "number"
        ? epoch >= lowestEpoch
        : item.rowIndex > lowest.item.rowIndex;
    return isLater ? { destination, item } : lowest;
  }, undefined);

  return lowestPriority
    ? routeBasedTrimming(
        section,
        lowestPriority.destination,
        lowestPriority.item,
      )
    : false;
};

/**
 * Builds a temporary index of above-the-fold departure times by route-based
 * for trimming.
 *
 * @param rows The section's above-the-fold rows.
 * @returns Destinations in first-seen order, with each departure's row and
 * time indices.
 */
const indexDeparturesByRoute = (rows: Row[]): RouteBasedDepartures[] => {
  const destinations: RouteBasedDepartures[] = [];
  const destinationsByKey = new Map<string, RouteBasedDepartures>();

  rows.forEach((row, rowIndex) => {
    if (row.type !== "departure_row") {
      return;
    }

    const key = JSON.stringify([row.route, row.headsign]);
    let destination = destinationsByKey.get(key);
    if (!destination) {
      destination = { items: [] };
      destinationsByKey.set(key, destination);
      destinations.push(destination);
    }

    row.times_with_crowding.forEach((time, timeIndex) => {
      destination.items.push({ rowIndex, timeIndex, time });
    });
  });

  return destinations;
};

/**
 * Checks whether a destination's earliest countdown is later than two minutes.
 *
 * @param destination The destination and its departure items.
 * @param now The current time used to calculate the displayed countdown.
 * @returns `true` when the earliest countdown displays more than two minutes.
 */
const hasLaterFirstCountdown = (
  { items }: RouteBasedDepartures,
  now: Date,
): boolean => {
  const hasZeroMinuteCountdown = items.some(
    ({ time }) =>
      time.time?.type === "text" && time.time.text.toLowerCase() === "now",
  );
  if (hasZeroMinuteCountdown) {
    return false;
  }

  const firstCountdown = items
    .filter(({ time }) => time.time?.type === "minutes")
    .reduce<RouteDepartureItem | undefined>(
      (earliest, item) =>
        !earliest || item.time.time_in_epoch < earliest.time.time_in_epoch
          ? item
          : earliest,
      undefined,
    );

  return (
    firstCountdown !== undefined &&
    adjustMinute(new Date(firstCountdown.time.time_in_epoch), now) > 2
  );
};

/**
 * Removes a selected departure from above the fold and moves it to Later when
 * the layout and destination rules allow.
 *
 * @param section The section to mutate.
 * @param destination The destination containing the departure to trim.
 * @param item The specific departure time to trim.
 * @returns `true` if the departure was trimmed, otherwise `false`.
 */
const routeBasedTrimming = (
  section: FoldedSection,
  destination: RouteBasedDepartures,
  item: RouteDepartureItem,
): boolean => {
  const { aboveFold, belowFold } = section.rows;
  const aboveFoldRow = aboveFold[item.rowIndex];
  if (!aboveFoldRow || aboveFoldRow.type !== "departure_row") {
    return false;
  }

  if (aboveFoldRow.times_with_crowding.length === 1) {
    // remove the entire row from above the fold
    aboveFold.splice(item.rowIndex, 1);
  } else {
    // remove the departure time from the row
    aboveFoldRow.times_with_crowding.splice(item.timeIndex, 1);
  }

  if (
    section.layout.include_later &&
    destination.items.length === 1 &&
    item.time.time?.type === "minutes"
  ) {
    belowFold.unshift({
      ...aboveFoldRow,
      id: `${aboveFoldRow.id}_${crypto.randomUUID()}`,
      times_with_crowding: [item.time],
    });
  }

  return true;
};

const trimSectionForDestinationGrouping = (
  section: FoldedDepartureGroupedSection,
): boolean => {
  const {
    rows: { aboveFold },
    direction_trim_priority: directionTrimPriority,
  } = section;

  let directionZeroCount = 0;
  let directionOneCount = 0;
  let lastDirectionZeroRowIndex = -1;
  let lastDirectionOneRowIndex = -1;

  for (let aboveIndex = aboveFold.length - 1; aboveIndex >= 0; aboveIndex--) {
    const row = aboveFold[aboveIndex];
    if (row.type !== "departure_row") continue;

    if (row.direction_id === 0) {
      directionZeroCount++;
      if (lastDirectionZeroRowIndex === -1) {
        lastDirectionZeroRowIndex = aboveIndex;
      }
    } else {
      directionOneCount++;
      if (lastDirectionOneRowIndex === -1) {
        lastDirectionOneRowIndex = aboveIndex;
      }
    }
  }

  if (directionZeroCount === 0 && directionOneCount === 0) {
    return false;
  }

  if (directionZeroCount < directionOneCount) {
    aboveFold.splice(lastDirectionOneRowIndex, 1);
    return true;
  }

  if (directionZeroCount > directionOneCount) {
    aboveFold.splice(lastDirectionZeroRowIndex, 1);
    return true;
  }

  const indexToTrim =
    directionTrimPriority === 0
      ? lastDirectionZeroRowIndex
      : lastDirectionOneRowIndex;

  aboveFold.splice(indexToTrim, 1);
  return true;
};
