import { notFound } from "next/navigation";
import Reader from "@/components/Reader";
import { getReaderBook, getReaderTitle } from "@/lib/reader-data";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export async function generateMetadata({ params }) {
  const { id } = await params;
  return {
    title: `Reading ${(await getReaderTitle(id)) ?? "a story"}`,
    robots: { index: false, follow: true },
  };
}

export default async function ReadPage({ params }) {
  const { id } = await params;
  const result = await getReaderBook(id);
  if (!result) notFound();

  // Signed-out readers get a "Sign In to Restore Purchase" link on the paywall.
  let signedIn = false;
  if (isSupabaseConfigured) {
    const supabase = await createClient();
    signedIn = Boolean((await supabase.auth.getUser()).data.user);
  }

  return <Reader key={result.book.id} book={result.book} hasAccess={result.hasAccess} signedIn={signedIn} />;
}
