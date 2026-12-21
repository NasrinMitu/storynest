"use client";

import Image from "next/image";
import Link from "next/link";
import { motion } from "framer-motion";

export default function HeroSection() {
  return (
    <section className="grid items-center gap-8 px-4 py-10 md:grid-cols-2 md:px-12 md:py-16 lg:px-24">
      <motion.div initial={{ y: 20 }} animate={{ y: 0 }} transition={{ duration: 0.5 }} className="space-y-6">
        <h1 className="text-4xl font-extrabold leading-tight md:text-5xl lg:text-6xl">Discover Enchanting Stories</h1>
        <p className="max-w-lg text-lg text-text-dark/80">
          Dive into a world of imagination with our curated collection of captivating children&apos;s ebooks. Every page is
          an adventure waiting to unfold!
        </p>
        <div className="flex flex-wrap gap-3">
          <Link href="/books" className="rounded-full bg-primary-accent px-7 py-3 font-semibold text-white transition-colors hover:bg-primary-accent-hover">
            Explore Books
          </Link>
          <Link href="#age-levels" className="rounded-full border-2 border-primary-accent px-7 py-2.5 font-semibold text-primary-accent transition-colors hover:bg-primary-accent hover:text-white">
            Browse by Age
          </Link>
        </div>
      </motion.div>
      <div className="relative aspect-[4/3] w-full">
        <Image
          src="/images/hero-treehouse.png"
          alt="A cozy treehouse library"
          fill
          priority
          sizes="(min-width: 768px) 50vw, 100vw"
          className="object-contain"
        />
      </div>
    </section>
  );
}