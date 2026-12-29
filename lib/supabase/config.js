export const supabaseUrl = process.env.NEXT_PUBLIC_SUPABASE_URL;
export const supabaseKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
export const isSupabaseConfigured = Boolean(supabaseUrl && supabaseKey);
export const MEDIA_BUCKET = "storynest-media";
export const PAID_MEDIA_BUCKET = "storynest-paid-media"; // private: paid pages past the free preview, served only by signed URLs
