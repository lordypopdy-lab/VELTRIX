import { createFileRoute, Link } from "@tanstack/react-router";
import { ArrowRight, Lock, ShieldCheck, Wallet } from "lucide-react";
import { Logo } from "@/components/Logo";
import { Button } from "@/components/ui/button";
import {
  useLiveBalances,
  type FlashDirection,
} from "@/hooks/useLandingAnimations";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "Vaultline — Modern Digital Banking Platform" },
      {
        name: "description",
        content:
          "Vaultline is a premium digital banking experience with real-time balances, secure withdrawal requests, time-locked savings and full administrative controls.",
      },
      {
        property: "og:title",
        content: "Vaultline — Modern Digital Banking Platform",
      },
      {
        property: "og:description",
        content:
          "Vaultline is a premium digital banking experience with real-time balances, secure withdrawal requests, time-locked savings and full administrative controls.",
      },
      { property: "og:type", content: "website" },
      { property: "og:url", content: "https://veltrix-x.vercel.app" },
      { property: "og:site_name", content: "Vaultline" },
      {
        property: "og:image",
        content: "https://veltrix-x.vercel.app/og-image.png",
      },
      { property: "og:image:width", content: "1200" },
      { property: "og:image:height", content: "630" },
      {
        property: "og:image:alt",
        content: "Vaultline — Modern Digital Banking Platform",
      },
      { property: "og:image:type", content: "image/png" },
      { name: "twitter:card", content: "summary_large_image" },
      {
        name: "twitter:title",
        content: "Vaultline — Modern Digital Banking Platform",
      },
      {
        name: "twitter:description",
        content:
          "Vaultline is a premium digital banking experience with real-time balances, secure withdrawal requests, time-locked savings and full administrative controls.",
      },
      {
        name: "twitter:image",
        content: "https://veltrix-x.vercel.app/og-image.png",
      },
      {
        name: "twitter:image:alt",
        content: "Vaultline — Modern Digital Banking Platform",
      },
    ],
  }),
  component: Landing,
});

const features = [
  {
    icon: Wallet,
    title: "Clear balance intelligence",
    body: "Total, available, locked and pending balances always reconcile — no misleading numbers.",
  },
  {
    icon: Lock,
    title: "Time-locked funds",
    body: "Move part of your available balance into a locked pot until a date you choose.",
  },
  {
    icon: ShieldCheck,
    title: "Bank-grade controls",
    body: "Every balance movement is written to an immutable ledger with a full audit trail.",
  },
];

// ─── Balance card base amounts ────────────────────────────────────────────────
// These are the SSR values and the base values the live animation drifts around.
// Total is derived from the other three (never hardcoded separately).
const BASE_AVAILABLE = 18_491.03;
const BASE_LOCKED = 4_235.25;
const BASE_PENDING = 1_244.02;

// Entrance animation delay ladder (ms).
const CARD_ENTER_DELAY = 300;

// ─── Flash helper — adds/removes the vl-flash class to trigger the keyframe ──
// We key the span with a counter so React sees a new element and replays it.
function FlashSpan({
  value,
  dir,
  className,
}: {
  value: string;
  dir: FlashDirection;
  className?: string;
}) {
  return (
    <span
      key={dir === "none" ? "idle" : value}
      className={[className, dir !== "none" ? "vl-flash" : ""]
        .filter(Boolean)
        .join(" ")}
    >
      {value}
    </span>
  );
}

