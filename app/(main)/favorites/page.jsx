import FavoritesList from "@/components/FavoritesList";

export const metadata = { title: "Favorites" };

export default function FavoritesPage() {
  return (
    <div className="px-4 py-10 md:px-12 lg:px-24">
      <h1 className="mb-8 text-3xl font-bold">Your Favorites</h1>
      <FavoritesList />
    </div>
  );
}
