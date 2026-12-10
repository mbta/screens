import { Factory } from "fishery";

import { Section } from "Components/departures/section";
import { TimeWithCrowding } from "Components/departures/departure_times";
import type DepartureRow from "Components/departures/departure_row";

export const normalSection = Factory.define<Section>(() => ({
  type: "normal_section",
  layout: { min: 1, base: null, max: null, include_later: false },
  rows: departureRow.buildList(1),
  header: {
    title: null,
    arrow: null,
    subtitle: null,
    wayfinding_information: null,
  },
  grouping_type: "time",
  mode: "bus",
}));

export const departureRow = Factory.define<
  DepartureRow & { type: "departure_row" }
>(({ sequence }) => ({
  type: "departure_row",
  id: sequence.toString(),
  route: { type: "text", color: "yellow", text: sequence.toString() },
  headsign: {
    headsigns: [`Destination ${sequence}`],
  },
  times_with_crowding: timeWithCrowding.buildList(1),
  direction_id: 0,
  isBeforeDirectionSplit: false,
  is_first_trip: false,
  enableTimePaging: true,
}));

export const timeWithCrowding = Factory.define<TimeWithCrowding>(
  ({ sequence }) => ({
    id: sequence.toString(),
    time: { type: "minutes", minutes: sequence },
    time_in_epoch: new Date(2026, 7, 20, 16, sequence).getTime() / 60_000,
    crowding: null,
    is_live: true,
  }),
);
