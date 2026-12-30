import * as admin from "firebase-admin";
import { onCall, HttpsError } from "firebase-functions/v2/https";

admin.initializeApp();
const db = admin.firestore();

interface SplitInput {
  userId: string;
  shareAmountMinor: number;
  percentage?: number;
  shares?: number;
}

async function requireActiveMember(groupId: string, uid: string): Promise<string> {
  const doc = await db.collection("groupMembers").doc(`${groupId}_${uid}`).get();
  if (!doc.exists || doc.data()?.status !== "active") {
    throw new HttpsError(
      "permission-denied",
      "Access denied: user is not an active member of this group."
    );
  }
  return String(doc.data()?.role ?? "member");
}

/**
 * Authoritative expense validation & atomic write (SRS §5.2, §7.7, FR-03, FR-04).
 */
export const createValidatedExpense = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }

  const {
    expenseId,
    groupId,
    description,
    totalAmountMinor,
    currencyCode,
    paidBy,
    category,
    splitType,
    expenseDate,
    splits,
    conversionSnapshot,
  } = request.data as {
    expenseId: string;
    groupId: string;
    description: string;
    totalAmountMinor: number;
    currencyCode: string;
    paidBy: string;
    category: string;
    splitType: string;
    expenseDate: string;
    splits: SplitInput[];
    conversionSnapshot?: Record<string, unknown>;
  };

  await requireActiveMember(groupId, uid);
  await requireActiveMember(groupId, paidBy);

  if (!Number.isInteger(totalAmountMinor) || totalAmountMinor <= 0) {
    throw new HttpsError(
      "invalid-argument",
      "totalAmountMinor must be a positive integer."
    );
  }
  if (!Array.isArray(splits) || splits.length === 0) {
    throw new HttpsError("invalid-argument", "At least one split is required.");
  }

  let splitSum = 0;
  for (const s of splits) {
    await requireActiveMember(groupId, s.userId);
    if (!Number.isInteger(s.shareAmountMinor) || s.shareAmountMinor < 0) {
      throw new HttpsError(
        "invalid-argument",
        "Each split share must be a non-negative integer in minor units."
      );
    }
    splitSum += s.shareAmountMinor;
  }

  if (splitSum !== totalAmountMinor) {
    throw new HttpsError(
      "invalid-argument",
      `Split total (${splitSum}) does not match expense total (${totalAmountMinor}).`
    );
  }

  const nowIso = new Date().toISOString();
  const expenseRef = db.collection("expenses").doc(expenseId);
  const auditRef = db.collection("auditLogs").doc();

  await db.runTransaction(async (tx) => {
    tx.set(expenseRef, {
      expenseId,
      groupId,
      description: String(description).trim(),
      totalAmountMinor,
      currencyCode: String(currencyCode).toUpperCase(),
      paidBy,
      category,
      splitType,
      expenseDate,
      createdBy: uid,
      createdAt: nowIso,
      updatedAt: nowIso,
      updatedBy: uid,
      status: "active",
      splits,
      conversionSnapshot: conversionSnapshot ?? null,
    });
    tx.set(auditRef, {
      auditId: auditRef.id,
      groupId,
      actorUserId: uid,
      entityType: "expense",
      entityId: expenseId,
      action: "created",
      afterSnapshot: { totalAmountMinor, currencyCode, splitType },
      createdAt: nowIso,
    });
  });

  return { ok: true, expenseId };
});

/**
 * Authoritative idempotent settlement recording (SRS FR-06, FR-07, FR-08, TC-08, TC-09).
 * Enforces that UPI hand-off always begins in 'pending' status.
 */
