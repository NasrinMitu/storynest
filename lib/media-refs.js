import { MEDIA_BUCKET, PAID_MEDIA_BUCKET } from "@/lib/supabase/config";
import { mediaPathFromUrl } from "@/lib/media";

// A stored image reference is one of:
//   a public URL in storynest-media       -> { bucket: MEDIA_BUCKET, path }
//   a path starting "paid/" (private)     -> { bucket: PAID_MEDIA_BUCKET, path }
//   anything else (starter images in /public, external URLs) -> { external: true }
// Safe on the server and in the browser.
export const PAID_PREFIX = "paid/";
export const PENDING_PREFIX = "paid/pending/"; // uploaded by the editor before the book has an id; the server moves it to paid/<bookId>/

export function parseRef(ref) {
  if (!ref || typeof ref !== "string") return null;
  if (ref.startsWith(PAID_PREFIX)) return { bucket: PAID_MEDIA_BUCKET, path: ref, pending: ref.startsWith(PENDING_PREFIX) };
  const path = mediaPathFromUrl(ref);
  if (path) return { bucket: MEDIA_BUCKET, path };
  return { external: true };
}

export const extOf = (name) => name.split(".").pop()?.toLowerCase().replace(/[^a-z0-9]/g, "") || "png";

/** Which bucket page `pageNumber` (1-based) belongs in: free books and the preview pages are public, the rest private. */
export const pageBucket = ({ isFree, previewPages }, pageNumber) => (isFree || pageNumber <= previewPages ? MEDIA_BUCKET : PAID_MEDIA_BUCKET);
