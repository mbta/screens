/**
 * @file Finds a fitting departure layout while minimizing rendered measurements.
 *
 * Whether departures fit depends on their rendered height, which cannot be
 * determined by section-trimming rules alone. Rendering and measuring one
 * trim at a time can require many React updates and exceed its nested-update
 * limit, so this module coordinates a search over trimmed layouts instead.
 *
 * Generates candidates in section-trimming order, then binary-searches the
 * layouts using overflow measurements supplied by the caller. A search stops
 * at the "Later Departures" threshold because that component can increase
 * layout height; if earlier candidates overflow, fitting resumes from the
 * threshold layout.
 */
import { trimSections, type DepartureSection } from "./section";
import { MIN_LATER_DEPARTURES } from "./later_departures";

/**
 * State for a binary search across layouts with fewer visible departures.
 */
export type LayoutFitSearch = {
  // TODO(dept_grouping): Remove the legacy destination grouping comment
  /**
   * Successive layouts in trim order, starting with the original. For example,
   * a time-grouped section with four departure times (whether in one row or
   * four rows) and a minimum of one can produce layouts containing 4, 3, 2,
   * and 1 times, unless Later Departures interrupts the sequence. Trimming
   * rules vary by section: legacy destination grouping can remove a whole row
   * at once. With multiple sections, each step trims whichever section the
   * rules select; it does not trim every section.
   */
  candidates: DepartureSection[][];
  // Highest index known to overflow the container.
  overflowingIndex: number;
  // Lowest index known to fit within the container.
  lowestFitIndex: number;
  // Layout that would make "Later Departures" visible if no less-trimmed layout fits.
  laterDeparturesVisibleLayout?: DepartureSection[];
};

/**
 * The result of advancing a layout fit search.
 */
type FitSearchResult = {
  // Remaining search state, or null when the search is complete.
  remainingSearches: LayoutFitSearch | null;
  // Layout to render and, if needed, measure next.
  sections: DepartureSection[];
  // Warnings produced while advancing the search.
  warnings: string[];
};

/**
 * Departure layouts generated during trimming, including the layout that would
 * make "Later Departures" visible.
 */
type TrimCandidates = {
  // Layouts ordered from the original layout to the smallest layout.
  candidates: DepartureSection[][];
  // Layout that would make "Later Departures" visible if no less-trimmed layout fits.
  laterDeparturesVisibleLayout?: DepartureSection[];
};

/**
 * Starts a search for a fitting layout after the current layout overflows.
 *
 * @param sections The overflowing departure layout.
 * @returns The next layout, remaining search state, and any warnings.
 */
export const startLayoutFit = (
  sections: DepartureSection[],
): FitSearchResult => {
  const { candidates, laterDeparturesVisibleLayout } =
    getTrimCandidates(sections);
  return nextLayoutFit(sections, {
    candidates,
    // The original layout at index 0 is already known to overflow.
    overflowingIndex: 0,
    // Use an out-of-range sentinel until a candidate is measured as fitting.
    lowestFitIndex: candidates.length,
    laterDeparturesVisibleLayout,
  });
};

/**
 * Builds a sequence of layouts by removing visible departures one trim at a
 * time. It stops before a trim would make "Later Departures" visible and
 * potentially increase the layout height.
 *
 * @param sections The starting departure layout.
 * @returns The original and successively smaller layouts, plus the layout that
 * would cross the "Later Departures" threshold, if one exists.
 */
const getTrimCandidates = (sections: DepartureSection[]): TrimCandidates => {
  const candidates = [sections];
  let currentSections = sections;
  let laterDeparturesVisibleLayout: DepartureSection[] | undefined;

  while (true) {
    const trimmedSections = trimSections(currentSections);
    if (trimmedSections === currentSections) {
      break;
    }

    // Later Departures change the layout height - detect it before adding this
    // layout to the candidate list.
    const thresholdCrossed = trimmedSections.some((section, index) =>
      crossesLaterDeparturesThreshold(currentSections[index], section),
    );

    if (thresholdCrossed) {
      laterDeparturesVisibleLayout = trimmedSections;
      break;
    }

    candidates.push(trimmedSections);
    currentSections = trimmedSections;
  }

  return { candidates, laterDeparturesVisibleLayout };
};

/**
 * Checks whether trimming moves a folded section across the threshold that
 * makes "Later Departures" visible.
 *
 * @param previous The layout before trimming.
 * @param section The corresponding layout after trimming.
 * @returns Whether the trimmed section crossed the threshold.
 */
const crossesLaterDeparturesThreshold = (
  previous: DepartureSection,
  section: DepartureSection,
): boolean =>
  section.type === "folded_section" &&
  previous.type === "folded_section" &&
  section.layout.include_later &&
  previous.rows.belowFold.length < MIN_LATER_DEPARTURES &&
  section.rows.belowFold.length >= MIN_LATER_DEPARTURES;

/**
 * Selects the next layout to measure or completes the search.
 *
 * @param sections The layout that was most recently measured for overflow.
 * @param search The search state whose overflow and fitting bounds account for the measured layout.
 * @returns The next layout, remaining search state, and any warnings.
 */
const nextLayoutFit = (
  sections: DepartureSection[],
  search: LayoutFitSearch,
): FitSearchResult => {
  const {
    candidates,
    overflowingIndex,
    lowestFitIndex,
    laterDeparturesVisibleLayout,
  } = search;

  if (lowestFitIndex - overflowingIndex > 1) {
    // More candidates remain between the known overflowing and fitting layouts.
    const midpoint = Math.floor((overflowingIndex + lowestFitIndex) / 2);
    return {
      remainingSearches: search,
      sections: candidates[midpoint],
      warnings: [],
    };
  } else if (lowestFitIndex < candidates.length) {
    // The search is complete; the lowest fitting trimmed candidate is known.
    return {
      remainingSearches: null,
      sections: candidates[lowestFitIndex],
      warnings: [],
    };
  } else if (laterDeparturesVisibleLayout) {
    // No trimmed candidate fits, so try the layout that introduces "Later Departures".
    return {
      remainingSearches: null,
      sections: laterDeparturesVisibleLayout,
      warnings: [],
    };
  } else {
    // No candidate or next segment fits, so report overflow.
    return {
      remainingSearches: null,
      sections,
      warnings: ["layout failed: departures will overflow"],
    };
  }
};

/**
 * Updates the layout fit search based on whether the measured layout overflows.
 *
 * @param sections The layout measured for overflow.
 * @param overflowing Whether the measured layout currently overflows.
 * @param search The active binary search.
 * @returns The next layout to measure, the updated or completed search, and
 * any warnings produced while advancing it.
 */
export const advanceLayoutFit = (
  sections: DepartureSection[],
  overflowing: boolean,
  search: LayoutFitSearch,
): FitSearchResult => {
  const index = search.candidates.indexOf(sections);

  if (index === -1) {
    const warning = "layout fit search lost current departure layout";
    if (!overflowing) {
      return { remainingSearches: null, sections, warnings: [warning] };
    }
    const result = startLayoutFit(sections);
    return { ...result, warnings: [warning, ...result.warnings] };
  }

  return nextLayoutFit(sections, {
    ...search,
    overflowingIndex: overflowing ? index : search.overflowingIndex,
    lowestFitIndex: overflowing ? search.lowestFitIndex : index,
  });
};
