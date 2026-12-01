import _ from "lodash";

import type {
  Layout,
  NormalSection,
  FoldedDepartureGroupedSection,
  BaseFoldedSection,
  FoldedSection,
} from "./normal_section";
import { OvernightSection } from "./overnight_section";
import { NoServiceSection } from "./no_service_section";
import type { TimeWithCrowding } from "./departure_times";

export type Section =
  | (NormalSection & { type: "normal_section" })
  | (NoServiceSection & { type: "no_service_section" })
  | (OvernightSection & { type: "overnight_section" });

export type DepartureSection =
  FoldedSection | OvernightSection | NoServiceSection;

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

      const foldedSection: FoldedSection =
        section.grouping_type === "destination"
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

        for (let l = length; l > foldedSection.layout.max; l--)
          trimSection(foldedSection);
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
    if (trimStage(sortedDescSizedSections)) return trimmed;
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
      section.type === "folded_section" &&
      condition(length, section.layout)
    ) {
      if (section.grouping_type === "destination" && section.mode !== "bus") {
        if (trimSectionForDestinationGrouping(section)) return true;
      } else {
        if (trimSection(section)) return true;
      }
    }
  }

  return false;
};

// Destructively shift the last above-the-fold departure time in a section to
// below-the-fold, if possible. Returns `true` if the section was trimmed.
const trimSection = (section: FoldedSection): boolean => {
  if (section.mode === "bus") return trimLatestBusDeparture(section);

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

const busTimeSortKey = (time: TimeWithCrowding): [number, number] => {
  if (typeof time.time_in_epoch === "number") {
    return [0, time.time_in_epoch];
  }
  return [time.time?.type === "headway" ? 3 : 2, 0];
};

const trimLatestBusDeparture = (section: FoldedSection): boolean => {
  const { aboveFold, belowFold } = section.rows;
  let latestRowIndex = -1;
  let latestTimeIndex = -1;
  let latestKey: [number, number] | undefined;

  aboveFold.forEach((row, rowIndex) => {
    if (row.type !== "departure_row") return;
    row.times_with_crowding.forEach((time, timeIndex) => {
      const key = busTimeSortKey(time);
      if (
        !latestKey ||
        key[0] > latestKey[0] ||
        (key[0] === latestKey[0] && key[1] >= latestKey[1])
      ) {
        latestKey = key;
        latestRowIndex = rowIndex;
        latestTimeIndex = timeIndex;
      }
    });
  });

  const row = aboveFold[latestRowIndex];
  if (!row || row.type !== "departure_row") return false;
  const trimmedTime = row.times_with_crowding[latestTimeIndex];
  if (row.times_with_crowding.length === 1) {
    aboveFold.splice(latestRowIndex, 1);
  } else {
    row.times_with_crowding.splice(latestTimeIndex, 1);
  }
  belowFold.unshift({
    ...row,
    id: _.uniqueId(`${row.id}_`),
    times_with_crowding: [trimmedTime],
  });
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
