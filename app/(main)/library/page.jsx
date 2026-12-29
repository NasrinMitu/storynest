import LibraryView from "@/components/monetization/LibraryView";
import { getLibrary } from "@/lib/bundles";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "My Library", robots: { index: false, follow: false } };

export default async function LibraryPage() {
  let user = null;
  let supabase = null;
  if (isSupabaseConfigured) {
    supabase = await createClient();
    user = (await supabase.auth.getUser()).data.user;
  }
  const { signedIn, bundles, books } = await getLibrary(supabase, user);
  return <LibraryView signedIn={signedIn} bundles={bundles} books={books} />;
}
