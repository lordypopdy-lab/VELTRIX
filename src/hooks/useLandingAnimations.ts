/**
 * Landing-page animation hooks.
 *
 * useLiveBalances  — initial count-up from 0 → base values, then periodic
 *                    live nudges with smooth tweening and change-flash signals.
 *
 * formatMoney      — shared $X,XXX.XX formatter.
 *
 * Rules enforced here:
 *  • requestAnimationFrame for all tweens; setTimeout for tick scheduling.
 *  • All timers cleaned up on unmount.
 *  • Tab-hidden pausing via visibilitychange.
 *  • prefers-reduced-motion: static base values, no animation of any kind.
 *  • SSR-safe: useState initialiser returns final base values so server-
 *    rendered HTML always shows real numbers.
 */

import { useCallback, useEffect, useRef, useState } from "react";

// ─────────────────────────────────────────────────────────────────────────────
// CONFIG — tweak these to adjust every aspect of the live card animation.
// ─────────────────────────────────────────────────────────────────────────────
export const LIVE_CONFIG = {
  /** Initial count-up duration from $0 to base values (ms). */
  countUpDuration: 1400,

  /** Delay before the count-up starts (ms). Card enters at 300ms. */
  countUpDelay: 400,

  /** Stagger between Available / Locked / Pending count-up starts (ms). */
  countUpStagger: 60,

  /** Min/max interval between live ticks (ms). Randomised per tick. */
  tickIntervalMin: 3_000,
  tickIntervalMax: 5_000,

  /** Smooth tween duration for each live nudge (ms). */
  tweenDuration: 700,

  /**
   * Maximum absolute change per tick for Available and Pending ($).
   * A random value in [-maxChange, +maxChange] is applied.
   */
  maxChangeLarge: 60,

  /**
   * Maximum absolute change per tick for Locked ($).
   * Kept small so savings feel stable.
   */
  maxChangeLocked: 8,

  /**
   * Probability (0–1) that Locked changes on a given tick.
   * 0.15 = ~15 % chance each tick.
   */
  lockedChangeProbability: 0.15,

  /**
   * Maximum drift from the base value as a fraction (0.03 = 3 %).
   * Values are clamped so they never stray beyond base ± (base * drift).
   */
  maxDriftFraction: 0.03,

  /** Flash animation duration in CSS — keep in sync with @keyframes vl-flash. */
  flashDurationMs: 500,
} as const;

// ─────────────────────────────────────────────────────────────────────────────
// Types
// ─────────────────────────────────────────────────────────────────────────────
export type FlashDirection = "up" | "down" | "none";

export interface LiveBalances {
  /** Formatted strings ready to render, e.g. "$23,970.30" */
  total: string;
  available: string;
  locked: string;
  pending: string;
  /** Flash signals — "up", "down", or "none". Resets to "none" after one cycle. */
  flashTotal: FlashDirection;
  flashAvailable: FlashDirection;
  flashLocked: FlashDirection;
  flashPending: FlashDirection;
}

// ─────────────────────────────────────────────────────────────────────────────
// Helpers
// ─────────────────────────────────────────────────────────────────────────────
export function formatMoney(value: number): string {
  return new Intl.NumberFormat("en-US", {
    style: "currency",
    currency: "USD",
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  }).format(value);
}

/** Ease-out cubic: fast start, smooth stop. */
function easeOutCubic(t: number): number {
  return 1 - Math.pow(1 - t, 3);
}

/** Random float in [min, max]. */
function rand(min: number, max: number): number {
  return min + Math.random() * (max - min);
}

/** Round to 2 decimal places (avoids float drift). */
function r2(n: number): number {
  return Math.round(n * 100) / 100;
}

/**
 * Nudge a value by a random amount within ±maxChange,
 * clamped to [base*(1-drift), base*(1+drift)] and never below zero.
 */
function nudge(
  current: number,
  base: number,
  maxChange: number,
  drift: number,
): number {
  const delta = rand(-maxChange, maxChange);
  const lo = r2(Math.max(0, base * (1 - drift)));
  const hi = r2(base * (1 + drift));
  return r2(Math.min(hi, Math.max(lo, current + delta)));
}

