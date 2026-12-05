import { assertEquals } from "jsr:@std/assert@1";
import { type ActivityRecord, friendRequestMessage, isStale, message, recipientFor, reminderMessage, shouldNotifyFriendRequest, STALE_AFTER_MS, timingSafeEqual, wantsNotification } from "./logic.ts";

const activity = (overrides: Partial<ActivityRecord> = {}): ActivityRecord => ({
  id: "a1",
  connection_id: "c1",
  type: "created",
  expense_title: "Dinner",
  amount: 30,
  actor_user_id: "alice",
  date: "2026-11-03T10:00:00Z",
  ...overrides,
});

Deno.test("webhook secret must match exactly", () => {
  assertEquals(timingSafeEqual("secret", "secret"), true);
  assertEquals(timingSafeEqual("secret", "secreT"), false);
  assertEquals(timingSafeEqual("secret", "secret "), false);
  assertEquals(timingSafeEqual("", "secret"), false);
});

Deno.test("fresh activity is not stale", () => {
  const date = "2026-11-03T10:00:00Z";
  const now = new Date(date).getTime() + STALE_AFTER_MS - 1;
  assertEquals(isStale(date, now), false);
});

Deno.test("history older than the window is stale", () => {
  const date = "2026-11-03T10:00:00Z";
  const now = new Date(date).getTime() + STALE_AFTER_MS + 1;
  assertEquals(isStale(date, now), true);
});

Deno.test("recipient is the member who didn't act", () => {
  assertEquals(recipientFor({ user_a: "alice", user_b: "bob" }, "alice"), "bob");
  assertEquals(recipientFor({ user_a: "alice", user_b: "bob" }, "bob"), "alice");
});

Deno.test("no recipient before the invite is redeemed", () => {
  assertEquals(recipientFor({ user_a: "alice", user_b: null }, "alice"), null);
});

Deno.test("actor never notifies themselves", () => {
  assertEquals(recipientFor({ user_a: "alice", user_b: "alice" }, "alice"), null);
});

Deno.test("messages per activity type", () => {
  assertEquals(message(activity(), "Ana"), {
    title: "Ana added an expense",
    body: "“Dinner” · $30.00",
  });
  assertEquals(message(activity({ type: "updated", amount: 12.5 }), "Ana").title, "Ana updated an expense");
  assertEquals(message(activity({ type: "deleted" }), "Ana"), {
    title: "Ana deleted an expense",
    body: "“Dinner”",
  });
  assertEquals(message(activity({ type: "paid" }), "Ana").title, "Ana marked an expense as paid");
  assertEquals(message(activity({ type: "budgetCreated", expense_title: "Groceries", amount: 600 }), "Ana"), {
    title: "Ana shared a budget with you",
    body: "“Groceries” · $600.00 limit",
  });
  assertEquals(message(activity({ type: "budgetUpdated", expense_title: "Trip", amount: 0 }), "Ana").body, "“Trip” · No limit");
  assertEquals(message(activity({ type: "budgetDeleted", expense_title: "Groceries" }), "Ana").title, "Ana deleted a shared budget");
  assertEquals(message(activity({ type: "settledUp", amount: 56.5 }), "Ana"), {
    title: "Ana settled up with you",
    body: "$56.50",
  });
  assertEquals(message(activity({ type: "unknown" }), "Ana").title, "Ana changed a shared expense");
});

const allOn = { notify_expense_changes: true, notify_paid: true, notify_settled_up: true };

Deno.test("expense changes share one switch", () => {
  const device = { ...allOn, notify_expense_changes: false };
  for (const type of ["created", "updated", "deleted"]) {
    assertEquals(wantsNotification(device, type), false);
  }
  assertEquals(wantsNotification(device, "paid"), true);
  assertEquals(wantsNotification(device, "settledUp"), true);
});

Deno.test("paid and settled up have their own switches", () => {
  assertEquals(wantsNotification({ ...allOn, notify_paid: false }, "paid"), false);
  assertEquals(wantsNotification({ ...allOn, notify_settled_up: false }, "settledUp"), false);
  assertEquals(wantsNotification({ ...allOn, notify_paid: false }, "created"), true);
  assertEquals(wantsNotification({ ...allOn, notify_budgets: false }, "budgetUpdated"), false);
  assertEquals(wantsNotification({ ...allOn, notify_reminders: false }, "reminder"), false);
  assertEquals(wantsNotification({ ...allOn, notify_friend_requests: false }, "friendRequest"), false);
  // A project without migration 0024 doesn't send these columns: they count as on.
  assertEquals(wantsNotification(allOn, "friendRequest"), true);
});

Deno.test("unknown types ignore the per-type switches", () => {
  const allOff = { notify_expense_changes: false, notify_paid: false, notify_settled_up: false };
  assertEquals(wantsNotification(allOff, "somethingNew"), true);
});

Deno.test("reminder message names the amount and what for", () => {
  const reminder = { id: "r1", connection_id: "c1", sender_id: "alice", amount: 94, summary: "Ramen night, Groceries", created_at: "2026-12-04T10:00:00Z" };
  assertEquals(reminderMessage(reminder, "Cristian"), { title: "Reminder from Cristian", body: "You owe $94.00 for Ramen night, Groceries." });
  assertEquals(reminderMessage({ ...reminder, summary: " " }, "Cristian").body, "You owe $94.00.");
});

Deno.test("friend requests only notify a known recipient while pending", () => {
  const request = { id: "f1", sender_id: "alice", recipient_id: "bob", status: "pending", created_at: "2026-12-04T10:00:00Z" };
  assertEquals(shouldNotifyFriendRequest(request), true);
  assertEquals(shouldNotifyFriendRequest({ ...request, recipient_id: null }), false);
  assertEquals(shouldNotifyFriendRequest({ ...request, status: "cancelled" }), false);
  assertEquals(shouldNotifyFriendRequest({ ...request, recipient_id: "alice" }), false);
  assertEquals(friendRequestMessage("alice@example.com").body, "alice@example.com wants to connect and share expenses on DebtsBook.");
});
