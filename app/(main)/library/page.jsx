import PlaceholderPage from "@/components/monetization/PlaceholderPage";

// Placeholder until the real library is built.
export const metadata = { title: "My Library", robots: { index: false, follow: false } };

export default function LibraryPage() {
  return (
    <PlaceholderPage titleKey="myLibrary">
      <p>Your unlocked stories will be collected here.</p>
    </PlaceholderPage>
  );
}
