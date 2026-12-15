import { MEDIA_BUCKET } from "@/lib/supabase/config";

// Storage path inside the bucket for one of our public URLs, or null for anything else
// (for example the starter images in /public/images).
export function mediaPathFromUrl(url) {
  const marker = `/storage/v1/object/public/${MEDIA_BUCKET}/`;
  const i = url ? url.indexOf(marker) : -1;
  return i === -1 ? null : decodeURIComponent(url.slice(i + marker.length).split("?")[0]);
}
