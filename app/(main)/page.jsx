import HeroSection from "@/components/HeroSection";
import ExploreAgeLevels from "@/components/ExploreAgeLevels";
import BooksCarousel from "@/components/BooksCarousel";
import WhyStorynest from "@/components/WhyStorynest";
import { featuredBooks } from "@/data/booksData";

export default function HomePage() {
  return (
    <>
      <HeroSection />
      <ExploreAgeLevels />
      <BooksCarousel title="Featured Books" books={featuredBooks} />
      <WhyStorynest />
    </>
  );
}
