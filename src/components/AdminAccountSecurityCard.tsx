import { useState } from "react";
import { useNavigate } from "@tanstack/react-router";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useServerFn } from "@tanstack/react-start";
import { KeyRound, Loader2, Mail, Trash2 } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/db";
import { adminChangeEmail, adminDeleteUser, adminSetPassword } from "@/lib/adminUsers.functions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription,
  AlertDialogFooter, AlertDialogHeader, AlertDialogTitle,
} from "@/components/ui/alert-dialog";

export function AdminAccountSecurityCard({ userId, email, name }: { userId: string; email: string; name: string }) {
  const qc = useQueryClient();
  const navigate = useNavigate();
  const changeEmail = useServerFn(adminChangeEmail);
  const setPassword = useServerFn(adminSetPassword);
  const deleteUser = useServerFn(adminDeleteUser);
  const [newEmail, setNewEmail] = useState("");
  const [pw, setPw] = useState("");
  const [pw2, setPw2] = useState("");
  const [confirmOpen, setConfirmOpen] = useState(false);
  const [typed, setTyped] = useState("");

  const emailM = useMutation({
    mutationFn: () => changeEmail({ data: { userId, email: newEmail } }),
    onSuccess: () => {
      toast.success("Email address updated");
      setNewEmail("");
      void qc.invalidateQueries({ queryKey: ["admin-user", userId] });
      void qc.invalidateQueries({ queryKey: ["admin-users"] });
    },
    onError: (e) => toast.error(friendlyError(e)),
  });
  const pwM = useMutation({
    mutationFn: () => setPassword({ data: { userId, password: pw } }),
    onSuccess: () => { toast.success("Password has been reset"); setPw(""); setPw2(""); },
    onError: (e) => toast.error(friendlyError(e)),
  });
  const delM = useMutation({
    mutationFn: () => deleteUser({ data: { userId } }),
    onSuccess: async () => {
      toast.success(`${email} was permanently deleted`);
      setConfirmOpen(false);
      qc.removeQueries({ queryKey: ["admin-user", userId] });
      await Promise.all(["admin-users", "admin-overview", "admin-withdrawals", "admin-activity", "admin-kyc", "admin-investments", "support"].map((k) => qc.invalidateQueries({ queryKey: [k] })));
      void navigate({ to: "/admin/users" });
    },
    onError: (e) => toast.error(friendlyError(e)),
  });

  const emailValid = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(newEmail.trim());
  const pwError = pw && pw.length < 8 ? "At least 8 characters" : pw2 && pw !== pw2 ? "Passwords do not match" : "";

  return (
    <section className="surface-card p-6">
      <h2 className="font-semibold">Sign-in & account security</h2>
      <p className="mt-1 text-sm text-muted-foreground">Passwords are never visible. All changes are recorded in the audit log.</p>

      <div className="mt-5 space-y-2">
        <Label className="flex items-center gap-2"><Mail className="h-4 w-4" /> Change email</Label>
        <div className="flex flex-col gap-2 sm:flex-row">
          <Input type="email" value={newEmail} onChange={(e) => setNewEmail(e.target.value)} placeholder={email} className="h-11 bg-background/60" />
          <Button className="h-11 shrink-0" disabled={!emailValid || emailM.isPending || newEmail.trim().toLowerCase() === email.toLowerCase()} onClick={() => emailM.mutate()}>
            {emailM.isPending ? <Loader2 className="h-4 w-4 animate-spin" /> : "Update email"}
          </Button>
        </div>
      </div>

      <div className="mt-5 space-y-2">
        <Label className="flex items-center gap-2"><KeyRound className="h-4 w-4" /> Set new password</Label>
        <div className="grid gap-2 sm:grid-cols-2">
          <Input type="password" autoComplete="new-password" value={pw} onChange={(e) => setPw(e.target.value)} placeholder="New password" className="h-11 bg-background/60" />
          <Input type="password" autoComplete="new-password" value={pw2} onChange={(e) => setPw2(e.target.value)} placeholder="Confirm password" className="h-11 bg-background/60" />
        </div>
        {pwError && <p className="text-xs text-destructive">{pwError}</p>}
        <Button className="h-11" disabled={!pw || pw !== pw2 || pw.length < 8 || pwM.isPending} onClick={() => pwM.mutate()}>
          {pwM.isPending ? <Loader2 className="h-4 w-4 animate-spin" /> : "Reset password"}
        </Button>
      </div>

      <div className="mt-6 rounded-lg border border-destructive/40 p-4">
        <h3 className="font-semibold text-destructive">Danger zone</h3>
        <p className="mt-1 text-sm text-muted-foreground">Permanently delete this account and all of its balances, transactions, withdrawals, investments, KYC files, notifications and support messages. This cannot be undone.</p>
        <Button variant="destructive" className="mt-3 h-11" onClick={() => { setTyped(""); setConfirmOpen(true); }}>
          <Trash2 className="h-4 w-4" /> Delete account permanently
        </Button>
      </div>

      <AlertDialog open={confirmOpen} onOpenChange={(o) => !delM.isPending && setConfirmOpen(o)}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>Delete {name}?</AlertDialogTitle>
            <AlertDialogDescription>
              This permanently removes <strong>{email}</strong> and all their data. Type the email address to confirm.
            </AlertDialogDescription>
          </AlertDialogHeader>
          <Input value={typed} onChange={(e) => setTyped(e.target.value)} placeholder={email} className="h-11 bg-background/60" />
          <AlertDialogFooter>
            <AlertDialogCancel disabled={delM.isPending}>Cancel</AlertDialogCancel>
            <AlertDialogAction
              className="bg-destructive text-destructive-foreground hover:bg-destructive/90"
              disabled={typed.trim().toLowerCase() !== email.toLowerCase() || delM.isPending}
              onClick={(e) => { e.preventDefault(); delM.mutate(); }}
            >
              {delM.isPending ? <Loader2 className="h-4 w-4 animate-spin" /> : "Delete permanently"}
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </section>
  );
}
