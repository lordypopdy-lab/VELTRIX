import { useState } from "react";
import { createFileRoute } from "@tanstack/react-router";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Loader2, ShieldAlert } from "lucide-react";
import { toast } from "sonner";
import { AdminShell } from "@/components/AdminShell";
import { LoadingBlock, ErrorState } from "@/components/States";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { useAuth } from "@/hooks/useAuth";
import { friendlyError } from "@/lib/db";
import {
  getWithdrawalSettings,
  adminSaveWithdrawalSettings,
} from "@/lib/withdrawal.functions";

export const Route = createFileRoute("/admin/withdrawal-settings")({
  ssr: false,
  head: () => ({
    meta: [
      { title: "Withdrawal settings — Vaultline Console" },
      { name: "description", content: "Control the withdrawal error-mode and customise the message shown to users." },
      { property: "og:title", content: "Withdrawal settings — Vaultline Console" },
      { name: "robots", content: "noindex" },
    ],
  }),
  component: WithdrawalSettingsPage,
});

function WithdrawalSettingsPage() {
  const { isAdmin } = useAuth();
  const queryClient = useQueryClient();

  const { data, isLoading, isError, refetch } = useQuery({
    queryKey: ["withdrawal-settings"],
    enabled: isAdmin,
    queryFn: () => getWithdrawalSettings(),
  });

  const [errorMode, setErrorMode] = useState<boolean | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  // Initialise local state from server data once loaded.
  const mode = errorMode ?? data?.error_mode ?? false;
  const message =
    errorMessage ??
    data?.error_message ??
    "Withdrawals are temporarily unavailable. Please try again later or contact support.";

  const save = useMutation({
    mutationFn: () =>
      adminSaveWithdrawalSettings({ data: { error_mode: mode, error_message: message } }),
    onSuccess: () => {
      toast.success("Withdrawal settings saved");
      void queryClient.invalidateQueries({ queryKey: ["withdrawal-settings"] });
      // Reset local overrides so the UI reflects the saved state.
      setErrorMode(null);
      setErrorMessage(null);
    },
    onError: (e) => toast.error(friendlyError(e, "Could not save settings.")),
  });

  return (
    <AdminShell
      title="Withdrawal settings"
      subtitle="Control whether withdrawals are accepted and customise the message shown when they are not."
    >
      {isLoading ? (
        <LoadingBlock label="Loading settings" />
      ) : isError ? (
        <ErrorState onRetry={() => void refetch()} />
      ) : (
        <div className="surface-card max-w-xl p-6 sm:p-8">
          {/* Error-mode toggle */}
          <div className="flex items-start justify-between gap-6">
            <div className="min-w-0">
              <div className="flex items-center gap-2">
                <ShieldAlert className="h-4 w-4 shrink-0 text-warning" />
                <p className="text-sm font-semibold">Error mode</p>
              </div>
              <p className="mt-1 text-xs text-muted-foreground">
                When enabled, all withdrawal attempts are blocked server-side and the message
                below is shown to users. No request is created, no funds are moved.
              </p>
            </div>
            {/* Toggle */}
            <button
              type="button"
              role="switch"
              aria-checked={mode}
              onClick={() => setErrorMode(!mode)}
              className={[
                "relative mt-0.5 h-6 w-11 shrink-0 rounded-full border-2 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-primary",
                mode
                  ? "border-warning/60 bg-warning/30"
                  : "border-border bg-elevated",
              ].join(" ")}
            >
              <span
                className={[
                  "block h-4 w-4 rounded-full transition-transform",
                  mode
                    ? "translate-x-5 bg-warning"
                    : "translate-x-0.5 bg-muted-foreground",
                ].join(" ")}
              />
              <span className="sr-only">{mode ? "Disable error mode" : "Enable error mode"}</span>
            </button>
          </div>

          {/* Status pill */}
          <div className="mt-4">
            <span
              className={[
                "inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-xs font-semibold",
                mode
                  ? "bg-warning/15 text-warning"
                  : "bg-success/15 text-success",
              ].join(" ")}
            >
              <span
                className={[
                  "h-1.5 w-1.5 rounded-full",
                  mode ? "bg-warning" : "bg-success",
                ].join(" ")}
              />
              {mode ? "Withdrawals are BLOCKED" : "Withdrawals are OPEN"}
            </span>
          </div>

          {/* Error message editor */}
          <div className="mt-6 space-y-2">
            <Label htmlFor="error-msg">
              Message shown to users when error mode is on
            </Label>
            <Textarea
              id="error-msg"
              rows={4}
              value={message}
              onChange={(e) => setErrorMessage(e.target.value)}
              placeholder="Describe why withdrawals are unavailable…"
              className="resize-none bg-background/60"
              maxLength={500}
            />
            <p className="text-right text-xs text-muted-foreground">
              {message.length} / 500
            </p>
          </div>

          <Button
            onClick={() => save.mutate()}
            disabled={save.isPending}
            className="mt-6 h-11 w-full text-sm font-semibold sm:w-auto sm:min-w-[160px]"
          >
            {save.isPending ? <Loader2 className="h-4 w-4 animate-spin" /> : "Save settings"}
          </Button>
        </div>
      )}
    </AdminShell>
  );
}
