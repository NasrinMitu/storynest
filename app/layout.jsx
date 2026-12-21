import "./globals.css";
import { SITE_URL } from "@/lib/site";

const description = "A cozy children's eBook store and reader. Discover illustrated bedtime stories and read them online.";

export const metadata = {
  metadataBase: new URL(SITE_URL),
  title: { default: "StoryNest", template: "%s | StoryNest" },
  description,
  openGraph: {
    siteName: "StoryNest",
    type: "website",
    locale: "en_US",
    alternateLocale: ["bn_BD"],
    title: "StoryNest",
    description,
  },
  twitter: { card: "summary_large_image", title: "StoryNest", description },
};

export default function RootLayout({ children }) {
  return (
    <html lang="en" className="scroll-smooth">
      <body className="antialiased">{children}</body>
    </html>
  );
}