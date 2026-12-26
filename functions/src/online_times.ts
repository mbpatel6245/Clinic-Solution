import {Timestamp, type DocumentData, type Firestore, type Transaction} from "firebase-admin/firestore";
import {overlaps} from "./operational_scheduling.js";

/** Bookings last two hours at most, so an earlier one cannot reach further. */
const LONGEST_VISIT_MS = 2 * 60 * 60_000;
const ONLINE_VISIT_MINUTES = 15;
const norm = (v: unknown) => String(v ?? "").toLowerCase().replace(/[\s_-]/g, "");

/**
 * Whether a time is already full, given the visits around it. With a chosen
 * doctor, that doctor must be free. Requests without a doctor each need one
 * too, so the time is full once every doctor has a visit or such a request.
 * Walk-ins wait their turn and hold no time.
 */
export function timeIsFull(visits: DocumentData[], doctorIds: string[], startMs: number, doctorId = ""): boolean {
  const end = startMs + ONLINE_VISIT_MINUTES * 60_000;
  const busy = new Set<string>();
  let unassigned = 0;
  for (const v of visits) {
    if (["cancelled", "no_show"].includes(v.status) || v.source === "walk_in") continue;
    const from = v.scheduled_at?.toMillis?.();
    if (!Number.isFinite(from) || !overlaps(startMs, end, from, from + Number(v.duration_minutes ?? 15) * 60_000)) continue;
    if (v.practitioner_id) busy.add(String(v.practitioner_id)); else unassigned++;
  }
  if (doctorId && busy.has(doctorId)) return true;
  return busy.size + unassigned >= Math.max(1, doctorIds.length);
}

/** Reads the visits and doctors inside the transaction, before any write. */
export async function onlineTimeTaken(
  tx: Transaction, db: Firestore, clinicId: string, startMs: number, doctorId = "",
): Promise<boolean> {
  const [visits, members] = await Promise.all([
    tx.get(db.collection(`clinics/${clinicId}/appointments`)
      .where("scheduled_at", ">", Timestamp.fromMillis(startMs - LONGEST_VISIT_MS))
      .where("scheduled_at", "<", Timestamp.fromMillis(startMs + ONLINE_VISIT_MINUTES * 60_000))),
    tx.get(db.collection("users").where("clinic_ids", "array-contains", clinicId)),
  ]);
  const doctors = members.docs.filter((u) => {
    const d = u.data();
    const roles: unknown[] = d.clinic_role_lists?.[clinicId] ?? [d.clinic_roles?.[clinicId] ?? d.role];
    return d.status === "approved" && roles.some((r) => ["doctor", "physician"].includes(norm(r)));
  }).map((u) => u.id);
  return timeIsFull(visits.docs.map((d) => d.data()), doctors, startMs, doctorId);
}
