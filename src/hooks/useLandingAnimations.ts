/**
 * Hooks for landing-page animations.
 *
 * Rules:
 * - All effects start on mount and run once (entrance) or loop (float/pulse).
 * - prefers-reduced-motion is handled via CSS (@media), not JS.
 * - No external libraries; just CSS classes + a tiny count-up hook.
 */

import { useEffect, useRef, useState } from "react";

// ─── Count-up hook ────────────────────────────────────────────────────────────
// Animates from 0 to `target` over `duration` ms with an ease-out curve.
// Returns the formatted string "$X,XXX.XX" ready to drop into a <span>.
// The final value is used immediately if JS hasn't run yet (SSR / no-JS).
export function useCountUp(
  target: number,
  duration = 1400,
  delay = 0,
): string {
  const [display, setDisplay] = useState(() => formatMoney(target));
  const hasRun = useRef(false);

  useEffect(() => {
    if (hasRun.current) return;
    hasRun.current = true;

    // Respect reduced-motion: skip the count-up entirely.
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      setDisplay(formatMoney(target));
      return;
    }

    let raf: number;
    let startTime: number | null = null;

    const tick = (now: number) => {
      if (startTime === null) startTime = now;
      const elapsed = now - startTime;
      const progress = Math.min(elapsed / duration, 1);
      // Ease-out cubic: t -> 1 - (1-t)^3
      const eased = 1 - Math.pow(1 - progress, 3);
      setDisplay(formatMoney(eased * target));
      if (progress < 1) {
        raf = requestAnimationFrame(tick);
      } else {
        setDisplay(formatMoney(target)); // ensure exact final value
      }
    };

    const timer = setTimeout(() => {
      setDisplay(formatMoney(0)); // start from $0.00
      raf = requestAnimationFrame(tick);
    }, delay);

    return () => {
      clearTimeout(timer);
      cancelAnimationFrame(raf);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  return display;
}

// ─── Helpers ──────────────────────────────────────────────────────────────────
export function formatMoney(value: number): string {
  return new Intl.NumberFormat("en-US", {
    style: "currency",
    currency: "USD",
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  }).format(value);
}
