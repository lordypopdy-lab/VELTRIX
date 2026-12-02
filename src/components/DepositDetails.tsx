import { useState } from "react";
import { QRCodeSVG } from "qrcode.react";
import { Copy, TriangleAlert } from "lucide-react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";

/**
 * Shared wallet-address display: QR + copy + instructions + network warning.
 * Used by the customer Deposit page and the admin preview so both look identical.
 */
export function DepositDetails({
  name,
  symbol,
  network,
  address,
  instructions,
}: {
  name: string;
  symbol: string;
  network: string;
  address: string;
  instructions?: string | undefined;
}) {
  const [copied, setCopied] = useState(false);

  const copy = async () => {
    try {
      if (navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(address);
      } else {
        const ta = document.createElement("textarea");
        ta.value = address;
        ta.style.position = "fixed";
        ta.style.opacity = "0";
        document.body.appendChild(ta);
        ta.select();
        document.execCommand("copy");
        document.body.removeChild(ta);
      }
      setCopied(true);
      toast.success("Wallet address copied");
      window.setTimeout(() => setCopied(false), 2000);
    } catch {
      toast.error("Couldn't copy automatically — please copy the address manually.");
    }
  };

  return (
    <div className="space-y-5">
      <div className="flex flex-col items-center gap-4 sm:flex-row sm:items-start">
        <div className="shrink-0 rounded-2xl border border-border bg-white p-3">
          <QRCodeSVG value={address} size={148} marginSize={2} />
        </div>
        <div className="min-w-0 flex-1 space-y-3">
          <div>
            <p className="text-[10px] font-semibold uppercase tracking-[0.16em] text-muted-foreground">
              {symbol} · {network} network
            </p>
            <p className="mt-1 text-xs text-muted-foreground">Scan the QR code or copy the address below.</p>
          </div>
          <div className="rounded-xl border border-border bg-background/60 p-3">
            <p className="break-all font-mono text-xs leading-relaxed text-foreground sm:text-[13px]">{address}</p>
          </div>
          <Button onClick={() => void copy()} className="h-10 w-full sm:w-auto">
            <Copy className="mr-2 h-4 w-4" />
            {copied ? "Copied" : "Copy address"}
          </Button>
        </div>
      </div>

      <div className="flex gap-3 rounded-xl border border-destructive/40 bg-destructive/10 p-4">
        <TriangleAlert className="mt-0.5 h-4 w-4 shrink-0 text-destructive" />
        <p className="text-xs leading-relaxed text-foreground">
          Only send <span className="font-semibold">{symbol}</span> to this address over the{" "}
          <span className="font-semibold">{network}</span> network. Sending assets on any other network or any other
          currency may result in a permanent loss of funds.
        </p>
      </div>

      {instructions ? (
        <div className="rounded-xl border border-border bg-background/60 p-4">
          <p className={cn("text-[10px] font-semibold uppercase tracking-[0.16em] text-muted-foreground")}>
            Deposit instructions
          </p>
          <p className="mt-2 whitespace-pre-wrap text-sm leading-relaxed text-foreground">{instructions}</p>
        </div>
      ) : null}

      <p className="text-center text-[11px] text-muted-foreground">
        Deposits are credited after the transfer is confirmed and verified by our team. Your {name} deposit will appear
        in your transactions once processed.
      </p>
    </div>
  );
}
