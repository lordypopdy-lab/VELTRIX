import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { Bitcoin, Info } from "lucide-react";
import { AppShell } from "@/components/AppShell";
import { DepositDetails } from "@/components/DepositDetails";
import { EmptyState, ErrorState, SkeletonRows } from "@/components/States";
import { useAuth } from "@/hooks/useAuth";
import { DEPOSIT_ASSETS, useDepositMethods, type DepositMethod } from "@/hooks/useDeposits";
import { cn } from "@/lib/utils";

export const Route = createFileRoute("/_authenticated/deposit")({
  head: () => ({
    meta: [
      { title: "Deposit — Vaultline Banking" },
      { name: "description", content: "Fund your Vaultline account with BTC, ETH, TRX or USDT." },
      { property: "og:title", content: "Deposit — Vaultline Banking" },
      { property: "og:description", content: "Fund your account with cryptocurrency." },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary" },
    ],
  }),
  component: DepositPage,
});

function AssetIcon({ asset, className }: { asset: string; className?: string }) {
  if (asset === "btc") return <Bitcoin className={cn("h-5 w-5", className)} />;
  const symbol = DEPOSIT_ASSETS.find((a) => a.value === asset)?.symbol ?? asset;
  return (
    <span
      className={cn(
        "grid h-6 w-6 shrink-0 place-items-center rounded-full bg-primary/15 text-[9px] font-bold text-primary-glow",
        className,
      )}
    >
      {symbol.slice(0, 3)}
    </span>
  );
}

function DepositPage() {
  const { profile } = useAuth();
  const { data: methods, isLoading, isError, refetch } = useDepositMethods(!!profile?.id);
  const [asset, setAsset] = useState<string>("btc");
  const [network, setNetwork] = useState<string | null>(null);

  const forAsset = (a: string): DepositMethod[] => (methods ?? []).filter((m) => m.asset === a);

  // Network follows the asset: pick the remembered one if it still exists, else the first configured.
  const networks = forAsset(asset).map((m) => m.network);
  const selectedNetwork = network && networks.includes(network) ? network : (networks[0] ?? null);
  const method = forAsset(asset).find((m) => m.network === selectedNetwork) ?? null;
  const assetMeta = DEPOSIT_ASSETS.find((a) => a.value === asset)!;

  return (
    <AppShell title="Deposit" subtitle="Fund your account with cryptocurrency.">
      <div className="space-y-5">
        <div className="flex gap-3 rounded-xl border border-border bg-surface/70 p-4">
          <Info className="mt-0.5 h-4 w-4 shrink-0 text-primary-glow" />
          <p className="text-xs leading-relaxed text-muted-foreground">
            Choose a cryptocurrency, send your transfer to the address shown, and our team will credit your balance once
            the payment is verified.
          </p>
        </div>

        <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-4">
          {DEPOSIT_ASSETS.map((a) => {
            const configured = forAsset(a.value).length > 0;
            const active = asset === a.value;
            return (
              <button
                key={a.value}
                onClick={() => {
                  setAsset(a.value);
                  setNetwork(null);
                }}
                className={cn(
                  "flex flex-col items-start gap-2 rounded-2xl border p-4 text-left transition-colors",
                  active
                    ? "border-primary/60 bg-primary/10 shadow-[inset_0_0_0_1px_var(--color-border)]"
                    : "border-border bg-surface/70 hover:bg-elevated",
                )}
              >
                <div className="flex w-full items-center justify-between">
                  <AssetIcon asset={a.value} />
                  <span
                    className={cn(
                      "rounded-full px-2 py-0.5 text-[9px] font-semibold uppercase tracking-wide",
                      configured ? "bg-primary/15 text-primary-glow" : "bg-muted text-muted-foreground",
                    )}
                  >
                    {configured ? "Available" : "Unavailable"}
                  </span>
                </div>
                <div>
                  <p className="text-sm font-semibold leading-tight">{a.label}</p>
                  <p className="text-[11px] text-muted-foreground">{a.symbol}</p>
                </div>
              </button>
            );
          })}
        </div>

        {isError ? (
          <ErrorState onRetry={() => void refetch()} />
        ) : isLoading ? (
          <SkeletonRows rows={3} />
        ) : networks.length === 0 ? (
          <EmptyState
            icon={Bitcoin}
            title={`${assetMeta.label} deposits unavailable`}
            description="This deposit option hasn't been activated yet. Please check back later or contact support."
          />
        ) : (
          <>
            {networks.length > 1 ? (
              <div className="flex flex-wrap gap-2">
                {networks.map((n) => (
                  <button
                    key={n}
                    onClick={() => setNetwork(n)}
                    className={cn(
                      "rounded-full border px-4 py-2 text-xs font-semibold transition-colors",
                      selectedNetwork === n
                        ? "border-primary/60 bg-primary/15 text-foreground"
                        : "border-border bg-surface/70 text-muted-foreground hover:text-foreground",
                    )}
                  >
                    {n}
                  </button>
                ))}
              </div>
            ) : null}

            <section className="surface-card p-5 sm:p-6">
              <h2 className="text-base font-bold">
                Deposit {assetMeta.label} <span className="text-muted-foreground">({assetMeta.symbol})</span>
              </h2>
              <p className="mb-5 text-xs text-muted-foreground">
                {networks.length > 1 ? `${selectedNetwork} network · ` : ""}
                {method?.network} wallet
              </p>
              {method ? (
                <DepositDetails
                  name={assetMeta.label}
                  symbol={assetMeta.symbol}
                  network={method.network}
                  address={method.wallet_address}
                  instructions={method.instructions || undefined}
                />
              ) : null}
            </section>
          </>
        )}
      </div>
    </AppShell>
  );
}
