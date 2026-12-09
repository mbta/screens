import {
  ComponentType,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import weakKey from "weak-key";

import { NormalSection } from "./departures/normal_section";
import {
  Section,
  trimSections,
  toDepartureSection,
} from "./departures/section";

import { report } from "Util/sentry";
import { hasOverflowY } from "Util/utils";
import { OvernightSection } from "./departures/overnight_section";
import { NoServiceSection } from "./departures/no_service_section";

type Departures = {
  sections: Section[];
};

const Departures: ComponentType<Departures> = ({ sections }) => {
  const ref = useRef<HTMLDivElement>(null);
  const initialSections = useMemo(
    () => sections.map(toDepartureSection),
    [sections],
  );
  const [departureSections, setDepartureSections] = useState(initialSections);

  // Restart trimming if the original sections are changed (i.e. new data).
  useLayoutEffect(
    // eslint-disable-next-line react-hooks/set-state-in-effect
    () => setDepartureSections(initialSections),
    [initialSections],
  );

  // Iteratively trim sections, including when children change size after mount.
  useLayoutEffect(() => {
    const container = ref.current;
    if (!container) {
      return;
    }

    const trimOverflow = () => {
      if (hasOverflowY(container)) {
        const newSections = trimSections(departureSections);

        if (departureSections !== newSections) {
          setDepartureSections(newSections);
        } else {
          report("warning", "layout failed: departures will overflow");
        }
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
      {departureSections.map((section) => {
        switch (section.type) {
          case "overnight_section": {
            return <OvernightSection {...section} key={weakKey(section)} />;
          }

          case "no_service_section": {
            return <NoServiceSection {...section} key={weakKey(section)} />;
          }

          case "folded_section": {
            return <NormalSection {...section} key={weakKey(section)} />;
          }
        }
      })}
    </div>
  );
};

export default Departures;
