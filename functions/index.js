const { onDocumentUpdated } = require("firebase-functions/v2/firestore");
const admin = require("firebase-admin");

admin.initializeApp();
const db = admin.firestore();

exports.onRideCompletedCreateEarnings = onDocumentUpdated(
  "rides/{rideId}",
  async (event) => {
    const before = event.data.before.data();
    const after = event.data.after.data();
    const rideId = event.params.rideId;

    // =============================
    // RUN ONLY WHEN COMPLETED
    // =============================
    if (before.status === "completed" || after.status !== "completed") {
      return;
    }

    const driverId = after.driverId;
    if (!driverId) return;

    // =============================
    // PREVENT DUPLICATES
    // =============================
    const existing = await db
      .collection("driver_earnings")
      .where("rideId", "==", rideId)
      .limit(1)
      .get();

    if (!existing.empty) {
      console.log("Earnings already exist for ride:", rideId);
      return;
    }

    // =============================
    // READ COMMISSION (DYNAMIC)
    // =============================
    const configDoc = await db
      .collection("app_config")
      .doc("commission")
      .get();

    const commissionPercent =
      configDoc.exists &&
      typeof configDoc.data().driverCommissionPercent === "number"
        ? configDoc.data().driverCommissionPercent
        : 25;

    // =============================
    // CALCULATIONS
    // =============================
    const price = Number(after.price || 0);
    const commission = Number(
      ((price * commissionPercent) / 100).toFixed(2)
    );
    const netAmount = Number((price - commission).toFixed(2));

    const completedAt = after.completedAt
      ? after.completedAt.toDate()
      : new Date();

    const date = completedAt.toISOString().split("T")[0];
    const month = date.substring(0, 7);
    const week = getWeekString(completedAt);

    const batch = db.batch();

    // =============================
    // CREATE DRIVER EARNINGS
    // =============================
    const earningRef = db.collection("driver_earnings").doc();

    batch.set(earningRef, {
      rideId,
      driverId,
      grossAmount: price,
      commission,
      commissionPercent,
      netAmount,
      date,
      week,
      month,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    // =============================
    // UPDATE DRIVER WALLET
    // =============================
    const walletRef = db.collection("driver_wallet").doc(driverId);

    batch.set(
      walletRef,
      {
        totalGross: admin.firestore.FieldValue.increment(price),
        totalCommission: admin.firestore.FieldValue.increment(commission),
        pendingCommission: admin.firestore.FieldValue.increment(commission),
        availableBalance: admin.firestore.FieldValue.increment(netAmount),
        totalTrips: admin.firestore.FieldValue.increment(1),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    // =============================
    // LOCK RIDE FINANCIAL FIELDS
    // =============================
    batch.update(event.data.after.ref, {
      driverGross: price,
      companyCommission: commission,
      commissionPercent,
      driverNet: netAmount,
    });

    await batch.commit();

    console.log(
      `Earnings created for ride ${rideId} (${commissionPercent}%)`
    );
  }
);

// =============================
// HELPER
// =============================
function getWeekString(date) {
  const d = new Date(
    Date.UTC(date.getFullYear(), date.getMonth(), date.getDate())
  );
  const dayNum = d.getUTCDay() || 7;
  d.setUTCDate(d.getUTCDate() + 4 - dayNum);
  const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
  const weekNum = Math.ceil((((d - yearStart) / 86400000) + 1) / 7);
  return `${d.getUTCFullYear()}-W${weekNum
    .toString()
    .padStart(2, "0")}`;
}
