import { notFound } from "next/navigation";
import Reader from "@/components/Reader";
import { getBookWithPages } from "@/lib/books";
import { isSupabaseConfigured } from "@/lib/supabase/config";
import { createClient } from "@/lib/supabase/server";

export async function generateMetadata({ params }) {
  const { id } = await params;
  return {
    title: `Reading ${(await getBookWithPages(id))?.title ?? "a story"}`,
    robots: { index: false, follow: true },
  };
}

export default async function ReadPage({ params }) {
  const { id } = await params;
  const book = await getBookWithPages(id);
  if (!book) notFound();

  // Signed-out readers get a "Sign In to Restore Purchase" link on the paywall.
  let signedIn = false;
  if (isSupabaseConfigured) {
    const supabase = await createClient();
    signedIn = Boolean((await supabase.auth.getUser()).data.user);
  }

  return <Reader key={book.id} book={book} signedIn={signedIn} />;
}
