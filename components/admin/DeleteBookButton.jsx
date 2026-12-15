"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import { MEDIA_BUCKET } from "@/lib/supabase/config";
import { mediaPathFromUrl } from "@/lib/media";

export default function DeleteBookButton({ id, title, urls }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  const remove = async () => {
    if (!window.confirm(`Delete "${title}" and all of its pages? This can't be undone.`)) return;
    setBusy(true);
    setError("");
    const supabase = createClient();
    // .select() returns the deleted rows, so a silently blocked delete shows up as an empty list.
    const { data, error: err } = await supabase.from("books").delete().eq("id", id).select("id");
    if (err || !data?.length) {
      setError(err?.message || "Not deleted. Are you signed in as the admin?");
      setBusy(false);
      return;
    }
    const paths = urls.map(mediaPathFromUrl).filter(Boolean);
    if (paths.length) await supabase.storage.from(MEDIA_BUCKET).remove(paths); // best effort
    router.refresh();
  };

  return (
    <span className="inline-flex flex-col items-start">
      <button type="button" onClick={remove} disabled={busy} className="font-semibold text-red-600 hover:underline disabled:opacity-50">
        {busy ? "Deleting…" : "Delete"}
      </button>
      {error && <span role="alert" className="text-xs text-red-600">{error}</span>}
    </span>
  );
}