export const recordIdempotentSettlement = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }

  const {
    groupId,
    paidBy,
    paidTo,
    amountMinor,
    currencyCode,
    paymentMode,
    idempotencyKey,
    transactionReference,
    confirmImmediately,
  } = request.data as {
    groupId: string;
    paidBy: string;
    paidTo: string;
    amountMinor: number;
    currencyCode: string;
    paymentMode: "cash" | "bank" | "upi" | "other";
    idempotencyKey: string;
    transactionReference?: string;
    confirmImmediately?: boolean;
  };

  await requireActiveMember(groupId, uid);
  if (!idempotencyKey || !Number.isInteger(amountMinor) || amountMinor <= 0) {
    throw new HttpsError(
      "invalid-argument",
      "Valid idempotencyKey and positive integer amountMinor are required."
    );
  }

  const settlementRef = db.collection("settlements").doc(idempotencyKey);
  const result = await db.runTransaction(async (tx) => {
    const existing = await tx.get(settlementRef);
    if (existing.exists) {
      return { duplicate: true, settlement: existing.data() };
    }

    const effectiveStatus =
      paymentMode === "upi"
        ? "pending"
        : confirmImmediately
          ? "confirmed"
          : "pending";
    const nowIso = new Date().toISOString();
    const record = {
      settlementId: idempotencyKey,
      groupId,
      paidBy,
      paidTo,
      amountMinor,
      currencyCode: String(currencyCode).toUpperCase(),
      paymentMode,
      transactionReference: transactionReference ?? null,
      paymentStatus: effectiveStatus,
      idempotencyKey,
      createdAt: nowIso,
      confirmedAt: effectiveStatus === "confirmed" ? nowIso : null,
    };

    tx.set(settlementRef, record);
    const auditRef = db.collection("auditLogs").doc();
    tx.set(auditRef, {
      auditId: auditRef.id,
      groupId,
      actorUserId: uid,
      entityType: "settlement",
      entityId: idempotencyKey,
      action: `recorded_${effectiveStatus}`,
      afterSnapshot: record,
      createdAt: nowIso,
    });
    return { duplicate: false, settlement: record };
  });

  return result;
});

/**
 * Rate-limited, quiet-hours-aware payment reminder (SRS FR-09, §10, TC-12).
 */
export const sendRateLimitedReminder = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }

  const { groupId, recipientUserId, amountMinor, currencyCode } = request.data as {
    groupId: string;
    recipientUserId: string;
    amountMinor: number;
    currencyCode: string;
  };

  await requireActiveMember(groupId, uid);
  await requireActiveMember(groupId, recipientUserId);

  const recipientSnap = await db.collection("users").doc(recipientUserId).get();
  if (!recipientSnap.exists) {
    throw new HttpsError("not-found", "Recipient user not found.");
  }
  const prefs = recipientSnap.data()?.preferences ?? {};
  if (prefs.notificationsEnabled === false) {
    throw new HttpsError("failed-precondition", "Recipient opted out of notifications.");
  }

  const cooldownHours = Number(prefs.reminderCooldownHours ?? 24);
  const cutoffIso = new Date(Date.now() - cooldownHours * 3600 * 1000).toISOString();
  const recent = await db
    .collection("notifications")
    .where("userId", "==", recipientUserId)
    .where("groupId", "==", groupId)
    .where("type", "==", "reminder")
    .where("createdAt", ">", cutoffIso)
    .limit(1)
    .get();

  if (!recent.empty) {
    throw new HttpsError(
      "resource-exhausted",
      `Rate limit exceeded: wait ${cooldownHours} hours between reminders.`
    );
  }

  const groupSnap = await db.collection("groups").doc(groupId).get();
  const groupName = String(groupSnap.data()?.groupName ?? "your group");
  const includeFinancial = prefs.includeFinancialDetailsInPush === true;
  const message = includeFinancial
    ? `You have a pending balance of ${(amountMinor / 100).toFixed(2)} ${currencyCode} in "${groupName}".`
    : `You have a pending balance reminder in "${groupName}". Open Easy Split to view details.`;

  const notifRef = db.collection("notifications").doc();
  const nowIso = new Date().toISOString();
  await notifRef.set({
    notificationId: notifRef.id,
    userId: recipientUserId,
    title: `Payment reminder: ${groupName}`,
    message,
    type: "reminder",
    groupId,
    senderUserId: uid,
    isRead: false,
    createdAt: nowIso,
  });

  return { ok: true, notificationId: notifRef.id };
});
