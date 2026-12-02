import { createServerFn } from "@tanstack/react-start";
import { z } from "zod";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";

type Ctx = { supabase: any; userId: string };

async function assertActiveAdmin({ supabase, userId }: Ctx) {
  const { data: isAdmin } = await supabase.rpc("has_role", { _user_id: userId, _role: "admin" });
  if (!isAdmin) throw new Error("Only administrators can perform this action.");
  const { data: me } = await supabase.from("profiles").select("status").eq("id", userId).maybeSingle();
  if (me?.status && me.status !== "active") throw new Error("Your administrator account is not active.");
}

async function audit(ctx: Ctx, action: string, target: string, reason: string | null) {
  await ctx.supabase.rpc("admin_log_event", { _action: action, _target: target, _reason: reason });
}

export const adminChangeEmail = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((d) => z.object({ userId: z.string().uuid(), email: z.string().trim().toLowerCase().email().max(255) }).parse(d))
  .handler(async ({ data, context }) => {
    await assertActiveAdmin(context as Ctx);
    const { supabaseAdmin } = await import("@/integrations/supabase/client.server");
    const { data: taken } = await supabaseAdmin.from("profiles").select("id").eq("email", data.email).neq("id", data.userId).maybeSingle();
    if (taken) throw new Error("That email address is already in use.");
    const { error } = await supabaseAdmin.auth.admin.updateUserById(data.userId, { email: data.email, email_confirm: true });
    if (error) throw new Error(/already/i.test(error.message) ? "That email address is already in use." : error.message);
    const { error: pErr } = await supabaseAdmin.from("profiles").update({ email: data.email }).eq("id", data.userId);
    if (pErr) throw new Error("Email changed for sign-in, but the profile could not be updated.");
    await audit(context as Ctx, "change_email", data.userId, `Email changed to ${data.email}`);
    return { ok: true };
  });

export const adminSetPassword = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((d) => z.object({ userId: z.string().uuid(), password: z.string().min(8).max(72) }).parse(d))
  .handler(async ({ data, context }) => {
    await assertActiveAdmin(context as Ctx);
    const { supabaseAdmin } = await import("@/integrations/supabase/client.server");
    const { error } = await supabaseAdmin.auth.admin.updateUserById(data.userId, { password: data.password });
    if (error) throw new Error(error.message);
    await audit(context as Ctx, "reset_password", data.userId, "Password reset by administrator");
    return { ok: true };
  });

export const adminDeleteUser = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((d) => z.object({ userId: z.string().uuid() }).parse(d))
  .handler(async ({ data, context }) => {
    const ctx = context as Ctx;
    await assertActiveAdmin(ctx);
    // Server-side authorization + last-admin / self-delete guards.
    const { data: info, error: cErr } = await ctx.supabase.rpc("admin_check_user_deletion", { _target: data.userId });
    if (cErr) throw new Error(cErr.message);
    const { supabaseAdmin } = await import("@/integrations/supabase/client.server");

    // Deleting the auth user cascades (single DB transaction) to profiles, accounts,
    // transactions, withdrawals, restrictions, fund locks, investments, KYC, notifications, roles.
    const { error } = await supabaseAdmin.auth.admin.deleteUser(data.userId);
    if (error) throw new Error(`Deletion failed, nothing was removed: ${error.message}`);

    // Records without a direct link to the auth user.
    await supabaseAdmin.from("support_conversations").delete().eq("user_id", data.userId);
    await supabaseAdmin.from("admin_activity").delete().eq("target_user_id", data.userId);

    // Private storage files.
    const kyc = (info?.kyc_paths ?? []).filter(Boolean) as string[];
    if (kyc.length) await supabaseAdmin.storage.from("kyc").remove(kyc);
    const { data: kycFolder } = await supabaseAdmin.storage.from("kyc").list(data.userId);
    if (kycFolder?.length) await supabaseAdmin.storage.from("kyc").remove(kycFolder.map((f) => `${data.userId}/${f.name}`));
    const { data: avFolder } = await supabaseAdmin.storage.from("avatars").list(data.userId);
    if (avFolder?.length) await supabaseAdmin.storage.from("avatars").remove(avFolder.map((f) => `${data.userId}/${f.name}`));
    if (info?.avatar_path && !String(info.avatar_path).startsWith("http")) await supabaseAdmin.storage.from("avatars").remove([info.avatar_path]);

    await audit(ctx, "delete_user", data.userId, `Permanently deleted ${info?.email ?? ""}`);
    return { ok: true };
  });
