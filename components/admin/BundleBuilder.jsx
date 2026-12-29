import BundleForm from "./BundleForm";

/** Create (no `initial`) or edit (`initial` = the bundle row loaded on the server). */
export default function BundleBuilder({ initial = null, books }) {
  return <BundleForm key={initial?.id ?? "new"} initial={initial} books={books} />;
}
