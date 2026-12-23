import { LanguageProvider } from "@/context/LanguageContext";
import UnlockModalHost from "@/components/monetization/UnlockModal";
import { MonetizationProvider } from "@/context/MonetizationContext";

// The reader sits outside (main), so it needs its own copies of the shared providers.
export default function ReaderLayout({ children }) {
  return (
    <LanguageProvider>
      <MonetizationProvider>
        {children}
        <UnlockModalHost />
      </MonetizationProvider>
    </LanguageProvider>
  );
}
