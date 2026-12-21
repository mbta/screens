import {
  ComponentType,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
} from "react";

import { NormalSection } from "./departures/normal_section";
import { Section, toDepartureSection } from "./departures/section";
import {
  advanceLayoutFit,
  startLayoutFit,
  type LayoutFitSearch,
} from "./departures/layout_fit";

import { report } from "Util/sentry";
import { hasOverflowY } from "Util/utils";
import { OvernightSection } from "./departures/overnight_section";
import { NoServiceSection } from "./departures/no_service_section";

type Departures = {
  sections: Section[];
};

const Departures: ComponentType<Departures> = ({ sections }) => {
  const ref = useRef<HTMLDivElement>(null);
  const layoutFitSearch = useRef<LayoutFitSearch | null>(null);
  const initialSections = useMemo(
    () => sections.map(toDepartureSection),
    [sections],
  );
  const [departureSections, setDepartureSections] = useState(initialSections);

  // Restart trimming if the original sections are changed (i.e. new data).
  useLayoutEffect(() => {
    layoutFitSearch.current = null;
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setDepartureSections(initialSections);
  }, [initialSections]);

  // Iteratively trim sections, including when children change size after mount.
  useLayoutEffect(() => {
    const container = ref.current;
    if (!container) {
      return;
    }

    const trimOverflow = () => {
      const overflowing = hasOverflowY(container);
      const currentLayoutFit = layoutFitSearch.current;

      if (!currentLayoutFit && !overflowing) {
        // We've never had to trim as a result of overflow, and don't have
        // any overflow at preset, so we can return
        return;
      }

      const layoutFitResult = currentLayoutFit
        ? advanceLayoutFit(departureSections, overflowing, currentLayoutFit)
        : startLayoutFit(departureSections);
      layoutFitSearch.current = layoutFitResult.remainingSearches;

      for (const warning of layoutFitResult.warnings) {
        report("warning", warning);
      }
      if (layoutFitResult.sections !== departureSections) {
        setDepartureSections(layoutFitResult.sections);
      }
    };

    trimOverflow();

    // The container has a fixed height, observe its sections to catch content resizing
    // that could push departure rows off the end of the screen (e.g. when a header image
    // finishes loading after useLayoutEffect has run).
    const observer = new ResizeObserver(trimOverflow);
    observer.observe(container);
    for (const section of container.children) {
      observer.observe(section);
    }

    return () => observer.disconnect();
  }, [departureSections]);

  return (
    <div className="departures-container" ref={ref}>
      {departureSections.map((section, index) => {
        switch (section.type) {
          case "overnight_section": {
            return <OvernightSection {...section} key={index} />;
          }

          case "no_service_section": {
            return <NoServiceSection {...section} key={index} />;
          }

          case "folded_section": {
            return <NormalSection {...section} key={index} />;
          }
        }
      })}
    </div>
  );
};

export default Departures;
