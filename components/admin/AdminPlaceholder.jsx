import Link from "next/link";

/** Minimal styled "coming soon" page so every sidebar link resolves. */
export default function AdminPlaceholder({ title, icon: Icon, children }) {
  return (
    <>
      <h1 className="mb-6 text-3xl font-bold">{title}</h1>
      <div className="flex flex-col items-center gap-3 rounded-2xl border border-[#3D2C2E]/10 bg-white p-10 text-center shadow">
        {Icon && (
          <span className="flex h-14 w-14 items-center justify-center rounded-full bg-[#FFD166]/30">
            <Icon size={26} aria-hidden="true" />
          </span>
        )}
        <p className="text-lg font-semibold">Coming soon</p>
        <p className="max-w-md text-sm text-[#3D2C2E]/70">{children}</p>
        <Link href="/admin/books" className="mt-2 rounded-full bg-[#FF6B6B] px-5 py-2.5 text-sm font-semibold text-white hover:bg-[#E05252]">
          Back to All Books
        </Link>
      </div>
    </>
  );
}
