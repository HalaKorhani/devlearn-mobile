// Copied from the website (src/features/onboarding/lib/trackPreview.ts at 1a96696). Keep the two in step: same rules, same numbers.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Seniority } from "./types";

/** A technology's three level tracks (Fresh / Junior, Mid, Senior). "student" is not a track: it shares the Junior track. */
export type TrackLevel = "junior" | "mid" | "senior";

export const TRACK_LABEL: Record<TrackLevel, string> = { junior: "Fresh / Junior", mid: "Mid", senior: "Senior" };

/** The track a learner of this level starts on. Students and juniors share the Junior track. */
export const trackLevelFor = (level: Seniority): TrackLevel => (level === "mid" || level === "senior" ? level : "junior");

export interface TrackInfo { description: string | null; estimatedWeeks: number | null; publishedTopics: number; }
export interface TrackPreview { technologyId: string; name: string; tracks: Record<TrackLevel, TrackInfo>; }

const emptyTrack = (): TrackInfo => ({ description: null, estimatedWeeks: null, publishedTopics: 0 });

interface TechRow { id: string; name: string }
interface TrackRow { technology_id: string; level: string; description: string | null; estimated_weeks: number | null }
interface TopicRow { technology_id: string; level: string }

/** Joins the three reads into one preview per technology, in the order the ids were chosen. Pure, so it can be tested. */
export function buildTrackPreviews(ids: string[], techs: TechRow[], tracks: TrackRow[], topics: TopicRow[]): TrackPreview[] {
  return ids.flatMap((id) => {
    const tech = techs.find((t) => t.id === id);
    if (!tech) return [];
    const levels: Record<TrackLevel, TrackInfo> = { junior: emptyTrack(), mid: emptyTrack(), senior: emptyTrack() };
    for (const r of tracks) {
      if (r.technology_id !== id || !(r.level in levels)) continue;
      const t = levels[r.level as TrackLevel];
      t.description = r.description?.trim() || null;
      t.estimatedWeeks = r.estimated_weeks;
    }
    for (const r of topics) if (r.technology_id === id && r.level in levels) levels[r.level as TrackLevel].publishedTopics += 1;
    return [{ technologyId: id, name: tech.name, tracks: levels }];
  });
}

/**
 * The tracks of the technologies chosen in step 1, read from Supabase: the track's description and weeks
 * (technology_tracks) and how many published topics it has. A track with no published topic is not available yet.
 * Row level security only returns published technologies and topics to a learner.
 */
export async function loadTrackPreviews(supabase: SupabaseClient, ids: string[]): Promise<TrackPreview[]> {
  if (ids.length === 0) return [];
  const [techs, tracks, topics] = await Promise.all([
    supabase.from("technologies").select("id, name").in("id", ids),
    supabase.from("technology_tracks").select("technology_id, level, description, estimated_weeks").in("technology_id", ids),
    supabase.from("topics").select("technology_id, level").in("technology_id", ids).eq("status", "published"),
  ]);
  const error = techs.error ?? tracks.error ?? topics.error;
  if (error) throw new Error(error.message);
  return buildTrackPreviews(ids, techs.data ?? [], tracks.data ?? [], topics.data ?? []);
}
