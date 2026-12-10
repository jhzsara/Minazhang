# aftershow — rebuild plan

This branch replaces the previous MINAFLIX presentation with a mobile-first TV discovery and fandom community experience.

## Front end
- Discover / trending and series rails via TMDB API.
- Search, detail pages, cast, trailers and legal regional provider data.
- Personal watchlist, saved interests and local ratings/reviews.
- Mood-based discovery entry points.
- Fandom games (This or That, Hot Take Hotline, Quote Detective).
- TV-taste profile, account screens and community matching preview.

## Important backend state
The existing Supabase project referenced by the previous site is `eaygnfaswhkkblzshgms` and is currently paused/inactive. Account UI is wired to Supabase Auth but will clearly report when the backend is unavailable. Live profiles, ratings sync, matching, stranger chat, moderation, blocking/reporting and realtime chat are NOT live until the project is restored and database migrations / RLS policies are applied.

## Required before public launch
1. Restore the MinaZhang Supabase project.
2. Apply the planned schema for profiles, show interests, ratings, matches, conversations, messages, blocks and reports with RLS.
3. Add a privacy policy, community rules, safety workflows and account deletion.
4. Configure TMDB attribution and secure an explicit commercial-use permission before monetising.
5. Test signup, email confirmation, reset-password, moderation and mobile layouts.
6. Review Play Store policies before packaging as Android app.

No Supabase service-role key or private credential belongs in this repository.
