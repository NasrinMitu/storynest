import AuthCard from "@/components/AuthCard";

export const metadata = { title: "Sign In" };

// Only allow redirects to paths on this site.
const safe = (n) => (typeof n === "string" && n.startsWith("/") && !n.startsWith("//") ? n : "/");

export default async function SignInPage({ searchParams }) {
  const { next } = await searchParams;
  return <AuthCard mode="sign-in" next={safe(next)} />;
}
