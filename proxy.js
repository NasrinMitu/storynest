// Next.js 16 renamed "middleware" to "proxy"; this is the same thing (it was middleware.js in Next 15).
import { NextResponse } from "next/server";
import { isAdminUser } from "@/lib/admin";
import { updateSession } from "@/lib/supabase/proxy";

export async function proxy(request) {
  const { response, user } = await updateSession(request);
  const { pathname, search } = request.nextUrl;

  if ((pathname === "/admin" || pathname.startsWith("/admin/")) && !isAdminUser(user)) {
    const url = request.nextUrl.clone();
    url.pathname = "/sign-in";
    url.search = `?next=${encodeURIComponent(pathname + search)}`;
    const redirect = NextResponse.redirect(url);
    response.cookies.getAll().forEach((c) => redirect.cookies.set(c));
    return redirect;
  }
  return response;
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon.ico|images/|.*\\.(?:svg|png|jpg|jpeg|gif|webp|ico)$).*)"],
};
