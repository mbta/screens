/** @jest-environment jsdom */

import {
  afterEach,
  beforeEach,
  describe,
  expect,
  jest,
  test,
} from "@jest/globals";
import { act, cleanup, render, screen, within } from "@testing-library/react";
import LaterDepartures, {
  MAX_PAGE_RATE_MS,
} from "Components/departures/later_departures";
import DepartureRow from "Components/departures/departure_row";
import { Provider as CurrentPageProvider } from "Context/current_page_provider";
import * as dataset from "Util/dataset";
import * as utils from "Util/utils";
import { departureRow } from "./factories";

describe("LaterDepartures", () => {
  const refreshRateSeconds = 10;
  const selectedRouteClass = "later-departures__route--selected";
  const routePillSelector = ".route-pill";
  const outlinedRoutePillClass = "route-pill--outline";

  /**
   * Builds distinct departure rows with both full and abbreviated route labels.
   * @param count Number of departure rows to build.
   * @returns Rows in their expected display order.
   */
  const buildRows = (count: number): DepartureRow[] => {
    const rows: DepartureRow[] = [];
    for (let index = 0; index < count; index++) {
      rows.push(
        departureRow.build({
          id: `row-${index + 1}`,
          headsign: { headsigns: [`Destination ${index + 1}`] },
          times_with_crowding: [],
          route: {
            type: "text",
            color: "yellow",
            text: `Route ${index + 1}`,
            route_abbrev: `R${index + 1}`,
          },
        }),
      );
    }
    return rows;
  };

  /**
   * Returns the route list items in display order.
   * @returns Route list items in the header.
   */
  const headerRouteItems = () =>
    within(screen.getByRole("list")).queryAllByRole("listitem");

  /**
   * Finds carousel departure rows by their destination text.
   * @returns Carousel row elements in display order.
   */
  const carouselDepartureRows = () =>
    screen.queryAllByText(/^Destination \d+$/).map((destination) => {
      const carouselRow = destination.closest<HTMLElement>(".departure-row");
      if (!carouselRow) {
        throw new Error("Missing departure row");
      }
      return carouselRow;
    });

  /**
   * Advances the carousel's fake clock.
   * @param milliseconds Amount of simulated time to advance.
   */
  const advance = (milliseconds: number) => {
    act(() => {
      jest.advanceTimersByTime(milliseconds);
    });
  };

  /**
   * Mocks the refresh rate and rejects unexpected dataset keys.
   * @param value Refresh rate returned by the mock.
   */
  const mockRefreshRate = (value: string) =>
    jest.spyOn(dataset, "fetchDatasetValue").mockImplementation((key) => {
      if (key !== "refreshRate") {
        throw new Error(`Unexpected dataset key: ${key}`);
      }
      return value;
    });

  beforeEach(() => {
    jest.useFakeTimers();
    // Keep paging deterministic without relying on the host screen's dataset.
    mockRefreshRate(String(refreshRateSeconds));
    // jsdom has no layout, so individual tests supply overflow behavior.
    jest.spyOn(utils, "hasOverflowX").mockReturnValue(false);
  });

  afterEach(() => {
    cleanup();
    jest.useRealTimers();
    jest.restoreAllMocks();
  });

  describe("initial rendering", () => {
    test("renders the Later Departures heading", () => {
      render(<LaterDepartures rows={buildRows(7)} />);

      expect(
        screen.getByRole("heading", { name: "Later Departures" }),
      ).toBeVisible();
    });

    test("renders at most five routes and their matching rows in order", () => {
      render(<LaterDepartures rows={buildRows(7)} />);

      const headerItems = headerRouteItems();
      const carouselRows = carouselDepartureRows();

      expect(headerItems).toHaveLength(5);
      expect(carouselRows).toHaveLength(5);
      for (const [index, headerItem] of headerItems.entries()) {
        const carouselRow = carouselRows[index];
        expect(headerItem).toHaveTextContent(`R${index + 1}`);
        expect(carouselRow).toHaveTextContent(`Destination ${index + 1}`);
        expect(carouselRow).toHaveTextContent(`Route ${index + 1}`);
      }
    });

    test("selects the first route and outlines the remaining routes initially", () => {
      render(<LaterDepartures rows={buildRows(7)} />);

      const [firstHeaderItem, ...remainingHeaderItems] = headerRouteItems();
      expect(firstHeaderItem).toHaveClass(selectedRouteClass);
      expect(firstHeaderItem.querySelector(routePillSelector)).not.toHaveClass(
        outlinedRoutePillClass,
      );
      for (const headerItem of remainingHeaderItems) {
        expect(headerItem).not.toHaveClass(selectedRouteClass);
        expect(headerItem.querySelector(routePillSelector)).toHaveClass(
          outlinedRoutePillClass,
        );
      }
      expect(carouselDepartureRows()[0].parentElement).toHaveStyle(
        "--later-departures-offset: 0",
      );
    });
  });

  describe("carousel paging", () => {
    test("advances selection, outlines, and carousel offset at the refresh-based rate", () => {
      const departureCount = 5;
      const pageIntervalMs = (refreshRateSeconds * 1000) / departureCount;
      render(<LaterDepartures rows={buildRows(departureCount)} />);
      const [firstHeaderItem, secondHeaderItem] = headerRouteItems();
      const carousel = carouselDepartureRows()[0].parentElement;

      advance(pageIntervalMs - 1);
      expect(firstHeaderItem).toHaveClass(selectedRouteClass);

      advance(1);
      expect(firstHeaderItem).not.toHaveClass(selectedRouteClass);
      expect(firstHeaderItem.querySelector(routePillSelector)).toHaveClass(
        outlinedRoutePillClass,
      );
      expect(secondHeaderItem).toHaveClass(selectedRouteClass);
      expect(secondHeaderItem.querySelector(routePillSelector)).not.toHaveClass(
        outlinedRoutePillClass,
      );
      expect(carousel).toHaveStyle("--later-departures-offset: 1");
    });

    test("wraps selection and carousel offset back to the first departure", () => {
      const departureCount = 5;
      render(<LaterDepartures rows={buildRows(departureCount)} />);
      const headerItems = headerRouteItems();
      const carousel = carouselDepartureRows()[0].parentElement;

      advance(refreshRateSeconds * 1000);
      expect(headerItems[0]).toHaveClass(selectedRouteClass);
      expect(carousel).toHaveStyle("--later-departures-offset: 0");
    });

    test(`caps the page interval at ${MAX_PAGE_RATE_MS}ms for a long refresh cycle`, () => {
      mockRefreshRate("30");
      render(<LaterDepartures rows={buildRows(2)} />);
      const headerItems = headerRouteItems();

      advance(MAX_PAGE_RATE_MS - 1);
      expect(headerItems[0]).toHaveClass(selectedRouteClass);

      advance(1);
      expect(headerItems[1]).toHaveClass(selectedRouteClass);
    });

    test("keeps live departure times visible when the screen page changes", () => {
      const controlRow = departureRow.build({
        times_with_crowding: [
          {
            id: "control-time",
            time: { type: "text", text: "Control live" },
            scheduled_time: { type: "text", text: "Control scheduled" },
            time_in_epoch: 0,
            is_live: true,
            crowding: null,
          },
        ],
      });
      const laterRow = departureRow.build({
        times_with_crowding: [
          {
            id: "later-time",
            time: { type: "text", text: "Later live" },
            scheduled_time: { type: "text", text: "Later scheduled" },
            time_in_epoch: 0,
            is_live: true,
            crowding: null,
          },
        ],
      });
      render(
        <CurrentPageProvider>
          <div data-testid="paging-control">
            <DepartureRow {...controlRow} enableTimePaging={true} />
          </div>
          <div data-testid="later-departures">
            <LaterDepartures rows={[laterRow]} />
          </div>
        </CurrentPageProvider>,
      );

      const control = within(screen.getByTestId("paging-control"));
      const later = within(screen.getByTestId("later-departures"));
      expect(control.getByText("Control live")).toBeVisible();
      expect(later.getByText("Later live")).toBeVisible();

      advance(MAX_PAGE_RATE_MS);
      expect(control.getByText("Control scheduled")).toBeVisible();
      expect(control.queryByText("Control live")).not.toBeInTheDocument();
      expect(later.getByText("Later live")).toBeVisible();
      expect(later.queryByText("Later scheduled")).not.toBeInTheDocument();

      advance(MAX_PAGE_RATE_MS);
      expect(control.getByText("Control live")).toBeVisible();
      expect(later.getByText("Later live")).toBeVisible();
      expect(control.queryByText("Control scheduled")).not.toBeInTheDocument();
      expect(later.queryByText("Later scheduled")).not.toBeInTheDocument();
    });
  });

  describe("with fewer than two departures", () => {
    test.each([0, 1])("renders %i departures", (count) => {
      render(<LaterDepartures rows={buildRows(count)} />);

      expect(headerRouteItems()).toHaveLength(count);
      expect(carouselDepartureRows()).toHaveLength(count);
    });

    test.each([0, 1])("does not start a timer with %i departures", (count) => {
      render(<LaterDepartures rows={buildRows(count)} />);

      expect(jest.getTimerCount()).toBe(0);
    });
  });

  describe("header overflow", () => {
    /**
     * Renders six departures with header overflow whenever more than two routes are shown.
     */
    const renderOverflowingHeader = () => {
      jest
        .spyOn(utils, "hasOverflowX")
        .mockImplementation(
          (header) => header.querySelectorAll("li").length > 2,
        );
      render(<LaterDepartures rows={buildRows(6)} />);
    };

    test("removes trailing departures until the header no longer overflows", () => {
      renderOverflowingHeader();
      const carouselRows = carouselDepartureRows();

      expect(
        headerRouteItems().map((headerItem) => headerItem.textContent),
      ).toEqual(["R1", "R2"]);
      expect(carouselRows).toHaveLength(2);
      expect(carouselRows[0]).toHaveTextContent("Destination 1");
      expect(carouselRows[1]).toHaveTextContent("Destination 2");
      expect(screen.queryByText("Destination 3")).not.toBeInTheDocument();
    });

    test("cycles through the departures remaining after overflow trimming", () => {
      renderOverflowingHeader();

      advance(MAX_PAGE_RATE_MS);
      expect(headerRouteItems()[1]).toHaveClass(selectedRouteClass);
    });

    test("stops trimming at zero even if the empty header still overflows", () => {
      jest.spyOn(utils, "hasOverflowX").mockReturnValue(true);
      render(<LaterDepartures rows={buildRows(5)} />);

      expect(headerRouteItems()).toHaveLength(0);
      expect(carouselDepartureRows()).toHaveLength(0);
      expect(jest.getTimerCount()).toBe(0);
    });
  });

  describe("updates and unmounting", () => {
    test("updates the interval when the departure count changes", () => {
      const { rerender } = render(<LaterDepartures rows={buildRows(5)} />);

      expect(jest.getTimerCount()).toBe(1);

      rerender(<LaterDepartures rows={buildRows(2)} />);

      expect(jest.getTimerCount()).toBe(1);

      advance(2000);
      expect(headerRouteItems()[0]).toHaveClass(selectedRouteClass);

      advance(1750);
      expect(headerRouteItems()[1]).toHaveClass(selectedRouteClass);
    });

    test("clears the carousel interval on unmount", () => {
      const { unmount } = render(<LaterDepartures rows={buildRows(2)} />);

      expect(jest.getTimerCount()).toBe(1);

      unmount();

      expect(jest.getTimerCount()).toBe(0);
    });

    test("stops paging when an update leaves only one departure", () => {
      const { rerender } = render(<LaterDepartures rows={buildRows(2)} />);

      expect(jest.getTimerCount()).toBe(1);

      rerender(<LaterDepartures rows={buildRows(1)} />);

      expect(headerRouteItems()).toHaveLength(1);
      expect(jest.getTimerCount()).toBe(0);

      advance(10000);
      expect(headerRouteItems()[0]).toHaveClass(selectedRouteClass);
    });

    /**
     * Builds two departure rows with updated route and destination data on the second row.
     * @returns The updated departure rows.
     */
    const updatedRows = () => {
      const updatedRows = buildRows(2);
      updatedRows[1] = {
        ...updatedRows[1],
        id: "updated-row",
        headsign: { headsigns: ["Updated destination"] },
        route: { type: "text", color: "red", text: "Updated" },
      };
      return updatedRows;
    };

    test("updates departure content when the number of departures stays the same", () => {
      const { rerender } = render(<LaterDepartures rows={buildRows(2)} />);
      rerender(<LaterDepartures rows={updatedRows()} />);

      expect(headerRouteItems()[1]).toHaveTextContent("Updated");
      expect(screen.getByText("Updated destination")).toBeVisible();
    });

    test("does not restart the carousel when updated rows have the same length", () => {
      const { rerender } = render(<LaterDepartures rows={buildRows(2)} />);
      advance(3000);
      rerender(<LaterDepartures rows={updatedRows()} />);

      advance(750);
      expect(headerRouteItems()[1]).toHaveClass(selectedRouteClass);
    });
  });
});
