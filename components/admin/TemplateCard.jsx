import Link from "next/link";
import { TEMPLATES } from "@/lib/constants";

const BADGE = {
  split: "bg-[#FFD166]/50 text-[#3D2C2E]",
  double_image: "bg-[#06D6A0]/20 text-[#3D2C2E]",
  full_image: "bg-[#FF6B6B]/20 text-[#3D2C2E]",
};

// Small rounded label for the dashboard table.
export function TemplateBadge({ template }) {
  const t = TEMPLATES[template] ?? TEMPLATES.split;
  return (
    <span className={`inline-block whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold ${BADGE[template] ?? BADGE.split}`}>
      {t.name}
    </span>
  );
}

// Minimal wireframe of each layout.
function Wireframe({ template }) {
  const image = "rounded-md border border-[#3D2C2E]/25 bg-[#FFD166]/60";
  return (
    <div aria-hidden="true" className="flex aspect-[16/10] w-full gap-1.5 rounded-lg border border-[#3D2C2E]/15 bg-[#FFF8F0] p-2">
      {template === "split" && (
        <>
          <div className="flex flex-1 flex-col justify-center gap-1.5 px-1.5">
            <div className="h-1.5 w-full rounded-full bg-[#3D2C2E]/35" />
            <div className="h-1.5 w-11/12 rounded-full bg-[#3D2C2E]/35" />
            <div className="h-1.5 w-full rounded-full bg-[#3D2C2E]/35" />
            <div className="h-1.5 w-2/3 rounded-full bg-[#3D2C2E]/35" />
          </div>
          <div className={`flex-1 ${image}`} />
        </>
      )}
      {template === "double_image" && (
        <>
          <div className={`flex-1 ${image}`} />
          <div className="my-0.5 w-px bg-[#3D2C2E]/60" />
          <div className={`flex-1 ${image}`} />
        </>
      )}
      {template === "full_image" && <div className={`flex-1 ${image}`} />}
    </div>
  );
}

// A link on the dashboard (pass href) or a selectable button in the editor (pass onSelect).
export default function TemplateCard({ template, href, selected = false, onSelect }) {
  const t = TEMPLATES[template];
  const base =
    "block h-full w-full rounded-2xl border-2 bg-white p-3 text-left shadow-sm transition hover:-translate-y-0.5 hover:border-primary-accent hover:shadow-md";
  const state = selected ? "border-primary-accent bg-secondary-accent/20" : "border-transparent";
  const body = (
    <>
      <Wireframe template={template} />
      <span className="mt-3 block font-bold">{t.name}</span>
      <span className="block text-sm text-text-dark/70">{t.subtitle}</span>
    </>
  );

  if (href) {
    return (
      <Link href={href} className={`${base} ${state}`}>
        {body}
      </Link>
    );
  }
  return (
    <button type="button" onClick={() => onSelect(template)} aria-pressed={selected} className={`${base} ${state}`}>
      {body}
    </button>
  );
}
