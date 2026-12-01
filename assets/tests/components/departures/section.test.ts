import { describe, expect, test } from "@jest/globals";
import _ from "lodash/fp";
import {
  toDepartureSection,
  trimSections,
} from "Components/departures/section";
import { departureRow, normalSection, timeWithCrowding } from "./factories";
import { OvernightSection } from "Components/departures/overnight_section";

const dropId = (rows) => rows.map((row) => _.omit(["id"], row));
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

    const section = normalSection.build({ layout: { max: 3 }, rows: rows });

    expect(toDepartureSection(section)).toMatchObject({
      ...section,
      type: "folded_section",
      rows: { aboveFold: [row1, row2, row3], belowFold: dropId(trimmed) },
    });
  });

  test.each(["time", "destination"] as const)(
    "keeps earlier bus departures above the fold with %s grouping",
    (groupingType) => {
      const time = (minutes: number) =>
        timeWithCrowding.build({
          id: `${minutes}`,
          time: { type: "minutes", minutes },
          time_in_epoch: minutes * 60,
        });
      const ruggles = departureRow.build({
        times_with_crowding: [time(2), time(3), time(20), time(25)],
      });
      const jackson = departureRow.build({ times_with_crowding: [time(4)] });
      const section = normalSection.build({
        mode: "bus",
        grouping_type: groupingType,
        layout: { max: 3, include_later: true },
        rows: [ruggles, jackson],
      });

      expect(toDepartureSection(section)).toMatchObject({
        rows: {
          aboveFold: [
            { times_with_crowding: [{ id: "2" }, { id: "3" }] },
            { times_with_crowding: [{ id: "4" }] },
          ],
          belowFold: [
            { times_with_crowding: [{ id: "20" }] },
            { times_with_crowding: [{ id: "25" }] },
          ],
        },
      });
    },
  );

  test("orders bus timestamps and countdowns together when trimming", () => {
    const countdown = timeWithCrowding.build({
      id: "countdown",
      time: { type: "minutes", minutes: 25 },
      time_in_epoch: 25 * 60,
    });
    const scheduled = timeWithCrowding.build({
      id: "scheduled",
      time: { type: "timestamp", hour: 12, minute: 4 },
      time_in_epoch: 4 * 60,
    });
    const section = normalSection.build({
      mode: "bus",
      layout: { max: 1, include_later: true },
      rows: [
        departureRow.build({ times_with_crowding: [scheduled, countdown] }),
      ],
    });

    expect(toDepartureSection(section)).toMatchObject({
      rows: {
        aboveFold: [{ times_with_crowding: [{ id: "scheduled" }] }],
        belowFold: [{ times_with_crowding: [{ id: "countdown" }] }],
      },
    });
  });

  test("keeps SL4 visible when limiting grouped buses without Later Departures", () => {
    const time = (minutes: number) =>
      timeWithCrowding.build({
        id: `${minutes}`,
        time: { type: "minutes", minutes },
        time_in_epoch: minutes * 60,
      });
    const section = normalSection.build({
      mode: "bus",
      layout: { max: 3, include_later: false },
      rows: [
        departureRow.build({
          route: { type: "text", color: "silver", text: "SL5" },
          times_with_crowding: [time(1), time(10), time(20), time(30)],
        }),
        departureRow.build({
          route: { type: "text", color: "silver", text: "SL4" },
          times_with_crowding: [time(4), time(15)],
        }),
      ],
    });

    expect(toDepartureSection(section)).toMatchObject({
      rows: {
        aboveFold: [
          {
            route: { text: "SL5" },
            times_with_crowding: [{ id: "1" }, { id: "10" }],
          },
          { route: { text: "SL4" }, times_with_crowding: [{ id: "4" }] },
        ],
      },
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
      buildFoldedSection({ layout: { base: 2 }, rows: rowsB }),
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
      buildFoldedSection({ layout: { min: 1, base: null }, rows: rowsA }),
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
      buildFoldedSection({ layout: { min: 1 }, rows: rowsA }),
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

    const sections = [buildFoldedSection({ rows: [row] })];

    expect(trimSections(sections)).toMatchObject([
      { rows: { aboveFold: [partialRow], belowFold: dropId([trimmedRow]) } },
    ]);
  });

  test("trims the latest grouped bus time during overflow, not the last row", () => {
    const time = (minutes: number) =>
      timeWithCrowding.build({
        id: `${minutes}`,
        time: { type: "minutes", minutes },
        time_in_epoch: minutes * 60,
      });
    const sections = [
      buildFoldedSection({
        mode: "bus",
        grouping_type: "destination",
        layout: { include_later: true },
        rows: [
          departureRow.build({
            times_with_crowding: [time(2), time(3), time(20), time(25)],
          }),
          departureRow.build({ times_with_crowding: [time(4)] }),
        ],
      }),
    ];

    expect(trimSections(sections)).toMatchObject([
      {
        rows: {
          aboveFold: [
            { times_with_crowding: [{ id: "2" }, { id: "3" }, { id: "20" }] },
            { times_with_crowding: [{ id: "4" }] },
          ],
          belowFold: [{ times_with_crowding: [{ id: "25" }] }],
        },
      },
    ]);
  });

  test("retains an earlier SL4 departure when trimming a taller SL5 row", () => {
    const time = (minutes: number) =>
      timeWithCrowding.build({
        id: `${minutes}`,
        time: { type: "minutes", minutes },
        time_in_epoch: minutes * 60,
      });
    const section = buildFoldedSection({
      mode: "bus",
      layout: { include_later: false },
      rows: [
        departureRow.build({
          route: { type: "text", color: "silver", text: "SL5" },
          times_with_crowding: [time(1), time(10), time(20), time(30)],
        }),
        departureRow.build({
          route: { type: "text", color: "silver", text: "SL4" },
          times_with_crowding: [time(4)],
        }),
      ],
    });

    const once = trimSections([section]);
    const twice = trimSections(once);
    expect(twice).toMatchObject([
      {
        rows: {
          aboveFold: [
            {
              route: { text: "SL5" },
              times_with_crowding: [{ id: "1" }, { id: "10" }],
            },
            { route: { text: "SL4" }, times_with_crowding: [{ id: "4" }] },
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
});
