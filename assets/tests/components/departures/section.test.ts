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
let now: Date;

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
  now = new Date("2026-08-20T16:00:00Z");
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

  test("trims the latest grouped bus time during overflow, not the last row", () => {
    const sections = [
      buildFoldedSection({
        mode: "bus",
        layout: { include_later: true },
        rows: [
          departureRow.build({
            route: { type: "text", color: "yellow", text: "22" },
            headsign: { headsigns: ["Ruggles"] },
            times_with_crowding: [
              countdown(2),
              countdown(3),
              countdown(20),
              countdown(25),
            ],
          }),
          departureRow.build({
            route: { type: "text", color: "yellow", text: "29" },
            headsign: { headsigns: ["Jackson Square"] },
            times_with_crowding: [countdown(4)],
          }),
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
              times_with_crowding: [{ id: "2" }, { id: "3" }, { id: "20" }],
            },
            {
              route: { text: "29" },
              headsign: { headsigns: ["Jackson Square"] },
              times_with_crowding: [{ id: "4" }],
            },
          ],
          belowFold: [],
        },
      },
    ]);
  });

  test("retains a single departure when trimming a row with multiple departures", () => {
    const section = buildFoldedSection({
      mode: "bus",
      layout: { include_later: false },
      rows: [
        departureRow.build({
          route: { type: "text", color: "yellow", text: "22" },
          headsign: { headsigns: ["Ruggles"] },
          times_with_crowding: [
            countdown(1),
            countdown(10),
            countdown(20),
            countdown(30),
          ],
        }),
        departureRow.build({
          route: { type: "text", color: "yellow", text: "29" },
          headsign: { headsigns: ["Jackson Square"] },
          times_with_crowding: [countdown(4)],
        }),
      ],
    });

    const once = trimSections([section]);
    const twice = trimSections(once);

    expect(once).toMatchObject([
      {
        rows: {
          aboveFold: [
            {
              route: { text: "22" },
              times_with_crowding: [{ id: "1" }, { id: "10" }, { id: "20" }],
            },
            { route: { text: "29" }, times_with_crowding: [{ id: "4" }] },
          ],
        },
      },
    ]);
    expect(twice).toMatchObject([
      {
        rows: {
          aboveFold: [
            {
              route: { text: "22" },
              times_with_crowding: [{ id: "1" }, { id: "10" }],
            },
            { route: { text: "29" }, times_with_crowding: [{ id: "4" }] },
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

    test("cuts destinations with more than two items over two or less destinations", () => {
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
                times_with_crowding: [{ id: "a1" }, { id: "a2" }],
              },
              {
                route: { text: "B" },
                times_with_crowding: [{ id: "b1" }, { id: "b5" }],
              },
              { route: { text: "C" }, times_with_crowding: [{ id: "c6" }] },
            ],
            belowFold: [],
          },
        },
      ]);
    });

    test("falls back to destinations with multiple items before singleton destinations", () => {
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
              { route: { text: "A" }, times_with_crowding: [{ id: "a2" }] },
              { route: { text: "B" }, times_with_crowding: [{ id: "b9" }] },
            ],
            belowFold: [],
          },
        },
      ]);
    });

    test("cuts the lowest-priority item across eligible destinations", () => {
      const sections = [
        busDepartureSection([
          departureRowWithRouteAndHeadsign("A", [
            countdown(3, "a3"),
            countdown(50, "a50"),
          ]),
          departureRowWithRouteAndHeadsign("B", [
            countdown(4, "b4"),
            countdown(10, "b10"),
          ]),
        ]),
      ];

      expect(trimSections(sections)).toMatchObject([
        {
          rows: {
            aboveFold: [
              { route: { text: "A" }, times_with_crowding: [{ id: "a3" }] },
              {
                route: { text: "B" },
                times_with_crowding: [{ id: "b4" }, { id: "b10" }],
              },
            ],
            belowFold: [],
          },
        },
      ]);
    });

    test("uses the serializer's priority for non-timed items", () => {
      const sections = [
        busDepartureSection([
          departureRowWithRouteAndHeadsign("A", [countdown(3)]),
          departureRowWithRouteAndHeadsign("B", [
            timeWithCrowding.build({
              time: { type: "overnight", with_text: true },
              time_in_epoch: undefined,
            }),
          ]),
          departureRowWithRouteAndHeadsign("C", [
            timeWithCrowding.build({
              time: { type: "headway", range: { lo: 10, hi: 15 } },
              time_in_epoch: undefined,
            }),
          ]),
        ]),
      ];

      expect(trimSections(sections)).toMatchObject([
        {
          rows: {
            aboveFold: [{ route: { text: "A" } }, { route: { text: "B" } }],
            belowFold: [],
          },
        },
      ]);
    });

    test("uses serialized row order for untimed items across grouped destinations", () => {
      const sections = [
        busDepartureSection([
          departureRowWithRouteAndHeadsign("A", [countdown(1)]),
          departureRowWithRouteAndHeadsign("B", [countdown(2)]),
          departureRowWithRouteAndHeadsign("B", [
            timeWithCrowding.build({
              id: "overnight",
              time: { type: "overnight", with_text: true },
              time_in_epoch: undefined,
            }),
          ]),
          departureRowWithRouteAndHeadsign("A", [
            timeWithCrowding.build({
              id: "headway",
              time: { type: "headway", range: { lo: 10, hi: 15 } },
              time_in_epoch: undefined,
            }),
          ]),
        ]),
      ];

      expect(trimSections(sections)).toMatchObject([
        {
          rows: {
            aboveFold: [
              { times_with_crowding: [{ id: "1" }] },
              { times_with_crowding: [{ id: "2" }] },
              { times_with_crowding: [{ id: "overnight" }] },
            ],
          },
        },
      ]);
    });

    test("uses the current displayed countdown at the two-minute boundary", () => {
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
            belowFold: [],
          },
        },
      ]);
    });

    test.each([
      ["1m", () => countdown(1, "28-imminent")],
      [
        "Now",
        () =>
          timeWithCrowding.build({
            id: "28-imminent",
            time: { type: "text", text: "Now" },
            time_in_epoch: now.getTime() / 1000,
          }),
      ],
    ])(
      "preserves a second countdown when the first is %s instead of a later timestamp",
      (_label, firstDeparture) => {
        const first = firstDeparture();
        const scheduled = (
          minutes: number,
          id: string,
          hour: number,
          minute: number,
        ): TimeWithCrowding =>
          timeWithCrowding.build({
            id,
            time: { type: "timestamp", hour, minute },
            time_in_epoch: now.getTime() / 1000 + minutes * 60,
          });
        const sections = [
          busDepartureSection([
            departureRowWithRouteAndHeadsign("28", [first, countdown(10)]),
            departureRowWithRouteAndHeadsign("31", [countdown(8)]),
            departureRowWithRouteAndHeadsign("29 via Franklin", [
              countdown(21),
            ]),
            departureRowWithRouteAndHeadsign("29", [
              scheduled(30, "6:13", 6, 13),
              scheduled(109, "7:32", 7, 32),
            ]),
          ]),
        ];

        expect(trimSections(sections)).toMatchObject([
          {
            rows: {
              aboveFold: [
                {
                  route: { text: "28" },
                  times_with_crowding: [{ id: "28-imminent" }, { id: "10" }],
                },
                { route: { text: "31" } },
                { route: { text: "29 via Franklin" } },
                {
                  route: { text: "29" },
                  times_with_crowding: [{ id: "6:13" }],
                },
              ],
              belowFold: [],
            },
          },
        ]);
      },
    );

    test("still trims a third departure when the first is Now", () => {
      const first = timeWithCrowding.build({
        id: "now",
        time: { type: "text", text: "Now" },
        time_in_epoch: now.getTime() / 1000,
      });
      const sections = [
        busDepartureSection([
          departureRowWithRouteAndHeadsign("28", [
            first,
            countdown(10),
            countdown(20),
          ]),
          departureRowWithRouteAndHeadsign("29", [countdown(1), countdown(30)]),
        ]),
      ];

      expect(trimSections(sections)).toMatchObject([
        {
          rows: {
            aboveFold: [
              {
                route: { text: "28" },
                times_with_crowding: [{ id: "now" }, { id: "10" }],
              },
              {
                route: { text: "29" },
                times_with_crowding: [{ id: "1" }, { id: "30" }],
              },
            ],
          },
        },
      ]);
    });

    test("moves only a destination's final countdown into Later", () => {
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
            belowFold: [],
            aboveFold: [
              { route: { text: "A" }, times_with_crowding: [{ id: "1" }] },
              { route: { text: "B" } },
              { route: { text: "C" } },
            ],
          },
        },
      ]);
      expect(sectionsAfterTwoTrims).toMatchObject([
        {
          rows: {
            aboveFold: [
              { route: { text: "A" }, times_with_crowding: [{ id: "1" }] },
              { route: { text: "B" }, times_with_crowding: [{ id: "5" }] },
            ],
            belowFold: [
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

    test("counts the same route and destination across separate rows", () => {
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
              { route: { text: "B" }, times_with_crowding: [{ id: "20" }] },
            ],
            belowFold: [],
          },
        },
      ]);
    });

    test("moves just the final countdown after earlier cuts from that destination", () => {
      const departureSection = toDepartureSection(
        normalSection.build({
          mode: "bus",
          layout: { max: 1, include_later: true },
          rows: [
            departureRowWithRouteAndHeadsign("B", [countdown(1)]),
            departureRowWithRouteAndHeadsign("A", [
              countdown(3),
              countdown(20),
            ]),
          ],
        }),
      );
      const [trimmedSection] = trimSections(trimSections([departureSection]));
      expect(trimmedSection).toMatchObject({
        rows: {
          aboveFold: [{ route: { text: "B" } }],
          belowFold: [
            { route: { text: "A" }, times_with_crowding: [{ id: "3" }] },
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
    ])("drops a final %s rather than adding it to Later", (_name, time) => {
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
            belowFold: [],
          },
        },
      ]);
    });

    test("drops final countdowns when Later is disabled", () => {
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
            belowFold: [],
          },
        },
      ]);
    });
  });
});

