import FavoritesList from "@/components/FavoritesList";
import Notice from "@/components/Notice";
import { getBooks } from "@/lib/books";

export const metadata = { title: "Favorites" };

export default async function FavoritesPage() {
  const { books, error } = await getBooks();
  return (
    <div className="px-4 py-10 md:px-12 lg:px-24">
      <h1 className="mb-8 text-3xl font-bold">Your Favorites</h1>
      {error && <Notice>Couldn&apos;t load books: {error}</Notice>}
      <FavoritesList books={books} />
    </div>
  );
}