// ─── Animated balance card ───────────────────────────────────────────────────
function BalanceCard() {
  const {
    total,
    available,
    locked,
    pending,
    flashTotal,
    flashAvailable,
    flashLocked,
    flashPending,
  } = useLiveBalances(BASE_AVAILABLE, BASE_LOCKED, BASE_PENDING);

  return (
    /*
     * Outer div: entrance animation (vl-card-enter).
     * Inner div: continuous float (vl-float).
     * Keeping them on separate elements avoids compositing two simultaneous
     * transforms on the same layer.
     */
    <div
      className="vl-card-enter"
      style={{ "--vl-delay": `${CARD_ENTER_DELAY}ms` } as React.CSSProperties}
    >
      <div className="vl-float">
        {/* ── Balance card ── */}
        <div className="balance-gradient rounded-3xl border border-white/10 p-7 shadow-[var(--shadow-float)]">
          <p className="text-xs font-medium uppercase tracking-[0.16em] text-primary-foreground/70">
            Total balance
          </p>
          {/*
           * tabular-nums keeps column width stable while numbers change.
           * SSR renders the real base value; JS animates from there.
           */}
          <p className="numeric mt-2 text-4xl font-extrabold text-primary-foreground sm:text-5xl">
            <FlashSpan value={total} dir={flashTotal} />
          </p>

          {/* ── Three pills — staggered fade-in ── */}
          <div className="mt-7 grid grid-cols-3 gap-3">
            {(
              [
                ["Available", available, flashAvailable, 0],
                ["Locked", locked, flashLocked, 120],
                ["Pending", pending, flashPending, 240],
              ] as [string, string, FlashDirection, number][]
            ).map(([label, value, dir, extraDelay]) => (
              <div
                key={label}
                className="vl-rise rounded-2xl bg-black/20 p-3"
                style={
                  {
                    "--vl-delay": `${CARD_ENTER_DELAY + 500 + extraDelay}ms`,
                  } as React.CSSProperties
                }
              >
                <p className="text-[10px] uppercase tracking-wider text-primary-foreground/60">
                  {label}
                </p>
                <p className="numeric mt-1 text-sm font-bold text-primary-foreground">
                  <FlashSpan value={value} dir={dir} />
                </p>
              </div>
            ))}
          </div>
        </div>

        {/* ── Transaction list ── */}
        <div className="surface-card mt-4 space-y-3 p-5">
          {(
            [
              ["Salary credit", "+ $4,500.00", 0],
              ["Withdrawal request", "− $1,244.02", 100],
              ["Funds locked", "− $2,000.00", 200],
            ] as [string, string, number][]
          ).map(([label, value, extraDelay]) => (
            <div
              key={label}
              className="vl-rise flex items-center justify-between text-sm"
              style={
                {
                  "--vl-delay": `${CARD_ENTER_DELAY + 700 + extraDelay}ms`,
                } as React.CSSProperties
              }
            >
              <span className="text-muted-foreground">{label}</span>
              <span className="numeric font-semibold">{value}</span>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}

// ─── Main landing page ───────────────────────────────────────────────────────
function Landing() {
  return (
    <div className="min-h-screen bg-background">
      <header className="mx-auto flex max-w-6xl items-center justify-between px-5 py-6">
        <Logo />
        <div className="flex items-center gap-2">
          <Button asChild variant="ghost" className="hidden sm:inline-flex">
            <Link to="/login">Sign in</Link>
          </Button>
          <Button asChild>
            <Link to="/signup">Open account</Link>
          </Button>
        </div>
      </header>

      <main className="mx-auto max-w-6xl px-5 pb-24">
        <section className="grid items-center gap-12 py-12 lg:grid-cols-[1.05fr_0.95fr] lg:py-20">
          {/* ── Left column: hero text ── */}
          <div>
            {/* Badge — first element in, delay 0 */}
            <span
              className="vl-rise inline-flex items-center gap-2 rounded-full border border-border bg-surface px-3 py-1.5 text-xs font-medium text-muted-foreground"
              style={{ "--vl-delay": "0ms" } as React.CSSProperties}
            >
              <span className="h-1.5 w-1.5 rounded-full bg-success" />A
              financial platform — where your funds are managed securely.
            </span>

            {/* Headline — two visual lines, staggered 100ms apart */}
            <h1 className="mt-6 text-4xl font-extrabold leading-[1.05] sm:text-5xl lg:text-6xl">
              {/* Line 1 */}
              <span
                className="vl-rise block"
                style={{ "--vl-delay": "100ms" } as React.CSSProperties}
              >
                Banking that shows you{" "}
              </span>
              {/* Line 2 — contains "exactly" with its existing gradient + glow pulse */}
              <span
                className="vl-rise block"
                style={{ "--vl-delay": "200ms" } as React.CSSProperties}
              >
                <span className="text-gradient vl-glow-pulse">exactly</span>{" "}
                where your money stands.
              </span>
            </h1>

            {/* Body copy */}
            <p
              className="vl-rise mt-5 max-w-xl text-base leading-relaxed text-muted-foreground"
              style={{ "--vl-delay": "320ms" } as React.CSSProperties}
            >
              Vaultline gives every account a transparent ledger, controlled
              withdrawal requests and time-locked savings — backed by a real
              database and real authentication.
            </p>

            {/* CTA buttons */}
            <div
              className="vl-rise mt-8 flex flex-col gap-3 sm:flex-row"
              style={{ "--vl-delay": "440ms" } as React.CSSProperties}
            >
              <Button asChild size="lg" className="h-12 px-6">
                <Link to="/signup">
                  Create your account <ArrowRight className="ml-1 h-4 w-4" />
                </Link>
              </Button>
              <Button asChild size="lg" variant="outline" className="h-12 px-6">
                <Link to="/login">I already have an account</Link>
              </Button>
            </div>
          </div>

          {/* ── Right column: animated balance card ── */}
          <div className="relative">
            <BalanceCard />
          </div>
        </section>

        <section className="grid gap-4 sm:grid-cols-3">
          {features.map((f) => (
            <div key={f.title} className="surface-card p-6">
              <span className="grid h-11 w-11 place-items-center rounded-xl border border-border bg-elevated">
                <f.icon className="h-5 w-5 text-primary-glow" />
              </span>
              <h2 className="mt-4 text-base font-bold">{f.title}</h2>
              <p className="mt-2 text-sm leading-relaxed text-muted-foreground">
                {f.body}
              </p>
            </div>
          ))}
        </section>
      </main>

      <footer className="border-t border-border py-8 text-center text-xs text-muted-foreground">
        Vaultline is a modern investment platform designed to provide
        individuals with simple, secure, and accessible tools for managing and
        growing their investments. Our platform brings investment opportunities,
        portfolio management, and financial insights together in one seamless
        digital experience. Built with security, transparency, and reliability
        in mind, Vaultline is designed to help investors make informed decisions
        and manage their financial goals with confidence.
      </footer>
    </div>
  );
}
