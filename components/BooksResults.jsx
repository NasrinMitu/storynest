"use client";

import { AnimatePresence, MotionConfig, motion } from "framer-motion";
import BookCard from "@/components/BookCard";
import BooksCarousel from "@/components/BooksCarousel";
import { useAccessFilter } from "@/components/monetization/AccessPills";
import { useMonetization } from "@/context/MonetizationContext";
import { matchesAccess } from "@/lib/mock-store";

/**
 * Results area of /books. With no filters it shows the carousels; with a search, category, age or
 * access filter it shows an animated grid that re-flows smoothly when the access pill changes.
 */
export default function BooksResults({ books, filtered }) {
  const access = useAccessFilter();
  const { publishedBundles } = useMonetization();
  const visible = books.filter((b) => matchesAccess(b, access, publishedBundles));
  const showGrid = filtered || access !== "all";

  const featured = books.filter((b) => b.featured);
  const byCategory = [...new Set(books.map((b) => b.category))].map((c) => [c, books.filter((b) => b.category === c)]);

  return (
    <MotionConfig reducedMotion="user">
      <AnimatePresence mode="wait" initial={false}>
        {showGrid ? (
          <motion.div key="grid" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.15 }} className="px-4 py-8 md:px-12 lg:px-24">
            <p className="mb-4" aria-live="polite">{visible.length} book(s) found.</p>
            {visible.length === 0 ? (
              <p className="py-10 text-center text-lg">No books match this filter. Try another one.</p>
            ) : (
              <motion.ul layout className="grid gap-6 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4">
                <AnimatePresence mode="popLayout" initial={false}>
                  {visible.map((book) => (
                    <motion.li
                      key={book.id}
                      layout
                      initial={{ opacity: 0, scale: 0.95 }}
                      animate={{ opacity: 1, scale: 1 }}
                      exit={{ opacity: 0, scale: 0.95 }}
                      transition={{ duration: 0.25 }}
                    >
                      <BookCard book={book} />
                    </motion.li>
                  ))}
                </AnimatePresence>
              </motion.ul>
            )}
          </motion.div>
        ) : (
          <motion.div key="carousels" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.15 }}>
            {featured.length > 0 && <BooksCarousel title="Featured Books" books={featured} />}
            {byCategory.map(([c, list]) => <BooksCarousel key={c} title={c} books={list} />)}
          </motion.div>
        )}
      </AnimatePresence>
    </MotionConfig>
  );
}
