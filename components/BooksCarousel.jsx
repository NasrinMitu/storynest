"use client";

import { useCallback, useEffect, useState } from "react";
import useEmblaCarousel from "embla-carousel-react";
import { ChevronLeft, ChevronRight } from "lucide-react";
import BookCard from "./BookCard";

export default function BooksCarousel({ title, books }) {
  const [emblaRef, emblaApi] = useEmblaCarousel({ align: "start", containScroll: "trimSnaps" });
  const [canPrev, setCanPrev] = useState(false);
  const [canNext, setCanNext] = useState(false);

  const update = useCallback((api) => {
    setCanPrev(api.canScrollPrev());
    setCanNext(api.canScrollNext());
  }, []);

  useEffect(() => {
    if (!emblaApi) return;
    update(emblaApi);
    emblaApi.on("select", update).on("reInit", update);
    return () => {
      emblaApi.off("select", update).off("reInit", update);
    };
  }, [emblaApi, update]);

  const arrow = "rounded-full border border-primary-accent p-2 text-primary-accent hover:bg-primary-accent hover:text-white disabled:pointer-events-none disabled:opacity-30";

  return (
    <section className="px-4 py-8 md:px-12 lg:px-24" aria-label={title}>
      <div className="mb-4 flex items-center justify-between gap-4">
        <h2 className="text-2xl font-bold md:text-3xl">{title}</h2>
        <div className="flex gap-2">
          <button type="button" className={arrow} disabled={!canPrev} onClick={() => emblaApi?.scrollPrev()} aria-label={`Previous ${title}`}>
            <ChevronLeft size={20} />
          </button>
          <button type="button" className={arrow} disabled={!canNext} onClick={() => emblaApi?.scrollNext()} aria-label={`Next ${title}`}>
            <ChevronRight size={20} />
          </button>
        </div>
      </div>
      <div className="overflow-hidden" ref={emblaRef}>
        <div className="-ml-4 flex touch-pan-y">
          {books.map((book) => (
            <div key={book.id} className="min-w-0 shrink-0 grow-0 basis-full py-2 pl-4 sm:basis-1/2 md:basis-1/3 lg:basis-1/4">
              <BookCard book={book} />
            </div>
          ))}
        </div>
      </div>
    </section>
  );
}
