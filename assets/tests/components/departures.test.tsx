/** @jest-environment jsdom */

import {
  afterEach,
  beforeEach,
  describe,
  expect,
  jest,
  test,
} from "@jest/globals";
import { act, render } from "@testing-library/react";

import Departures from "Components/departures";
import { report } from "Util/sentry";
import {
  departureRow,
  normalSection,
  timeWithCrowding,
} from "./departures/factories";
import type { Section } from "Components/departures/section";

jest.mock("Util/dataset", () => ({
  getDatasetValue: () => undefined,
  fetchDatasetValue: () => "15",
}));

jest.mock("Util/sentry", () => ({
  report: jest.fn(),
}));

class MockResizeObserver {
  // Trimming departure rows can recreate the observer - keep the latest one available to tests.
  static latestInstance: MockResizeObserver | undefined;

  observe = jest.fn<(target: Element) => void>();
  disconnect = jest.fn();
  unobserve = jest.fn();

  constructor(private callback: ResizeObserverCallback) {
    MockResizeObserver.latestInstance = this;
  }

  resize() {
    // Simulate a browser notification
    this.callback([], this);
  }
}

describe("Departures resizing", () => {
  const originalResizeObserver = Object.getOwnPropertyDescriptor(
    globalThis,
    "ResizeObserver",
  );

  /**
   * Returns all departure rows rendered inside the provided container.
   * @param container - The HTML container to query.
   * @returns The matching departure row elements.
   */
  const queryForDepartureRows = (container: HTMLElement): NodeListOf<Element> =>
    container.querySelectorAll(".departure-row");

  /**
   * Returns all departure times with crowding rendered inside the provided container.
   * @param container - The HTML container to query.
   * @returns The matching departure time elements.
   */
  const queryForDepartureTimesWithCrowding = (
    container: HTMLElement,
  ): NodeListOf<Element> =>
    container.querySelectorAll(".departure-time-with-crowding");

  /**
   * Mocks scrollHeight for each element using the provided calculation.
   * @param heightFor - Computes the scroll height of an element.
   */
  const mockScrollHeight = (heightFor: (element: HTMLElement) => number) => {
    jest
      .spyOn(HTMLElement.prototype, "scrollHeight", "get")
      .mockImplementation(function (this: HTMLElement) {
        return heightFor(this);
      });
  };

  /**
   * Returns the most recently created mock resize observer.
   * @returns The latest mock resize observer.
   */
  const currentObserver = (): MockResizeObserver => {
    if (!MockResizeObserver.latestInstance) {
      throw new Error("No MockResizeObserver was setup!");
    }
    return MockResizeObserver.latestInstance;
  };

  /**
   * Builds a section with four departure rows and an image header.
   * @returns An array containing the built section.
   */
  const normalSectionWithHeader = (): Section[] => [
    normalSection.build({
      rows: departureRow.buildList(4),
      header: {
        wayfinding_information: {
          image_path: "/header.png",
          wayfinding_point: null,
        },
      },
    }),
  ];

  let imageHeaderHeight: number;
  let availableHeight: number;

  beforeEach(() => {
    Object.assign(globalThis, { ResizeObserver: MockResizeObserver });
    MockResizeObserver.latestInstance = undefined;

    availableHeight = 400;
    imageHeaderHeight = 0;

    jest
      .spyOn(HTMLElement.prototype, "clientHeight", "get")
      .mockImplementation(() => availableHeight);
    mockScrollHeight(
      (element) =>
        element.querySelectorAll(".departure-row").length * 100 +
        imageHeaderHeight,
    );
  });

  afterEach(() => {
    jest.restoreAllMocks();

    if (originalResizeObserver) {
      Object.defineProperty(
        globalThis,
        "ResizeObserver",
        originalResizeObserver,
      );
    } else {
      Reflect.deleteProperty(globalThis, "ResizeObserver");
    }
  });

  test("observes the fixed-height container and each child section", () => {
    const { container: host } = render(
      <Departures
        sections={[...normalSectionWithHeader(), ...normalSectionWithHeader()]}
      />,
    );

    const container = host.querySelector(".departures-container")!;
    const observer = currentObserver();

    expect(observer.observe.mock.calls.map(([element]) => element)).toEqual([
      container,
      ...container.children,
    ]);
  });

  test("trims when the available container height shrinks", () => {
    const { container } = render(
      <Departures sections={normalSectionWithHeader()} />,
    );
    expect(queryForDepartureRows(container)).toHaveLength(4);

    const previousObserver = currentObserver();

    // Simulate the header image gaining height after its initial render.
    imageHeaderHeight = 200;
    act(() => previousObserver.resize());

    expect(queryForDepartureRows(container)).toHaveLength(2);
    expect(report).not.toHaveBeenCalled();
  });

  test("continues trimming when a child grows again after trimming", () => {
    const { container } = render(
      <Departures sections={normalSectionWithHeader()} />,
    );

    imageHeaderHeight = 200;
    act(() => currentObserver().resize());
    expect(queryForDepartureRows(container)).toHaveLength(2);

    imageHeaderHeight = 300;
    act(() => currentObserver().resize());

    expect(queryForDepartureRows(container)).toHaveLength(1);
    expect(report).not.toHaveBeenCalled();
  });

  test("leaves fitting departures unchanged on resize", () => {
    const { container } = render(
      <Departures sections={normalSectionWithHeader()} />,
    );
    const observer = currentObserver();

    act(() => observer.resize());

    expect(queryForDepartureRows(container)).toHaveLength(4);
    expect(currentObserver()).toBe(observer);
    expect(observer.disconnect).not.toHaveBeenCalled();
    expect(report).not.toHaveBeenCalled();
  });

  test("respects max even when more departure times would fit", () => {
    // Give each rendered time a fixed height so the test has room to verify the section's max limit.
    mockScrollHeight(
      (element) => queryForDepartureTimesWithCrowding(element).length * 100,
    );

    const section = normalSection.build({
      mode: "bus",
      layout: { max: 1, base: 1, min: 1 },
      rows: [
        departureRow.build({
          times_with_crowding: timeWithCrowding.buildList(4),
        }),
      ],
    });

    const { container } = render(<Departures sections={[section]} />);

    expect(queryForDepartureTimesWithCrowding(container)).toHaveLength(1);
    expect(report).not.toHaveBeenCalled();
  });

  /**
   * Renders a section with departure times in each departure row.
   * @param options - Row count and mocked layout dimensions.
   * @param options.rowCount - Number of departure rows to render.
   * @param options.timesPerRow - Number of departure times in each row.
   * @param options.rowHeightPx - Extra height per row in pixels, added to 100px per departure time. Defaults to 0.
   * @param options.containerHeightPx - Available container height in pixels. Defaults to 200.
   * @returns The result of rendering the Departures component.
   */
  const renderDepartureRowWithTimes = ({
    rowCount,
    timesPerRow,
    rowHeightPx = 0,
    containerHeightPx = 200,
  }: {
    rowCount: number;
    timesPerRow: number;
    rowHeightPx?: number;
    containerHeightPx?: number;
  }) => {
    mockScrollHeight(
      (element) =>
        queryForDepartureTimesWithCrowding(element).length * 100 +
        element.querySelectorAll(".departure-row").length * rowHeightPx,
    );

    availableHeight = containerHeightPx;

    return render(
      <Departures
        sections={[
          normalSection.build({
            rows: Array.from({ length: rowCount }, () =>
              departureRow.build({
                times_with_crowding: timeWithCrowding.buildList(timesPerRow),
              }),
            ),
          }),
        ]}
      />,
    );
  };

  test("trims more than 50 departures before render returns", () => {
    const { container } = renderDepartureRowWithTimes({
      rowCount: 1,
      timesPerRow: 65,
      containerHeightPx: 200,
    });

    // At 100px per departure time, only two fit in the 200px container.
    expect(queryForDepartureTimesWithCrowding(container)).toHaveLength(2);
    expect(report).not.toHaveBeenCalled();
  });

  test("keeps all times that fit when a row has additional height", () => {
    const { container } = renderDepartureRowWithTimes({
      rowCount: 1,
      timesPerRow: 65,
      rowHeightPx: 200,
      containerHeightPx: 500,
    });

    // The row uses 200px, leaving room for three 100px departure times in the
    // 500px container.
    expect(queryForDepartureTimesWithCrowding(container)).toHaveLength(3);
    expect(report).not.toHaveBeenCalled();
  });

  test("renders the requested number of departure rows when they fit", () => {
    const { container } = renderDepartureRowWithTimes({
      rowCount: 2,
      timesPerRow: 65,
      containerHeightPx: 13_000,
    });

    expect(queryForDepartureRows(container)).toHaveLength(2);
    expect(queryForDepartureTimesWithCrowding(container)).toHaveLength(130);
    expect(report).not.toHaveBeenCalled();
  });

  test("finds the fullest fitting layout when removing a time changes row height", () => {
    mockScrollHeight((element) => {
      const count = queryForDepartureTimesWithCrowding(element).length;
      // Simulate 500px of extra row height disappearing when trimming reaches
      // five departure times.
      return count * 100 + (count > 5 ? 500 : 0);
    });
    availableHeight = 550;

    const sections: Section[] = [
      normalSection.build({
        rows: [
          departureRow.build({
            times_with_crowding: timeWithCrowding.buildList(65),
          }),
        ],
      }),
    ];

    const { container } = render(<Departures sections={sections} />);

    expect(queryForDepartureTimesWithCrowding(container)).toHaveLength(5);
    expect(report).not.toHaveBeenCalled();
  });

  test("does not skip a fitting layout before Later Departures appears", () => {
    mockScrollHeight(
      (element) =>
        element.querySelectorAll(".departures-section > .departure-row")
          .length *
          100 +
        (element.querySelector(".later-departures") ? 300 : 0),
    );
    availableHeight = 650;
    const sections: Section[] = [
      normalSection.build({
        mode: "rl",
        layout: { include_later: true },
        rows: departureRow.buildList(8),
      }),
    ];

    const { container } = render(<Departures sections={sections} />);

    expect(queryForDepartureRows(container)).toHaveLength(6);
    expect(container.querySelector(".later-departures")).toBeNull();
  });

  test("continues trimming after Later Departures appears when earlier layouts overflow", () => {
    mockScrollHeight(
      (element) =>
        element.querySelectorAll(".departures-section > .departure-row")
          .length *
          100 +
        (element.querySelector(".later-departures") ? 300 : 0),
    );
    availableHeight = 550;
    const sections: Section[] = [
      normalSection.build({
        mode: "rl",
        layout: { include_later: true },
        rows: departureRow.buildList(8),
      }),
    ];

    const { container } = render(<Departures sections={sections} />);

    expect(
      container.querySelectorAll(".departures-section > .departure-row"),
    ).toHaveLength(2);
    expect(container.querySelector(".later-departures")).not.toBeNull();
    expect(report).not.toHaveBeenCalled();
  });

  test("restarts fitting from new data rather than retaining the previous trim", () => {
    const { container, rerender } = renderDepartureRowWithTimes({
      rowCount: 1,
      timesPerRow: 65,
    });
    expect(queryForDepartureTimesWithCrowding(container)).toHaveLength(2);
    availableHeight = 350;
    const times = timeWithCrowding.buildList(65);
    const newRow = departureRow.build({ times_with_crowding: times });
    rerender(
      <Departures sections={[normalSection.build({ rows: [newRow] })]} />,
    );

    expect(queryForDepartureTimesWithCrowding(container)).toHaveLength(3);
    expect(queryForDepartureRows(container)).toHaveLength(1);
    expect(container.textContent).toContain(newRow.headsign.headsigns[0]);
    expect(report).not.toHaveBeenCalled();
  });

  test("reports overflow when no more departures can be trimmed", () => {
    const { container } = render(
      <Departures sections={normalSectionWithHeader()} />,
    );

    imageHeaderHeight = 400;
    act(() => currentObserver().resize());

    expect(queryForDepartureRows(container)).toHaveLength(1);
    expect(report).toHaveBeenCalledWith(
      "warning",
      "layout failed: departures will overflow",
    );
  });

  test("preserves header elements while trimming", () => {
    const { container } = render(
      <Departures sections={normalSectionWithHeader()} />,
    );
    const image = container.querySelector("img");
    expect(image).not.toBeNull();

    imageHeaderHeight = 200;
    act(() => currentObserver().resize());

    expect(queryForDepartureRows(container)).toHaveLength(2);
    expect(container.querySelector("img")).toBe(image);
  });

  test("disconnects the observer on unmount", () => {
    const { unmount } = render(
      <Departures sections={normalSectionWithHeader()} />,
    );
    const observer = currentObserver();

    unmount();

    expect(observer.disconnect).toHaveBeenCalledTimes(1);
  });
});
