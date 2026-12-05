// Sends APNs pushes: to the other member of a connection when an activity or a reminder is
// inserted, and to the recipient of a new friend request.
//
// Triggered by Database Webhooks on INSERT into public.activities, public.reminders and
// public.friend_requests, which must send
// the header `x-webhook-secret: <WEBHOOK_SECRET>`. Deploy with --no-verify-jwt since
// the webhook secret, not a user JWT, authenticates the call.
//
// Secrets (supabase secrets set ...), never committed:
//   APNS_KEY       contents of the AuthKey_XXXXXXXXXX.p8 file
//   APNS_KEY_ID    the key's 10-character ID
//   APNS_TEAM_ID   Apple Developer Team ID
//   WEBHOOK_SECRET random string shared with the webhook
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.

import { createClient } from "jsr:@supabase/supabase-js@2";
import {
  type ActivityRecord,
  type DevicePreferences,
  type FriendRequestRecord,
  friendRequestMessage,
  isStale,
  message,
  recipientFor,
  type ReminderRecord,
  reminderMessage,
  shouldNotifyFriendRequest,
  timingSafeEqual,
  wantsNotification,
} from "./logic.ts";

const BUNDLE_ID = "Cristian.DebtsBook";
const APNS_HOSTS: Record<string, string> = {
  sandbox: "https://api.sandbox.push.apple.com",
  production: "https://api.push.apple.com",
};

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

function base64url(data: ArrayBuffer | Uint8Array | string): string {
  const bytes = typeof data === "string"
    ? new TextEncoder().encode(data)
    : new Uint8Array(data);
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

// APNs rejects provider tokens refreshed more than once per 20 minutes, so a warm
// instance reuses its token for 50 minutes (APNs accepts them for up to an hour).
let cachedJWT: { token: string; issuedAt: number } | null = null;

async function apnsJWT(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedJWT && now - cachedJWT.issuedAt < 50 * 60) return cachedJWT.token;

  const pem = Deno.env.get("APNS_KEY")!
    .replace(/-----(BEGIN|END) PRIVATE KEY-----/g, "")
    .replace(/\s/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );

  const header = base64url(JSON.stringify({ alg: "ES256", kid: Deno.env.get("APNS_KEY_ID") }));
  const claims = base64url(JSON.stringify({ iss: Deno.env.get("APNS_TEAM_ID"), iat: now }));
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(`${header}.${claims}`),
  );
  const token = `${header}.${claims}.${base64url(signature)}`;
  cachedJWT = { token, issuedAt: now };
  return token;
}

type Device = DevicePreferences & { token: string; env: string };

async function devicesFor(userID: string): Promise<Device[]> {
  const { data } = await supabase
    .from("device_tokens")
    // All columns, so this keeps working on a project without migration 0024 yet.
    .select("*")
    .eq("user_id", userID);
  return (data ?? []) as Device[];
}

/** The name `owner` gave the friend who is `linkedUserID`, if any. */
async function friendName(owner: string, linkedUserID: string): Promise<string> {
  const { data } = await supabase
    .from("friends")
    .select("name")
    .eq("owner_id", owner)
    .eq("linked_user_id", linkedUserID)
    .limit(1)
    .maybeSingle();
  return data?.name ?? "A friend";
}

async function send(devices: Device[], alert: { title: string; body: string }, data: Record<string, unknown>, threadID: string, collapseID: string) {
  if (!devices.length) return;
  const apnsPayload = JSON.stringify({
    aps: { alert, sound: "default", "thread-id": threadID },
    // Read by the app to open the right screen when the notification is tapped.
    ...data,
  });
  const jwt = await apnsJWT();
  await Promise.all(devices.map(async ({ token, env }) => {
    const res = await fetch(`${APNS_HOSTS[env]}/3/device/${token}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${jwt}`,
        "apns-topic": BUNDLE_ID,
        "apns-push-type": "alert",
        "apns-priority": "10",
        "apns-collapse-id": collapseID,
      },
      body: apnsPayload,
    });
    if (res.status === 410 || res.status === 400) {
      const reason = (await res.json().catch(() => ({})))?.reason;
      if (res.status === 410 || reason === "BadDeviceToken") {
        await supabase.from("device_tokens").delete().eq("token", token);
      }
    } else {
      await res.body?.cancel();
    }
  }));
}

async function connectionRecipient(connectionID: string, actor: string): Promise<string | null> {
  const { data: connection } = await supabase
    .from("connections")
    .select("user_a, user_b")
    .eq("id", connectionID)
    .single();
  if (!connection) return null;
  return recipientFor(connection, actor);
}

async function handleActivity(activity: ActivityRecord): Promise<string> {
  if (!activity?.actor_user_id) return "No actor";
  if (isStale(activity.date, Date.now())) return "Stale";
  const recipient = await connectionRecipient(activity.connection_id, activity.actor_user_id);
  if (!recipient) return "No recipient";
  const devices = (await devicesFor(recipient)).filter((device) => wantsNotification(device, activity.type));
  if (!devices.length) return "No devices";
  const alert = message(activity, await friendName(recipient, activity.actor_user_id));
  await send(devices, alert, {
    type: activity.type,
    expense_id: activity.expense_id ?? null,
    connection_id: activity.connection_id,
  }, activity.connection_id, activity.id);
  return "OK";
}

async function handleReminder(reminder: ReminderRecord): Promise<string> {
  if (isStale(reminder.created_at, Date.now())) return "Stale";
  const recipient = await connectionRecipient(reminder.connection_id, reminder.sender_id);
  if (!recipient) return "No recipient";
  const devices = (await devicesFor(recipient)).filter((device) => wantsNotification(device, "reminder"));
  if (!devices.length) return "No devices";
  const alert = reminderMessage(reminder, await friendName(recipient, reminder.sender_id));
  await send(devices, alert, { type: "reminder", connection_id: reminder.connection_id }, reminder.connection_id, reminder.id);
  return "OK";
}

async function handleFriendRequest(request: FriendRequestRecord): Promise<string> {
  if (!shouldNotifyFriendRequest(request)) return "Nothing to send";
  if (isStale(request.created_at, Date.now())) return "Stale";
  const devices = (await devicesFor(request.recipient_id)).filter((device) => wantsNotification(device, "friendRequest"));
  if (!devices.length) return "No devices";
  // Senders are only ever shown by their @username, never an email.
  const { data: profile } = await supabase.from("profiles").select("username").eq("id", request.sender_id).maybeSingle();
  const senderLabel = profile?.username ? `@${profile.username}` : null;
  await send(devices, friendRequestMessage(senderLabel), { type: "friendRequest" }, "friend-requests", request.id);
  return "OK";
}

Deno.serve(async (req) => {
  const secret = Deno.env.get("WEBHOOK_SECRET");
  if (!secret || !timingSafeEqual(req.headers.get("x-webhook-secret") ?? "", secret)) {
    return new Response("Unauthorized", { status: 401 });
  }

  const payload = await req.json();
  if (payload?.type !== "INSERT") {
    return new Response("Ignored", { status: 200 });
  }
  let result = "Ignored";
  switch (payload?.table) {
    case "activities":
      result = await handleActivity(payload.record as ActivityRecord);
      break;
    case "reminders":
      result = await handleReminder(payload.record as ReminderRecord);
      break;
    case "friend_requests":
      result = await handleFriendRequest(payload.record as FriendRequestRecord);
      break;
  }
  return new Response(result, { status: 200 });
});
