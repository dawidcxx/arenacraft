import { useEffect, useState } from "react";

export type Countdown = {
  days: number;
  hours: number;
  minutes: number;
};

/** Current epoch milliseconds, refreshed every 30 seconds. */
export function useNow(): number {
  const [now, setNow] = useState(() => Date.now());

  useEffect(() => {
    const id = window.setInterval(() => setNow(Date.now()), 30_000);
    return () => window.clearInterval(id);
  }, []);

  return now;
}

export function useCountdown(target: Date): Countdown {
  const now = useNow();
  const remainingMinutes = Math.max(0, Math.floor((target.getTime() - now) / 60_000));

  return {
    days: Math.floor(remainingMinutes / (24 * 60)),
    hours: Math.floor((remainingMinutes % (24 * 60)) / 60),
    minutes: remainingMinutes % 60,
  };
}
