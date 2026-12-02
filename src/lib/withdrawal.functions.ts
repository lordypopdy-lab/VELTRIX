import { createServerFn } from "@tanstack/react-start";
import { z } from "zod";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";

// Marker text injected into the Postgres exception message so the client can
// distinguish an error-mode block from a genuine validation failure.
export const WITHDRAWAL_BLOCKED_PREFIX = "WITHDRAWAL_BLOCKED:";

type Ctx = { supabase: any; userId: string };

/**
 * Submits a withdrawal request via the `request_withdrawal` RPC.
 *
 * Returns `{ ok: true, reference }` on success, or throws.
 * If error-mode is active, the RPC raises an exception whose message is
 * prefixed with WITHDRAWAL_BLOCKED_PREFIX so the caller can show the
 * admin-customised message in a modal rather than a generic error.
 */
export const submitWithdrawal = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((d) =>
    z
      .object({
        amount: z.number().positive().max(10_000_000),
        bank_name: z.string().trim().min(2).max(80),
        account_name: z.string().trim().min(2).max(80),
        account_number: z
          .string()
          .trim()
          .min(4)
          .max(34)
          .regex(/^[A-Za-z0-9 -]+$/),
        note: z.string().trim().max(240).optional(),
      })
      .parse(d),
  )
  .handler(async ({ data, context }) => {
    const { supabase } = context as Ctx;

    const { data: row, error } = await supabase.rpc("request_withdrawal", {
      _amount: data.amount,
      _bank_name: data.bank_name,
      _account_name: data.account_name,
      _account_number: data.account_number,
      _note: data.note ?? null,
    });

    if (error) {
      // Surface the raw message so the client can inspect the prefix.
      throw new Error(error.message);
    }

    return { ok: true as const, reference: (row as any)?.reference as string };
  });

/**
 * Reads the withdrawal error-mode settings.
 * Any authenticated user may call this — the data is public by design
 * (users need to know the error message before they hit submit).
 */
export const getWithdrawalSettings = createServerFn({ method: "GET" })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const { supabase } = context as Ctx;
    const { data, error } = await supabase.rpc("get_withdrawal_settings");
    if (error) throw new Error(error.message);
    return data as { error_mode: boolean; error_message: string };
  });

/**
 * Admin-only: saves withdrawal error-mode settings.
 */
export const adminSaveWithdrawalSettings = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((d) =>
    z
      .object({
        error_mode: z.boolean(),
        error_message: z.string().trim().max(500),
      })
      .parse(d),
  )
  .handler(async ({ data, context }) => {
    const { supabase, userId } = context as Ctx;

    // Verify admin on the server before touching the RPC.
    const { data: isAdmin } = await supabase.rpc("has_role", {
      _user_id: userId,
      _role: "admin",
    });
    if (!isAdmin) throw new Error("Only administrators can change withdrawal settings.");

    const { data: result, error } = await supabase.rpc("admin_save_withdrawal_settings", {
      _error_mode: data.error_mode,
      _error_message: data.error_message,
    });
    if (error) throw new Error(error.message);
    return result as { error_mode: boolean; error_message: string };
  });
