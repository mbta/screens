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
  /**
   * The “preferred” number of departures to show.
   * A section may show more departures (up to max) if there is extra space, or
   * may show less (as little as 1) if there isn’t enough space for all
   * sections to get their preferred number. When `null`, the preferred sizes
   * of other sections will take precedence over this one.
   */
  base: number | null;
  /**
   * The maximum number of departures to show. A value of `null` means there is
   * no upper limit of departures to show.
   */
  max: number | null;
  /**
   * @deprecated This value will default to 1 once all departure grouping work
   * is complete
   */
  min: number;
  /**
   * When `true` "Later Departures" may be shown on the screen. However, `true`
   * does not mean "Later Departures" will definitely be shown.
   */
  include_later: boolean;
};

export type Row =
  | (DepartureRow & { type: "departure_row" })
  | (NoticeRow & { type: "notice_row" })
  | (AlertRow & { type: "alert_row" });

export type NormalSection = {
  layout: Layout;
  header: Header;
  /**
   * @deprecated This value will be removed once all departure grouping work
   * is complete.
   */
  grouping_type: GroupingType;
  rows: Row[];
  // The `params` field on a Screen configuration can be `nil`. As a result,
  // the `mode` value may not be set.
  mode: Mode | undefined;
};

export interface BaseFoldedSection {
  type: "folded_section";
  layout: Layout;
  header: Header;
  /**
   * @deprecated This value will be removed once all departure grouping work
   * is complete.
   */
  grouping_type: GroupingType;
  // The `params` field on a Screen configuration can be `nil`. As a result,
  // the `mode` value may not be set.
  mode: Mode | undefined;
  rows: FoldedRows;
}

export interface FoldedDepartureGroupedSection extends BaseFoldedSection {
  /**
   * @deprecated
   *
   * How to group departures in a section. As `mode` is adopted across the codebase, this field
   * will be used less until it is eventually removed.
   */
  grouping_type: "destination";
  direction_trim_priority: 0 | 1;
}

interface FoldedNormalSection extends BaseFoldedSection {
  /**
   * @deprecated
   *
   * How to group departures in a section. As `mode` is adopted across the codebase, this field
   * will be used less until it is eventually removed. During this transition, some sections may
   * have their `grouping_type` set to "time", without adhering to the pre-existing semantics of
   * time-based grouping.
   */
  grouping_type: "time";
}

export type FoldedSection = FoldedNormalSection | FoldedDepartureGroupedSection;

/**
 * @deprecated This type will be removed once all departure grouping work is
 * complete.
 */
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
