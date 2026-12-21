import { MonetizationProvider } from "@/context/MonetizationContext";

// Temporary developer route: no nav link, never indexed.
export const metadata = { title: "Monetization demo", robots: { index: false, follow: false } };

export default function DevMonetizationLayout({ children }) {
  return <MonetizationProvider>{children}</MonetizationProvider>;
}
