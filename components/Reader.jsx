"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import Image from "next/image";
import Link from "next/link";
import { AnimatePresence, motion, useReducedMotion } from "framer-motion";
import {
  ArrowLeft,
  ChevronLeft,
  ChevronRight,
  Home,
  ImageOff,
  LayoutGrid,
  Maximize,
  Minimize,
  Moon,
  Proportions,
  RectangleHorizontal,
  Sun,
  Volume2,
  VolumeX,
} from "lucide-react";

const PREFS_KEY = "storynest-reader-prefs";
const HINT_KEY = "storynest-reader-hint-seen";
const FONT_SIZES = [
  { id: "sm", label: "Small", cls: "text-xl lg:text-2xl" },
  { id: "md", label: "Medium", cls: "text-2xl lg:text-4xl" },
  { id: "lg", label: "Large", cls: "text-3xl lg:text-5xl" },
];

// Warm cream and warm dark themes (StoryNest palette). Class strings are written out in full so Tailwind can see them.
const THEMES = {
  light: {
    root: "bg-[#FFF8F0] text-[#3D2C2E]",
    bar: "bg-[#FFF8F0]/90 border-[#3D2C2E]/10",
    btn: "border-[#3D2C2E]/20 hover:bg-[#FFD166]/40",
    track: "bg-[#3D2C2E]/15",
    well: "bg-[#3D2C2E]/10",
    muted: "text-[#3D2C2E]/70",
  },
  dark: {
    root: "bg-[#1E1B18] text-[#F5EDE2]",
    bar: "bg-[#1E1B18]/90 border-[#F5EDE2]/15",
    btn: "border-[#F5EDE2]/25 hover:bg-[#F5EDE2]/10",
    track: "bg-[#F5EDE2]/20",
    well: "bg-black/40",
    muted: "text-[#F5EDE2]/70",
  },
};

function IconButton({ label, onClick, pressed, active, theme, children, className = "" }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={label}
      title={label}
      aria-pressed={pressed}
      className={`inline-flex h-9 min-w-9 shrink-0 items-center justify-center rounded-full border px-2 text-sm font-bold transition-colors ${
        active ? "border-transparent bg-[#FFD166] text-[#3D2C2E]" : theme.btn
      } ${className}`}
    >
      {children}
    </button>
  );
}

function Illustration({ src, alt, fit, broken, onBroken, priority, sizes }) {
  if (broken) {
    return (
      <div className="flex h-full w-full flex-col items-center justify-center gap-2 text-center opacity-70">
        <ImageOff aria-hidden="true" />
        <span className="text-sm font-semibold">Illustration unavailable</span>
      </div>
    );
  }
  return (
    <Image
      src={src}
      alt={alt}
      fill
      priority={priority}
      sizes={sizes}
      onError={onBroken}
      className={fit === "cover" ? "object-cover" : "object-contain"}
    />
  );
}

// Position of a view ({ page, side }) inside the list of reading steps.
function stepIndex(steps, v) {
  const exact = steps.findIndex((s) => s.page === v.page && s.side === v.side);
  if (exact >= 0) return exact;
  return Math.max(0, steps.findIndex((s) => s.page === v.page));
}

