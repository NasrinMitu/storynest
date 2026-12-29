export const dynamic = "force-dynamic";

import Header from "@/components/Header";
import Footer from "@/components/Footer";
import { FavoritesProvider } from "@/context/FavoritesContext";
import { LanguageProvider } from "@/context/LanguageContext";
import UnlockModalHost from "@/components/monetization/UnlockModal";
import { MonetizationProvider } from "@/context/MonetizationContext";
import { isAdminUser } from "@/lib/admin";
import { getMonetizationData } from "@/lib/bundles";

export default async function MainLayout({ children }) {
  const { user, access, bundles } = await getMonetizationData();

  return (
    <LanguageProvider>
      <MonetizationProvider bundles={bundles} access={access}>
        <FavoritesProvider>
          <div className="flex min-h-screen flex-col">
            <Header signedIn={Boolean(user)} isAdmin={isAdminUser(user)} />
            <main className="flex-1">{children}</main>
            <Footer />
          </div>
        </FavoritesProvider>
        <UnlockModalHost />
      </MonetizationProvider>
    </LanguageProvider>
  );
}
