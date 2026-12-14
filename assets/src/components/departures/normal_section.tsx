import type { ComponentType } from "react";
import weakKey from "weak-key";

import DepartureRow from "./departure_row";
import NoticeRow from "./notice_row";
import AlertRow from "./alert_row";
import Header from "./header";
import LaterDepartures, { MIN_LATER_DEPARTURES } from "./later_departures";
import { classWithModifier } from "Util/utils";
import { Mode } from "Components/departures/mode";

export type Layout = {
  base: number | null;
  max: number | null;
  min: number;
  include_later: boolean;
};

export type Row =
  | (DepartureRow & { type: "departure_row" })
  | (NoticeRow & { type: "notice_row" })
  | (AlertRow & { type: "alert_row" });

export type NormalSection = {
  layout: Layout;
  header: Header;
  grouping_type: GroupingType;
  rows: Row[];
  // TODO(dept_group): remove undefined once we've rolled out departure grouping fully
  mode: Mode | undefined;
};

export interface BaseFoldedSection {
  type: "folded_section";
  layout: Layout;
  header: Header;
  grouping_type: GroupingType;
  rows: FoldedRows;
}

export interface FoldedDepartureGroupedSection extends BaseFoldedSection {
  grouping_type: "destination";
  direction_trim_priority: 0 | 1;
}

interface FoldedNormalSection extends BaseFoldedSection {
  grouping_type: "time";
}

export type FoldedSection = FoldedNormalSection | FoldedDepartureGroupedSection;

type GroupingType = "time" | "destination";

type FoldedRows = {
  aboveFold: Row[];
  belowFold: DepartureRow[];
};

export const NormalSection: ComponentType<FoldedSection> = ({
  header,
  layout: { include_later: includeLater },
  grouping_type: groupingType,
  rows: { aboveFold, belowFold },
}) => {
  const rowToAddDivider = (aboveFold: Row[]) =>
    aboveFold.findIndex((row, index, arr) => {
      const nextRow = arr[index + 1];
      return (
        row &&
        nextRow &&
        row.type === "departure_row" &&
        nextRow.type === "departure_row" &&
        row.direction_id !== nextRow.direction_id
      );
    });

  return (
    <div className="departures-section">
      <div
        className={classWithModifier(
          "departures-section-divider",
          !header.title && header.wayfinding_information?.image_path
            ? "only-image-header"
            : "",
        )}
      ></div>
      <Header {...header} />
      {aboveFold.map((row, index) => {
        if (row.type === "departure_row") {
          return (
            <DepartureRow
              {...row}
              key={row.id}
              isBeforeDirectionSplit={
                groupingType === "destination" &&
                index === rowToAddDivider(aboveFold)
              }
              enableTimePaging={true}
            />
          );
        } else if (row.type === "alert_row") {
          return <AlertRow {...row} key={weakKey(row)} />;
        } else {
          return <NoticeRow row={row} key={weakKey(row)} />;
        }
      })}

      {includeLater && belowFold.length >= MIN_LATER_DEPARTURES && (
        <LaterDepartures rows={belowFold} />
      )}
    </div>
  );
};