export default function Reader({ book }) {
  const template = book.template ?? "split";
  const isSplit = template === "split";
  const isDouble = template === "double_image";
  const total = book.pages.length;
  const reduceMotion = useReducedMotion();

  // `page` is the index into book.pages. `side` (0 = left, 1 = right) only matters for Open Spread on small screens,
  // where each spread is read one image at a time.
  const [view, setView] = useState({ page: 0, side: 0, dir: 1 });
  const [isDesktop, setIsDesktop] = useState(false);
  const [fontIdx, setFontIdx] = useState(1);
  const [dark, setDark] = useState(false);
  const [fit, setFit] = useState(isSplit ? "cover" : "contain");
  const [speaking, setSpeaking] = useState(false);
  const [canSpeak, setCanSpeak] = useState(false);
  const [canFullscreen, setCanFullscreen] = useState(false);
  const [fullscreen, setFullscreen] = useState(false);
  const [drawerOpen, setDrawerOpen] = useState(false);
  const [broken, setBroken] = useState({});
  const [showControls, setShowControls] = useState(true);
  const [hint, setHint] = useState(false);

  const textPanelRef = useRef(null);
  const trackRef = useRef(null);
  const dragging = useRef(false);
  const touchStart = useRef(null);
  const prefsLoaded = useRef(false);

  const { page, side, dir } = view;
  const current = book.pages[page];
  const theme = dark ? THEMES.dark : THEMES.light;

  const steps = useMemo(() => {
    if (isDouble && !isDesktop) {
      return book.pages.flatMap((p, i) => (p.secondary ? [{ page: i, side: 0 }, { page: i, side: 1 }] : [{ page: i, side: 0 }]));
    }
    return book.pages.map((_, i) => ({ page: i, side: 0 }));
  }, [book.pages, isDouble, isDesktop]);
  const last = steps.length - 1;
  const idx = stepIndex(steps, view);
  const stepOfPage = (i) => Math.max(0, steps.findIndex((s) => s.page === i && s.side === 0));

  const goTo = useCallback(
    (target) =>
      setView((v) => {
        const cur = stepIndex(steps, v);
        const n = Math.min(steps.length - 1, Math.max(0, typeof target === "function" ? target(cur) : target));
        return n === cur ? v : { ...steps[n], dir: n > cur ? 1 : -1 };
      }),
    [steps],
  );

  // Browser-only features and saved preferences are read after mount, so server and client HTML match.
  useEffect(() => {
    setCanSpeak("speechSynthesis" in window && "SpeechSynthesisUtterance" in window);
    setCanFullscreen(Boolean(document.fullscreenEnabled));
    try {
      const saved = JSON.parse(window.localStorage.getItem(PREFS_KEY));
      if (saved) {
        if ([0, 1, 2].includes(saved.fontIdx)) setFontIdx(saved.fontIdx);
        if (typeof saved.dark === "boolean") setDark(saved.dark);
        // Storybook Split and the picture-only templates remember their own fit/fill choice.
        const savedFit = isSplit ? saved.fit : saved.fitBaked;
        if (savedFit === "cover" || savedFit === "contain") setFit(savedFit);
      }
    } catch {
      // Storage unavailable or corrupt; defaults are fine.
    }
    prefsLoaded.current = true;

    // One-time hint (first visit only) that fades out by itself.
    let timer;
    try {
      if (!window.localStorage.getItem(HINT_KEY)) {
        window.localStorage.setItem(HINT_KEY, "1");
        setHint(true);
        timer = setTimeout(() => setHint(false), 2500);
      }
    } catch {
      // No storage: skip the hint rather than showing it on every visit.
    }
    return () => clearTimeout(timer);
  }, []);

  useEffect(() => {
    if (!prefsLoaded.current) return;
    try {
      let old = {};
      try {
        old = JSON.parse(window.localStorage.getItem(PREFS_KEY)) || {};
      } catch {
        // Corrupt value: start fresh.
      }
      window.localStorage.setItem(PREFS_KEY, JSON.stringify({ ...old, fontIdx, dark, [isSplit ? "fit" : "fitBaked"]: fit }));
    } catch {
      // Ignore storage errors.
    }
  }, [fontIdx, dark, fit, isSplit]);

  useEffect(() => {
    const sync = () => setFullscreen(Boolean(document.fullscreenElement));
    document.addEventListener("fullscreenchange", sync);
    return () => document.removeEventListener("fullscreenchange", sync);
  }, []);

  // Open Spread shows two pages at once from 1024px up; below that it steps through one image at a time.
  useEffect(() => {
    const mq = window.matchMedia("(min-width: 1024px)");
    const sync = () => setIsDesktop(mq.matches);
    sync();
    mq.addEventListener("change", sync);
    return () => mq.removeEventListener("change", sync);
  }, []);
  useEffect(() => {
    if (isDesktop) setView((v) => (v.side ? { ...v, side: 0 } : v));
  }, [isDesktop]);

  // Keyboard: arrows turn pages, Escape closes the thumbnail drawer.
  useEffect(() => {
    const onKey = (e) => {
      if (e.altKey || e.ctrlKey || e.metaKey) return;
      if (e.key === "ArrowLeft") goTo((p) => p - 1);
      else if (e.key === "ArrowRight") goTo((p) => p + 1);
      else if (e.key === "Escape") setDrawerOpen(false);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [goTo]);

  // Stop reading aloud whenever the page changes, and when leaving the reader.
  useEffect(() => {
    window.speechSynthesis?.cancel();
    setSpeaking(false);
    if (textPanelRef.current) textPanelRef.current.scrollTop = 0;
  }, [page, side]);

  useEffect(() => {
    const stop = () => window.speechSynthesis?.cancel();
    window.addEventListener("pagehide", stop);
    return () => {
      window.removeEventListener("pagehide", stop);
      stop();
    };
  }, []);

  const toggleSpeech = () => {
    const synth = window.speechSynthesis;
    if (speaking) {
      synth.cancel();
      setSpeaking(false);
      return;
    }
    const utterance = new SpeechSynthesisUtterance(current.text);
    utterance.rate = 0.9;
    utterance.onend = () => setSpeaking(false);
    utterance.onerror = () => setSpeaking(false);
    synth.cancel();
    synth.speak(utterance);
    setSpeaking(true);
  };

  // Tap or click the book to hide/show the bars. Ignored while the user is selecting text.
  const toggleControls = () => {
    if (window.getSelection()?.toString()) return;
    setHint(false);
    setDrawerOpen(false);
    setShowControls((v) => !v);
  };
  const stop = (e) => e.stopPropagation();

  const toggleFullscreen = () => {
    if (document.fullscreenElement) document.exitFullscreen?.().catch(() => {});
    else document.documentElement.requestFullscreen?.().catch(() => {});
  };

  // Progress bar: click or drag to jump to a page.
  const pageFromX = (x) => {
    const r = trackRef.current.getBoundingClientRect();
    const ratio = Math.min(1, Math.max(0, (x - r.left) / (r.width || 1)));
    return Math.round(ratio * last);
  };
  const onScrubDown = (e) => {
    e.currentTarget.setPointerCapture?.(e.pointerId);
    dragging.current = true;
    goTo(pageFromX(e.clientX));
  };
  const onScrubMove = (e) => dragging.current && goTo(pageFromX(e.clientX));
  const onScrubUp = () => {
    dragging.current = false;
  };
  const onScrubKey = (e) => {
    if (e.key === "Home") {
      e.preventDefault();
      goTo(0);
    } else if (e.key === "End") {
      e.preventDefault();
      goTo(last);
    }
  };

  // Swipe: left = next page, right = previous page. Ignored on the progress bar and thumbnail drawer.
  const onTouchStart = (e) => {
    if (e.target.closest("[data-no-swipe]")) return (touchStart.current = null);
    const t = e.touches[0];
    touchStart.current = { x: t.clientX, y: t.clientY };
  };
  const onTouchEnd = (e) => {
    const s = touchStart.current;
    touchStart.current = null;
    if (!s) return;
    const t = e.changedTouches[0];
    const dx = t.clientX - s.x;
    const dy = t.clientY - s.y;
    if (Math.abs(dx) > 50 && Math.abs(dx) > Math.abs(dy) * 1.5) goTo((p) => (dx < 0 ? p + 1 : p - 1));
  };

  if (total === 0) {
    return (
      <main className="flex min-h-screen flex-col items-center justify-center gap-4 bg-primary-bg px-4 text-center">
        <h1 className="text-2xl font-bold">{book.title}</h1>
        <p>This story doesn&apos;t have any pages yet.</p>
        <Link href={`/books/${book.id}`} className="rounded-full bg-primary-accent px-6 py-2 font-semibold text-white hover:bg-primary-accent-hover">
          Back to the book
        </Link>
      </main>
    );
  }

  const shift = reduceMotion ? 0 : 48;
  const textVariants = {
    enter: (d) => ({ opacity: 0, x: d * shift }),
    center: { opacity: 1, x: 0 },
    exit: (d) => ({ opacity: 0, x: -d * shift }),
  };
  const progress = last > 0 ? (idx / last) * 100 : 100;
  const hasText = Boolean(current.text?.trim());
  const unitLabel = isDouble ? (isDesktop ? "Spread" : "Image") : "Page";
  const renderImage = (src, alt, sizes, priority = false) => (
    <Illustration
      src={src}
      alt={alt}
      fit={fit}
      priority={priority}
      sizes={sizes}
      broken={broken[src]}
      onBroken={() => setBroken((b) => ({ ...b, [src]: true }))}
    />
  );
  const pageAlt = current.text?.trim() || `${isDouble ? "Spread" : "Page"} ${page + 1} of ${book.title}`;
  const thumb = (src, sizes, cls) =>
    broken[src] ? (
      <span className="flex h-full w-full items-center justify-center"><ImageOff size={18} aria-hidden="true" /></span>
    ) : (
      <Image src={src} alt="" fill sizes={sizes} className={cls} onError={() => setBroken((b) => ({ ...b, [src]: true }))} />
    );
  const fontSize = FONT_SIZES[fontIdx];
  const nextFont = FONT_SIZES[(fontIdx + 1) % FONT_SIZES.length];
  const pill = `inline-flex h-10 items-center gap-1 rounded-full border px-3 text-sm font-bold transition-colors disabled:pointer-events-none disabled:opacity-35 sm:px-4 ${theme.btn}`;
  const edge = `fixed top-1/2 z-30 hidden h-12 w-12 -translate-y-1/2 items-center justify-center rounded-full border shadow backdrop-blur-md transition-opacity duration-300 disabled:pointer-events-none disabled:opacity-0 lg:flex ${
    showControls ? "opacity-60 hover:opacity-100" : "pointer-events-none opacity-0"
  } ${theme.bar} ${theme.btn}`;
  const barMotion = "transition-[transform,opacity] duration-300 ease-out motion-reduce:transition-none";
  const sizes = "(min-width: 1024px) 50vw, 100vw";

  return (
    <main className={`relative h-screen w-full overflow-hidden supports-[height:100dvh]:h-dvh ${theme.root}`} onTouchStart={onTouchStart} onTouchEnd={onTouchEnd}>
      {/* ---------- Top bar ---------- */}
      <header
        data-no-swipe
        inert={!showControls}
        onClick={stop}
        className={`fixed inset-x-0 top-0 z-40 flex items-center justify-between gap-2 border-b px-2 py-2 backdrop-blur-md sm:px-4 ${barMotion} ${theme.bar} ${
          showControls ? "translate-y-0 opacity-100" : "pointer-events-none -translate-y-full opacity-0"
        }`}
      >
        <div className="flex min-w-0 items-center gap-1 sm:gap-2">
          <Link href={`/books/${book.id}`} aria-label="Back to book details" title="Back" className={`inline-flex h-9 shrink-0 items-center gap-1 rounded-full border px-2 text-sm font-bold sm:px-3 ${theme.btn}`}>
            <ArrowLeft size={18} aria-hidden="true" />
            <span className="hidden sm:inline">Back</span>
          </Link>
          <Link href="/" aria-label="Home" title="Home" className={`inline-flex h-9 shrink-0 items-center gap-1 rounded-full border px-2 text-sm font-bold sm:px-3 ${theme.btn}`}>
            <Home size={18} aria-hidden="true" />
            <span className="hidden md:inline">Home</span>
          </Link>
          <h1 title={book.title} className="min-w-0 truncate pl-1 text-sm font-bold sm:text-base">{book.title}</h1>
        </div>

        <div className="flex shrink-0 items-center gap-1 sm:gap-2">
          {canSpeak && hasText && (
            <IconButton theme={theme} label={speaking ? "Stop reading aloud" : "Read to me"} pressed={speaking} active={speaking} onClick={toggleSpeech} className={speaking ? "bg-[#06D6A0]!" : ""}>
              {speaking ? <VolumeX size={18} aria-hidden="true" /> : <Volume2 size={18} aria-hidden="true" />}
            </IconButton>
          )}
          {isSplit && (
            <IconButton theme={theme} label={`Text size: ${fontSize.label}. Click for ${nextFont.label}`} onClick={() => setFontIdx((i) => (i + 1) % FONT_SIZES.length)}>
              <span aria-hidden="true">
                A<span className="text-xs">a</span>
                <span className="ml-0.5 text-[10px] uppercase">{fontSize.id}</span>
              </span>
            </IconButton>
          )}
          <IconButton theme={theme} label={dark ? "Switch to day mode" : "Switch to bedtime mode"} pressed={dark} active={dark} onClick={() => setDark((d) => !d)}>
            {dark ? <Sun size={18} aria-hidden="true" /> : <Moon size={18} aria-hidden="true" />}
          </IconButton>
          <IconButton theme={theme} label={fit === "cover" ? "Show the whole image" : "Fill the panel with the image"} pressed={fit === "contain"} active={fit === "contain"} onClick={() => setFit((f) => (f === "cover" ? "contain" : "cover"))}>
            {fit === "cover" ? <Proportions size={18} aria-hidden="true" /> : <RectangleHorizontal size={18} aria-hidden="true" />}
          </IconButton>
          {canFullscreen && (
            <IconButton theme={theme} label={fullscreen ? "Exit fullscreen" : "Fullscreen"} pressed={fullscreen} onClick={toggleFullscreen} className="max-sm:hidden">
              {fullscreen ? <Minimize size={18} aria-hidden="true" /> : <Maximize size={18} aria-hidden="true" />}
            </IconButton>
          )}
        </div>
      </header>

      {isSplit ? (
        <>
          {/* ---------- Open book: text left, full-bleed illustration right ---------- */}
          <div onClick={toggleControls} className="grid h-full w-full grid-cols-1 grid-rows-2 overflow-hidden lg:grid-cols-2 lg:grid-rows-1">
            <section
              ref={textPanelRef}
              className="relative order-2 flex min-h-0 flex-col overflow-y-auto px-8 pb-28 pt-8 sm:px-14 lg:order-1 lg:pb-32 lg:pt-24"
            >
              <div className="my-auto w-full">
                <AnimatePresence mode="wait" custom={dir} initial={false}>
                  <motion.p
                    key={page}
                    custom={dir}
                    variants={textVariants}
                    initial="enter"
                    animate="center"
                    exit="exit"
                    transition={{ duration: reduceMotion ? 0 : 0.25, ease: "easeOut" }}
                    aria-live="polite"
                    className={`mx-auto max-w-xl whitespace-pre-line text-center leading-relaxed ${fontSize.cls}`}
                  >
                    {current.text}
                  </motion.p>
                </AnimatePresence>
              </div>
              {/* soft shadow on the inner edge of the left page */}
              <div aria-hidden="true" className="pointer-events-none absolute inset-y-0 right-0 hidden w-8 bg-gradient-to-r from-transparent to-black/10 lg:block" />
            </section>

            <div className={`relative order-1 h-full w-full overflow-hidden lg:order-2 lg:border-l lg:border-black/20 ${theme.well}`}>
              <AnimatePresence initial={false}>
                <motion.div
                  key={page}
                  className="absolute inset-0"
                  initial={{ opacity: 0 }}
                  animate={{ opacity: 1 }}
                  exit={{ opacity: 0 }}
                  transition={{ duration: reduceMotion ? 0 : 0.35 }}
                >
                  <Illustration
                    src={current.illustration}
                    alt={`Illustration for page ${page + 1} of ${book.title}`}
                    fit={fit}
                    priority
                    sizes={sizes}
                    broken={broken[current.illustration]}
                    onBroken={() => setBroken((b) => ({ ...b, [current.illustration]: true }))}
                  />
                </motion.div>
              </AnimatePresence>
              {/* book-spine shadow down the centre seam (desktop) */}
              <div aria-hidden="true" className="pointer-events-none absolute inset-y-0 left-0 z-10 hidden w-12 bg-gradient-to-r from-black/35 via-black/10 to-transparent lg:block" />
            </div>
          </div>
        </>
      ) : (
        /* ---------- Picture-only templates: the words are part of the artwork ---------- */
        <div onClick={toggleControls} className={`relative h-full w-full overflow-hidden ${theme.root}`}>
          <AnimatePresence initial={false}>
            <motion.div
              key={`${page}-${side}`}
              className="absolute inset-0"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              transition={{ duration: reduceMotion ? 0 : 0.35 }}
            >
              {isDouble ? (
                <>
                  {/* Desktop: two pages side by side. A lone left image is centred. */}
                  <div className="relative hidden h-full w-full lg:block">
                    <div className={`absolute inset-y-0 w-1/2 ${current.secondary ? "left-0" : "left-1/4"}`}>
                      {renderImage(current.illustration, `${pageAlt} (left page)`, "50vw")}
                    </div>
                    {current.secondary && (
                      <>
                        <div className="absolute inset-y-0 right-0 w-1/2">
                          {renderImage(current.secondary, `${pageAlt} (right page)`, "50vw")}
                        </div>
                        {/* book-spine shadow down the centre seam */}
                        <div aria-hidden="true" className="pointer-events-none absolute inset-y-0 left-1/2 z-10 w-24 -translate-x-1/2 bg-[linear-gradient(to_right,transparent,rgba(0,0,0,0.3)_50%,transparent)]" />
                        <div aria-hidden="true" className="pointer-events-none absolute inset-y-0 left-1/2 z-10 w-px bg-black/25" />
                      </>
                    )}
                  </div>
                  {/* Mobile: one image at a time, left then right. */}
                  <div className="relative h-full w-full lg:hidden">
                    {side === 1 && current.secondary
                      ? renderImage(current.secondary, `${pageAlt} (right page)`, "100vw")
                      : renderImage(current.illustration, `${pageAlt} (left page)`, "100vw")}
                  </div>
                </>
              ) : (
                renderImage(current.illustration, pageAlt, "100vw", true)
              )}
            </motion.div>
          </AnimatePresence>
        </div>
      )}

      {/* ---------- Edge buttons (desktop) ---------- */}
      <button type="button" data-no-swipe inert={!showControls} onClick={() => goTo((p) => p - 1)} disabled={idx === 0} aria-label="Previous page (left edge)" className={`${edge} left-3`}>
        <ChevronLeft aria-hidden="true" />
      </button>
      <button type="button" data-no-swipe inert={!showControls} onClick={() => goTo((p) => p + 1)} disabled={idx === last} aria-label="Next page (right edge)" className={`${edge} right-3`}>
        <ChevronRight aria-hidden="true" />
      </button>

      {/* ---------- Thumbnail drawer + bottom bar ---------- */}
      <AnimatePresence>
        {drawerOpen && (
          <motion.div
            key="backdrop"
            className="fixed inset-0 z-30 bg-black/30"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            onClick={(e) => {
              e.stopPropagation();
              setDrawerOpen(false);
            }}
            data-no-swipe
          />
        )}
      </AnimatePresence>

      <div
        data-no-swipe
        inert={!showControls}
        onClick={stop}
        className={`fixed inset-x-0 bottom-0 z-40 ${barMotion} ${showControls ? "translate-y-0 opacity-100" : "pointer-events-none translate-y-full opacity-0"}`}
      >
        <AnimatePresence>
          {drawerOpen && (
            <motion.div
              key="drawer"
              role="dialog"
              aria-label="Page thumbnails"
              className={`max-h-[50vh] overflow-y-auto border-t p-4 backdrop-blur-md ${theme.bar} ${dark ? "bg-[#1E1B18]/95" : "bg-[#FFF8F0]/95"}`}
              initial={{ y: reduceMotion ? 0 : "100%", opacity: reduceMotion ? 0 : 1 }}
              animate={{ y: 0, opacity: 1 }}
              exit={{ y: reduceMotion ? 0 : "100%", opacity: reduceMotion ? 0 : 1 }}
              transition={{ duration: reduceMotion ? 0 : 0.25, ease: "easeOut" }}
            >
              <ul
                className={
                  isSplit
                    ? "grid grid-cols-3 gap-3 sm:grid-cols-4 md:grid-cols-6 lg:grid-cols-8"
                    : isDouble
                      ? "grid grid-cols-2 gap-3 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5"
                      : "grid grid-cols-2 gap-3 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6"
                }
              >
                {book.pages.map((p, i) =>
                  !isSplit ? (
                    <li key={i}>
                      <button
                        type="button"
                        autoFocus={i === page}
                        onClick={() => {
                          goTo(stepOfPage(i));
                          setDrawerOpen(false);
                        }}
                        aria-label={`Go to ${isDouble ? "spread" : "page"} ${i + 1}`}
                        aria-current={i === page ? "page" : undefined}
                        className={`relative block w-full overflow-hidden rounded-lg ${theme.root} ${isDouble ? "aspect-[8/3]" : "aspect-video"} ${
                          i === page ? "ring-4 ring-[#FF6B6B]" : "ring-1 ring-black/15 hover:ring-2 hover:ring-[#FFD166]"
                        }`}
                      >
                        {isDouble ? (
                          <span className="grid h-full w-full grid-cols-2">
                            <span className="relative block">{thumb(p.illustration, "160px", "object-contain")}</span>
                            <span className="relative block border-l border-black/20">{p.secondary && thumb(p.secondary, "160px", "object-contain")}</span>
                          </span>
                        ) : (
                          thumb(p.illustration, "240px", "object-contain")
                        )}
                        <span className="absolute bottom-1 left-1 rounded-full bg-[#3D2C2E]/80 px-2 py-0.5 text-xs font-bold text-white">{i + 1}</span>
                      </button>
                    </li>
                  ) : (
                  <li key={i}>
                    <button
                      type="button"
                      autoFocus={i === page}
                      onClick={() => {
                        goTo(stepOfPage(i));
                        setDrawerOpen(false);
                      }}
                      aria-label={`Go to page ${i + 1}`}
                      aria-current={i === page ? "page" : undefined}
                      className={`relative block aspect-[4/3] w-full overflow-hidden rounded-lg ${theme.well} ${
                        i === page ? "ring-4 ring-[#FF6B6B]" : "ring-1 ring-black/10 hover:ring-2 hover:ring-[#FFD166]"
                      }`}
                    >
                      {broken[p.illustration] ? (
                        <span className="flex h-full items-center justify-center"><ImageOff size={18} aria-hidden="true" /></span>
                      ) : (
                        <Image src={p.illustration} alt="" fill sizes="160px" className="object-cover" onError={() => setBroken((b) => ({ ...b, [p.illustration]: true }))} />
                      )}
                      <span className="absolute bottom-1 left-1 rounded-full bg-[#3D2C2E]/80 px-2 py-0.5 text-xs font-bold text-white">{i + 1}</span>
                    </button>
                  </li>
                  ),
                )}
              </ul>
            </motion.div>
          )}
        </AnimatePresence>

        <nav aria-label="Page navigation" className={`flex items-center gap-2 border-t px-2 py-2 backdrop-blur-md sm:gap-4 sm:px-4 ${theme.bar}`}>
          <button type="button" className={pill} onClick={() => goTo((p) => p - 1)} disabled={idx === 0} aria-label="Previous page">
            <ChevronLeft size={18} aria-hidden="true" />
            <span className="hidden sm:inline">Previous</span>
          </button>

          <div className="min-w-0 flex-1">
            <p className={`mb-1 text-center text-xs font-bold ${theme.muted}`}>{unitLabel} {idx + 1} of {steps.length}</p>
            <div
              ref={trackRef}
              role="slider"
              tabIndex={0}
              aria-label="Reading progress"
              aria-valuemin={1}
              aria-valuemax={steps.length}
              aria-valuenow={idx + 1}
              aria-valuetext={`${unitLabel} ${idx + 1} of ${steps.length}`}
              onPointerDown={onScrubDown}
              onPointerMove={onScrubMove}
              onPointerUp={onScrubUp}
              onPointerCancel={onScrubUp}
              onKeyDown={onScrubKey}
              className="relative flex h-6 cursor-pointer touch-none items-center"
            >
              <div className={`h-2 w-full overflow-hidden rounded-full ${theme.track}`}>
                <div className="h-full rounded-full bg-[#FF6B6B]" style={{ width: `${progress}%` }} />
              </div>
              <div
                aria-hidden="true"
                className="absolute top-1/2 h-5 w-5 -translate-x-1/2 -translate-y-1/2 rounded-full border-2 border-[#FF6B6B] bg-[#FFD166] shadow"
                style={{ left: `${progress}%` }}
              />
            </div>
          </div>

          <button type="button" className={pill} onClick={() => goTo((p) => p + 1)} disabled={idx === last} aria-label="Next page">
            <span className="hidden sm:inline">Next</span>
            <ChevronRight size={18} aria-hidden="true" />
          </button>
          <IconButton theme={theme} label={drawerOpen ? "Close page thumbnails" : "Show page thumbnails"} pressed={drawerOpen} active={drawerOpen} onClick={() => setDrawerOpen((o) => !o)} className="h-10! min-w-10!">
            <LayoutGrid size={20} aria-hidden="true" />
          </IconButton>
        </nav>
      </div>

      <AnimatePresence>
        {hint && (
          <motion.p
            key="hint"
            role="status"
            initial={{ opacity: 0, y: -8 }}
            animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0 }}
            transition={{ duration: reduceMotion ? 0 : 0.4 }}
            className="pointer-events-none fixed left-1/2 top-20 z-40 -translate-x-1/2 whitespace-nowrap rounded-full bg-[#3D2C2E]/85 px-4 py-2 text-sm font-semibold text-white shadow-lg"
          >
            Tap anywhere to hide controls
          </motion.p>
        )}
      </AnimatePresence>
    </main>
  );
}
