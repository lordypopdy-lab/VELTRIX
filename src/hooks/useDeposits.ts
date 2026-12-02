import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { toast } from "sonner";
import { db, friendlyError } from "@/lib/db";

export interface DepositMethod {
  id: string;
  asset: string;
  network: string;
  wallet_address: string;
  instructions: string;
  active: boolean;
  created_at: string;
  updated_at: string;
}

export const DEPOSIT_ASSETS = [
  { value: "btc", label: "Bitcoin", symbol: "BTC", networks: ["Bitcoin"] },
  { value: "eth", label: "Ethereum", symbol: "ETH", networks: ["ERC20"] },
  { value: "trx", label: "TRON", symbol: "TRX", networks: ["TRC20"] },
  { value: "usdt", label: "Tether", symbol: "USDT", networks: ["TRC20", "ERC20", "BEP20"] },
] as const;

export type DepositAsset = (typeof DEPOSIT_ASSETS)[number]["value"];

export function depositAsset(value: string) {
  return DEPOSIT_ASSETS.find((a) => a.value === value);
}

/** Basic client-side address format check; the database re-validates on save. */
export function validateDepositAddress(asset: string, network: string, address: string): string | null {
  const a = address.trim();
  if (!a) return "Wallet address is required.";
  if (asset === "btc") {
    return /^(bc1[a-z0-9]{11,71}|[13][a-km-zA-HJ-NP-Z1-9]{25,34})$/.test(a)
      ? null
      : "That doesn't look like a valid Bitcoin address.";
  }
  if (asset === "trx" || network === "TRC20") {
    return /^T[1-9A-HJ-NP-Za-km-z]{33}$/.test(a) ? null : "That doesn't look like a valid TRON (TRC20) address.";
  }
  return /^0x[a-fA-F0-9]{40}$/.test(a) ? null : "That doesn't look like a valid ERC20/BEP20 address.";
}

/** Active deposit methods shown to signed-in customers. */
export function useDepositMethods(enabled: boolean) {
  return useQuery({
    queryKey: ["deposit-methods"],
    enabled,
    refetchInterval: 30000,
    queryFn: async (): Promise<DepositMethod[]> => {
      const { data, error } = await db.from("deposit_methods").select("*").eq("active", true);
      if (error) throw error;
      return (data ?? []) as DepositMethod[];
    },
  });
}

/** Every deposit method, including deactivated ones — admin console only. */
export function useAdminDepositMethods(enabled: boolean) {
  return useQuery({
    queryKey: ["admin-deposit-methods"],
    enabled,
    refetchInterval: 30000,
    queryFn: async (): Promise<DepositMethod[]> => {
      const { data, error } = await db.from("deposit_methods").select("*").order("created_at", { ascending: true });
      if (error) throw error;
      return (data ?? []) as DepositMethod[];
    },
  });
}

export function useSaveDepositMethod() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: async (input: {
      id: string | null;
      asset: string;
      network: string;
      wallet_address: string;
      instructions: string;
      active: boolean;
      reason?: string;
    }) => {
      const { error } = await db.rpc("admin_upsert_deposit_method", {
        _id: input.id,
        _asset: input.asset,
        _network: input.network,
        _wallet_address: input.wallet_address.trim(),
        _instructions: input.instructions,
        _active: input.active,
        _reason: input.reason || null,
      });
      if (error) throw error;
    },
    onSuccess: async () => {
      await qc.invalidateQueries({ queryKey: ["admin-deposit-methods"] });
      void qc.invalidateQueries({ queryKey: ["deposit-methods"] });
      void qc.invalidateQueries({ queryKey: ["admin-activity"] });
    },
    onError: (e) => toast.error(friendlyError(e, "We couldn't save this deposit method.")),
  });
}

export function useDeleteDepositMethod() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: async (input: { id: string; reason?: string }) => {
      const { error } = await db.rpc("admin_delete_deposit_method", { _id: input.id, _reason: input.reason || null });
      if (error) throw error;
    },
    onSuccess: async () => {
      await qc.invalidateQueries({ queryKey: ["admin-deposit-methods"] });
      void qc.invalidateQueries({ queryKey: ["deposit-methods"] });
      void qc.invalidateQueries({ queryKey: ["admin-activity"] });
    },
    onError: (e) => toast.error(friendlyError(e, "We couldn't delete this deposit method.")),
  });
}
