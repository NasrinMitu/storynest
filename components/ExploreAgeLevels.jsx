import Link from "next/link";
import { Backpack, Baby, BookOpen, Rocket, Sprout } from "lucide-react";

const levels = [
  { name: "Toddler Stories", ages: "1-3", text: "Simple, repetitive bedtime stories.", Icon: Sprout, style: "bg-emerald-100 text-emerald-800", tilt: "rotate-1" },
  { name: "Preschool Stories", ages: "3-5", text: "Fun learning & moral stories.", Icon: Baby, style: "bg-amber-100 text-amber-800", tilt: "-rotate-2" },
  { name: "Early Readers", ages: "6-8", text: "Short chapter books for growing readers.", Icon: BookOpen, style: "bg-rose-100 text-rose-800", tilt: "rotate-2" },
  { name: "Middle Grade", ages: "9-11", text: "Adventure & confidence-building stories.", Icon: Backpack, style: "bg-teal-100 text-teal-800", tilt: "-rotate-1" },
  { name: "Early Teen", ages: "12-14", text: "Clean fiction & inspiring stories.", Icon: Rocket, style: "bg-zinc-800 text-white", tilt: "rotate-1" },
];

export default function ExploreAgeLevels() {
  return (
    <section id="age-levels" className="scroll-mt-20 px-4 py-10 md:px-12 lg:px-24">
      <h2 className="mb-8 text-center text-2xl font-bold md:text-3xl">Children’s eBooks by Age Level (1–14 Years)</h2>
      <ul className="grid gap-6 sm:grid-cols-2 lg:grid-cols-5">
        {levels.map(({ name, ages, text, Icon, style, tilt }, i) => (
          <li key={name}>
            <Link href={`/books?age=${i + 1}`} className={`block h-full rounded-2xl p-5 text-center shadow-md transition-transform hover:rotate-0 ${style} ${tilt}`}>
            <Icon className="mx-auto mb-3" size={36} aria-hidden="true" />
            <p className="text-xs font-bold uppercase tracking-wide">Level {i + 1}</p>
            <h3 className="mt-1 text-lg font-bold">{name}</h3>
            <p className="text-sm font-semibold">(Ages {ages})</p>
            <p className="mt-2 text-sm">{text}</p>
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}