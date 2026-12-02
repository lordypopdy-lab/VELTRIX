<!-- LOVABLE:BEGIN -->
> [!IMPORTANT]
> This project is connected to [Lovable](https://lovable.dev). Avoid rewriting
> published git history — force pushing, or rebasing/amending/squashing commits
> that are already pushed — as it rewrites history on Lovable's side and the
> user will likely lose their project history.
>
> Commits you push to the connected branch sync back to Lovable and show up in
> the editor, so keep the branch in a working state.
<!-- LOVABLE:END -->
- Admin auth-account operations (email change, password reset, permanent user deletion) live in src/lib/adminUsers.functions.ts as server functions using the service-role client after a server-side admin check — they need the Auth Admin API, which the database can't reach.
- Deposit methods (public.deposit_methods) are written only through SECURITY DEFINER RPCs (admin_upsert_deposit_method / admin_delete_deposit_method); customers read active rows via RLS, and QR codes are always generated client-side from the wallet address — never stored or hardcoded.
- Portable Supabase access uses local adapters in src/lib/supabase, mapped from generated integration import paths by TypeScript; the service-role adapter is server-only so the app can use an independently owned project without editing generated Cloud files.
