# Urji Supabase integration notes

The current screens are interactive demos. Messages, notifications, broadcasts, profile edits, and call previews do not yet persist to a Supabase project. No Supabase project URL or keys were supplied, so nothing has been connected to a live service.

## Database groundwork

`migrations/202612190001_messaging.sql` creates the first messaging schema:

- private conversations and membership
- contextual messages referencing documents, tasks, applications, scholarships, or invoices
- private message attachment metadata and a private Storage bucket
- audio/video call sessions and short-lived WebRTC signaling records
- pinned messages and per-recipient delivered/read receipts
- row-level-security policies that limit access to conversation members
- Realtime publication for messages and call signaling

Apply it with the Supabase CLI after linking the correct project. Review the policies against the final Urji `profiles`/role model before production. Create conversations and add members only from trusted server code or tightly controlled RPCs; do not let a client add itself to arbitrary student conversations.

## Configure the application

1. Copy `.env.example` to `.env.local`.
2. Set `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_ANON_KEY` from the project’s public client settings.
3. Add Supabase Auth, verify email flows, and map each auth user to a role in a server-managed profile table.
4. Replace demo data in `MessagesView` with queries scoped by the signed-in user and conversation memberships.
5. Upload audio/file attachments to the private `urji-message-attachments` bucket using paths `conversation_id/user_id/random_filename`; keep signed URLs short-lived.
6. Use Supabase Realtime or private Realtime Broadcast for message delivery and WebRTC offer/answer/ICE signaling. Configure TURN servers for reliable calls on restrictive networks.
7. Store and deliver app notifications from database records; use an Edge Function/approved WhatsApp Business provider for consented external broadcasts.

## Device storage and message privacy

The demo chat does not write conversation content to `localStorage` or IndexedDB. Text and pin state are currently React in-memory demo state; refreshing clears them. Voice recordings and attachment previews use temporary browser memory/object URLs and are not persisted by this demo. In the Supabase integration, messages should be stored in the private Supabase database and media in the private Storage bucket, with signed URLs and RLS; the app should not cache them in a service worker or local database. A browser necessarily handles content transiently while rendering, recording, or uploading, and users can still take screenshots or save files they are allowed to download.

Supabase HTTPS and storage encryption do not by themselves provide WhatsApp-style end-to-end encryption. If Urji requires only participants—not even project admins—to read message contents, add client-side end-to-end encryption with a reviewed cryptographic library, per-user device keys, key rotation, and a recovery plan before launch. The current demo is not end-to-end encrypted.

## Security checklist

- The browser may use only the anon/public key. A service-role key must remain server-side.
- Enable and test RLS for every user-owned table and Storage object.
- Verify guardian consent and access rules; guardians should not get document-edit rights by default.
- Add rate limits, file MIME/size scanning, signed download URLs, retention rules, and abuse reporting before launch.
- Voice/video call buttons currently request local browser media only. They do not connect remote participants until authenticated Supabase signaling and WebRTC peer negotiation are implemented.
