// CSV export for /admin/orders. Pure functions, so they work in the browser and in tests.

// A cell starting with = + - @ (or a tab/CR) can run as a formula when the file is opened in Excel or Sheets.
// Prefixing a quote keeps it plain text.
const FORMULA_START = /^[=+\-@\t\r]/;

/** Quotes a value when it holds a comma, quote or line break, and doubles any quotes inside it. */
export function csvCell(value) {
  let text = value == null ? "" : String(value);
  if (typeof value === "string" && FORMULA_START.test(text)) text = `'${text}`;
  return /[",\r\n]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
}

export const ORDER_CSV_HEADERS = ["Order #", "Customer", "Item", "Type", "Date", "Gateway", "Transaction ID", "Currency", "Amount", "Status", "Access", "Unlocked items"];

/** Rows for the given orders (already filtered and sorted), with a header row. Lines end in CRLF. */
export function ordersToCsv(orders) {
  const rows = orders.map((o) => [
    o.id,
    o.customerEmail,
    o.itemTitle,
    o.itemType,
    Number.isNaN(Date.parse(o.createdAt)) ? o.createdAt : new Date(o.createdAt).toISOString(),
    o.gateway,
    o.transactionId,
    o.currency,
    o.amount,
    o.status,
    o.accessGranted ? "Active" : "Revoked",
    (o.unlockedItems ?? []).map((i) => i.title).join("; "),
  ]);
  return [ORDER_CSV_HEADERS, ...rows].map((r) => r.map(csvCell).join(",")).join("\r\n");
}

/** Downloads the CSV in the browser (UTF-8 with a BOM so Excel shows Bengali titles correctly). */
export function downloadCsv(filename, csv) {
  const url = URL.createObjectURL(new Blob(["\uFEFF", csv], { type: "text/csv;charset=utf-8" }));
  const a = document.createElement("a");
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
