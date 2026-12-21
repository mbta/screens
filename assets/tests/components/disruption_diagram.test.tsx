/** @jest-environment jsdom */

import {
  afterEach,
  beforeEach,
  describe,
  expect,
  jest,
  test,
} from "@jest/globals";
import {
  act,
  cleanup,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import DisruptionDiagram, {
  type DisruptionDiagramData,
} from "Components/disruption_diagram/disruption_diagram";

type Slots = DisruptionDiagramData["slots"];

const slots = [
  { type: "terminal", label_id: "place-ogmnl" },
  {
    label: { full: "Downtown Crossing", abbrev: "Downtown Xng" },
    show_symbol: true,
  },
  {
    label: { full: "Beaconsfield", abbrev: "Beaconsfield" },
    show_symbol: true,
  },
  { label: { full: "Park Street", abbrev: "Park St" }, show_symbol: true },
  { type: "terminal", label_id: "place-forhl" },
] as const satisfies Slots;

const shuttle = {
  line: "green",
  effect: "shuttle",
  current_station_slot_index: 3,
  effect_region_slot_index_range: [0, 3],
  slots,
} as const satisfies DisruptionDiagramData;

describe("DisruptionDiagram", () => {
  let diagramWidth: number;
  let diagramHeight: number;
  let containerHeight: number;
  let abbreviatedWidth: number | undefined;
  let fontsReady: Promise<void>;
  const originalResizeObserver = Object.getOwnPropertyDescriptor(
    globalThis,
    "ResizeObserver",
  );
  const originalGetBBox = Object.getOwnPropertyDescriptor(
    SVGElement.prototype,
    "getBBox",
  );
  const originalFonts = Object.getOwnPropertyDescriptor(document, "fonts");

  /** Simulates resize notifications and exposes the latest observer to tests. */
  class MockResizeObserver implements ResizeObserver {
    static latestInstance: MockResizeObserver | undefined;
    private target: Element | undefined;
    disconnect = jest.fn();
    unobserve = jest.fn();

    /** Stores the callback and makes this observer available to tests. */
    constructor(private callback: ResizeObserverCallback) {
      MockResizeObserver.latestInstance = this;
    }

    /**
     * Observes a target and immediately reports its initial size.
     * @param target Element being observed.
     */
    observe(target: Element) {
      this.target = target;
      this.notify();
    }

    /** Reports a resize for the observed target. */
    notify() {
      if (this.target) {
        this.callback([], this);
      }
    }
  }

  /**
   * Waits for diagram layout and returns the rendered SVG and its scale.
   * @param doc Document containing the diagram.
   * @returns The diagram SVG, line-map group, and scale factor.
   */
  const layout = async (doc: Document = document) => {
    await waitFor(() =>
      expect(doc.querySelector("svg[viewBox]")).toHaveAttribute(
        "visibility",
        "visible",
      ),
    );
    const svg = doc.querySelector("svg[viewBox]")!;
    const lineMap = svg.querySelector("#line-map")!;
    const transform = lineMap.getAttribute("transform")!;
    const scale = Number(transform.match(/scale\(([^)]+)\)/)![1]);
    return { svg, lineMap, scale };
  };

  /**
   * Finds the SVG group containing a station label.
   * @param label Text of the station label.
   * @returns The station's SVG group.
   */
  const stopGroup = (label: string) => {
    const group = screen.getByText(label).closest("g");
    if (!group) {
      throw new Error(`Missing group for ${label}`);
    }
    return group;
  };

  /**
   * Models untransformed SVG bounds, including an optional abbreviated width.
   * @returns A local-coordinate rectangle for the mock diagram.
   */
  function measureBounds(this: SVGElement): DOMRect {
    const width =
      this.textContent?.includes("Downtown Xng") &&
      abbreviatedWidth !== undefined
        ? abbreviatedWidth
        : diagramWidth;
    return {
      width,
      height: diagramHeight,
      x: 0,
      y: 0,
      top: 0,
      left: 0,
      right: width,
      bottom: diagramHeight,
      toJSON: () => ({}),
    };
  }

  beforeEach(() => {
    diagramWidth = 800;
    diagramHeight = 200;
    containerHeight = 400;
    abbreviatedWidth = undefined;
    fontsReady = Promise.resolve();
    MockResizeObserver.latestInstance = undefined;

    // jsdom does not provide ResizeObserver; tests control when sizes change.
    Object.defineProperty(globalThis, "ResizeObserver", {
      configurable: true,
      value: MockResizeObserver,
    });
    // Control font readiness so layout can be tested before and after fonts load.
    Object.defineProperty(document, "fonts", {
      configurable: true,
      get: () => ({ ready: fontsReady }),
    });
    // jsdom does not perform layout, so supply the available container height.
    jest
      .spyOn(HTMLElement.prototype, "clientHeight", "get")
      .mockImplementation(() => containerHeight);
    // jsdom does not implement SVG geometry; provide unscaled diagram bounds.
    Object.defineProperty(SVGElement.prototype, "getBBox", {
      configurable: true,
      value: measureBounds,
    });
  });

  afterEach(() => {
    cleanup();
    jest.restoreAllMocks();
    for (const [object, name, descriptor] of [
      [document, "fonts", originalFonts],
      [globalThis, "ResizeObserver", originalResizeObserver],
      [SVGElement.prototype, "getBBox", originalGetBBox],
    ] as const) {
      if (descriptor) {
        Object.defineProperty(object, name, descriptor);
      } else {
        Reflect.deleteProperty(object, name);
      }
    }
  });

  test("renders shuttle boundaries, affected stops, and the current station", async () => {
    const { container } = render(<DisruptionDiagram {...shuttle} />);
    const { lineMap } = await layout();

    expect(screen.getByText("OAK GROVE")).toBeVisible();
    expect(screen.getByText("FOREST")).toBeVisible();
    expect(screen.getByText("HILLS")).toBeVisible();
    expect(screen.getByText("Downtown Crossing")).toBeVisible();
    expect(screen.getByText("Park Street")).toBeVisible();
    expect(stopGroup("OAK GROVE").querySelector("circle")).toBeVisible();
    expect(
      stopGroup("Downtown Crossing").querySelector("circle"),
    ).toBeVisible();
    expect(stopGroup("OAK GROVE").querySelector("circle")).toHaveClass(
      "end-slot__icon--affected",
    );
    expect(stopGroup("Downtown Crossing").querySelector("circle")).toHaveClass(
      "shuttle-stop",
    );
    expect(
      stopGroup("Beaconsfield").querySelector(".small-x-stop"),
    ).toBeVisible();
    expect(
      stopGroup("Park Street").querySelector(".solid-diamond"),
    ).toBeVisible();
    expect(screen.getByText("Park Street")).toHaveClass(
      "label-large--current-stop",
    );
    expect(lineMap.querySelector("line")).toHaveAttribute("stroke-dasharray");
    expect(container.querySelectorAll("#alert-emphasis > path")).toHaveLength(
      3,
    );
  });

  test("renders a suspension with closed stops and a suspension background", async () => {
    render(
      <DisruptionDiagram
        {...shuttle}
        effect="suspension"
        current_station_slot_index={2}
        effect_region_slot_index_range={[0, 3]}
      />,
    );
    const { lineMap } = await layout();

    expect(stopGroup("OAK GROVE").querySelector(".large-x-stop")).toBeVisible();
    expect(
      stopGroup("Downtown Crossing").querySelector(".small-x-stop"),
    ).toBeVisible();
    expect(
      stopGroup("Beaconsfield").querySelector(".large-x-stop svg"),
    ).toHaveAttribute("color", "#ee2e24");
    expect(lineMap.querySelector('rect[fill="#AEAEAE"]')).toHaveAttribute(
      "width",
      "276",
    );
    expect(document.querySelector("#alert-emphasis svg")).toHaveAttribute(
      "width",
      "80",
    );
  });

  test("renders discrete closures without a continuous effect or emphasis", async () => {
    render(
      <DisruptionDiagram
        line="red"
        effect="station_closure"
        current_station_slot_index={3}
        closed_station_slot_indices={[0, 1, 4]}
        slots={slots}
      />,
    );
    const { lineMap } = await layout();

    expect(stopGroup("OAK GROVE").querySelector(".large-x-stop")).toBeVisible();
    expect(
      stopGroup("Downtown Crossing").querySelector(".large-x-stop"),
    ).toBeVisible();
    expect(stopGroup("Beaconsfield").querySelector("circle")).toHaveClass(
      "middle-slot__icon--red",
    );
    expect(
      stopGroup("Park Street").querySelector(".open-diamond"),
    ).toBeVisible();
    expect(stopGroup("FOREST").querySelector(".large-x-stop")).toBeVisible();
    expect(lineMap.querySelector("line")).not.toBeInTheDocument();
    expect(document.querySelector("#alert-emphasis")).not.toBeInTheDocument();
  });

  test("keeps the first suspension boundary open and excludes the ending boundary", async () => {
    render(
      <DisruptionDiagram
        {...shuttle}
        effect="suspension"
        effect_region_slot_index_range={[1, 3]}
      />,
    );
    await layout();
    expect(stopGroup("Downtown Crossing").querySelector("circle")).toHaveClass(
      "middle-slot__icon--green",
    );
    expect(
      stopGroup("Beaconsfield").querySelector(".small-x-stop"),
    ).toBeInTheDocument();
    expect(
      stopGroup("Park Street").querySelector(".solid-diamond"),
    ).toBeInTheDocument();
    expect(document.querySelectorAll("#alert-emphasis > path")).toHaveLength(3);
  });

  test.each([
    ["red", "open-diamond"],
    ["orange", "solid-diamond"],
  ] as const)(
    "renders the current endpoint on the %s line as a %s",
    async (line, icon) => {
      render(
        <DisruptionDiagram
          line={line}
          effect="station_closure"
          current_station_slot_index={0}
          closed_station_slot_indices={[]}
          slots={slots}
        />,
      );
      await layout();
      expect(
        stopGroup("OAK GROVE").querySelector(`.${icon} svg`),
      ).toHaveAttribute("width", "64");
    },
  );

  test("marks a closed current endpoint with the red closure icon", async () => {
    render(
      <DisruptionDiagram
        line="red"
        effect="station_closure"
        current_station_slot_index={0}
        closed_station_slot_indices={[0]}
        slots={slots}
      />,
    );
    await layout();
    expect(
      stopGroup("OAK GROVE").querySelector(".large-x-stop svg"),
    ).toHaveAttribute("color", "#ee2e24");
  });

  test("uses arrows and correctly formats multi-part endpoint labels", async () => {
    const arrowSlots = [
      { type: "arrow", label_id: "place-asmnl+place-brntn" },
      { type: "arrow", label_id: "place-mdftf+place-unsqu" },
    ] as const satisfies Slots;
    render(
      <DisruptionDiagram
        {...shuttle}
        slots={arrowSlots}
        current_station_slot_index={-1}
        effect_region_slot_index_range={[0, 1]}
      />,
    );
    const { lineMap } = await layout();
    expect(lineMap.querySelectorAll("svg.end-slot__arrow--green")).toHaveLength(
      2,
    );
    expect(screen.getByText("ASHMONT")).toHaveTextContent("to ASHMONT &");
    expect(screen.getByText("BRAINTREE")).toBeInTheDocument();
    expect(screen.getByText("MEDFORD/TUFTS")).toHaveTextContent(
      "to MEDFORD/TUFTS",
    );
    expect(screen.getByText("UNION SQ")).toHaveTextContent("& UNION SQ");
    expect(document.querySelectorAll("#alert-emphasis > path")).toHaveLength(0);
  });

  test("hides symbols when requested and handles ellipsis and dense labels", async () => {
    const manySlots = [
      slots[0],
      { label: "…", show_symbol: false },
      ...Array.from({ length: 10 }, (_, i) => ({
        label: { full: `Station ${i}`, abbrev: `S${i}` },
        show_symbol: false,
      })),
      { type: "terminal", label_id: "place-forhl" },
    ] as const satisfies Slots;
    render(
      <DisruptionDiagram
        {...shuttle}
        slots={manySlots}
        current_station_slot_index={1}
        effect_region_slot_index_range={[0, 1]}
      />,
    );
    await layout();
    expect(screen.getByText("…")).toHaveClass("label-small--current-stop");
    expect(stopGroup("…").querySelector("circle, svg")).not.toBeInTheDocument();
    expect(screen.getByText("Station 0")).toHaveClass("label-small");
    expect(screen.getByText("Station 9")).toBeInTheDocument();
  });

  test("uses the full station label when there is enough room", async () => {
    render(<DisruptionDiagram {...shuttle} />);
    await layout();
    expect(screen.getByText("Downtown Crossing")).toBeInTheDocument();
    expect(screen.queryByText("Downtown Xng")).not.toBeInTheDocument();
  });

  test("abbreviates known station names when the diagram is too wide", async () => {
    diagramWidth = 1000;
    render(<DisruptionDiagram {...shuttle} />);
    await layout();
    expect(screen.getByText("Downtown Xng")).toBeInTheDocument();
    expect(screen.queryByText("Downtown Crossing")).not.toBeInTheDocument();
    expect(screen.getByText("Beaconsfield")).toBeInTheDocument();
  });

  test("scales and centers the diagram in an untransformed screen", async () => {
    render(<DisruptionDiagram {...shuttle} />);
    const { svg, scale } = await layout();
    const viewBox = svg.getAttribute("viewBox")!.split(" ").map(Number);
    expect(scale).toBeCloseTo(904 / 800);
    expect(viewBox[2]).toBe(904);
    expect(viewBox[0]).toBe(0);
    expect(viewBox[1]).toBeCloseTo(-200 * scale + 44 * scale);
    expect(viewBox[3]).toBeCloseTo(200 * scale + 80 + 8 * scale);
    expect(
      Number(svg.getAttribute("transform")!.match(/translate\(([^)]+)\)/)![1]),
    ).toBeCloseTo(0);
  });

  test.each([
    [0.25, false],
    [0.5, false],
    [1.5, false],
    [0.5, true],
  ] as const)(
    "keeps diagram geometry unchanged at inspector zoom %s (simulation: %s)",
    async (zoom, simulation) => {
      const frame = document.createElement("iframe");
      document.body.appendChild(frame);
      try {
        const frameDocument = frame.contentDocument!;
        // An iframe has its own element prototypes, which also lack layout in jsdom.
        const frameWindow = frameDocument.defaultView!;
        jest
          .spyOn(frameWindow.HTMLElement.prototype, "clientHeight", "get")
          .mockImplementation(() => containerHeight);
        Object.defineProperty(frameWindow.SVGElement.prototype, "getBBox", {
          configurable: true,
          value: measureBounds,
        });
        const container = frameDocument.createElement("div");
        frameDocument.body.appendChild(container);
        const { unmount } = render(
          <div style={{ transform: `scale(${zoom})` }}>
            <div
              id={simulation ? "simulation" : undefined}
              style={{ transform: simulation ? "scale(0.1792)" : undefined }}
            >
              <DisruptionDiagram {...shuttle} />
            </div>
          </div>,
          { container },
        );
        try {
          const { svg, scale } = await layout(frameDocument);
          const viewBox = svg.getAttribute("viewBox")!.split(" ").map(Number);

          expect(
            within(frameDocument.body).getByText("Park Street"),
          ).toBeVisible();
          expect(scale).toBeCloseTo(904 / 800);
          expect(viewBox[2]).toBe(904);
          expect(viewBox[3]).toBeCloseTo(200 * scale + 80 + 8 * scale);
        } finally {
          unmount();
        }
      } finally {
        frame.remove();
      }
    },
  );

  test("limits scale by available height, including shuttle emphasis", async () => {
    containerHeight = 250;
    render(<DisruptionDiagram {...shuttle} />);
    const { scale } = await layout();
    expect(scale).toBeCloseTo((250 - 88) / 200);
    expect(screen.getByText("Downtown Xng")).toBeInTheDocument();
  });

  test("remeasures the diagram after abbreviating labels", async () => {
    diagramWidth = 1000;
    abbreviatedWidth = 800;
    render(<DisruptionDiagram {...shuttle} />);
    const { scale } = await layout();

    expect(screen.getByText("Downtown Xng")).toBeVisible();
    expect(scale).toBeCloseTo(904 / 800);
  });

  test("fits a station-closure diagram to the available height", async () => {
    diagramHeight = 400;
    render(
      <DisruptionDiagram
        line="orange"
        effect="station_closure"
        current_station_slot_index={1}
        closed_station_slot_indices={[1]}
        slots={slots}
      />,
    );
    const { svg, scale } = await layout();
    const viewBox = svg.getAttribute("viewBox")!.split(" ").map(Number);

    expect(scale).toBeCloseTo(1);
    expect(viewBox[3]).toBeCloseTo(400);
  });

  test("waits for fonts and a nonzero container height before showing the diagram", async () => {
    let resolveFonts!: () => void;
    fontsReady = new Promise((resolve) => {
      resolveFonts = resolve;
    });
    containerHeight = 0;
    render(<DisruptionDiagram {...shuttle} />);
    const svg = document.querySelector("svg[viewBox]")!;
    expect(svg).toHaveAttribute("visibility", "hidden");
    await act(async () => resolveFonts());
    expect(svg).toHaveAttribute("visibility", "hidden");
    containerHeight = 400;
    act(() => MockResizeObserver.latestInstance?.notify());
    await layout();
  });

  test("disconnects its resize observer when unmounted", () => {
    const { unmount } = render(<DisruptionDiagram {...shuttle} />);
    const observer = MockResizeObserver.latestInstance;
    expect(observer).toBeDefined();
    unmount();
    expect(observer!.disconnect).toHaveBeenCalled();
  });
});
