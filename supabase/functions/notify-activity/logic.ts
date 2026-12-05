// Pure helpers for index.ts, kept free of Deno.env and network so they can be unit tested.

export interface ActivityRecord {
  id: string;
  connection_id: string;
  type: string;
  expense_title: string;
  amount: number;
  actor_user_id: string | null;
  date: string;
  expense_id?: string | null;
}

export interface DevicePreferences {
  notify_expense_changes: boolean;
  notify_paid: boolean;
  notify_settled_up: boolean;
  // Migration 0024. Missing (a project without it yet) means on.
  notify_friend_requests?: boolean;
  notify_reminders?: boolean;
  notify_budgets?: boolean;
}

export const STALE_AFTER_MS = 10 * 60 * 1000;

export function timingSafeEqual(a: string, b: string): boolean {
  const ea = new TextEncoder().encode(a);
  const eb = new TextEncoder().encode(b);
  if (ea.length !== eb.length) return false;
  let diff = 0;
  for (let i = 0; i < ea.length; i++) diff |= ea[i] ^ eb[i];
  return diff === 0;
}

// A newly linked friend's whole history is inserted in one go; only notify about fresh changes.
export function isStale(activityDate: string, now: number): boolean {
  return now - new Date(activityDate).getTime() > STALE_AFTER_MS;
}

/** The connection member who didn't perform the action, or null if there's nobody to notify. */
export function recipientFor(
  connection: { user_a: string; user_b: string | null },
  actorUserID: string,
): string | null {
  const recipient = connection.user_a === actorUserID ? connection.user_b : connection.user_a;
  if (!recipient || recipient === actorUserID) return null;
  return recipient;
}

/** Whether a device's switches allow this activity type. Unknown types only follow the master switch. */
export function wantsNotification(device: DevicePreferences, type: string): boolean {
  switch (type) {
    case "created":
    case "updated":
    case "deleted":
      return device.notify_expense_changes;
    case "paid":
      return device.notify_paid;
    case "settledUp":
      return device.notify_settled_up;
    case "budgetCreated":
    case "budgetUpdated":
    case "budgetDeleted":
      return device.notify_budgets ?? true;
    case "reminder":
      return device.notify_reminders ?? true;
    case "friendRequest":
      return device.notify_friend_requests ?? true;
    default:
      return true;
  }
}

// Shared budgets without a limit are logged with amount 0.
function budgetLimit(amount: number | null): string {
  const value = Number(amount);
  return value > 0 ? `$${value.toFixed(2)} limit` : "No limit";
}

export function message(activity: ActivityRecord, friendName: string): { title: string; body: string } {
  const title = `“${activity.expense_title}”`;
  const amount = `$${Number(activity.amount).toFixed(2)}`;
  switch (activity.type) {
    case "created":
      return { title: `${friendName} added an expense`, body: `${title} · ${amount}` };
    case "updated":
      return { title: `${friendName} updated an expense`, body: `${title} · ${amount}` };
    case "deleted":
      return { title: `${friendName} deleted an expense`, body: title };
    case "paid":
      return { title: `${friendName} marked an expense as paid`, body: `${title} · ${amount}` };
    case "settledUp":
      return { title: `${friendName} settled up with you`, body: amount };
    case "budgetCreated":
      return { title: `${friendName} shared a budget with you`, body: `${title} · ${budgetLimit(activity.amount)}` };
    case "budgetUpdated":
      return { title: `${friendName} changed a shared budget`, body: `${title} · ${budgetLimit(activity.amount)}` };
    case "budgetDeleted":
      return { title: `${friendName} deleted a shared budget`, body: title };
    default:
      return { title: `${friendName} changed a shared expense`, body: title };
  }
}

export interface ReminderRecord {
  id: string;
  connection_id: string;
  sender_id: string;
  amount: number;
  summary: string;
  created_at: string;
}

export interface FriendRequestRecord {
  id: string;
  sender_id: string;
  recipient_id: string | null;
  status: string;
  created_at: string;
}

export function reminderMessage(reminder: ReminderRecord, friendName: string): { title: string; body: string } {
  const amount = `$${Number(reminder.amount).toFixed(2)}`;
  const summary = reminder.summary.trim();
  return {
    title: `Reminder from ${friendName}`,
    body: summary ? `You owe ${amount} for ${summary}.` : `You owe ${amount}.`,
  };
}

/** Pushes only for a pending request that already has a recipient account. */
export function shouldNotifyFriendRequest(request: FriendRequestRecord): request is FriendRequestRecord & { recipient_id: string } {
  return request.status === "pending" && !!request.recipient_id && request.recipient_id !== request.sender_id;
}

export function friendRequestMessage(senderEmail: string | null): { title: string; body: string } {
  const who = senderEmail ?? "Someone";
  return {
    title: "New friend request",
    body: `${who} wants to connect and share expenses on DebtsBook.`,
  };
}
