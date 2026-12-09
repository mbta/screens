/** @jest-environment jsdom */

import { describe, expect, jest, test } from "@jest/globals";
import { render, screen } from "@testing-library/react";

import {
  NormalSection,
  type FoldedSection,
} from "Components/departures/normal_section";
import { MIN_LATER_DEPARTURES } from "Components/departures/later_departures";
import type DepartureRow from "Components/departures/departure_row";

jest.mock("Util/dataset", () => ({
  fetchDatasetValue: () => "10",
  getDatasetValue: () => undefined,
}));

/**
 * Builds a departure row with a route and destination based on its ID.
 *
 * @param id Identifier used for the row, route, and destination.
 * @returns A bus departure row.
 */
const departureRow = (id: string): DepartureRow => ({
  id,
  route: { type: "text", color: "yellow", text: id },
  headsign: { headsigns: [`Destination ${id}`] },
  times_with_crowding: [
    {
      id: `time-${id}`,
      time: { type: "minutes", minutes: 5 },
      time_in_epoch: 1_798_761_900,
      is_live: false,
      crowding: null,
    },
  ],
  direction_id: 0,
  is_first_trip: false,
  isBeforeDirectionSplit: false,
  enableTimePaging: true,
});

/**
 * Renders a folded departure section with configurable later-departure rows.
 *
 * @param includeLater Whether later departures are included in the section.
 * @param laterCount Number of below-fold departure rows to add.
 * @returns The rendered section.
 */
const renderSection = (includeLater: boolean, laterCount: number) => {
  const section: FoldedSection = {
    type: "folded_section",
    grouping_type: "time",
    layout: { base: null, max: null, min: 1, include_later: includeLater },
    header: {
      title: null,
      arrow: null,
      subtitle: null,
      wayfinding_information: null,
    },
    rows: {
      aboveFold: [{ ...departureRow("above"), type: "departure_row" }],
      belowFold: [...Array(laterCount).keys()].map((index) =>
        departureRow(`later-${index}`),
      ),
    },
  };
  return render(<NormalSection {...section} />);
};

describe("NormalSection", () => {
  describe("Later Departures", () => {
    test.each([...Array(MIN_LATER_DEPARTURES).keys()])(
      `does not render Later Departures with %i below-fold rows (fewer than ${MIN_LATER_DEPARTURES})`,
      (count) => {
        renderSection(true, count);

        expect(screen.getByText("Destination above")).toBeInTheDocument();
        expect(
          screen.queryByRole("heading", { name: "Later Departures" }),
        ).not.toBeInTheDocument();
        expect(
          screen.queryByText("Destination later-0"),
        ).not.toBeInTheDocument();
      },
    );

    test("does not render Later Departures when disabled, even at the threshold", () => {
      renderSection(false, MIN_LATER_DEPARTURES);

      expect(screen.getByText("Destination above")).toBeInTheDocument();
      expect(
        screen.queryByRole("heading", { name: "Later Departures" }),
      ).not.toBeInTheDocument();
      expect(screen.queryByText("Destination later-0")).not.toBeInTheDocument();
    });

    test.each([MIN_LATER_DEPARTURES, MIN_LATER_DEPARTURES + 1])(
      "renders Later Departures with %i below-fold rows when enabled",
      (count) => {
        renderSection(true, count);

        expect(screen.getByText("Destination above")).toBeInTheDocument();
        expect(
          screen.getByRole("heading", { name: "Later Departures" }),
        ).toBeInTheDocument();
        for (let index = 0; index < count; index++) {
          expect(
            screen.getByText(`Destination later-${index}`),
          ).toBeInTheDocument();
        }
      },
    );
  });
});
