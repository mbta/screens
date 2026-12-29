/** @jest-environment jsdom */

import {
  afterEach,
  beforeEach,
  describe,
  expect,
  jest,
  test,
} from "@jest/globals";
import { act, cleanup, render, screen, waitFor } from "@testing-library/react";
import Destination, {
  buildPageContent,
  nextSizingState,
  PHASES,
} from "Components/dup/departures/destination";
import {
  CURRENT_PAGE_INTERVAL_MS,
  Provider as CurrentPageProvider,
} from "Context/current_page_provider";

describe("DUPs Destination", () => {
  describe("Rendering", () => {
    const originalFonts = Object.getOwnPropertyDescriptor(document, "fonts");
    let availableWidth: number;

    beforeEach(() => {
      availableWidth = 100;

      // jsdom does not calculate layout; model each character as one unit wide.
      jest
        .spyOn(Element.prototype, "scrollWidth", "get")
        .mockImplementation(function (this: Element) {
          // If `textContent` does not exist on `this`, our test was incorrectly setup
          return this.textContent!.length;
        });
      jest
        .spyOn(Element.prototype, "clientWidth", "get")
        .mockImplementation(() => availableWidth);

      // jsdom does not implement the font loading API, requiring us to override it
      Object.defineProperty(document, "fonts", {
        configurable: true,
        value: { ready: Promise.resolve() },
      });
    });

    afterEach(() => {
      cleanup();
      jest.useRealTimers();
      jest.restoreAllMocks();

      if (originalFonts) {
        Object.defineProperty(document, "fonts", originalFonts);
      } else {
        Reflect.deleteProperty(document, "fonts");
      }
    });

    test("waits for fonts before measuring and renders a single fitting headsign on either page", async () => {
      let resolveFonts: () => void = () => {
        throw new Error("Font promise was not initialized");
      };

      Object.defineProperty(document, "fonts", {
        configurable: true,
        value: {
          ready: new Promise<void>((resolve) => {
            resolveFonts = resolve;
          }),
        },
      });

      const { container } = render(
        <Destination headsigns={["North Station"]} />,
      );

      // before fonts are loaded, we render two headsign lines
      expect(
        container.querySelectorAll(".departure-destination__headsign"),
      ).toHaveLength(2);

      await act(async () => resolveFonts());

      // fonts have loaded, "North Station" should fit on just one line
      await waitFor(() =>
        expect(
          container.querySelectorAll(".departure-destination__headsign"),
        ).toHaveLength(1),
      );
      expect(screen.getByText("North Station")).toBeInTheDocument();
    });

    test("uses a fitting abbreviation on one page before trying two pages", async () => {
      const abbreviatedHeadsign = "North Sta";
      availableWidth = abbreviatedHeadsign.length + 1;

      const { container } = render(
        <Destination headsigns={["North Station", abbreviatedHeadsign]} />,
      );

      await waitFor(() =>
        expect(
          container.querySelectorAll(".departure-destination__headsign"),
        ).toHaveLength(1),
      );
      expect(screen.getByText(abbreviatedHeadsign)).toBeInTheDocument();
    });

    test("splits a headsign across pages and follows the current page", async () => {
      jest.useFakeTimers();

      // enough to fit "North Station" + ellipsis
      availableWidth = 15;

      const headsigns = ["North Station via Downtown"];
      const { container } = render(
        <CurrentPageProvider>
          <Destination headsigns={headsigns} />
        </CurrentPageProvider>,
      );

      await waitFor(() =>
        expect(
          container.querySelectorAll(".departure-destination__headsign"),
        ).toHaveLength(1),
      );
      expect(screen.getByText("North Station…")).toBeInTheDocument();

      act(() => jest.advanceTimersByTime(CURRENT_PAGE_INTERVAL_MS));
      expect(screen.getByText("…via Downtown")).toBeInTheDocument();
    });

    test("tries a shorter headsign on two pages when the full headsign cannot fit", async () => {
      jest.useFakeTimers();

      // this available width value does not cleanly align with word breaks in our headsigns
      availableWidth = 13;

      const headsigns = [
        "Extraordinarily long destination",
        "Long destination",
      ];
      const { container } = render(
        <CurrentPageProvider>
          <Destination headsigns={headsigns} />
        </CurrentPageProvider>,
      );

      await waitFor(() =>
        expect(
          container.querySelectorAll(".departure-destination__headsign"),
        ).toHaveLength(1),
      );
      expect(screen.getByText("Long…")).toBeInTheDocument();

      act(() => jest.advanceTimersByTime(CURRENT_PAGE_INTERVAL_MS));
      expect(screen.getByText("…destination")).toBeInTheDocument();
    });

    test("keeps the full second-page text for CSS truncation when it cannot fit", async () => {
      jest.useFakeTimers();

      availableWidth = 4;

      const headsigns = ["One Two Three Four"];
      const { container } = render(
        <CurrentPageProvider>
          <Destination headsigns={headsigns} />
        </CurrentPageProvider>,
      );

      await waitFor(() =>
        expect(
          container.querySelectorAll(".departure-destination__headsign"),
        ).toHaveLength(1),
      );
      expect(screen.getByText("One…")).toBeInTheDocument();

      act(() => jest.advanceTimersByTime(CURRENT_PAGE_INTERVAL_MS));
      // we cannot assert against CSS-truncated text. The next closest thing is
      // to look at the text content in the DOM
      expect(screen.getByText("…Two Three Four")).toBeInTheDocument();
    });

    test("does not measure after unmounting while fonts are loading", async () => {
      let resolveFonts: () => void = () => {
        throw new Error("Font promise was not initialized");
      };

      Object.defineProperty(document, "fonts", {
        configurable: true,
        value: {
          ready: new Promise<void>((resolve) => {
            resolveFonts = resolve;
          }),
        },
      });

      const scrollWidth = jest.spyOn(Element.prototype, "scrollWidth", "get");
      const { unmount } = render(<Destination headsigns={["North Station"]} />);

      unmount();
      await act(async () => resolveFonts());
      expect(scrollWidth).not.toHaveBeenCalled();
    });
  });

  describe("nextSizingState", () => {
    // Helper constants for different line fit scenarios
    const fits = { firstLineFits: true, secondLineFits: true };
    const firstOverflows = { firstLineFits: false, secondLineFits: true };
    const secondOverflows = { firstLineFits: true, secondLineFits: false };
    const bothOverflow = { firstLineFits: false, secondLineFits: false };

    const oneLineBase = {
      phase: PHASES.OneLine,
      headsignIndex: 0,
      partsIndex1: 3,
      partsIndex2: 3,
      partsLength: 3,
      headsigns: ["Wonderland"],
    };

    const twoLinesBase = {
      phase: PHASES.TwoLines,
      headsignIndex: 0,
      partsIndex1: 3,
      partsIndex2: 3,
      partsLength: 3,
      headsigns: ["Wonderland"],
    };

    describe("PHASES.OneLine", () => {
      test("transitions to DONE and resets indices when first line fits", () => {
        expect(nextSizingState({ ...oneLineBase, ...fits })).toEqual({
          partsIndex1: oneLineBase.partsLength,
          partsIndex2: oneLineBase.partsLength,
          phase: PHASES.Done,
        });
      });

      test("advances to next headsign when overflow and a shorter version exists", () => {
        const state = {
          ...oneLineBase,
          headsigns: ["Union Square", "Union Sq"],
          ...bothOverflow,
        };
        expect(nextSizingState(state)).toEqual({ headsignIndex: 1 });
      });

      test("transitions to TWO_LINES when overflow and no shorter headsign", () => {
        expect(nextSizingState({ ...oneLineBase, ...bothOverflow })).toEqual({
          headsignIndex: 0,
          phase: PHASES.TwoLines,
        });
      });
    });

    describe("PHASES.TwoLines", () => {
      test("transitions to DONE when both lines fit", () => {
        expect(nextSizingState({ ...twoLinesBase, ...fits })).toEqual({
          phase: PHASES.Done,
        });
      });

      test("decrements partsIndex1 when first line overflows and partsIndex1 > 1", () => {
        const state = { ...twoLinesBase, partsIndex1: 2, ...firstOverflows };
        expect(nextSizingState(state)).toEqual({ partsIndex1: 1 });
      });

      test("advances to next headsign when partsIndex1 is 1 and a shorter headsign exists", () => {
        const state = {
          ...twoLinesBase,
          partsIndex1: 1,
          headsigns: ["Union Square", "Union Sq"],
          ...bothOverflow,
        };
        expect(nextSizingState(state)).toEqual({
          partsIndex1: state.headsigns.length,
          partsIndex2: state.headsigns.length,
          headsignIndex: 1,
        });
      });

      test("decrements partsIndex2 when second line overflows and canAdjustSecondLine is true", () => {
        const state = {
          ...twoLinesBase,
          partsIndex1: 2,
          partsIndex2: 4,
          ...secondOverflows,
        };
        expect(nextSizingState(state)).toEqual({ partsIndex2: 3 });
      });

      test("transitions to DONE when cannot adjust second line", () => {
        const state = {
          ...twoLinesBase,
          partsIndex1: 2,
          partsIndex2: 3,
          ...secondOverflows,
        };
        expect(nextSizingState(state)).toEqual({ phase: PHASES.Done });
      });

      test("transitions to DONE when no adjustments are possible", () => {
        // partsIndex1 === 1 (can't decrement), no shorter headsign, canAdjustSecondLine false
        const state = {
          ...twoLinesBase,
          partsIndex1: 1,
          partsIndex2: 2,
          ...bothOverflow,
        };
        expect(nextSizingState(state)).toEqual({ phase: PHASES.Done });
      });

      test("remains DONE regardless of line fit", () => {
        expect(
          nextSizingState({
            ...oneLineBase,
            phase: PHASES.Done,
            ...bothOverflow,
          }),
        ).toEqual({ phase: PHASES.Done });
      });
    });
  });

  describe("buildPageContent", () => {
    describe("message fits on the first line", () => {
      test("places all content in a single page", () => {
        const messageContent = ["Framingham"];

        const actual = buildPageContent({
          entireMessageByWord: messageContent,
          firstLineEndIndex: messageContent.length, // fit the entire message
        });

        expect(actual).toEqual(messageContent);
      });
    });

    describe("message extends to two lines", () => {
      test("paginates the content", () => {
        const messageContent = "Readville v/ Fairmount".split(" ");

        const actual = buildPageContent({
          entireMessageByWord: messageContent,
          firstLineEndIndex: messageContent.length - 1, // "Readville v/"
        });

        expect(actual).toEqual(["Readville v/…", "…Fairmount"]);
      });

      test("paginates particularly long content", () => {
        const messageContent =
          "Wickford Junction (Express to Sharon after Ruggles)".split(" ");

        const actual = buildPageContent({
          entireMessageByWord: messageContent,
          firstLineEndIndex: 3, // "Wickford Junction (Express"
        });

        expect(actual).toEqual([
          "Wickford Junction (Express…",
          "…to Sharon after Ruggles)",
        ]);
      });

      test.each([{ preposition: "v/" }, { preposition: "via" }])(
        "paginates the content with the preposition '$preposition'",
        ({ preposition }) => {
          const messageContent =
            `Wickford Junction ${preposition} Park Street`.split(" ");

          const actual = buildPageContent({
            entireMessageByWord: messageContent,
            firstLineEndIndex: 2, // "Wickford Junction"
          });

          expect(actual).toEqual([
            "Wickford Junction…",
            `…${preposition} Park Street`,
          ]);
        },
      );
    });
  });
});
