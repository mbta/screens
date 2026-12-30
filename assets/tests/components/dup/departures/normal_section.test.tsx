/** @jest-environment jsdom */

import { afterEach, describe, expect, jest, test } from "@jest/globals";
import { act, cleanup, render, screen, waitFor } from "@testing-library/react";

import NormalSection from "Components/dup/departures/normal_section";
import {
  departureRow,
  normalSection,
  timeWithCrowding,
} from "../../departures/factories";
import { mockDocumentFonts } from "../../../setup";

describe("DUP NormalSection", () => {
  mockDocumentFonts();
  afterEach(() => {
    cleanup();
    jest.useRealTimers();
  });

  test("returns null if there are no departures", () => {
    const section = normalSection.build({
      mode: "cr",
      rows: [],
    });
    if (section.type !== "normal_section") {
      throw new Error("Expected normal section from factory");
    }

    const { container } = render(<NormalSection {...section} />);

    expect(container).toBeEmptyDOMElement();
  });

  test("reserves first-trip width instead of its departure time type", async () => {
    const section = normalSection.build({
      mode: "cr",
      rows: [
        departureRow.build({
          is_first_trip: true,
          times_with_crowding: [
            timeWithCrowding.build({
              time: { type: "status", pages: ["Boarding"] },
            }),
          ],
        }),
        departureRow.build({
          times_with_crowding: [
            timeWithCrowding.build({
              time: { type: "timestamp", hour: 10, minute: 30 },
            }),
          ],
        }),
      ],
    });
    if (section.type !== "normal_section") {
      throw new Error("Expected normal section from factory");
    }

    const { container } = render(<NormalSection {...section} />);
    await act(async () => {
      await document.fonts.ready;
    });

    expect(container.querySelector(".departures-section")).toHaveClass(
      "departures-section--first",
    );
    expect(screen.getByText("First")).toBeInTheDocument();
  });

  test("sizes a grouped CR row for its widest departure time", async () => {
    const now = new Date("2026-08-20T16:00:00Z");
    jest.useFakeTimers().setSystemTime(now);

    const section = normalSection.build({
      mode: "cr",
      rows: [
        departureRow.build({
          id: "framingham",
          headsign: { headsigns: ["Framingham"] },
          times_with_crowding: [
            timeWithCrowding.build({
              id: "soon",
              time: { type: "minutes", minutes: 10 },
              time_in_epoch: now.getTime() / 1000 + 10 * 60,
            }),
            timeWithCrowding.build({
              id: "later",
              time: { type: "minutes", minutes: 60 },
              time_in_epoch: now.getTime() / 1000 + 60 * 60,
            }),
          ],
        }),
      ],
    });
    if (section.type !== "normal_section") {
      throw new Error("Expected normal section from factory");
    }

    render(<NormalSection {...section} />);
    await waitFor(() =>
      expect(screen.getByText("Framingham")).toBeInTheDocument(),
    );

    const row = screen.getByText("Framingham").closest(".departure-row");
    const departureSection = row?.closest(".departures-section");

    expect(row).toHaveTextContent("10m");
    expect(row).toHaveTextContent("1 h0m");
    expect(departureSection).toHaveClass(
      "departures-section--hours-and-minutes",
    );
  });

  test("renders a notice row", () => {
    const section = normalSection.build({
      mode: "cr",
      rows: [{ type: "notice_row", text: { text: ["Service information"] } }],
    });
    if (section.type !== "normal_section") {
      throw new Error("Expected normal section from factory");
    }

    render(<NormalSection {...section} />);

    expect(screen.getByText("Service information")).toBeInTheDocument();
  });

  test("rejects an unsupported row type", () => {
    const section = normalSection.build({
      mode: "cr",
      rows: [
        {
          type: "alert_row",
          id: "alert",
          route: { type: "text", color: "purple", text: "CR" },
          header_text: { text: ["Service alert"] },
          additional_text: { text: [] },
          icon: { effect: "shuttle" },
        },
      ],
    });
    if (section.type !== "normal_section") {
      throw new Error("Expected normal section from factory");
    }

    expect(() => render(<NormalSection {...section} />)).toThrow(
      'Row type not supported: "alert_row"',
    );
  });

  test("rejects an unknown departure time type", () => {
    const section = normalSection.build({
      mode: "cr",
      rows: [
        departureRow.build({
          times_with_crowding: [
            timeWithCrowding.build({
              // Simulate an unsupported time type from the backend.
              // @ts-expect-error Unknown time types are invalid.
              time: { type: "unknown" },
            }),
          ],
        }),
      ],
    });
    if (section.type !== "normal_section") {
      throw new Error("Expected normal section from factory");
    }

    expect(() => render(<NormalSection {...section} />)).toThrow(
      'Unknown time type: "unknown"',
    );
  });

  test("renders a scheduled-only departure without using it for time width", async () => {
    const section = normalSection.build({
      mode: "cr",
      rows: [
        departureRow.build({
          times_with_crowding: [
            timeWithCrowding.build({
              time: { type: "text", text: "Boarding" },
            }),
            {
              id: "cancelled",
              scheduled_time: { type: "timestamp", hour: 10, minute: 30 },
              time_in_epoch: 0,
              is_live: false,
              crowding: null,
            },
          ],
        }),
      ],
    });
    if (section.type !== "normal_section") {
      throw new Error("Expected normal section from factory");
    }

    render(<NormalSection {...section} />);
    await act(async () => {
      await document.fonts.ready;
    });

    const scheduledTime = screen.getByText("10:30");
    expect(scheduledTime.closest(".departure-time")).toHaveClass(
      "departure-time--cancelled",
    );

    expect(screen.getByText("Boarding")).toBeInTheDocument();
    expect(scheduledTime.closest(".departures-section")).toHaveClass(
      "departures-section--text",
    );
  });
});
