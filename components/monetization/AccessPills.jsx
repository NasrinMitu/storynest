"use client";

import { usePathname, useSearchParams } from "next/navigation";
import { useLanguage } from "@/context/LanguageContext";
import { ACCESS_FILTERS } from "@/lib/mock-store";
import { label } from "@/lib/monetization-labels";

const keys = { all: "all", free: "free", paid: "paid", bundle: "inBundle" };

/** Reads the current access filter from ?access= (the URL is the single source of truth). */
export function useAccessFilter() {
  const value = useSearchParams().get("access");
  return ACCESS_FILTERS.includes(value) ? value : "all";
}

/**
 * All / Free / Paid / In a Bundle pills. Clicking updates ?access= in place (no page reload),
 * and a hidden input keeps the choice when the surrounding search form is submitted.
 */
export default function AccessPills() {
  const { lang } = useLanguage();
  const pathname = usePathname();
  const access = useAccessFilter();

  const choose = (next) => {
    const params = new URLSearchParams(window.location.search);
    if (next === "all") params.delete("access");
    else params.set("access", next);
    const qs = params.toString();
    window.history.replaceState(null, "", qs ? `${pathname}?${qs}` : pathname);
  };

  return (
    <div className="w-full min-w-0">
      {access !== "all" && <input type="hidden" name="access" value={access} />}
      <div role="group" aria-label={label(lang, "accessFilter")} className="no-scrollbar flex gap-2 overflow-x-auto pb-1">
        {ACCESS_FILTERS.map((value) => {
          const active = access === value;
          return (
            <button
              key={value}
              type="button"
              aria-pressed={active}
              onClick={() => choose(value)}
              className={`shrink-0 whitespace-nowrap rounded-full border px-4 py-1.5 text-sm font-semibold leading-normal transition-colors ${
                active ? "border-[#FF6B6B] bg-[#FF6B6B] text-white" : "border-[#3D2C2E]/15 bg-white text-[#3D2C2E] hover:bg-[#FFD166]/20"
              }`}
            >
              {label(lang, keys[value])}
            </button>
          );
        })}
      </div>
    </div>
  );
}
