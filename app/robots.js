import { SITE_URL } from "@/lib/site";

export default function robots() {
  return {
    rules: [
      {
        userAgent: "*",
        allow: "/",
        disallow: ["/admin/", "/api/", "/favorites", "/sign-in", "/sign-up", "/books/*/read"],
      },
    ],
    sitemap: `${SITE_URL}/sitemap.xml`,
  };
}
