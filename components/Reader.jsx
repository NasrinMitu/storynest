"use client";

import { useCallback, useEffect, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { motion } from "framer-motion";
import { ChevronLeft, ChevronRight, Home } from "lucide-react";

export default function Reader({ book }) {
  const [page, setPage] = useState(0);
  const last = book.pages.length - 1;

  const turn = useCallback((step) => setPage((p) => Math.min(last, Math.max(0, p + step))), [last]);

  useEffect(() => {
    const onKey = (e) => {
      if (e.altKey || e.ctrlKey || e.metaKey) return;
      if (e.key === "ArrowLeft") turn(-1);
      if (e.key === "ArrowRight") turn(1);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [turn]);

  if (book.pages.length === 0) {
    return (
      <main className="flex min-h-screen flex-col items-center justify-center gap-4 bg-primary-bg px-4 text-center">
        <h1 className="text-2xl font-bold">{book.title}</h1>
        <p>This story doesn&apos;t have any pages yet.</p>
        <Link href={`/books/${book.id}`} className="rounded-full bg-primary-accent px-6 py-2 font-semibold text-white hover:bg-primary-accent-hover">Back to the book</Link>
      </main>
    );
  }

  const current = book.pages[page];
  const chevron = "fixed top-1/2 z-10 -translate-y-1/2 rounded-full bg-white p-3 shadow-lg hover:bg-secondary-accent disabled:pointer-events-none disabled:opacity-30";

  return (
    <main className="min-h-screen bg-primary-bg">
      <h1 className="sr-only">{book.title}</h1>
      <motion.div key={page} initial={{ opacity: 0 }} animate={{ opacity: 1 }} className="grid min-h-screen md:grid-cols-2">
        <section className="order-2 flex flex-col items-center justify-center px-16 pb-24 pt-8 md:order-1 md:py-20">
          <p className="mb-4 text-sm font-bold uppercase tracking-wide text-primary-accent">{book.title}</p>
          <p className="max-w-md text-center text-2xl leading-relaxed md:text-3xl" aria-live="polite">{current.text}</p>
          <p className="mt-8 text-sm text-text-dark/60">Page {page + 1} of {book.pages.length}</p>
        </section>
        <div className="relative order-1 min-h-[50vh] bg-secondary-accent/20 md:order-2">
          <Image
            src={current.illustration}
            alt={`Illustration for page ${page + 1} of ${book.title}`}
            fill
            priority
            sizes="(min-width: 768px) 50vw, 100vw"
            className="object-contain p-4"
          />
        </div>
      </motion.div>

      <button type="button" onClick={() => turn(-1)} disabled={page === 0} aria-label="Previous page" className={`${chevron} left-3`}>
        <ChevronLeft />
      </button>
      <button type="button" onClick={() => turn(1)} disabled={page === last} aria-label="Next page" className={`${chevron} right-3`}>
        <ChevronRight />
      </button>
      <Link href="/" aria-label="Home" className="fixed bottom-4 right-4 z-10 rounded-full bg-primary-accent p-3 text-white shadow-lg hover:bg-primary-accent-hover">
        <Home />
      </Link>
    </main>
  );
}
