// Small shared pieces for the Orders manager and its detail drawer.

const TZ = "Asia/Dhaka"; // a fixed zone keeps server and browser output identical (no hydration mismatch)

export const shortDate = (iso) => new Date(iso).toLocaleDateString("en-US", { timeZone: TZ, month: "short", day: "numeric", year: "numeric" });
export const dateTime = (iso) =>
  new Date(iso).toLocaleString("en-US", { timeZone: TZ, month: "short", day: "numeric", year: "numeric", hour: "numeric", minute: "2-digit", timeZoneName: "short" });
/** YYYY-MM-DD in the store's time zone, for the From / To filters. */
export const dayKey = (iso) => new Intl.DateTimeFormat("en-CA", { timeZone: TZ }).format(new Date(iso));

export const STATUS = {
  paid: { text: "Paid", cls: "bg-[#06D6A0]/20 text-[#1f6b55]" },
  pending: { text: "Pending", cls: "bg-[#FFD166]/50 text-[#3D2C2E]" },
  failed: { text: "Failed", cls: "bg-[#FF6B6B]/15 text-[#E05252]" },
  refunded: { text: "Refunded", cls: "bg-[#9CA3AF]/25 text-[#4B5563]" },
};

export function StatusPill({ status }) {
  const s = STATUS[status] ?? STATUS.pending;
  return <span className={`inline-block whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold ${s.cls}`}>{s.text}</span>;
}
