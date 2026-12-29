import { LanguageProvider } from "@/context/LanguageContext";
import UnlockModalHost from "@/components/monetization/UnlockModal";
import { MonetizationProvider } from "@/context/MonetizationContext";
import { getMonetizationData } from "@/lib/bundles";

export const dynamic = "force-dynamic";

// The reader sits outside (main), so it needs its own copies of the shared providers.
export default async function ReaderLayout({ children }) {
  const { access, bundles } = await getMonetizationData();
  return (
    <LanguageProvider>
      <MonetizationProvider bundles={bundles} access={access}>
        {children}
        <UnlockModalHost />
      </MonetizationProvider>
    </LanguageProvider>
  );
}
