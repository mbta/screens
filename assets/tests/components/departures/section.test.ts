import {
  afterEach,
  beforeEach,
  describe,
  expect,
  jest,
  test,
} from "@jest/globals";
import _ from "lodash/fp";
import {
  type DepartureSection,
  toDepartureSection,
  trimSections,
} from "Components/departures/section";
import { departureRow, normalSection, timeWithCrowding } from "./factories";
import { OvernightSection } from "Components/departures/overnight_section";
import type { TimeWithCrowding } from "Components/departures/departure_times";
import type { Row } from "Components/departures/normal_section";

const dropId = (rows) => rows.map((row) => _.omit(["id"], row));
const now = new Date("2026-08-20T16:00:00Z");

/**
 * Builds a countdown relative to the fixed test time.
 *
 * @param minutes Minutes until departure.
 * @param id Identifier for the departure time, e.g. "bus-1"; defaults to `minutes`.
 * @returns A departure time with crowding data.
 */
const countdown = (minutes: number, id = `${minutes}`): TimeWithCrowding =>
  timeWithCrowding.build({
    id,
    time: { type: "minutes", minutes },
    time_in_epoch: now.getTime() / 1000 + minutes * 60,
  });

beforeEach(() => {
  jest.useFakeTimers().setSystemTime(now);
});

afterEach(() => {
  jest.useRealTimers();
});

const overnightSection: OvernightSection = {
  type: "overnight_section",
  header: {
    title: null,
    arrow: null,
    subtitle: null,
    wayfinding_information: null,
  },
  text: {
    icon: undefined,
    text: [
      {
        text: "Svc Ended",
      },
    ],
  },
  with_headsign: false,
};

describe("toDepartureSection", () => {
  test("trims departures above the section's `max`", () => {
    const rows = departureRow.buildList(5);
    const [row1, row2, row3, ...trimmed] = rows;

    const section = normalSection.build({
      mode: "rl",
      layout: { max: 3 },
      rows: rows,
    });

    expect(toDepartureSection(section)).toMatchObject({
      ...section,
      type: "folded_section",
      rows: { aboveFold: [row1, row2, row3], belowFold: dropId(trimmed) },
    });
  });

  test.each(["bus", "ferry"] as const)(
    "trims %s departures above the section's `max`",
    (mode) => {
      const ruggles = {
        ...departureRow.build({
          route: { type: "text", color: "yellow", text: "22" },
          times_with_crowding: [
            countdown(2),
            countdown(3),
            countdown(20),
            countdown(25),
          ],
        }),
        headsign: { headsigns: ["Ruggles"] },
      };

      const jackson = {
        ...departureRow.build({
          route: { type: "text", color: "yellow", text: "29" },
          times_with_crowding: [countdown(4), countdown(6)],
        }),
        headsign: { headsigns: ["Jackson Square"] },
      };

      const section = normalSection.build({
        mode,
        layout: { max: 3, include_later: false },
        rows: [ruggles, jackson],
      });

      expect(toDepartureSection(section)).toMatchObject({
        rows: {
          aboveFold: [
            {
              route: { text: "22" },
              times_with_crowding: [{ id: "2" }, { id: "3" }, { id: "20" }],
            },
          ],
          belowFold: [
            {
              route: { text: "22" },
              times_with_crowding: [{ id: "25" }],
            },
            {
              route: { text: "29" },
              times_with_crowding: [{ id: "4" }],
            },
            {
              route: { text: "29" },
              times_with_crowding: [{ id: "6" }],
            },
          ],
        },
      });
    },
  );

  test("creates overnight section", () => {
    expect(toDepartureSection(overnightSection)).toMatchObject({
      ...overnightSection,
      type: "overnight_section",
    });
  });
});

