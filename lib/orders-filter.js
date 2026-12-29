// Filtering and sorting shared by the Orders screen (in the browser) and the CSV export (on the server), so both always agree.

const TZ = "Asia/Dhaka"; // a fixed zone keeps server and browser output identical
/** YYYY-MM-DD in the store's time zone, for the From / To filters. */
export const dayKey = (iso) => new Intl.DateTimeFormat("en-CA", { timeZone: TZ }).format(new Date(iso));

const BDT_PER_USD = 120; // only used to order mixed-currency amounts when sorting
const inUsd = (o) => (o.currency === "BDT" ? o.amount / BDT_PER_USD : o.amount);

export const ORDER_TABS = ["all", "pending", "paid", "failed", "refunded"];
export const ORDER_SORTS = ["newest", "oldest", "high", "low"];

/** filters: { tab, q, gateway, from, to, sort }. Returns a new, sorted array. */
export function filterOrders(orders, { tab = "all", q = "", gateway = "", from = "", to = "", sort = "newest" } = {}) {
  const term = q.trim().toLowerCase();
  const list = orders.filter((o) => {
    if (tab !== "all" && o.status !== tab) return false;
    if (gateway && o.gateway !== gateway) return false;
    if (term && ![o.customerEmail, o.id, o.transactionId].some((v) => v?.toLowerCase().includes(term))) return false;
    const day = dayKey(o.createdAt);
    if (from && day < from) return false;
    if (to && day > to) return false;
    return true;
  });
  const by = {
    newest: (a, b) => new Date(b.createdAt) - new Date(a.createdAt),
    oldest: (a, b) => new Date(a.createdAt) - new Date(b.createdAt),
    high: (a, b) => inUsd(b) - inUsd(a),
    low: (a, b) => inUsd(a) - inUsd(b),
  }[sort] ?? ((a, b) => new Date(b.createdAt) - new Date(a.createdAt));
  return list.sort(by);
}
