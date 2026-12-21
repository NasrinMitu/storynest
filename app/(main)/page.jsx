import HeroSection from "@/components/HeroSection";
import ExploreAgeLevels from "@/components/ExploreAgeLevels";
import BooksCarousel from "@/components/BooksCarousel";
import WhyStorynest from "@/components/WhyStorynest";
import Notice from "@/components/Notice";
import StoryBundlesSection from "@/components/monetization/StoryBundlesSection";
import { getFeaturedBooks } from "@/lib/books";
import { SHOW_MOCK_CATALOG, mockBundles } from "@/lib/mock-store";

export default async function HomePage() {
  const { books, error } = await getFeaturedBooks();
  return (
    <>
      <HeroSection />
      <ExploreAgeLevels />
      {error && <Notice>Couldn&apos;t load books: {error}</Notice>}
      {books.length > 0 && <BooksCarousel title="Featured Books" books={books} />}
      <StoryBundlesSection bundles={SHOW_MOCK_CATALOG ? mockBundles : []} />
      <WhyStorynest />
    </>
  );
}