describe("trimSections", () => {
  const buildFoldedSection = (attrs) =>
    toDepartureSection(normalSection.build(attrs));
  const buildOvernightSection = () => toDepartureSection(overnightSection);

  test("trims one departure from the largest section above its `base`", () => {
    const rowsB = departureRow.buildList(5);
    const [rowB1, rowB2, rowB3, rowB4, ...trimmedB] = rowsB;

    const sections = [
      buildFoldedSection({
        layout: { base: 2 },
        rows: departureRow.buildList(3),
      }),
      buildFoldedSection({ mode: "rl", layout: { base: 2 }, rows: rowsB }),
      buildFoldedSection({
        layout: { base: 2 },
        rows: departureRow.buildList(2),
      }),
      buildOvernightSection(),
    ];

    expect(trimSections(sections)).toMatchObject([
      { ...sections[0] },
      {
        ...sections[1],
        rows: {
          aboveFold: [rowB1, rowB2, rowB3, rowB4],
          belowFold: dropId(trimmedB),
        },
      },
      { ...sections[2] },
      { ...sections[3] },
    ]);
  });

  test("treats sections with a null `base` as being equal to `min`", () => {
    const rowsA = departureRow.buildList(3);
    const [rowA1, rowA2, ...trimmedA] = rowsA;

    const sections = [
      buildFoldedSection({
        mode: "rl",
        layout: { min: 1, base: null },
        rows: rowsA,
      }),
      buildFoldedSection({
        layout: { min: 1, base: 2 },
        rows: departureRow.buildList(2),
      }),
    ];

    expect(trimSections(sections)).toMatchObject([
      {
        ...sections[0],
        rows: { aboveFold: [rowA1, rowA2], belowFold: dropId(trimmedA) },
      },
      sections[1],
    ]);
  });

  test("trims one departure from the largest section above its `min`", () => {
    const rowsA = departureRow.buildList(3);
    const [rowA1, rowA2, ...trimmedA] = rowsA;

    const sections = [
      buildFoldedSection({ mode: "rl", layout: { min: 1 }, rows: rowsA }),
      buildFoldedSection({
        layout: { min: 3 },
        rows: departureRow.buildList(3),
      }),
      buildFoldedSection({
        layout: { min: 1 },
        rows: departureRow.buildList(2),
      }),
    ];

    expect(trimSections(sections)).toMatchObject([
      {
        ...sections[0],
        rows: { aboveFold: [rowA1, rowA2], belowFold: dropId(trimmedA) },
      },
      sections[1],
      sections[2],
    ]);
  });

  test("returns the original array if no sections are over their `min`", () => {
    const sections = [
      buildFoldedSection({
        layout: { min: 2 },
        rows: departureRow.buildList(2),
      }),
    ];

    expect(trimSections(sections)).toBe(sections);
  });

  test("trims individual departure times from rows with multiple", () => {
    const times = timeWithCrowding.buildList(3);
    const [time1, time2, ...trimmedTimes] = times;
    const row = departureRow.build({ times_with_crowding: times });
    const partialRow = { ...row, times_with_crowding: [time1, time2] };
    const trimmedRow = { ...row, times_with_crowding: trimmedTimes };

    const sections = [buildFoldedSection({ mode: "rl", rows: [row] })];

    expect(trimSections(sections)).toMatchObject([
      { rows: { aboveFold: [partialRow], belowFold: dropId([trimmedRow]) } },
    ]);
  });

  test("moves the latest grouped bus row to Later during overflow", () => {
    const sections = [
      buildFoldedSection({
        mode: "bus",
        layout: { include_later: true },
        rows: [
          {
            ...departureRow.build({
              route: { type: "text", color: "yellow", text: "22" },
              times_with_crowding: [
                countdown(2),
                countdown(3),
                countdown(20),
                countdown(25),
              ],
            }),
            headsign: { headsigns: ["Ruggles"] },
          },
          {
            ...departureRow.build({
              route: { type: "text", color: "yellow", text: "29" },
              times_with_crowding: [countdown(4)],
            }),
            headsign: { headsigns: ["Jackson Square"] },
          },
        ],
      }),
    ];

    expect(trimSections(sections)).toMatchObject([
      {
        rows: {
          aboveFold: [
            {
              route: { text: "22" },
              headsign: { headsigns: ["Ruggles"] },
              times_with_crowding: [
                { id: "2" },
                { id: "3" },
                { id: "20" },
                { id: "25" },
              ],
            },
          ],
          belowFold: [
            {
              route: { text: "29" },
              headsign: { headsigns: ["Jackson Square"] },
              times_with_crowding: [{ id: "4" }],
            },
          ],
        },
      },
    ]);
  });

  test("trims a multi-departure row through repeated overflow passes", () => {
    const section = buildFoldedSection({
      mode: "bus",
      layout: { include_later: false },
      rows: [
        {
          ...departureRow.build({
            route: { type: "text", color: "yellow", text: "22" },
            times_with_crowding: [
              countdown(1),
              countdown(10),
              countdown(20),
              countdown(30),
            ],
          }),
          headsign: { headsigns: ["Ruggles"] },
        },
        {
          ...departureRow.build({
            route: { type: "text", color: "yellow", text: "29" },
            times_with_crowding: [countdown(4)],
          }),
          headsign: { headsigns: ["Jackson Square"] },
        },
      ],
    });

    const once = trimSections([section]);
    const twice = trimSections(once);
    expect(twice).toMatchObject([
      {
        rows: {
          aboveFold: [
            {
              route: { text: "22" },
              times_with_crowding: [{ id: "1" }, { id: "10" }, { id: "20" }],
            },
          ],
        },
      },
    ]);
  });

  test("trims by time when destination grouping and only going one direction", () => {
    const rowsB = departureRow.buildList(5);
    const [rowB1, rowB2, rowB3, rowB4, ..._] = rowsB;

    const sections = [
      buildFoldedSection({
        layout: { base: 2 },
        rows: departureRow.buildList(2),
      }),
      buildFoldedSection({
        layout: { base: 2 },
        rows: rowsB,
        grouping_type: "destination",
        mode: "rl",
      }),
      buildFoldedSection({
        layout: { base: 2 },
        rows: departureRow.buildList(2),
      }),
    ];

    expect(trimSections(sections)).toMatchObject([
      { ...sections[0] },
      {
        ...sections[1],
        rows: {
          aboveFold: [rowB1, rowB2, rowB3, rowB4],
          belowFold: [],
        },
      },
      { ...sections[2] },
    ]);
  });

  test("trims the direction_id group with the most when destination grouping", () => {
    const rowsA = departureRow.buildList(3, { direction_id: 1 });
    const rowsB = departureRow.buildList(2, { direction_id: 0 });
    const allRows = [...rowsA, ...rowsB];
    const [row1, row2, _, row4, row5] = allRows;

    const sections = [
      buildFoldedSection({
        layout: { base: 2 },
        rows: departureRow.buildList(2),
      }),
      buildFoldedSection({
        layout: { base: 2 },
        rows: allRows,
        grouping_type: "destination",
        mode: "rl",
        direction_time_priority: 0,
      }),
      buildFoldedSection({
        layout: { base: 2 },
        rows: departureRow.buildList(2),
      }),
    ];

    expect(trimSections(sections)).toMatchObject([
      { ...sections[0] },
      {
        ...sections[1],
        rows: {
          aboveFold: [row1, row2, row4, row5],
          belowFold: [],
        },
      },
      { ...sections[2] },
    ]);
  });

  test("trims the row based on direction_to_trim if the number of different direction_id rows are the same after trimming", () => {
    const rowsA = departureRow.buildList(4, { direction_id: 1 });
    const rowsB = departureRow.buildList(3, { direction_id: 0 });
    const allRows = [...rowsA, ...rowsB];
    const [row1, row2, row3, _1, row5, row6, _2] = allRows;

    const sections = [
      buildFoldedSection({
        layout: { base: 2 },
        rows: departureRow.buildList(2),
      }),
      buildFoldedSection({
        layout: { base: 7, min: 2, max: null, include_later: false },
        rows: allRows,
        grouping_type: "destination",
        mode: "rl",
      }),
      buildFoldedSection({
        layout: { base: 2 },
        rows: departureRow.buildList(2),
      }),
    ];

    expect(trimSections(trimSections(sections))).toMatchObject([
      { ...sections[0] },
      {
        ...sections[1],
        rows: {
          aboveFold: [row1, row2, row3, row5, row6],
          belowFold: [],
        },
      },
      { ...sections[2] },
    ]);
  });

  test("trims the direction_id == 1 rows if direction_ids were initially equal for destination grouping", () => {
    const rowsA = departureRow.buildList(3, { direction_id: 1 });
    const rowsB = departureRow.buildList(3, { direction_id: 0 });
    const allRows = [...rowsA, ...rowsB];
    const [row1, _1, _2, row4, row5, ..._3] = allRows;

    const sections = [
      buildFoldedSection({
        layout: { base: 2 },
        rows: departureRow.buildList(2),
      }),
      buildFoldedSection({
        layout: { base: 7, min: 2, max: null, include_later: false },
        rows: allRows,
        grouping_type: "destination",
        mode: "rl",
      }),
      buildFoldedSection({
        layout: { base: 2 },
        rows: departureRow.buildList(2),
      }),
    ];

    expect(trimSections(trimSections(trimSections(sections)))).toMatchObject([
      { ...sections[0] },
      {
        ...sections[1],
        rows: {
          aboveFold: [row1, row4, row5],
          belowFold: [],
        },
      },
      { ...sections[2] },
    ]);
  });

  describe("destination-based trimming", () => {
    /**
     * Builds a departure row with a matching route and destination.
     *
     * @param name Route name used to identify the destination.
     * @param times Departure times to include in the row.
     * @returns A bus departure row.
     */
    const departureRowWithRouteAndHeadsign = (
      name: string,
      times: TimeWithCrowding[],
    ): Row => {
      const row = departureRow.build({
        route: { type: "text", color: "yellow", text: name },
        times_with_crowding: times,
      });

      return { ...row, headsign: { headsigns: [`Destination ${name}`] } };
    };

    /**
     * Builds a folded bus section containing the given rows.
     *
     * @param rows Departure rows to include in the section.
     * @param includeLater Whether to include Later Departures; defaults to true.
     * @returns A folded bus departure section.
     */
    const busDepartureSection = (
      rows: Row[],
      includeLater = true,
    ): DepartureSection =>
      toDepartureSection(
        normalSection.build({
          mode: "bus",
          rows,
          layout: { include_later: includeLater },
        }),
      );

    test("keeps destination-based direction trimming for Silver Line sections", () => {
      const section = toDepartureSection(
        normalSection.build({
          mode: "sl",
          grouping_type: "destination",
          rows: [
            departureRow.build({ direction_id: 0 }),
            departureRow.build({ direction_id: 1 }),
            departureRow.build({ direction_id: 1 }),
          ],
        }),
      );

      expect(trimSections([section])).toMatchObject([
        {
          grouping_type: "destination",
          rows: {
            aboveFold: [{ direction_id: 0 }, { direction_id: 1 }],
            belowFold: [],
          },
        },
      ]);
    });

    test("moves a singleton destination to Later when destinations overflow", () => {
      const sections = [
        busDepartureSection([
          departureRowWithRouteAndHeadsign("A", [
            countdown(1, "a1"),
            countdown(2, "a2"),
            countdown(4, "a4"),
          ]),
          departureRowWithRouteAndHeadsign("B", [
            countdown(1, "b1"),
            countdown(5, "b5"),
          ]),
          departureRowWithRouteAndHeadsign("C", [countdown(6, "c6")]),
        ]),
      ];

      expect(trimSections(sections)).toMatchObject([
        {
          rows: {
            aboveFold: [
              {
                route: { text: "A" },
                times_with_crowding: [{ id: "a1" }, { id: "a2" }, { id: "a4" }],
              },
              {
                route: { text: "B" },
                times_with_crowding: [{ id: "b1" }, { id: "b5" }],
              },
            ],
            belowFold: [
              { route: { text: "C" }, times_with_crowding: [{ id: "c6" }] },
            ],
          },
        },
      ]);
    });

    test("moves a singleton destination after trimming a multi-item destination", () => {
      const sections = [
        busDepartureSection([
          departureRowWithRouteAndHeadsign("A", [
            countdown(2, "a2"),
            countdown(8, "a8"),
          ]),
          departureRowWithRouteAndHeadsign("B", [countdown(9, "b9")]),
        ]),
      ];

      expect(trimSections(sections)).toMatchObject([
        {
          rows: {
            aboveFold: [
              {
                route: { text: "A" },
                times_with_crowding: [{ id: "a2" }, { id: "a8" }],
              },
            ],
            belowFold: [
              { route: { text: "B" }, times_with_crowding: [{ id: "b9" }] },
            ],
          },
        },
      ]);
    });

    test("keeps displayed countdowns at the two-minute boundary while trimming later times", () => {
      jest.setSystemTime(new Date(now.getTime() + 30_000));

      const approaching = countdown(3);

      const sections = [
        busDepartureSection([
          departureRowWithRouteAndHeadsign("A", [approaching, countdown(50)]),
          departureRowWithRouteAndHeadsign("B", [countdown(4), countdown(10)]),
        ]),
      ];

      expect(trimSections(sections)).toMatchObject([
        {
          rows: {
            aboveFold: [
              {
                route: { text: "A" },
                times_with_crowding: [{ id: "3" }, { id: "50" }],
              },
              { route: { text: "B" }, times_with_crowding: [{ id: "4" }] },
            ],
            belowFold: [
              { route: { text: "B" }, times_with_crowding: [{ id: "10" }] },
            ],
          },
        },
      ]);
    });

    test("moves destination rows into Later during repeated trims", () => {
      const initialSections = [
        busDepartureSection([
          departureRowWithRouteAndHeadsign("A", [countdown(1), countdown(10)]),
          departureRowWithRouteAndHeadsign("B", [countdown(5)]),
          departureRowWithRouteAndHeadsign("C", [countdown(20)]),
        ]),
      ];

      const sectionsAfterOneTrim = trimSections(initialSections);
      const sectionsAfterTwoTrims = trimSections(sectionsAfterOneTrim);

      expect(sectionsAfterOneTrim).toMatchObject([
        {
          rows: {
            aboveFold: [
              {
                route: { text: "A" },
                times_with_crowding: [{ id: "1" }, { id: "10" }],
              },
              { route: { text: "B" } },
            ],
            belowFold: [
              { route: { text: "C" }, times_with_crowding: [{ id: "20" }] },
            ],
          },
        },
      ]);
      expect(sectionsAfterTwoTrims).toMatchObject([
        {
          rows: {
            aboveFold: [
              {
                route: { text: "A" },
                times_with_crowding: [{ id: "1" }, { id: "10" }],
              },
            ],
            belowFold: [
              { route: { text: "B" }, times_with_crowding: [{ id: "5" }] },
              { route: { text: "C" }, times_with_crowding: [{ id: "20" }] },
            ],
          },
        },
      ]);
      expect(initialSections[0]).toMatchObject({
        rows: {
          aboveFold: [
            {
              route: { text: "A" },
              times_with_crowding: [{ id: "1" }, { id: "10" }],
            },
            { route: { text: "B" } },
            { route: { text: "C" } },
          ],
        },
      });
    });

    test("trims separate rows for the same route and destination", () => {
      const aFirst = departureRowWithRouteAndHeadsign("A", [countdown(1)]);
      const aSecond = departureRowWithRouteAndHeadsign("A", [countdown(10)]);

      expect(aFirst).toEqual(
        expect.objectContaining({ headsign: { headsigns: ["Destination A"] } }),
      );
      expect(aSecond).toEqual(
        expect.objectContaining({ headsign: { headsigns: ["Destination A"] } }),
      );

      const section = busDepartureSection([
        aFirst,
        aSecond,
        departureRowWithRouteAndHeadsign("B", [countdown(20)]),
      ]);

      expect(trimSections([section])).toMatchObject([
        {
          rows: {
            aboveFold: [
              { route: { text: "A" }, times_with_crowding: [{ id: "1" }] },
              { route: { text: "A" }, times_with_crowding: [{ id: "10" }] },
            ],
            belowFold: [
              { route: { text: "B" }, times_with_crowding: [{ id: "20" }] },
            ],
          },
        },
      ]);
    });

    test("moves complete destination rows across repeated trims", () => {
      const departureSection = toDepartureSection(
        normalSection.build({
          mode: "bus",
          layout: { max: 1, include_later: true },
          rows: [
            departureRowWithRouteAndHeadsign("A", [
              countdown(3),
              countdown(20),
            ]),
            departureRowWithRouteAndHeadsign("B", [countdown(1)]),
          ],
        }),
      );
      const [trimmedSection] = trimSections(trimSections([departureSection]));
      expect(trimmedSection).toMatchObject({
        rows: {
          aboveFold: [{ route: { text: "A" } }],
          belowFold: [
            { route: { text: "A" }, times_with_crowding: [{ id: "20" }] },
            { route: { text: "B" }, times_with_crowding: [{ id: "1" }] },
          ],
        },
      });
    });

    test.each<[string, NonNullable<TimeWithCrowding["time"]>]>([
      ["timestamp", { type: "timestamp", hour: 12, minute: 10 }],
      ["status", { type: "status", pages: ["Delayed"] }],
      ["headway", { type: "headway", range: { lo: 10, hi: 15 } }],
      ["text", { type: "text", text: "Now" }],
      ["overnight", { type: "overnight", with_text: true }],
    ])("moves a final %s row into Later", (_name, time) => {
      const first = countdown(1);
      if (time.type === "text") {
        first.time_in_epoch = now.getTime() / 1000;
      }
      const nonCountdown = timeWithCrowding.build({
        id: "non-countdown",
        time,
        time_in_epoch:
          time.type === "timestamp"
            ? now.getTime() / 1000 + 10 * 60
            : time.type === "text"
              ? now.getTime() / 1000 + 20
              : undefined,
      });
      const result = trimSections([
        busDepartureSection([
          departureRowWithRouteAndHeadsign("A", [first]),
          departureRowWithRouteAndHeadsign("B", [nonCountdown]),
        ]),
      ]);
      expect(result).toMatchObject([
        {
          rows: {
            aboveFold: [{ times_with_crowding: [{ id: "1" }] }],
            belowFold: [
              {
                route: { text: "B" },
                times_with_crowding: [{ id: "non-countdown" }],
              },
            ],
          },
        },
      ]);
    });

    test("preserves the server's priority order for untimed items", () => {
      const headway = timeWithCrowding.build({
        id: "headway",
        time: { type: "headway", range: { lo: 10, hi: 15 } },
        time_in_epoch: undefined,
      });
      const status = timeWithCrowding.build({
        id: "status",
        time: { type: "status", pages: ["Delayed"] },
        time_in_epoch: undefined,
      });
      const result = trimSections([
        busDepartureSection([
          departureRowWithRouteAndHeadsign("A", [status]),
          departureRowWithRouteAndHeadsign("B", [headway]),
        ]),
      ]);
      expect(result).toMatchObject([
        {
          rows: {
            aboveFold: [{ times_with_crowding: [{ id: "status" }] }],
            belowFold: [{ times_with_crowding: [{ id: "headway" }] }],
          },
        },
      ]);
    });

    test("trims final countdowns when Later is disabled", () => {
      const result = trimSections([
        busDepartureSection(
          [
            departureRowWithRouteAndHeadsign("A", [countdown(1)]),
            departureRowWithRouteAndHeadsign("B", [countdown(5)]),
          ],
          false,
        ),
      ]);
      expect(result).toMatchObject([
        {
          rows: {
            aboveFold: [{ times_with_crowding: [{ id: "1" }] }],
            belowFold: [{ times_with_crowding: [{ id: "5" }] }],
          },
        },
      ]);
    });
  });
});
