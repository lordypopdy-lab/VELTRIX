import { useMemo, useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useQueryClient } from "@tanstack/react-query";
import { Loader2, Plus, Trash2, Wallet } from "lucide-react";
import { toast } from "sonner";
import { AdminShell } from "@/components/AdminShell";
import { DepositDetails } from "@/components/DepositDetails";
import { EmptyState, ErrorState, SkeletonRows } from "@/components/States";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { useAuth } from "@/hooks/useAuth";
import {
  DEPOSIT_ASSETS,
  depositAsset,
  useAdminDepositMethods,
  useDeleteDepositMethod,
  useSaveDepositMethod,
  validateDepositAddress,
  type DepositMethod,
} from "@/hooks/useDeposits";
import { formatDateTime } from "@/lib/format";
import { cn } from "@/lib/utils";

export const Route = createFileRoute("/admin/deposits")({
  ssr: false,
  head: () => ({
    meta: [
      { title: "Deposit management — Vaultline Console" },
      { name: "description", content: "Configure cryptocurrency deposit addresses and networks." },
      { property: "og:title", content: "Deposit management — Vaultline Console" },
      { property: "og:description", content: "Manage customer deposit options." },
      { name: "robots", content: "noindex" },
    ],
  }),
  component: AdminDepositsPage,
});

interface FormState {
  id: string | null;
  asset: string;
  network: string;
  wallet_address: string;
  instructions: string;
  active: boolean;
  reason: string;
}

const emptyForm: FormState = {
  id: null,
  asset: "btc",
  network: "Bitcoin",
  wallet_address: "",
  instructions: "",
  active: true,
  reason: "",
};

function MethodRow({
  row,
  onEdit,
  save,
  remove,
  pending,
}: {
  row: DepositMethod;
  onEdit: () => void;
  save: ReturnType<typeof useSaveDepositMethod>;
  remove: ReturnType<typeof useDeleteDepositMethod>;
  pending: boolean;
}) {
  const meta = depositAsset(row.asset);
  return (
    <article className="rounded-2xl border border-border bg-surface/70 p-4">
      <div className="grid gap-3 sm:grid-cols-[auto_minmax(0,1fr)_auto] sm:items-center">
        <div className="flex items-center gap-3">
          <span className="grid h-10 w-10 shrink-0 place-items-center rounded-xl bg-primary/15 text-[10px] font-bold text-primary-glow">
            {meta?.symbol ?? row.asset}
          </span>
          <div className="min-w-0">
            <p className="text-sm font-semibold">
              {meta?.label ?? row.asset} · {row.network}
            </p>
            <p className="truncate font-mono text-[11px] text-muted-foreground">{row.wallet_address || "No address set"}</p>
            <p className="text-[10px] text-muted-foreground">Updated {formatDateTime(row.updated_at)}</p>
          </div>
        </div>
        <div className="sm:justify-self-center">
          <span
            className={cn(
              "rounded-full px-2.5 py-1 text-[10px] font-semibold uppercase tracking-wide",
              row.active ? "bg-primary/15 text-primary-glow" : "bg-muted text-muted-foreground",
            )}
          >
            {row.active ? "Active" : "Deactivated"}
          </span>
        </div>
        <div className="flex items-center gap-2 sm:justify-self-end">
          <Switch
            checked={row.active}
            disabled={pending}
            onCheckedChange={(active) =>
              save.mutate({
                id: row.id,
                asset: row.asset,
                network: row.network,
                wallet_address: row.wallet_address,
                instructions: row.instructions,
                active,
                reason: active ? "Activated from deposit management" : "Deactivated from deposit management",
              })
            }
            aria-label={row.active ? "Deactivate" : "Activate"}
          />
          <Button variant="outline" size="sm" className="h-9" onClick={onEdit}>
            Edit
          </Button>
          <Button
            variant="destructive"
            size="sm"
            className="h-9"
            disabled={remove.isPending}
            onClick={() => {
              if (window.confirm(`Delete the ${meta?.label ?? row.asset} ${row.network} deposit method? This cannot be undone.`)) {
                remove.mutate({ id: row.id, reason: "Deleted from deposit management" });
              }
            }}
          >
            <Trash2 className="h-4 w-4" />
          </Button>
        </div>
      </div>
    </article>
  );
}

