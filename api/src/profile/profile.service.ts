import { BadRequestException, Injectable, ServiceUnavailableException } from '@nestjs/common';
import { AuthUser } from '../auth/auth.types';
import { SupabaseService } from '../supabase/supabase.service';
import { AVATAR_BUCKET, avatarPath, avatarPathFromUrl } from '../web/avatar';
import { UpdateProfileDto } from './profile.dto';

const COLUMNS = 'id, first_name, last_name, email, avatar_url, timezone, language, gender, country, show_in_rankings';

interface ProfileRow {
  id: string;
  first_name: string | null;
  last_name: string | null;
  email: string;
  avatar_url: string | null;
  timezone: string | null;
  language: string | null;
  gender: string | null;
  country: string | null;
  show_in_rankings?: boolean;
}

@Injectable()
export class ProfileService {
  constructor(private readonly supabase: SupabaseService) {}

  async get(user: AuthUser) {
    const [profile, prefs] = await Promise.all([
      this.row(user),
      this.supabase
        .asUser(user.accessToken)
        .from('learning_prefs')
        .select('level, goals, sessions_per_day, reminder_time, onboarding_done')
        .eq('user_id', user.id)
        .maybeSingle(),
    ]);
    if (prefs.error) throw new ServiceUnavailableException('Could not load your profile. Please try again.');
    return {
      profile: toProfile(profile),
      learning: prefs.data
        ? {
            level: prefs.data.level,
            goals: prefs.data.goals ?? [],
            sessionsPerDay: prefs.data.sessions_per_day,
            reminderTime: prefs.data.reminder_time,
            onboardingDone: prefs.data.onboarding_done,
          }
        : null,
    };
  }

  /** Saves through the same database function as the website, which always writes every column. */
  async update(user: AuthUser, dto: UpdateProfileDto) {
    if (dto.showInRankings !== undefined) {
      // the website writes this column directly too; the rest goes through save_profile
      const { error } = await this.supabase.asUser(user.accessToken).from('profiles').update({ show_in_rankings: dto.showInRankings }).eq('id', user.id);
      if (error) throw new ServiceUnavailableException('Could not save your profile. Please try again.');
    }
    const now = await this.row(user);
    if (Object.entries(dto).every(([key, value]) => key === 'showInRankings' || value === undefined)) return toProfile(now);
    const { data, error } = await this.supabase.asUser(user.accessToken).rpc('save_profile', {
      p_first_name: dto.firstName ?? now.first_name ?? '',
      p_last_name: dto.lastName ?? now.last_name ?? '',
      p_timezone: dto.timezone ?? now.timezone ?? 'UTC',
      p_language: dto.language ?? now.language ?? 'en',
      p_gender: dto.gender ?? now.gender ?? '',
      p_country: dto.country ?? now.country ?? '',
      p_avatar_url: now.avatar_url ?? '', // changed by the upload endpoint only (Phase 3)
    });
    if (error) {
      // P0001 = a rule the function raised itself; its text is meant for the learner
      if (error.code === 'P0001') throw new BadRequestException(error.message);
      throw new ServiceUnavailableException('Could not save your profile. Please try again.');
    }
    return toProfile(data as ProfileRow);
  }

  /** Stores a new picture in the learner's own folder, points the profile at it and removes the old one. */
  async setAvatar(user: AuthUser, file: Buffer, type: string) {
    const now = await this.row(user);
    const storage = this.supabase.asUser(user.accessToken).storage.from(AVATAR_BUCKET);
    const path = avatarPath(user.id, type);
    const upload = await storage.upload(path, file, { contentType: type, upsert: false });
    if (upload.error) throw new ServiceUnavailableException('Could not upload the photo. Please try again.');
    const url = storage.getPublicUrl(path).data.publicUrl;
    const { data, error } = await this.supabase.asUser(user.accessToken).rpc('save_profile', {
      p_first_name: now.first_name ?? '',
      p_last_name: now.last_name ?? '',
      p_timezone: now.timezone ?? 'UTC',
      p_language: now.language ?? 'en',
      p_gender: now.gender ?? '',
      p_country: now.country ?? '',
      p_avatar_url: url,
    });
    if (error) {
      await storage.remove([path]); // do not leave a picture nothing points at
      if (error.code === 'P0001') throw new BadRequestException(error.message);
      throw new ServiceUnavailableException('Could not save your photo. Please try again.');
    }
    // removing the previous picture is a courtesy: a failure is ignored
    const old = avatarPathFromUrl(now.avatar_url, user.id);
    if (old) await storage.remove([old]).catch(() => undefined);
    return toProfile(data as ProfileRow);
  }

  private async row(user: AuthUser): Promise<ProfileRow> {
    const { data, error } = await this.supabase.asUser(user.accessToken).from('profiles').select(COLUMNS).eq('id', user.id).maybeSingle();
    if (error || !data) throw new ServiceUnavailableException('Could not load your profile. Please try again.');
    return data as ProfileRow;
  }
}

const toProfile = (r: ProfileRow) => ({
  id: r.id,
  email: r.email,
  firstName: r.first_name ?? '',
  lastName: r.last_name ?? '',
  avatarUrl: r.avatar_url,
  timezone: r.timezone ?? 'UTC',
  language: r.language ?? 'en',
  gender: r.gender,
  country: r.country,
  showInRankings: r.show_in_rankings !== false,
});