// ─────────────────────────────────────────────────────────────────────────────
// Hook
// ─────────────────────────────────────────────────────────────────────────────
export function useLiveBalances(
  baseAvailable: number,
  baseLocked: number,
  basePending: number,
): LiveBalances {
  const baseTotal = r2(baseAvailable + baseLocked + basePending);

  // ── Numeric state (raw numbers, not formatted) ───────────────────────────
  const [nums, setNums] = useState({
    available: baseAvailable,
    locked: baseLocked,
    pending: basePending,
  });

  // ── Flash state ───────────────────────────────────────────────────────────
  const [flash, setFlash] = useState<{
    available: FlashDirection;
    locked: FlashDirection;
    pending: FlashDirection;
    total: FlashDirection;
  }>({ available: "none", locked: "none", pending: "none", total: "none" });

  // ── Refs for cleanup and pause logic ─────────────────────────────────────
  const rafRef         = useRef<number>(0);
  const tickTimerRef   = useRef<ReturnType<typeof setTimeout>>();
  const flashTimerRef  = useRef<ReturnType<typeof setTimeout>>();
  const isHiddenRef    = useRef(false);
  const hasInitRef     = useRef(false);

  // ── Tween from currentNums → targetNums over tweenDuration ms ────────────
  const tween = useCallback(
    (
      from: typeof nums,
      to: typeof nums,
      duration: number,
      onDone?: () => void,
    ) => {
      cancelAnimationFrame(rafRef.current);
      let start: number | null = null;

      const step = (now: number) => {
        if (start === null) start = now;
        const t = Math.min((now - start) / duration, 1);
        const e = easeOutCubic(t);
        setNums({
          available: r2(from.available + (to.available - from.available) * e),
          locked:    r2(from.locked    + (to.locked    - from.locked)    * e),
          pending:   r2(from.pending   + (to.pending   - from.pending)   * e),
        });
        if (t < 1) {
          rafRef.current = requestAnimationFrame(step);
        } else {
          // Snap to exact targets to eliminate any floating-point residue.
          setNums({ available: to.available, locked: to.locked, pending: to.pending });
          onDone?.();
        }
      };

      rafRef.current = requestAnimationFrame(step);
    },
    [],
  );

  // ── Schedule the next live tick ──────────────────────────────────────────
  const scheduleTick = useCallback(() => {
    const delay = rand(
      LIVE_CONFIG.tickIntervalMin,
      LIVE_CONFIG.tickIntervalMax,
    );

    tickTimerRef.current = setTimeout(() => {
      if (isHiddenRef.current) {
        scheduleTick(); // tab hidden — keep scheduling, skip the update
        return;
      }

      setNums((prev) => {
        const cfg = LIVE_CONFIG;

        const newAvailable = nudge(
          prev.available, baseAvailable, cfg.maxChangeLarge, cfg.maxDriftFraction,
        );
        const newPending = nudge(
          prev.pending, basePending, cfg.maxChangeLarge, cfg.maxDriftFraction,
        );
        const shouldChangeLocked = Math.random() < cfg.lockedChangeProbability;
        const newLocked = shouldChangeLocked
          ? nudge(prev.locked, baseLocked, cfg.maxChangeLocked, cfg.maxDriftFraction)
          : prev.locked;

        const next = {
          available: newAvailable,
          locked: newLocked,
          pending: newPending,
        };

        const newTotal = r2(next.available + next.locked + next.pending);
        const prevTotal = r2(prev.available + prev.locked + prev.pending);

        // Fire flash signals.
        clearTimeout(flashTimerRef.current);
        setFlash({
          available: newAvailable !== prev.available
            ? newAvailable > prev.available ? "up" : "down"
            : "none",
          locked: newLocked !== prev.locked
            ? newLocked > prev.locked ? "up" : "down"
            : "none",
          pending: newPending !== prev.pending
            ? newPending > prev.pending ? "up" : "down"
            : "none",
          total: newTotal !== prevTotal
            ? newTotal > prevTotal ? "up" : "down"
            : "none",
        });
        // Clear flash after animation completes.
        flashTimerRef.current = setTimeout(() => {
          setFlash({ available: "none", locked: "none", pending: "none", total: "none" });
        }, cfg.flashDurationMs + 50);

        // Run the tween from current → next.
        tween(prev, next, cfg.tweenDuration);

        // Return current state unchanged here; tween will drive updates.
        return prev;
      });

      scheduleTick();
    }, delay);
  }, [baseAvailable, baseLocked, basePending, tween]);

  // ── Mount: count-up then start ticking ───────────────────────────────────
  useEffect(() => {
    if (hasInitRef.current) return;
    hasInitRef.current = true;

    // Reduced-motion: show final state immediately, never tick.
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;

    const cfg = LIVE_CONFIG;

    // Staggered count-up: Available starts first, Locked, then Pending.
    // We animate all three independently from 0 → base.
    const startCountUp = (
      key: "available" | "locked" | "pending",
      base: number,
      extraDelay: number,
    ) => {
      const timer = setTimeout(() => {
        let start: number | null = null;
        const duration = cfg.countUpDuration;

        const step = (now: number) => {
          if (start === null) start = now;
          const t = Math.min((now - start) / duration, 1);
          const e = easeOutCubic(t);
          setNums((prev) => ({ ...prev, [key]: r2(e * base) }));
          if (t < 1) {
            requestAnimationFrame(step);
          } else {
            setNums((prev) => ({ ...prev, [key]: base }));
          }
        };

        // Start from 0.
        setNums((prev) => ({ ...prev, [key]: 0 }));
        requestAnimationFrame(step);
      }, cfg.countUpDelay + extraDelay);

      return timer;
    };

    const t1 = startCountUp("available", baseAvailable, 0);
    const t2 = startCountUp("locked",    baseLocked,    cfg.countUpStagger);
    const t3 = startCountUp("pending",   basePending,   cfg.countUpStagger * 2);

    // Start ticking after count-ups finish.
    const startTick = setTimeout(
      scheduleTick,
      cfg.countUpDelay + cfg.countUpDuration + cfg.countUpStagger * 2 + 100,
    );

    // Visibility: pause while hidden.
    const onVisibility = () => {
      isHiddenRef.current = document.visibilityState === "hidden";
    };
    document.addEventListener("visibilitychange", onVisibility);

    return () => {
      clearTimeout(t1);
      clearTimeout(t2);
      clearTimeout(t3);
      clearTimeout(startTick);
      clearTimeout(tickTimerRef.current);
      clearTimeout(flashTimerRef.current);
      cancelAnimationFrame(rafRef.current);
      document.removeEventListener("visibilitychange", onVisibility);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // ── Derived totals ────────────────────────────────────────────────────────
  const total = r2(nums.available + nums.locked + nums.pending);

  return {
    total:          formatMoney(total),
    available:      formatMoney(nums.available),
    locked:         formatMoney(nums.locked),
    pending:        formatMoney(nums.pending),
    flashTotal:     flash.total,
    flashAvailable: flash.available,
    flashLocked:    flash.locked,
    flashPending:   flash.pending,
  };
}
