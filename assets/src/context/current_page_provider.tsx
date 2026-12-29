import {
  type ComponentType,
  type PropsWithChildren,
  createContext,
  useContext,
  useEffect,
  useState,
} from "react";

import { getMRAID } from "Util/outfront";

export const CURRENT_PAGE_INTERVAL_MS = 3750;

const Context = createContext(0);

export const useCurrentPage = () => useContext(Context);

export const Provider: ComponentType<PropsWithChildren> = ({ children }) => {
  const [page, setPage] = useState(0);
  const [didInit, setDidInit] = useState(false);
  const [isPaging, setIsPaging] = useState(false);

  if (!didInit) {
    const mraid = getMRAID();

    if (mraid) {
      const layoutID = mraid.requestInit();

      mraid.addEventListener(
        mraid.EVENTS.ONSCREEN,
        () => setIsPaging(true),
        layoutID,
      );
    } else {
      setIsPaging(true);
    }

    setDidInit(true);
  }

  useEffect(() => {
    if (isPaging) {
      const interval = setInterval(
        () => setPage((p) => 1 - p),
        CURRENT_PAGE_INTERVAL_MS,
      );
      return () => clearInterval(interval);
    } else {
      return () => {};
    }
  }, [isPaging]);

  return <Context.Provider value={page}>{children}</Context.Provider>;
};
