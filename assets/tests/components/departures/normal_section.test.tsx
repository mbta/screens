/** @jest-environment jsdom */

import { describe, expect, jest, test } from "@jest/globals";
import { render, screen } from "@testing-library/react";

import {
  NormalSection,
  type FoldedSection,
} from "Components/departures/normal_section";
import { MIN_LATER_DEPARTURES } from "Components/departures/later_departures";
import { departureRow } from "./factories";

jest.mock("Util/dataset", () => ({
  fetchDatasetValue: () => "10",
  getDatasetValue: () => undefined,
}));

const buildDepartureRow = (id: string) => {
  const row = departureRow.build({
    id,
    headsign: { headsigns: [`Destination ${id}`] },
  });
  if (row.type !== "departure_row") {
    throw new Error("Expected departure row from factory");
  }
  return row;
};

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
      aboveFold: [buildDepartureRow("above")],
      belowFold: [...Array(laterCount).keys()].map((index) =>
        buildDepartureRow(`later-${index}`),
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
