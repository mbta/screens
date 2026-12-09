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
import { departureRow, normalSection } from "./departures/factories";
import type { Section } from "Components/departures/section";

jest.mock("Util/dataset", () => ({
  getDatasetValue: () => undefined,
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
    jest
      .spyOn(HTMLElement.prototype, "scrollHeight", "get")
      .mockImplementation(function (this: HTMLElement) {
        return (
          this.querySelectorAll(".departure-row").length * 100 +
          imageHeaderHeight
        );
      });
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

  test("disconnects the observer on unmount", () => {
    const { unmount } = render(
      <Departures sections={normalSectionWithHeader()} />,
    );
    const observer = currentObserver();

    unmount();

    expect(observer.disconnect).toHaveBeenCalledTimes(1);
  });
});