describe("commuter rail sections", () => {
  /**
   * Builds a commuter rail row with timestamps.
   *
   * One timestamp is generated per entry in the `minutes` argument, where a
   * timestamp will always have an hour value of '7', and a minutes value
   * corresponding to the entry in `minutes`.
   *
   * @param id Identifier for the row and its departure times.
   * @param direction Direction of travel.
   * @param minutes Minute values for the departure timestamps.
   * @returns A commuter rail departure row.
   */
  const railRow = (id: string, direction: 0 | 1, minutes: number[]): Row =>
    departureRow.build({
      id,
      direction_id: direction,
      route: { type: "icon", icon: "rail", color: "purple" },
      headsign: {
        headsigns: [direction === 0 ? "Providence" : "South Station"],
      },
      times_with_crowding: minutes.map((minute) =>
        timeWithCrowding.build({
          id: `${id}-${minute}`,
          time: { type: "timestamp", hour: 7, minute },
          time_in_epoch: now.getTime() / 1000 + minute * 60,
        }),
      ),
    });

  test("preserves grouped departures and their direction order when they fit", () => {
    const outbound = railRow("outbound", 0, [5, 25]);
    const inbound = railRow("inbound", 1, [10, 30]);

    expect(
      toDepartureSection(
        normalSection.build({
          mode: "cr",
          grouping_type: "time",
          rows: [outbound, inbound],
        }),
      ),
    ).toMatchObject({
      grouping_type: "time",
      rows: { aboveFold: [outbound, inbound], belowFold: [] },
    });
  });

  test("applies the maximum to individual times in grouped CR rows", () => {
    const outbound = railRow("outbound", 0, [5, 25]);
    const inbound = railRow("inbound", 1, [10, 30]);

    expect(
      toDepartureSection(
        normalSection.build({
          mode: "cr",
          layout: { max: 3, include_later: true },
          rows: [outbound, inbound],
        }),
      ),
    ).toMatchObject({
      rows: {
        aboveFold: [
          {
            id: "outbound",
            times_with_crowding: [{ id: "outbound-5" }, { id: "outbound-25" }],
          },
          { id: "inbound", times_with_crowding: [{ id: "inbound-10" }] },
        ],
        belowFold: [{ times_with_crowding: [{ id: "inbound-30" }] }],
      },
    });
  });

  test("trims CR time-grouped rows from the end over repeated overflow passes", () => {
    const section = toDepartureSection(
      normalSection.build({
        mode: "cr",
        grouping_type: "time",
        layout: { include_later: true },
        rows: [
          railRow("outbound", 0, [5, 25]),
          railRow("inbound", 1, [10, 30]),
        ],
      }),
    );

    const once = trimSections([section]);
    const twice = trimSections(once);

    expect(once).toMatchObject([
      {
        rows: {
          aboveFold: [
            {
              id: "outbound",
              times_with_crowding: [
                { id: "outbound-5" },
                { id: "outbound-25" },
              ],
            },
            { id: "inbound", times_with_crowding: [{ id: "inbound-10" }] },
          ],
          belowFold: [{ times_with_crowding: [{ id: "inbound-30" }] }],
        },
      },
    ]);
    expect(twice).toMatchObject([
      {
        rows: {
          aboveFold: [
            {
              id: "outbound",
              times_with_crowding: [
                { id: "outbound-5" },
                { id: "outbound-25" },
              ],
            },
          ],
          belowFold: [
            { times_with_crowding: [{ id: "inbound-10" }] },
            { times_with_crowding: [{ id: "inbound-30" }] },
          ],
        },
      },
    ]);
  });

  test("trims CR special times in row order while retaining alerts", () => {
    const alert: Row = {
      type: "alert_row",
      id: "alert",
      route: { type: "icon", icon: "rail", color: "purple" },
      header_text: { text: [] },
      additional_text: { text: [] },
      icon: { effect: "shuttle" },
    };
    const headway = departureRow.build({
      id: "headway",
      times_with_crowding: [
        timeWithCrowding.build({
          id: "headway-time",
          time: { type: "headway", range: { lo: 10, hi: 15 } },
        }),
      ],
    });
    const firstTrip = departureRow.build({
      id: "first-trip",
      is_first_trip: true,
      times_with_crowding: [
        timeWithCrowding.build({
          id: "first-trip-time",
          time: { type: "timestamp", hour: 7, minute: 30 },
        }),
      ],
    });
    const serviceEnded = departureRow.build({
      id: "service-ended",
      times_with_crowding: [
        timeWithCrowding.build({
          id: "service-ended-time",
          time: { type: "overnight", with_text: true },
        }),
      ],
    });
    const section = toDepartureSection(
      normalSection.build({
        mode: "cr",
        layout: { min: 2, include_later: true },
        rows: [
          railRow("outbound", 0, [5, 25]),
          alert,
          headway,
          firstTrip,
          serviceEnded,
        ],
      }),
    );

    const once = trimSections([section]);
    const twice = trimSections(once);
    const threeTimes = trimSections(twice);
    const fourTimes = trimSections(threeTimes);

    expect(once).toMatchObject([
      {
        rows: {
          belowFold: [{ times_with_crowding: [{ id: "service-ended-time" }] }],
        },
      },
    ]);
    expect(threeTimes).toMatchObject([
      {
        rows: {
          aboveFold: [{ id: "outbound" }, alert],
          belowFold: [
            { times_with_crowding: [{ id: "headway-time" }] },
            {
              is_first_trip: true,
              times_with_crowding: [{ id: "first-trip-time" }],
            },
            { times_with_crowding: [{ id: "service-ended-time" }] },
          ],
        },
      },
    ]);
    expect(fourTimes).toMatchObject([
      {
        rows: {
          aboveFold: [
            { id: "outbound", times_with_crowding: [{ id: "outbound-5" }] },
            alert,
          ],
          belowFold: [
            { times_with_crowding: [{ id: "outbound-25" }] },
            { times_with_crowding: [{ id: "headway-time" }] },
            { is_first_trip: true },
            { times_with_crowding: [{ id: "service-ended-time" }] },
          ],
        },
      },
    ]);
    expect(trimSections(fourTimes)).toBe(fourTimes);
  });

  test("trims CR to base before other sections, then stops at min", () => {
    const rail = toDepartureSection(
      normalSection.build({
        mode: "cr",
        layout: { base: 2, min: 1, include_later: true },
        rows: [railRow("outbound", 0, [5, 15, 25])],
      }),
    );
    const other = toDepartureSection(
      normalSection.build({
        mode: "rl",
        layout: { base: 2, min: 2 },
        rows: departureRow.buildList(2),
      }),
    );

    const once = trimSections([rail, other]);
    const twice = trimSections(once);

    expect(once).toMatchObject([
      {
        rows: {
          aboveFold: [
            {
              times_with_crowding: [
                { id: "outbound-5" },
                { id: "outbound-15" },
              ],
            },
          ],
          belowFold: [{ times_with_crowding: [{ id: "outbound-25" }] }],
        },
      },
      other,
    ]);
    expect(twice).toMatchObject([
      {
        rows: {
          aboveFold: [{ times_with_crowding: [{ id: "outbound-5" }] }],
          belowFold: [
            { times_with_crowding: [{ id: "outbound-15" }] },
            { times_with_crowding: [{ id: "outbound-25" }] },
          ],
        },
      },
      other,
    ]);
    expect(trimSections(twice)).toBe(twice);
  });

  test("trims CR departures from the end without balancing directions", () => {
    const outbound = railRow("outbound", 0, [5, 25]);
    const extraOutbound = railRow("extra-outbound", 0, [15]);
    const inbound = railRow("inbound", 1, [10]);
    const section = toDepartureSection(
      normalSection.build({
        mode: "cr",
        grouping_type: "time",
        layout: { include_later: true },
        rows: [outbound, extraOutbound, inbound],
      }),
    );

    const once = trimSections([section]);
    expect(once).toMatchObject([
      {
        rows: {
          aboveFold: [outbound, extraOutbound],
          belowFold: [{ times_with_crowding: [{ id: "inbound-10" }] }],
        },
      },
    ]);
    expect(trimSections(once)).toMatchObject([
      {
        rows: {
          aboveFold: [outbound],
          belowFold: [
            { times_with_crowding: [{ id: "extra-outbound-15" }] },
            { times_with_crowding: [{ id: "inbound-10" }] },
          ],
        },
      },
    ]);
  });

  test("trims a larger CR section before a bus section at its base", () => {
    const bus = toDepartureSection(
      normalSection.build({
        mode: "bus",
        layout: { base: 2 },
        rows: departureRow.buildList(2),
      }),
    );
    const outbound = railRow("outbound", 0, [5, 25]);
    const extraOutbound = railRow("extra-outbound", 0, [15, 35]);
    const inbound = railRow("inbound", 1, [10]);
    const rail = toDepartureSection(
      normalSection.build({
        mode: "cr",
        grouping_type: "time",
        layout: { base: 2, include_later: true },
        rows: [outbound, extraOutbound, inbound],
      }),
    );

    const once = trimSections([bus, rail]);
    const twice = trimSections(once);

    expect(once).toMatchObject([
      bus,
      {
        rows: {
          aboveFold: [outbound, extraOutbound],
          belowFold: [{ times_with_crowding: [{ id: "inbound-10" }] }],
        },
      },
    ]);
    expect(twice).toMatchObject([
      bus,
      {
        rows: {
          aboveFold: [
            outbound,
            {
              id: "extra-outbound",
              times_with_crowding: [{ id: "extra-outbound-15" }],
            },
          ],
          belowFold: [
            { times_with_crowding: [{ id: "extra-outbound-35" }] },
            { times_with_crowding: [{ id: "inbound-10" }] },
          ],
        },
      },
    ]);
  });

  test("applies max to time-grouped CR departures", () => {
    const outbound = railRow("outbound", 0, [5]);
    const extraOutbound = railRow("extra-outbound", 0, [15]);

    expect(
      toDepartureSection(
        normalSection.build({
          mode: "cr",
          grouping_type: "time",
          layout: { max: 2, include_later: true },
          rows: [outbound, extraOutbound, railRow("inbound", 1, [10])],
        }),
      ),
    ).toMatchObject({
      rows: {
        aboveFold: [outbound, extraOutbound],
        belowFold: [{ times_with_crowding: [{ id: "inbound-10" }] }],
      },
    });
  });
});
