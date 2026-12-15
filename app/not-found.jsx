import Link from "next/link";

export default function NotFound() {
  return (
    <main className="flex min-h-screen flex-col items-center justify-center gap-4 px-4 text-center">
      <h1 className="text-3xl font-bold">This page flew away</h1>
      <p>We couldn&apos;t find what you were looking for.</p>
      <Link href="/" className="rounded-full bg-primary-accent px-6 py-2 font-semibold text-white hover:bg-primary-accent-hover">
        Back to Home
      </Link>
    </main>
  );
}
