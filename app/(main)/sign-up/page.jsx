import AuthCard from "@/components/AuthCard";

export const metadata = { title: "Sign Up" };

// Only allow redirects to paths on this site.
const safe = (n) => (typeof n === "string" && n.startsWith("/") && !n.startsWith("//") ? n : "/");

export default async function SignUpPage({ searchParams }) {
  const { next } = await searchParams;
  return <AuthCard mode="sign-up" next={safe(next)} />;
}