function AdminDepositsPage() {
  const { isAdmin } = useAuth();
  const { data, isLoading, isError, refetch } = useAdminDepositMethods(isAdmin);
  const save = useSaveDepositMethod();
  const remove = useDeleteDepositMethod();
  const [form, setForm] = useState<FormState>(emptyForm);
  const [showForm, setShowForm] = useState(false);

  const error = useMemo(
    () => validateDepositAddress(form.asset, form.network, form.wallet_address),
    [form.asset, form.network, form.wallet_address],
  );

  const setAsset = (asset: string) => {
    const meta = depositAsset(asset);
    setForm((f) => ({ ...f, asset, network: meta?.networks[0] ?? "" }));
  };

  const submit = () => {
    if (error) {
      toast.error(error);
      return;
    }
    save.mutate(
      {
        id: form.id,
        asset: form.asset,
        network: form.network,
        wallet_address: form.wallet_address,
        instructions: form.instructions,
        active: form.active,
        reason: form.reason || (form.id ? "Updated from deposit management" : "Created from deposit management"),
      },
      {
        onSuccess: () => {
          toast.success(form.id ? "Deposit method updated" : "Deposit method created");
          setForm(emptyForm);
          setShowForm(false);
        },
      },
    );
  };

  const previewMeta = depositAsset(form.asset);
  const address = form.wallet_address.trim();

  return (
    <AdminShell
      title="Deposit management"
      subtitle="Configure the wallet addresses customers see on the Deposit page."
      actions={
        <Button
          onClick={() => {
            setForm(emptyForm);
            setShowForm((s) => !s);
          }}
          className="h-10"
        >
          <Plus className="mr-2 h-4 w-4" /> Add method
        </Button>
      }
    >
      <div className="space-y-5">
        {showForm ? (
          <section className="surface-card p-5 sm:p-6">
            <h2 className="text-base font-bold">{form.id ? "Edit deposit method" : "Add deposit method"}</h2>
            <div className="mt-4 grid gap-4 sm:grid-cols-2">
              <div className="space-y-1.5">
                <Label className="text-xs text-muted-foreground">Cryptocurrency</Label>
                <Select value={form.asset} onValueChange={setAsset}>
                  <SelectTrigger className="h-11 bg-background/60">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    {DEPOSIT_ASSETS.map((a) => (
                      <SelectItem key={a.value} value={a.value}>
                        {a.label} ({a.symbol})
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </div>
              <div className="space-y-1.5">
                <Label className="text-xs text-muted-foreground">Network</Label>
                <Select value={form.network} onValueChange={(network) => setForm((f) => ({ ...f, network }))}>
                  <SelectTrigger className="h-11 bg-background/60">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    {(depositAsset(form.asset)?.networks ?? []).map((n) => (
                      <SelectItem key={n} value={n}>
                        {n}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </div>
              <div className="space-y-1.5 sm:col-span-2">
                <Label className="text-xs text-muted-foreground">Wallet address</Label>
                <Input
                  value={form.wallet_address}
                  onChange={(e) => setForm((f) => ({ ...f, wallet_address: e.target.value }))}
                  placeholder={`Paste the ${form.network} deposit address`}
                  className="h-11 bg-background/60 font-mono text-xs"
                />
                {error ? <p className="text-xs text-destructive">{error}</p> : null}
              </div>
              <div className="space-y-1.5 sm:col-span-2">
                <Label className="text-xs text-muted-foreground">Deposit instructions / notes (optional)</Label>
                <Textarea
                  value={form.instructions}
                  onChange={(e) => setForm((f) => ({ ...f, instructions: e.target.value }))}
                  placeholder="Shown to customers under the address, e.g. minimum deposit, confirmation time…"
                  className="min-h-20 bg-background/60"
                />
              </div>
              <div className="flex items-center gap-3 sm:col-span-2">
                <Switch
                  checked={form.active}
                  onCheckedChange={(active) => setForm((f) => ({ ...f, active }))}
                  id="deposit-active"
                />
                <Label htmlFor="deposit-active" className="text-sm">
                  Active — visible to customers
                </Label>
              </div>
              <div className="space-y-1.5 sm:col-span-2">
                <Label className="text-xs text-muted-foreground">Audit note (optional)</Label>
                <Input
                  value={form.reason}
                  onChange={(e) => setForm((f) => ({ ...f, reason: e.target.value }))}
                  placeholder="Reason for this change"
                  className="h-11 bg-background/60"
                />
              </div>
            </div>
            <div className="mt-4 flex flex-wrap gap-2">
              <Button onClick={submit} disabled={save.isPending} className="h-10">
                {save.isPending ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : null}
                {form.id ? "Save changes" : "Add method"}
              </Button>
              <Button
                variant="outline"
                className="h-10"
                onClick={() => {
                  setForm(emptyForm);
                  setShowForm(false);
                }}
              >
                Cancel
              </Button>
            </div>
            {address && !error ? (
              <div className="mt-6 border-t border-border pt-5">
                <p className="mb-3 text-[10px] font-semibold uppercase tracking-[0.16em] text-muted-foreground">
                  Customer preview
                </p>
                <DepositDetails
                  name={previewMeta?.label ?? form.asset}
                  symbol={previewMeta?.symbol ?? form.asset}
                  network={form.network}
                  address={address}
                  instructions={form.instructions || undefined}
                />
              </div>
            ) : null}
          </section>
        ) : null}

        <div className="surface-card p-5 sm:p-6">
          {isLoading ? (
            <SkeletonRows rows={4} />
          ) : isError ? (
            <ErrorState onRetry={() => void refetch()} />
          ) : (data ?? []).length === 0 ? (
            <EmptyState
              icon={Wallet}
              title="No deposit methods"
              description="Add a wallet address so customers can fund their accounts."
            />
          ) : (
            <div className="space-y-2.5">
              {(data ?? []).map((row) => (
                <MethodRow
                  key={row.id}
                  row={row}
                  pending={save.isPending}
                  save={save}
                  remove={remove}
                  onEdit={() => {
                    setForm({
                      id: row.id,
                      asset: row.asset,
                      network: row.network,
                      wallet_address: row.wallet_address,
                      instructions: row.instructions,
                      active: row.active,
                      reason: "",
                    });
                    setShowForm(true);
                  }}
                />
              ))}
            </div>
          )}
        </div>
      </div>
    </AdminShell>
  );
}
