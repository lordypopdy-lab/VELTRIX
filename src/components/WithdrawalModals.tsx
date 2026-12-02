import { CheckCircle2, X, AlertCircle } from "lucide-react";
import { Button } from "@/components/ui/button";

/* ─── shared overlay ─────────────────────────────────────────────────────── */
function Backdrop({ onClose }: { onClose: () => void }) {
  return (
    <div
      className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm"
      aria-hidden="true"
      onClick={onClose}
    />
  );
}

/* ─── Success Modal ───────────────────────────────────────────────────────── */
interface SuccessProps {
  reference: string;
  onClose: () => void;
}

export function WithdrawalSuccessModal({ reference, onClose }: SuccessProps) {
  return (
    <>
      <Backdrop onClose={onClose} />
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="wd-success-title"
        className="fixed inset-0 z-50 flex items-center justify-center p-4"
      >
        <div className="surface-card relative w-full max-w-md p-8 text-center shadow-2xl">
          {/* close */}
          <button
            onClick={onClose}
            aria-label="Close"
            className="absolute right-4 top-4 rounded-lg p-1.5 text-muted-foreground transition-colors hover:bg-elevated hover:text-foreground"
          >
            <X className="h-4 w-4" />
          </button>

          {/* icon */}
          <span className="mx-auto mb-5 flex h-16 w-16 items-center justify-center rounded-full bg-success/15">
            <CheckCircle2 className="h-8 w-8 text-success" />
          </span>

          <h2 id="wd-success-title" className="text-xl font-extrabold tracking-tight">
            Request submitted
          </h2>
          <p className="mt-2 text-sm text-muted-foreground">
            Your withdrawal request has been received and is now pending review. You'll receive a
            notification as it moves through processing.
          </p>

          {reference ? (
            <div className="mx-auto mt-5 inline-flex items-center gap-2 rounded-xl border border-border bg-elevated px-4 py-2.5">
              <span className="text-xs text-muted-foreground">Reference</span>
              <span className="numeric text-sm font-semibold tracking-wide">{reference}</span>
            </div>
          ) : null}

          <Button onClick={onClose} className="mt-6 h-11 w-full text-sm font-semibold">
            Done
          </Button>
        </div>
      </div>
    </>
  );
}

/* ─── Error / blocked Modal ───────────────────────────────────────────────── */
interface BlockedProps {
  message: string;
  onClose: () => void;
}

export function WithdrawalBlockedModal({ message, onClose }: BlockedProps) {
  return (
    <>
      <Backdrop onClose={onClose} />
      <div
        role="alertdialog"
        aria-modal="true"
        aria-labelledby="wd-blocked-title"
        className="fixed inset-0 z-50 flex items-center justify-center p-4"
      >
        <div className="surface-card relative w-full max-w-md p-8 text-center shadow-2xl">
          {/* close */}
          <button
            onClick={onClose}
            aria-label="Close"
            className="absolute right-4 top-4 rounded-lg p-1.5 text-muted-foreground transition-colors hover:bg-elevated hover:text-foreground"
          >
            <X className="h-4 w-4" />
          </button>

          {/* icon — neutral amber, not red */}
          <span className="mx-auto mb-5 flex h-16 w-16 items-center justify-center rounded-full bg-warning/15">
            <AlertCircle className="h-8 w-8 text-warning" />
          </span>

          <h2 id="wd-blocked-title" className="text-xl font-extrabold tracking-tight">
            Withdrawal unavailable
          </h2>
          <p className="mt-3 text-sm leading-relaxed text-muted-foreground">{message}</p>

          <Button
            variant="outline"
            onClick={onClose}
            className="mt-6 h-11 w-full text-sm font-semibold"
          >
            Understood
          </Button>
        </div>
      </div>
    </>
  );
}
