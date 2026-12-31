import { describe, expect, test } from "@jest/globals";

import {
  advanceLayoutFit,
  startLayoutFit,
  type LayoutFitSearch,
} from "Components/departures/layout_fit";
import { toDepartureSection } from "Components/departures/section";
import { MIN_LATER_DEPARTURES } from "Components/departures/later_departures";
import { departureRow, normalSection } from "./factories";

describe("startLayoutFit", () => {
  test("builds a candidate for each trimmed layout", () => {
    const sections = [
      toDepartureSection(
        normalSection.build({
          layout: { min: 1, include_later: false },
          rows: departureRow.buildList(3),
        }),
      ),
    ];

    const { remainingSearches } = startLayoutFit(sections);
    if (!remainingSearches) {
      throw new Error("expected an active search");
    }

    expect(
      remainingSearches.candidates.map((candidate) =>
        candidate[0].type === "folded_section"
          ? candidate[0].rows.aboveFold.length
          : 0,
      ),
    ).toEqual([3, 2, 1]);
    expect(remainingSearches.candidates[0]).toBe(sections);
  });

  test("does not initialize `laterDeparturesVisibleLayout` when `include_later` is false", () => {
    const sections = [
      toDepartureSection(
        normalSection.build({
          layout: { min: 1, include_later: false },
          rows: departureRow.buildList(MIN_LATER_DEPARTURES + 1),
        }),
      ),
    ];

    const { remainingSearches } = startLayoutFit(sections);
    if (!remainingSearches) {
      throw new Error("expected an active search");
    }

    expect(remainingSearches.laterDeparturesVisibleLayout).toBeUndefined();
  });

  test("selects an intermediate trimmed layout to measure", () => {
    const sections = [
      toDepartureSection(
        normalSection.build({
          layout: { min: 1, include_later: false },
          rows: departureRow.buildList(5),
        }),
      ),
    ];

    const { remainingSearches, sections: resultSections } =
      startLayoutFit(sections);
    if (!remainingSearches) {
      throw new Error("expected an active search");
    }

    // Index 2 is the midpoint (zero-indexed) for a list of 5 entries
    expect(resultSections).toBe(remainingSearches.candidates[2]);
  });

  test("starts a new segment when trimming reaches the Later Departures threshold", () => {
    const sections = [
      toDepartureSection(
        normalSection.build({
          layout: { min: 1, include_later: true },
          rows: departureRow.buildList(MIN_LATER_DEPARTURES + 2),
        }),
      ),
    ];

    const { remainingSearches } = startLayoutFit(sections);

    if (!remainingSearches?.laterDeparturesVisibleLayout) {
      throw new Error("expected laterDeparturesVisibleLayout to be set");
    }

    const section = remainingSearches.laterDeparturesVisibleLayout[0];
    expect(section).toBeDefined();
    expect(
      section.type === "folded_section" ? section.rows.belowFold.length : -1,
    ).toBe(MIN_LATER_DEPARTURES);
  });

  test("detects the Later Departures threshold across multiple sections", () => {
    const sections = [
      toDepartureSection(
        normalSection.build({
          layout: { min: 1, include_later: true },
          rows: departureRow.buildList(MIN_LATER_DEPARTURES + 2),
        }),
      ),
      toDepartureSection(
        normalSection.build({
          layout: { min: 1, include_later: false },
          rows: departureRow.buildList(1),
        }),
      ),
    ];

    const { remainingSearches } = startLayoutFit(sections);
    if (!remainingSearches?.laterDeparturesVisibleLayout) {
      throw new Error("expected laterDeparturesVisibleLayout to be set");
    }

    const [thresholdSection, unchangedSection] =
      remainingSearches.laterDeparturesVisibleLayout;
    expect(
      thresholdSection.type === "folded_section"
        ? thresholdSection.rows.belowFold.length
        : -1,
    ).toBe(MIN_LATER_DEPARTURES);
    expect(
      unchangedSection.type === "folded_section"
        ? unchangedSection.rows.aboveFold.length
        : -1,
    ).toBe(1);
  });

  test("reports overflow when no more candidates are available", () => {
    const sections = [
      toDepartureSection(
        normalSection.build({
          layout: { min: 1 },
          rows: departureRow.buildList(1),
        }),
      ),
    ];

    expect(startLayoutFit(sections)).toEqual({
      remainingSearches: null,
      sections,
      warnings: ["layout failed: departures will overflow"],
    });
  });
});

describe("advanceLayoutFit", () => {
  test("uses each measurement to find the fullest fitting layout", () => {
    const original = [
      toDepartureSection(
        normalSection.build({
          mode: "rl",
          rows: departureRow.buildList(5),
        }),
      ),
    ];
    const first = startLayoutFit(original);
    if (!first.remainingSearches) {
      throw new Error("expected an active search");
    }

    // For five rows, index two is the midpoint in the binary search
    expect(first.sections).toBe(first.remainingSearches.candidates[2]);

    const second = advanceLayoutFit(
      first.sections,
      false,
      first.remainingSearches,
    );
    if (!second.remainingSearches) {
      throw new Error("expected an active search");
    }

    // For three rows remaining, index one is the midpoint in the binary search
    expect(second.sections).toBe(second.remainingSearches.candidates[1]);

    const final = advanceLayoutFit(
      second.sections,
      true,
      second.remainingSearches,
    );
    expect(final.remainingSearches).toBeNull();
    expect(final.sections).toBe(first.sections);
    expect(final.warnings).toEqual([]);
  });

  test.each([false, true])(
    "discards a stale search when overflow is %s",
    (overflowing: boolean) => {
      const stale = [
        toDepartureSection(
          normalSection.build({
            mode: "rl",
            rows: departureRow.buildList(4),
          }),
        ),
      ];
      const sections = [
        toDepartureSection(
          normalSection.build({
            mode: "rl",
            rows: departureRow.buildList(4),
          }),
        ),
      ];
      const search: LayoutFitSearch = {
        candidates: [stale],
        overflowingIndex: 0,
        lowestFitIndex: 1,
      };

      const result = advanceLayoutFit(sections, overflowing, search);
      expect(result.warnings).toEqual([
        "layout fit search lost current departure layout",
      ]);
      if (overflowing) {
        expect(result.remainingSearches?.candidates[0]).toBe(sections);
        expect(result.sections).not.toBe(sections);
      } else {
        expect(result.remainingSearches).toBeNull();
        expect(result.sections).toBe(sections);
      }
    },
  );

  test("reports both a stale search and an untrimmable overflowing layout", () => {
    const stale = [
      toDepartureSection(
        normalSection.build({
          mode: "rl",
          rows: departureRow.buildList(2),
        }),
      ),
    ];
    const sections = [
      toDepartureSection(
        normalSection.build({
          mode: "rl",
          rows: departureRow.buildList(1),
        }),
      ),
    ];
    const search: LayoutFitSearch = {
      candidates: [stale],
      overflowingIndex: 0,
      lowestFitIndex: 1,
    };

    expect(advanceLayoutFit(sections, true, search)).toEqual({
      remainingSearches: null,
      sections,
      warnings: [
        "layout fit search lost current departure layout",
        "layout failed: departures will overflow",
      ],
    });
  });
});
